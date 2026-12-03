begin;

insert into erp_private.first_admin_email(email)
values ('public-admin@example.test');

insert into auth.users(id, email, email_confirmed_at, raw_user_meta_data)
values
  (
    'fb000000-0000-4000-8000-000000000001',
    'public-admin@example.test',
    now(),
    '{"display_name":"Public Bootstrap Administrator"}'
  ),
  (
    'fb000000-0000-4000-8000-000000000002',
    'second-user@example.test',
    now(),
    '{"display_name":"Second User"}'
  ),
  (
    'fb000000-0000-4000-8000-000000000003',
    'unverified-user@example.test',
    null,
    '{"display_name":"Unverified User"}'
  );
insert into auth.sessions(id, user_id, created_at)
values
  (
    'fc000000-0000-4000-8000-000000000001',
    'fb000000-0000-4000-8000-000000000001',
    now()
  ),
  (
    'fc000000-0000-4000-8000-000000000002',
    'fb000000-0000-4000-8000-000000000002',
    now()
  ),
  (
    'fc000000-0000-4000-8000-000000000003',
    'fb000000-0000-4000-8000-000000000003',
    now()
  );

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub":"fb000000-0000-4000-8000-000000000003","session_id":"fc000000-0000-4000-8000-000000000003","role":"authenticated"}',
  true
);
do $$
begin
  begin
    perform public.erp_claim_invitation();
    raise exception 'An unverified signup claimed administrator access';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;

select set_config(
  'request.jwt.claims',
  '{"sub":"fb000000-0000-4000-8000-000000000001","session_id":"fc000000-0000-4000-8000-000000000001","role":"authenticated"}',
  true
);
select set_config(
  'request.jwt.claims',
  '{"sub":"fb000000-0000-4000-8000-000000000002","session_id":"fc000000-0000-4000-8000-000000000002","role":"authenticated"}',
  true
);
do $$
begin
  begin
    perform public.erp_claim_invitation();
    raise exception 'An email other than the designated email claimed setup';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;
select set_config(
  'request.jwt.claims',
  '{"sub":"fb000000-0000-4000-8000-000000000001","session_id":"fc000000-0000-4000-8000-000000000001","role":"authenticated"}',
  true
);
select public.erp_claim_invitation();

do $$
begin
  assert public.erp_context()->'profile'->>'display_name'
    = 'Public Bootstrap Administrator';
  assert exists (
    select 1 from public.role_assignments
    where staff_id = 'fb000000-0000-4000-8000-000000000001'
      and role_id = '00000000-0000-4000-8000-000000000001'
      and scope = 'global'
  );
end;
$$;

select set_config(
  'request.jwt.claims',
  '{"sub":"fb000000-0000-4000-8000-000000000002","session_id":"fc000000-0000-4000-8000-000000000002","role":"authenticated"}',
  true
);
do $$
begin
  begin
    perform public.erp_claim_invitation();
    raise exception 'A later uninvited signup claimed administrator access';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;

reset role;
set local role service_role;
do $$
begin
  assert not public.erp_admin_bootstrap_available();
  delete from public.role_assignments
    where staff_id = 'fb000000-0000-4000-8000-000000000001';
  assert not public.erp_admin_bootstrap_available();
  begin
    perform public.erp_bootstrap_administrator(
      'second-user@example.test',
      'Second Administrator'
    );
    raise exception 'The trusted bootstrap path allowed a second administrator';
  exception when check_violation then
    null;
  end;
end;
$$;

rollback;
