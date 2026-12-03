alter table public.workflow_steps
  add column parallel_approver_ids uuid[] not null default '{}' check(cardinality(parallel_approver_ids)<=9),
  add column deadline_hours integer check(deadline_hours between 1 and 8760);
alter table public.workflow_instances
  add column pending_approver_ids uuid[] not null default '{}',
  add column approval_due_at timestamptz;
alter table public.workflow_history
  add column comment text check(length(comment)<=4000);

create or replace function erp_private.workflow_visible(item public.workflow_instances)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.active_staff() and (
    item.requested_by=auth.uid() or item.approver_id=auth.uid() or
    auth.uid()=any(item.pending_approver_ids) or
    erp_private.has_permission('workflows.view',item.department_id,item.project_id,false) or
    erp_private.has_permission('workflows.manage',item.department_id,item.project_id,false)
  );
$$;

create or replace function erp_private.workflow_authorized(action_name text, payload jsonb)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  item public.workflow_instances;
  definition public.workflow_definitions;
  reference public.record_references;
  assigned boolean;
begin
  if not erp_private.active_staff() then return false; end if;
  if action_name='workflow.publish' then
    if payload->>'definitionId' is null then
      return erp_private.has_permission('workflows.manage',(payload->>'departmentId')::uuid);
    end if;
    select * into definition from public.workflow_definitions where id=(payload->>'definitionId')::uuid;
    return found and erp_private.has_permission('workflows.manage',definition.department_id);
  elsif action_name='workflow.create' then
    select d.* into definition from public.workflow_definitions d join public.workflow_versions v
      on v.definition_id=d.id where v.id=(payload->>'versionId')::uuid;
    if not found then return false; end if;
    if payload->>'referenceId' is not null then
      select * into reference from public.record_references where id=(payload->>'referenceId')::uuid;
      if not found or (definition.department_id is not null
        and definition.department_id is distinct from reference.department_id) then return false; end if;
    end if;
    return erp_private.has_permission('workflows.create',
      coalesce(reference.department_id,definition.department_id),reference.project_id,
      reference.id is null and definition.department_id is null);
  end if;
  select * into item from public.workflow_instances where id=(payload->>'id')::uuid;
  if not found then return false; end if;
  assigned := item.requested_by=auth.uid();
  return case action_name
    when 'workflow.edit' then assigned and erp_private.has_permission('workflows.edit',item.department_id,item.project_id,true)
    when 'workflow.submit' then assigned and erp_private.has_permission('workflows.submit',item.department_id,item.project_id,true)
    when 'workflow.start' then assigned and erp_private.has_permission('workflows.submit',item.department_id,item.project_id,true)
    when 'workflow.approve' then coalesce(auth.uid()=any(coalesce(nullif(item.pending_approver_ids,'{}'::uuid[]),array[item.approver_id])),false) and not assigned
      and erp_private.has_permission('workflows.approve',item.department_id,item.project_id,true)
    when 'workflow.reject' then coalesce(auth.uid()=any(coalesce(nullif(item.pending_approver_ids,'{}'::uuid[]),array[item.approver_id])),false) and not assigned
      and erp_private.has_permission('workflows.reject',item.department_id,item.project_id,true)
    when 'workflow.return' then coalesce(auth.uid()=any(coalesce(nullif(item.pending_approver_ids,'{}'::uuid[]),array[item.approver_id])),false) and not assigned
      and erp_private.has_permission('workflows.reject',item.department_id,item.project_id,true)
    when 'workflow.complete' then
      (assigned and erp_private.has_permission('workflows.edit',item.department_id,item.project_id,true))
      or erp_private.has_permission('workflows.manage',item.department_id,item.project_id)
    when 'workflow.reassign' then
      erp_private.has_permission('workflows.manage',item.department_id,item.project_id)
    else false end;
end;
$$;

create or replace function erp_private.workflow_command(action_name text, payload jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  version_key uuid := (payload->>'versionId')::uuid;
  reference_key uuid := (payload->>'referenceId')::uuid;
  definition_key uuid := (payload->>'definitionId')::uuid;
  version_number integer;
  step_count integer;
  next_step public.workflow_steps;
  item public.workflow_instances;
  updated public.workflow_instances;
  next_status text;
  next_title text;
  remaining_approvers uuid[];
  next_approvers uuid[];
  next_deadline timestamptz;
  comment_text text := nullif(btrim(payload->>'comment'),'');
  replaced_approver uuid := (payload->>'replacedApproverId')::uuid;
  replacement_approver uuid := (payload->>'replacementApproverId')::uuid;
begin
  perform pg_advisory_xact_lock_shared(70101);
  if action_name='workflow.publish' then
    if definition_key is not null then
      perform 1 from public.workflow_definitions where id=definition_key for update;
    end if;
    if not erp_private.workflow_authorized(action_name,payload) then raise insufficient_privilege; end if;
    if definition_key is null then
      insert into public.workflow_definitions(name,department_id)
        values(btrim(payload->>'name'),(payload->>'departmentId')::uuid) returning id into definition_key;
    end if;
    step_count := jsonb_array_length(payload->'steps');
    if step_count is null or step_count not between 1 and 20 or exists (
      select 1 from jsonb_array_elements(payload->'steps') x
      left join public.staff_profiles s on s.id=(x->>'approverId')::uuid and s.active
      where s.id is null
    ) or exists (
      select 1 from jsonb_array_elements(payload->'steps') x
      cross join lateral jsonb_array_elements_text(coalesce(x->'parallelApproverIds','[]'::jsonb)) a(staff_id)
      left join public.staff_profiles p on p.id=a.staff_id::uuid and p.active
      where p.id is null or p.id=(x->>'approverId')::uuid
    ) then raise check_violation; end if;
    select coalesce(max(version),0)+1 into version_number from public.workflow_versions where definition_id=definition_key;
    insert into public.workflow_versions(definition_id,version) values(definition_key,version_number)
      returning id into version_key;
    insert into public.workflow_steps(version_id,position,name,approver_id,parallel_approver_ids,deadline_hours)
      select version_key,position,btrim(x->>'name'),(x->>'approverId')::uuid,
        array(select distinct value::uuid from jsonb_array_elements_text(coalesce(x->'parallelApproverIds','[]'::jsonb))),
        (x->>'deadlineHours')::integer
      from jsonb_array_elements(payload->'steps') with ordinality as steps(x,position);
    perform erp_private.audit(action_name,'workflow_version',version_key,null,
      jsonb_build_object('definition_id',definition_key,'version',version_number,'step_count',step_count));
    return version_key;
  elsif action_name='workflow.create' then
    if not erp_private.workflow_authorized(action_name,payload) then raise insufficient_privilege; end if;
    insert into public.workflow_instances(version_id,title,reference_id,department_id,project_id,requested_by)
      select v.id,btrim(payload->>'title'),r.id,coalesce(r.department_id,d.department_id),r.project_id,auth.uid()
      from public.workflow_versions v join public.workflow_definitions d on d.id=v.definition_id
      left join public.record_references r on r.id=reference_key where v.id=version_key
      returning * into updated;
  else
    select * into item from public.workflow_instances where id=target for update;
    if not erp_private.workflow_authorized(action_name,payload) then raise insufficient_privilege; end if;
    if (payload->>'revision')::integer is distinct from item.revision then raise check_violation; end if;
    next_title := item.title;
    case action_name
      when 'workflow.edit' then
        if item.status not in ('draft','returned') then raise check_violation; end if;
        next_status := item.status;
        next_title := btrim(payload->>'title');
      when 'workflow.submit' then
        if item.status not in ('draft','returned') then raise check_violation; end if;
        next_status := 'submitted';
      when 'workflow.start' then
        if item.status<>'submitted' then raise check_violation; end if;
        if exists (
          select 1 from public.workflow_steps s join public.staff_profiles p
            on p.id=any(array[s.approver_id]||s.parallel_approver_ids)
          where s.version_id=item.version_id and (not p.active or p.id=item.requested_by)
        ) then raise check_violation; end if;
        select * into next_step from public.workflow_steps where version_id=item.version_id and position=1;
        next_status := 'pending_approval';
      when 'workflow.approve' then
        if item.status<>'pending_approval' then raise check_violation; end if;
        remaining_approvers := array_remove(
          coalesce(nullif(item.pending_approver_ids,'{}'::uuid[]),array[item.approver_id]),auth.uid());
        if cardinality(remaining_approvers)>0 then
          select * into strict next_step from public.workflow_steps
            where version_id=item.version_id and position=item.current_step;
        else
          remaining_approvers := null;
          select * into next_step from public.workflow_steps
            where version_id=item.version_id and position=item.current_step+1;
        end if;
        next_status := case when next_step.position is null then 'approved' else 'pending_approval' end;
      when 'workflow.reject' then
        if item.status<>'pending_approval' then raise check_violation; end if;
        next_status := 'rejected';
      when 'workflow.return' then
        if item.status<>'pending_approval' then raise check_violation; end if;
        next_status := 'returned';
      when 'workflow.reassign' then
        remaining_approvers := coalesce(nullif(item.pending_approver_ids,'{}'::uuid[]),array[item.approver_id]);
        if item.status<>'pending_approval' or comment_text is null or replaced_approver is null
          or replacement_approver is null or not coalesce(replaced_approver=any(remaining_approvers),false)
          or replacement_approver=any(remaining_approvers)
          or exists (
            select 1 from public.workflow_history h where h.instance_id=item.id
              and h.action='workflow.approve' and h.step=item.current_step and h.actor_id=replacement_approver
              and h.revision>(select max(revision) from public.workflow_history
                where instance_id=item.id and action='workflow.start')
          ) or not exists (
            select 1 from public.role_assignments a join public.role_permissions p on p.role_id=a.role_id
            where a.staff_id=replacement_approver and p.permission_code='workflows.approve'
              and (a.scope in ('global','assigned') or (a.scope='department' and a.scope_id=item.department_id)
                or (a.scope='project' and a.scope_id=item.project_id))
          ) then raise check_violation; end if;
        remaining_approvers := array_replace(remaining_approvers,replaced_approver,replacement_approver);
        select * into strict next_step from public.workflow_steps
          where version_id=item.version_id and position=item.current_step;
        next_status := 'pending_approval';
      when 'workflow.complete' then
        if item.status not in ('approved','rejected') then raise check_violation; end if;
        next_status := 'completed';
      else raise insufficient_privilege;
    end case;
    if next_step.position is not null then
      next_approvers := coalesce(remaining_approvers,array[next_step.approver_id]||next_step.parallel_approver_ids);
      if exists (
        select 1 from unnest(next_approvers) approver(id)
        left join public.staff_profiles p on p.id=approver.id and p.active
        where p.id is null or p.id=item.requested_by
      ) then raise check_violation; end if;
      next_deadline := case when remaining_approvers is not null then item.approval_due_at
        else clock_timestamp()+make_interval(hours=>next_step.deadline_hours) end;
    end if;
    update public.workflow_instances set status=next_status, title=next_title,
      current_step=next_step.position, approver_id=next_approvers[1],
      pending_approver_ids=coalesce(next_approvers,'{}'::uuid[]), approval_due_at=next_deadline,
      revision=item.revision+1
      where id=target returning * into updated;
  end if;

  insert into public.workflow_history(instance_id,actor_id,action,previous_status,status,step,revision,comment)
    values(updated.id,auth.uid(),action_name,item.status,updated.status,
      coalesce(item.current_step,updated.current_step),updated.revision,
      case when action_name in ('workflow.approve','workflow.reject','workflow.return','workflow.reassign') then comment_text end);
  perform erp_private.audit(action_name,'workflow_instance',updated.id,
    case when item.id is not null then jsonb_build_object('status',item.status,'step',item.current_step) end,
    jsonb_build_object('status',updated.status,'step',updated.current_step) ||
      case when action_name='workflow.reassign' then jsonb_build_object(
        'replaced_approver_id',replaced_approver,'replacement_approver_id',replacement_approver)
      else '{}'::jsonb end,updated.id);
  if updated.approver_id is not null then
    if remaining_approvers is null then
      insert into public.notifications(recipient_id,kind,workflow_id,reference_id)
        select recipient,'approval_requested',updated.id,updated.reference_id
        from unnest(updated.pending_approver_ids) recipient;
    elsif action_name='workflow.reassign' then
      insert into public.notifications(recipient_id,kind,workflow_id,reference_id)
        values(replacement_approver,'approval_requested',updated.id,updated.reference_id);
    end if;
  elsif action_name in ('workflow.approve','workflow.reject','workflow.return') then
    insert into public.notifications(recipient_id,kind,workflow_id,reference_id)
      values(updated.requested_by,'workflow_updated',updated.id,updated.reference_id);
  end if;
  return updated.id;
end;
$$;

revoke all on function erp_private.workflow_authorized(text,jsonb),
  erp_private.workflow_command(text,jsonb) from public, anon, authenticated;

create function public.erp_approval_inbox()
returns setof public.workflow_instances language sql stable security invoker set search_path='' as $$
  select i.* from public.workflow_instances i
  where i.status='pending_approval' and (i.approver_id=auth.uid() or auth.uid()=any(i.pending_approver_ids))
  order by i.created_at desc,i.id;
$$;
revoke all on function public.erp_approval_inbox() from public, anon, authenticated;
grant execute on function public.erp_approval_inbox() to authenticated;
