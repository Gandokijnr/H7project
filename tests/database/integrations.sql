begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('bf000000-0000-4000-8000-000000000001','integrations-admin@example.test',now()),
 ('bf000000-0000-4000-8000-000000000002','integrations-staff@example.test',now());
insert into auth.sessions(id,user_id,created_at) values
 ('bf100000-0000-4000-8000-000000000001','bf000000-0000-4000-8000-000000000001',now()),
 ('bf100000-0000-4000-8000-000000000002','bf000000-0000-4000-8000-000000000002',now());
insert into public.staff_profiles(id,display_name)
select id,email from auth.users where email like 'integrations-%@example.test';
insert into public.role_assignments(role_id,staff_id,scope)
values('00000000-0000-4000-8000-000000000001','bf000000-0000-4000-8000-000000000001','global');
set local role authenticated;
do $$
begin
 perform set_config('request.jwt.claims','{"sub":"bf000000-0000-4000-8000-000000000002","session_id":"bf100000-0000-4000-8000-000000000002","role":"authenticated"}',true);
 begin
  perform public.integration_admin('status');
  raise exception 'Unprivileged staff accessed integration administration';
 exception when insufficient_privilege then null; end;
 begin
  perform public.integration_claim();
  raise exception 'Authenticated staff claimed a worker job';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"sub":"bf000000-0000-4000-8000-000000000001","session_id":"bf100000-0000-4000-8000-000000000001","role":"authenticated"}',true);
 perform public.integration_admin('rule','{"kind":"website","channel":"lead","enabled":true,"template":"","subject":"","delay":0,"representative":"bf000000-0000-4000-8000-000000000002"}');
 perform public.integration_admin('rule','{"kind":"approval_requested","channel":"email","enabled":true,"template":"Open the staff workspace","subject":"Approval reminder","delay":0}');
end $$;
set local role service_role;
do $$
declare j record;
begin
 perform public.integration_schedule();
 assert public.integration_intake('website','sub-1','{"name":"Test Lead","email":"lead-integration@example.test"}')='accepted';
 assert public.integration_intake('website','sub-1','{"name":"Test Lead","email":"lead-integration@example.test"}')='duplicate';
 select * into j from public.integration_claim();
 assert j.kind='website';
 assert not exists(select 1 from public.integration_claim());
 perform public.integration_finish(j.id,gen_random_uuid(),null,null,false);
 assert public.integration_capture(j.id,j.lease)<>'duplicate_contact';
 assert public.integration_intake('website','sub-2','{"name":"Test Lead","email":"LEAD-INTEGRATION@example.test"}')='accepted';
 select * into j from public.integration_claim();
 assert public.integration_capture(j.id,j.lease)='duplicate_contact';
end $$;
reset role;
do $$
declare j record;
begin
 assert (select count(*) from public.sales_leads where email_key='lead-integration@example.test')=1;
 assert exists(select 1 from public.notifications where kind='lead_assigned'
   and recipient_id='bf000000-0000-4000-8000-000000000002');
 perform erp_private.integration_enqueue('email','approval_requested','test-mail',
   '{"staff":"bf000000-0000-4000-8000-000000000002"}');
 select * into j from public.integration_claim();
 assert public.integration_render(j.id,j.lease)->>'contact'='integrations-staff@example.test';
 perform public.integration_finish(j.id,j.lease,null,'provider_429',true);
 assert (select state from erp_private.integration_jobs where id=j.id)='pending';
 assert not exists(select 1 from public.integration_claim());
 update erp_private.integration_jobs set available_at=now() where id=j.id;
 select * into j from public.integration_claim();
 assert j.attempts=2;
 perform public.integration_delivery('delivery-first','test-mail-ref','email.delivered',now());
 perform public.integration_finish(j.id,j.lease,'test-mail-ref',null,false);
 perform public.integration_delivery('delivery-first','test-mail-ref','email.failed',now()+interval '1 hour');
 assert (select state='sent' and delivery_status='email.delivered' and attempts=2
   from erp_private.integration_jobs where id=j.id);
end $$;
rollback;
