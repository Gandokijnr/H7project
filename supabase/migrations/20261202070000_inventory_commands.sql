create function erp_private.inventory_project(action_name text, payload jsonb)
returns uuid language sql stable security definer set search_path = '' as $$
  select case
    when action_name in ('project.save','project.archive') then (payload->>'id')::uuid
    when action_name='document.finalize' then (select f.project_id from public.project_files f where f.id=(payload->>'id')::uuid)
    when (action_name='unit.save' and payload->>'id' is null) or action_name in ('document.prepare','reservation.expire')
      then (payload->>'projectId')::uuid
    else (select u.project_id from public.property_units u where u.id=(payload->>'id')::uuid)
  end;
$$;

create function public.inventory_authorize(action_name text, payload jsonb)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare project_key uuid;
begin
  if not erp_private.active_staff() then return false; end if;
  if action_name='type.save' then return erp_private.has_permission('property_types.manage'); end if;
  project_key := erp_private.inventory_project(action_name,payload);
  if action_name='project.save' and payload->>'id' is null then
    return erp_private.has_permission('projects.create',(select department_id from erp_private.portfolio_department));
  end if;
  if project_key is null then return false; end if;
  if action_name='project.save' then
    return erp_private.project_permission('projects.edit',project_key)
      or erp_private.project_permission('projects.manage',project_key);
  end if;
  if action_name='project.archive' then
    return erp_private.project_permission('projects.archive',project_key)
      or erp_private.project_permission('projects.manage',project_key);
  end if;
  if action_name='document.prepare' then
    return erp_private.project_permission(case when payload->>'unitId' is null then 'projects.manage'
      else 'inventory.manage' end,project_key);
  end if;
  if action_name='document.finalize' then
    return exists(select 1 from public.project_files f where f.id=(payload->>'id')::uuid
      and f.created_by=auth.uid()
      and erp_private.project_permission(case when f.unit_id is null then 'projects.manage'
        else 'inventory.manage' end,project_key));
  end if;
  return case
    when action_name='unit.save' and payload->>'id' is null then
      erp_private.project_permission('inventory.create',project_key) or erp_private.project_permission('inventory.manage',project_key)
    when action_name='unit.save' then
      erp_private.project_permission('inventory.edit',project_key) or erp_private.project_permission('inventory.manage',project_key)
    when action_name in ('unit.status','unit.reserve','unit.cancel','reservation.expire') then
      erp_private.project_permission('inventory.manage',project_key)
    else false end;
end;
$$;

create function erp_private.save_project(payload jsonb, prior public.projects)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  parent_key uuid := (payload->>'parentId')::uuid;
  manager_key uuid := (payload->>'managerId')::uuid;
  next_status text := payload->>'status';
  saved public.projects;
begin
  if prior.status='archived' or next_status='archived' or (manager_key is not null and manager_key is distinct from prior.manager_id
    and not exists(select 1 from public.staff_profiles where id=manager_key and active)) then raise check_violation; end if;
  if parent_key is not null and parent_key is distinct from prior.parent_id then
    if not erp_private.projects_read(parent_key) then raise insufficient_privilege; end if;
    if exists(
      with recursive ancestors(id,parent_id) as (
        select p.id,p.parent_id from public.projects p where p.id=parent_key
        union select p.id,p.parent_id from public.projects p join ancestors a on a.parent_id=p.id
      ) select 1 from ancestors where id=prior.id
    ) then raise check_violation; end if;
  end if;
  if prior.id is null then
    insert into public.projects(reference,name,location,description,category,parent_id,manager_id,department_id,status,confirmed)
    values(upper(btrim(payload->>'reference')),btrim(payload->>'name'),payload->>'location',payload->>'description',
      payload->>'category',parent_key,manager_key,(select department_id from erp_private.portfolio_department),
      next_status,(payload->>'confirmed')::boolean) returning * into saved;
    insert into public.record_references(record_type,record_id,department_id,project_id)
      values('project',saved.id,saved.department_id,saved.id);
  else
    update public.projects set reference=upper(btrim(payload->>'reference')),name=btrim(payload->>'name'),
      location=payload->>'location',description=payload->>'description',category=payload->>'category',
      parent_id=parent_key,manager_id=manager_key,status=next_status,confirmed=(payload->>'confirmed')::boolean,
      updated_at=clock_timestamp() where id=prior.id returning * into saved;
  end if;
  perform erp_private.audit(case when prior.id is null then 'project.create' else 'project.edit' end,
    'project',saved.id,case when prior.id is not null then to_jsonb(prior)-'description' end,to_jsonb(saved)-'description');
  return saved.id;
end;
$$;

create function erp_private.save_unit(payload jsonb, project public.projects, prior public.property_units)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  type_key uuid := (payload->>'propertyTypeId')::uuid;
  price numeric := (payload->>'askingPrice')::numeric;
  area numeric := (payload->>'areaSqm')::numeric;
  saved public.property_units;
begin
  if project.status='archived' or (prior.id is null and project.status<>'active')
    or (payload->>'projectId')::uuid is distinct from project.id
    or (type_key is distinct from prior.property_type_id and not exists(select 1 from public.property_types where id=type_key and active))
    or price is distinct from trunc(price,2) or area is distinct from trunc(area,2)
  then raise check_violation; end if;
  if prior.id is null then
    insert into public.property_units(reference,project_id,property_type_id,unit_number,building,floor,area_sqm,bedrooms,asking_price,notes)
    values(upper(btrim(payload->>'reference')),project.id,type_key,btrim(payload->>'unitNumber'),payload->>'building',
      payload->>'floor',area,(payload->>'bedrooms')::integer,price,payload->>'notes') returning * into saved;
    insert into public.record_references(record_type,record_id,department_id,project_id)
      values('property_unit',saved.id,project.department_id,project.id);
  else
    update public.property_units set reference=upper(btrim(payload->>'reference')),property_type_id=type_key,
      unit_number=btrim(payload->>'unitNumber'),building=payload->>'building',floor=payload->>'floor',
      area_sqm=area,bedrooms=(payload->>'bedrooms')::integer,asking_price=price,notes=payload->>'notes',
      updated_at=clock_timestamp() where id=prior.id returning * into saved;
  end if;
  perform erp_private.audit(case when prior.id is null then 'unit.create' else 'unit.edit' end,'property_unit',saved.id,
    case when prior.id is not null then jsonb_build_object('reference',prior.reference,'asking_price',prior.asking_price::text,'status',prior.status) end,
    jsonb_build_object('reference',saved.reference,'asking_price',saved.asking_price::text,'status',saved.status));
  return saved.id;
end;
$$;

create function erp_private.change_unit(action_name text, payload jsonb, project public.projects, prior public.property_units)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  next_status text := payload->>'status';
  expiry timestamptz := (payload->>'expiresAt')::timestamptz;
  event_at timestamptz := clock_timestamp();
  related uuid;
begin
  if prior.id is null or project.status='archived' then raise check_violation; end if;
  if project.status<>'active' and action_name<>'unit.cancel' then raise check_violation; end if;
  if action_name='unit.reserve' then
    if prior.status<>'available' or (expiry is not null and expiry<=event_at) then raise check_violation; end if;
    insert into public.unit_reservations(unit_id,created_by,expires_at,created_at)
      values(prior.id,auth.uid(),expiry,event_at) returning id into related;
    next_status := 'reserved';
  elsif action_name='unit.cancel' then
    if prior.status<>'reserved' then raise check_violation; end if;
    update public.unit_reservations set status='cancelled',closed_at=event_at
      where unit_id=prior.id and status='active' returning id into related;
    if not found then raise check_violation; end if;
    next_status := 'available';
  elsif prior.status='reserved' and next_status='sold' then
    update public.unit_reservations set status='converted',closed_at=event_at
      where unit_id=prior.id and status='active' and (expires_at is null or expires_at>event_at)
      returning id into related;
    if not found then raise check_violation; end if;
  elsif prior.status='sold' and next_status='allocated' then
    insert into public.unit_allocations(unit_id,created_by) values(prior.id,auth.uid()) returning id into related;
  elsif prior.status='allocated' and next_status='handed_over' then
    update public.unit_allocations set handed_over_at=event_at
      where unit_id=prior.id and handed_over_at is null returning id into related;
    if not found then raise check_violation; end if;
  elsif not coalesce((prior.status='available' and next_status='unavailable')
    or (prior.status='unavailable' and next_status='available'),false)
  then raise check_violation; end if;
  update public.property_units set status=next_status,updated_at=event_at where id=prior.id;
  perform erp_private.audit(action_name,'property_unit',prior.id,jsonb_build_object('status',prior.status),
    jsonb_build_object('status',next_status,'transaction_id',related,'expires_at',expiry));
  return prior.id;
end;
$$;

create function erp_private.expire_project_reservations(project_key uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare expired record; expired_count integer := 0; event_at timestamptz := clock_timestamp();
begin
  for expired in select r.id,r.unit_id from public.unit_reservations r
    join public.property_units u on u.id=r.unit_id
    where u.project_id=project_key and u.status='reserved' and r.status='active' and r.expires_at<=event_at
    order by r.expires_at,r.id limit 250
  loop
    update public.unit_reservations set status='expired',closed_at=event_at where id=expired.id;
    update public.property_units set status='available',updated_at=event_at where id=expired.unit_id;
    perform erp_private.audit('unit.expire','property_unit',expired.unit_id,jsonb_build_object('status','reserved'),
      jsonb_build_object('status','available','transaction_id',expired.id));
    expired_count := expired_count+1;
  end loop;
  return expired_count;
end;
$$;

create function public.inventory_execute(action_name text, payload jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  project_key uuid;
  project public.projects;
  unit public.property_units;
  prior_type public.property_types;
  saved_type public.property_types;
  file public.project_files;
  unit_key uuid := (payload->>'unitId')::uuid;
  object_key text;
begin
  if not public.inventory_authorize(action_name,payload) then raise insufficient_privilege; end if;
  perform pg_advisory_xact_lock_shared(70101);
  if action_name='project.save' then perform pg_advisory_xact_lock(70102); end if;
  project_key := erp_private.inventory_project(action_name,payload);
  if project_key is not null then
    select * into project from public.projects where id=project_key for update;
  end if;
  if not public.inventory_authorize(action_name,payload) then raise insufficient_privilege; end if;

  if action_name='type.save' then
    if target is null then
      insert into public.property_types(name,active)
        values(btrim(payload->>'name'),(payload->>'active')::boolean) returning * into saved_type;
    else
      select * into strict prior_type from public.property_types where id=target for update;
      update public.property_types set name=btrim(payload->>'name'),active=(payload->>'active')::boolean
        where id=target returning * into saved_type;
    end if;
    perform erp_private.audit(action_name,'property_type',saved_type.id,
      case when prior_type.id is not null then to_jsonb(prior_type) end,to_jsonb(saved_type));
    target := saved_type.id;
  elsif action_name='project.save' then
    target := erp_private.save_project(payload,project);
  elsif action_name='project.archive' then
    if project.status='archived' or exists(
      select 1 from public.property_units where project_id=project_key and status in ('reserved','allocated')
    ) then raise check_violation; end if;
    update public.projects set status='archived',updated_at=clock_timestamp() where id=target;
    perform erp_private.audit(action_name,'project',target,jsonb_build_object('status',project.status),
      jsonb_build_object('status','archived'));
  elsif action_name='reservation.expire' then
    return jsonb_build_object('expired',erp_private.expire_project_reservations(project_key));
  elsif action_name='document.prepare' then
    if project.status='archived' or (unit_key is not null and not exists(
      select 1 from public.property_units where id=unit_key and project_id=project_key
    )) then raise check_violation; end if;
    insert into public.project_files(project_id,unit_id,name,kind,mime_type,created_by)
      values(project_key,unit_key,btrim(payload->>'name'),payload->>'kind',payload->>'mimeType',auth.uid()) returning * into file;
    return jsonb_build_object('id',file.id,'path','inventory/' || project_key || '/' || file.id);
  elsif action_name='document.finalize' then
    select * into strict file from public.project_files where id=target for update;
    if file.ready_at is not null then return jsonb_build_object('id',target); end if;
    if project.status='archived' then raise check_violation; end if;
    object_key := 'inventory/' || project_key || '/' || file.id;
    if not exists(select 1 from storage.objects where bucket_id='erp-private' and name=object_key
      and metadata->>'mimetype'=file.mime_type) then raise check_violation; end if;
    update public.project_files set ready_at=clock_timestamp() where id=target;
    perform erp_private.audit('document.upload','project_file',target,null,
      jsonb_build_object('kind',file.kind,'unit_id',file.unit_id));
  else
    if target is not null then select * into strict unit from public.property_units where id=target for update; end if;
    if action_name='unit.save' then target := erp_private.save_unit(payload,project,unit);
    else target := erp_private.change_unit(action_name,payload,project,unit); end if;
  end if;
  return jsonb_build_object('id',target);
end;
$$;

create function public.inventory_activity(project_key uuid, unit_key uuid default null)
returns table(id uuid,actor_id uuid,action text,record_type text,record_id uuid,
  previous_values jsonb,updated_values jsonb,created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select a.id,a.actor_id,a.action,a.record_type,a.record_id,a.previous_values,a.updated_values,a.created_at
  from public.audit_events a
  where (unit_key is null and a.record_type='project' and a.record_id=project_key and erp_private.projects_read(project_key))
    or (a.record_type='property_unit' and erp_private.inventory_read(project_key)
      and exists(select 1 from public.property_units u where u.id=a.record_id and u.project_id=project_key
        and (unit_key is null or u.id=unit_key)))
    or (a.record_type='project_file' and exists(select 1 from public.project_files f
      where f.id=a.record_id and f.project_id=project_key and (unit_key is null or f.unit_id=unit_key)
      and case when f.unit_id is null then erp_private.projects_read(project_key) else erp_private.inventory_read(project_key) end))
  order by a.created_at desc,a.id desc;
$$;
create index audit_events_record_idx on public.audit_events(record_type,record_id,created_at desc);

revoke all on function erp_private.inventory_project(text,jsonb),erp_private.save_project(jsonb,public.projects),
  erp_private.save_unit(jsonb,public.projects,public.property_units),
  erp_private.change_unit(text,jsonb,public.projects,public.property_units),erp_private.expire_project_reservations(uuid)
  from public,anon,authenticated;
revoke all on function public.inventory_authorize(text,jsonb),public.inventory_execute(text,jsonb),
  public.inventory_activity(uuid,uuid) from public,anon,authenticated;
grant execute on function public.inventory_authorize(text,jsonb),public.inventory_execute(text,jsonb),
  public.inventory_activity(uuid,uuid) to authenticated;

update storage.buckets set file_size_limit=10485760,
  allowed_mime_types=array['application/pdf','image/jpeg','image/png','image/webp']
where id='erp-private';

create function erp_private.inventory_file_allowed(object_name text, upload boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(
    select 1 from public.project_files f join public.projects p on p.id=f.project_id
    where object_name=('inventory/' || f.project_id || '/' || f.id)
      and case when upload then f.ready_at is null and f.created_by=auth.uid() and p.status<>'archived'
        and erp_private.project_permission(case when f.unit_id is null then 'projects.manage' else 'inventory.manage' end,f.project_id)
      else f.ready_at is not null and case when f.unit_id is null then erp_private.projects_read(f.project_id)
        else erp_private.inventory_read(f.project_id) end end
  );
$$;
revoke all on function erp_private.inventory_file_allowed(text,boolean) from public,anon,authenticated;
grant execute on function erp_private.inventory_file_allowed(text,boolean) to authenticated;
create policy inventory_file_upload on storage.objects for insert to authenticated
  with check (bucket_id='erp-private' and erp_private.inventory_file_allowed(name,true));
create policy inventory_file_read on storage.objects for select to authenticated
  using (bucket_id='erp-private' and erp_private.inventory_file_allowed(name,false));
