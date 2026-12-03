begin;

insert into auth.users(id, email, email_confirmed_at)
values (
  'fa000000-0000-4000-8000-000000000001',
  'first-admin@example.test',
  now()
);

do $$
begin
  assert public.erp_admin_bootstrap_available();
end;
$$;

set local role service_role;
select public.erp_bootstrap_administrator(
  'first-admin@example.test',
  'Verification administrator'
);

do $$
begin
  assert not public.erp_admin_bootstrap_available();
  assert exists (
    select 1 from public.staff_profiles
    where id = 'fa000000-0000-4000-8000-000000000001'
      and display_name = 'Verification administrator'
      and department_id = (
        select id from public.departments where name = 'Executive Management'
      )
  );
  assert exists (
    select 1 from public.role_assignments
    where staff_id = 'fa000000-0000-4000-8000-000000000001'
      and role_id = '00000000-0000-4000-8000-000000000001'
      and scope = 'global'
  );
  begin
    perform public.erp_bootstrap_administrator(
      'first-admin@example.test',
      'Second administrator'
    );
    raise exception 'A second initial administrator was allowed';
  exception when check_violation then
    null;
  end;
end;
$$;

reset role;
set local role anon;
do $$
begin
  begin
    perform public.erp_admin_bootstrap_available();
    raise exception 'Anonymous bootstrap status access was allowed';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;

rollback;
