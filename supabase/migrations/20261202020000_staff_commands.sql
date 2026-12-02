create function erp_private.staff_authorized(action_name text, payload jsonb)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.active_staff() and case action_name
    when 'profile.edit' then true
    when 'staff.edit' then erp_private.has_permission('staff.manage')
    when 'department.save' then erp_private.has_permission('departments.manage')
    when 'role.save' then erp_private.has_permission('roles.manage')
    when 'role.assign' then erp_private.has_permission('roles.manage')
    when 'role.revoke' then erp_private.has_permission('roles.manage')
    when 'settings.edit' then erp_private.has_permission('settings.manage')
    when 'reference.create' then erp_private.has_permission('settings.manage')
    else false end;
$$;

create function erp_private.assert_system_admin()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from public.role_assignments a
    join public.staff_profiles s on s.id=a.staff_id
    join public.roles r on r.id=a.role_id
    where r.system_role and a.scope='global' and s.active
  ) then raise check_violation; end if;
end;
$$;

create function erp_private.staff_command(action_name text, payload jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  department uuid := (payload->>'departmentId')::uuid;
  manager uuid := (payload->>'managerId')::uuid;
  head uuid := (payload->>'headId')::uuid;
  role_key uuid := (payload->>'roleId')::uuid;
  member uuid := (payload->>'staffId')::uuid;
  scope_key uuid := (payload->>'scopeId')::uuid;
  previous jsonb;
  current_values jsonb;
  entity text;
  cleared_id uuid;
begin
  perform pg_advisory_xact_lock(70101);
  if not erp_private.staff_authorized(action_name,payload) then raise insufficient_privilege; end if;
  if action_name='profile.edit' then
    target := auth.uid();
    update public.staff_profiles set display_name=btrim(payload->>'displayName') where id=target;
    -- Record the change without copying personal profile details into audit.
    entity := 'staff';
  elsif action_name='staff.edit' then
    if exists (
      with recursive chain(id,manager_id) as (
        select s.id,s.manager_id from public.staff_profiles s where s.id=manager
        union
        select s.id,s.manager_id from public.staff_profiles s join chain c on s.id=c.manager_id
      ) select 1 from chain where id=target
    ) then raise check_violation; end if;
    select jsonb_build_object('department_id',department_id,'manager_id',manager_id,'active',active)
      into previous from public.staff_profiles where id=target;
    if previous is null then raise no_data_found; end if;
    update public.staff_profiles set department_id=department, manager_id=manager,
      sessions_valid_after=case when active and not (payload->>'active')::boolean
        then clock_timestamp() else sessions_valid_after end,
      active=(payload->>'active')::boolean, display_name=btrim(payload->>'displayName') where id=target
      returning jsonb_build_object('department_id',department_id,'manager_id',manager_id,'active',active) into current_values;
    for cleared_id in
      update public.departments set head_id=null where head_id=target
        and (id is distinct from department or not (payload->>'active')::boolean)
      returning id
    loop
      perform erp_private.audit('department.head_cleared','department',cleared_id,
        jsonb_build_object('head_id',target),jsonb_build_object('head_id',null));
    end loop;
    perform erp_private.assert_system_admin();
    entity := 'staff';
  elsif action_name='department.save' then
    if head is not null and not exists (
      select 1 from public.staff_profiles s where s.id=head and s.department_id=target and s.active
    ) then raise check_violation; end if;
    if target is null then
      insert into public.departments(name) values(btrim(payload->>'name')) returning id into target;
    else
      select jsonb_build_object('name',name,'head_id',head_id) into previous from public.departments where id=target;
      if previous is null then raise no_data_found; end if;
      update public.departments set name=btrim(payload->>'name'),head_id=head where id=target;
    end if;
    current_values := jsonb_build_object('name',payload->>'name','head_id',head);
    entity := 'department';
  elsif action_name='role.save' then
    if target is null then
      insert into public.roles(name) values(btrim(payload->>'name')) returning id into target;
    else
      select jsonb_build_object('name',r.name,'permissions',coalesce((
        select jsonb_agg(p.permission_code order by p.permission_code)
        from public.role_permissions p where p.role_id=r.id), '[]'::jsonb))
        into previous from public.roles r where r.id=target and not r.system_role;
      if previous is null then raise insufficient_privilege; end if;
      update public.roles set name=btrim(payload->>'name') where id=target;
      delete from public.role_permissions where role_id=target;
    end if;
    insert into public.role_permissions(role_id,permission_code)
      select target, value from jsonb_array_elements_text(payload->'permissions')
      group by value;
    current_values := jsonb_build_object('name',payload->>'name','permissions',payload->'permissions');
    entity := 'role';
  elsif action_name='role.assign' then
    if not exists(select 1 from public.staff_profiles where id=member and active)
      or ((payload->>'scope')='department' and not exists(select 1 from public.departments where id=scope_key))
      or ((payload->>'scope')='project' and not exists(
        select 1 from public.record_references where project_id=scope_key))
      or ((payload->>'scope')<>'global' and exists(select 1 from public.roles where id=role_key and system_role))
    then raise check_violation; end if;
    insert into public.role_assignments(role_id,staff_id,scope,scope_id)
      values(role_key,member,payload->>'scope',scope_key) returning id,to_jsonb(role_assignments)
      into target,current_values;
    entity := 'role_assignment';
  elsif action_name='role.revoke' then
    delete from public.role_assignments where id=target returning to_jsonb(role_assignments) into previous;
    if previous is null then raise no_data_found; end if;
    perform erp_private.assert_system_admin();
    entity := 'role_assignment';
  elsif action_name='settings.edit' then
    select jsonb_build_object('organization_name',organization_name)
      into previous from public.system_settings where id;
    update public.system_settings set organization_name=btrim(payload->>'organizationName') where id
      returning jsonb_build_object('organization_name',organization_name) into current_values;
    entity := 'system_settings';
  elsif action_name='reference.create' then
    insert into public.record_references(record_type,record_id,department_id,project_id)
      values(payload->>'recordType',(payload->>'recordId')::uuid,department,(payload->>'projectId')::uuid)
      returning id,to_jsonb(record_references) into target,current_values;
    entity := 'record_reference';
  end if;
  perform erp_private.audit(action_name,entity,target,previous,current_values);
  return target;
end;
$$;

revoke all on function erp_private.staff_authorized(text,jsonb),
  erp_private.staff_command(text,jsonb), erp_private.assert_system_admin()
  from public, anon, authenticated;
