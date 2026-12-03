\set ON_ERROR_STOP on
begin;
select set_config('erp.bootstrap_email', :'staff_email',true) is not null as email_supplied;
select set_config('erp.bootstrap_name', :'staff_name',true) is not null as name_supplied;

do $$
declare
  staff_id_value uuid;
  name_value text := btrim(current_setting('erp.bootstrap_name'));
begin
  perform pg_advisory_xact_lock(70101);
  select id into strict staff_id_value from auth.users
  where lower(email)=lower(current_setting('erp.bootstrap_email')) and email_confirmed_at is not null;
  if exists(
    select 1 from public.role_assignments where role_id='00000000-0000-4000-8000-000000000001'
      and staff_id=staff_id_value and scope='global'
  ) then return; end if;
  if exists(select 1 from public.role_assignments a join public.roles r on r.id=a.role_id where r.system_role)
  then raise exception 'Bootstrap is only for the first system administrator'; end if;
  insert into public.staff_profiles(id,display_name,department_id) values (staff_id_value,name_value,
    (select id from public.departments where name='Executive Management'));
  insert into public.role_assignments(role_id,staff_id,scope)
    values ('00000000-0000-4000-8000-000000000001',staff_id_value,'global');
  insert into erp_private.admin_bootstrap_state default values;
  insert into public.audit_events(action,record_type,record_id)
    values ('staff.bootstrap','staff',staff_id_value);
end;
$$;

commit;
