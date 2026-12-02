create function erp_private.task_context(payload jsonb)
returns table(department_id uuid,project_id uuid,reference_id uuid)
language plpgsql stable security definer set search_path = '' as $$
declare
  assignee public.staff_profiles;
  reference public.record_references;
  workflow public.workflow_instances;
begin
  select * into assignee from public.staff_profiles where id=(payload->>'assigneeId')::uuid and active;
  if not found then return; end if;
  if payload->>'workflowId' is not null then
    select * into workflow from public.workflow_instances where id=(payload->>'workflowId')::uuid;
    if not found or not erp_private.workflow_visible(workflow) or
      (payload->>'referenceId' is not null and (payload->>'referenceId')::uuid is distinct from workflow.reference_id)
    then return; end if;
    return query select workflow.department_id,workflow.project_id,workflow.reference_id;
  elsif payload->>'referenceId' is not null then
    select * into reference from public.record_references where id=(payload->>'referenceId')::uuid;
    if found then return query select reference.department_id,reference.project_id,reference.id; end if;
  else
    return query select assignee.department_id,null::uuid,null::uuid;
  end if;
end;
$$;

create function erp_private.task_authorized(action_name text, payload jsonb)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  item public.tasks;
  context record;
  assigned boolean;
begin
  if not erp_private.active_staff() then return false; end if;
  if action_name='task.create' then
    select * into context from erp_private.task_context(payload);
    return found and erp_private.has_permission('tasks.create',context.department_id,context.project_id,
      (payload->>'assigneeId')::uuid=auth.uid()
        and payload->>'referenceId' is null and payload->>'workflowId' is null);
  end if;
  select * into item from public.tasks where id=(payload->>'id')::uuid;
  if not found then return false; end if;
  assigned := item.assignee_id=auth.uid();
  return case action_name
    when 'task.edit' then erp_private.has_permission('tasks.manage',item.department_id,item.project_id,assigned)
    when 'task.status' then erp_private.has_permission('tasks.edit',item.department_id,item.project_id,assigned)
    when 'task.comment' then erp_private.task_visible(item)
      and erp_private.has_permission('tasks.edit',item.department_id,item.project_id,assigned)
    when 'task.archive' then erp_private.has_permission('tasks.archive',item.department_id,item.project_id,assigned)
    else false end;
end;
$$;

create function erp_private.task_command(action_name text, payload jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  assignee uuid := (payload->>'assigneeId')::uuid;
  workflow uuid := (payload->>'workflowId')::uuid;
  context record;
  item public.tasks;
  updated public.tasks;
  comment_id uuid;
  next_status text := payload->>'status';
begin
  perform pg_advisory_xact_lock_shared(70101);
  if action_name<>'task.create' then
    select * into item from public.tasks where id=target for update;
  end if;
  if not erp_private.task_authorized(action_name,payload) then raise insufficient_privilege; end if;
  if action_name='task.create' then
    select * into context from erp_private.task_context(payload);
    insert into public.tasks(title,assignee_id,created_by, department_id,project_id,reference_id,workflow_id,priority,due_on)
      values(btrim(payload->>'title'),assignee,auth.uid(),context.department_id,context.project_id,
        context.reference_id,workflow,payload->>'priority',(payload->>'dueOn')::date)
      returning * into updated;
  elsif action_name='task.comment' then
    if item.status='archived' then raise check_violation; end if;
    insert into public.task_comments(task_id,author_id,body)
      values(target,auth.uid(),btrim(payload->>'body')) returning id into comment_id;
    perform erp_private.audit(action_name,'task_comment',comment_id,null,
      jsonb_build_object('task_id',target),item.workflow_id);
    return comment_id;
  elsif action_name='task.edit' then
    if item.status='archived' or not exists(select 1 from public.staff_profiles where id=assignee and active)
    then raise check_violation; end if;
    update public.tasks set title=btrim(payload->>'title'),assignee_id=assignee,
      priority=payload->>'priority',due_on=(payload->>'dueOn')::date where id=target returning * into updated;
  elsif action_name='task.status' then
    if not coalesce((item.status='open' and next_status in ('in_progress','completed'))
      or (item.status='in_progress' and next_status in ('open','completed')),false)
    then raise check_violation; end if;
    update public.tasks set status=next_status where id=target returning * into updated;
  elsif action_name='task.archive' then
    if item.status<>'completed' then raise check_violation; end if;
    update public.tasks set status='archived' where id=target returning * into updated;
  end if;

  perform erp_private.audit(action_name,'task',updated.id,
    case when item.id is not null then jsonb_build_object(
      'assignee_id',item.assignee_id,'priority',item.priority,'status',item.status,'due_on',item.due_on) end,
    jsonb_build_object('assignee_id',updated.assignee_id,'priority',updated.priority,
      'status',updated.status,'due_on',updated.due_on),updated.workflow_id);
  if item.assignee_id is distinct from updated.assignee_id then
    insert into public.notifications(recipient_id,kind,task_id,workflow_id,reference_id)
      values(updated.assignee_id,'task_assigned',updated.id,updated.workflow_id,updated.reference_id);
  end if;
  return updated.id;
end;
$$;

create function public.erp_authorize(action_name text, payload jsonb)
returns boolean language plpgsql stable security definer set search_path = '' as $$
begin
  if action_name like 'workflow.%' then
    return erp_private.workflow_authorized(action_name,payload);
  elsif action_name like 'task.%' then
    return erp_private.task_authorized(action_name,payload);
  elsif action_name='notification.read' then
    return erp_private.active_staff() and exists(
      select 1 from public.notifications where id=(payload->>'id')::uuid and recipient_id=auth.uid());
  end if;
  return erp_private.staff_authorized(action_name,payload);
end;
$$;

create function public.erp_execute(action_name text, payload jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare target uuid := (payload->>'id')::uuid;
begin
  if action_name like 'workflow.%' then
    return erp_private.workflow_command(action_name,payload);
  elsif action_name like 'task.%' then
    return erp_private.task_command(action_name,payload);
  elsif action_name='notification.read' then
    perform pg_advisory_xact_lock_shared(70101);
    if not public.erp_authorize(action_name,payload) then raise insufficient_privilege; end if;
    update public.notifications set read_at=coalesce(read_at,now()) where id=target and recipient_id=auth.uid();
    return target;
  end if;
  return erp_private.staff_command(action_name,payload);
end;
$$;

create function public.erp_directory()
returns table(id uuid,display_name text,department_id uuid)
language sql stable security definer set search_path = '' as $$
  select p.id,p.display_name,p.department_id from public.staff_profiles p
  where p.active and erp_private.active_staff() order by p.display_name,p.id;
$$;

create function public.erp_references()
returns table(id uuid,record_type text,record_id uuid,project_id uuid)
language sql stable security definer set search_path = '' as $$
  select r.id,r.record_type,r.record_id,r.project_id from public.record_references r
  where erp_private.has_permission('settings.manage')
    or erp_private.has_permission('roles.manage')
    or erp_private.has_permission('workflows.create',r.department_id,r.project_id)
    or erp_private.has_permission('tasks.create',r.department_id,r.project_id)
  order by r.record_type,r.id;
$$;

revoke all on function erp_private.task_context(jsonb), erp_private.task_authorized(text,jsonb),
  erp_private.task_command(text,jsonb) from public, anon, authenticated;
revoke all on function public.erp_authorize(text,jsonb), public.erp_execute(text,jsonb),
  public.erp_directory(), public.erp_references() from public, anon, authenticated;
grant execute on function public.erp_authorize(text,jsonb), public.erp_execute(text,jsonb),
  public.erp_directory(), public.erp_references() to authenticated;
