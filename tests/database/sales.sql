begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('f6000000-0000-4000-8000-000000000001','sales-admin@example.test',now()),
 ('f6000000-0000-4000-8000-000000000002','sales-rep@example.test',now()),
 ('f6000000-0000-4000-8000-000000000003','sales-outsider@example.test',now());
insert into auth.sessions(id,user_id,created_at)
select ('f7000000-0000-4000-8000-' || right(id::text,12))::uuid,id,clock_timestamp()
from auth.users where email in ('sales-admin@example.test','sales-rep@example.test','sales-outsider@example.test');
insert into public.staff_profiles(id,display_name) select id,email from auth.users
where email in ('sales-admin@example.test','sales-rep@example.test','sales-outsider@example.test');
insert into public.role_assignments(role_id,staff_id,scope)
values ('00000000-0000-4000-8000-000000000001','f6000000-0000-4000-8000-000000000001','global');
set local role authenticated;
do $$
declare
 admin_claims constant text := '{"sub":"f6000000-0000-4000-8000-000000000001","session_id":"f7000000-0000-4000-8000-000000000001","role":"authenticated"}';
 rep_claims constant text := '{"sub":"f6000000-0000-4000-8000-000000000002","session_id":"f7000000-0000-4000-8000-000000000002","role":"authenticated"}';
 other_claims constant text := '{"sub":"f6000000-0000-4000-8000-000000000003","session_id":"f7000000-0000-4000-8000-000000000003","role":"authenticated"}';
 rep constant uuid := 'f6000000-0000-4000-8000-000000000002';
 project_key uuid; unit_key uuid; second_unit uuid; type_key uuid; lead_key uuid; duplicate_key uuid;
 visit uuid; customer_key uuid; role_key uuid; version_key uuid; workflow_key uuid;
 payload jsonb;
begin
 perform set_config('request.jwt.claims',admin_claims,true);
 select id into project_key from public.projects where reference='CAPE';
 select id into type_key from public.property_types where name='Land';
 unit_key := (public.inventory_execute('unit.save',jsonb_build_object('projectId',project_key,'propertyTypeId',type_key,
   'reference','CRM-UNIT-1','unitNumber','1','askingPrice','100')) ->>'id')::uuid;
 second_unit := (public.inventory_execute('unit.save',jsonb_build_object('projectId',project_key,'propertyTypeId',type_key,
   'reference','CRM-UNIT-2','unitNumber','2','askingPrice','200')) ->>'id')::uuid;
 payload:=jsonb_build_object('fullName','CRM verification prospect','phone','0800 555 0111','email','lead@example.test',
  'source','website','projectId',project_key,'propertyTypeId',type_key,'unitId',unit_key,'estimatedValue','100000.00');
 lead_key:=public.sales_execute('lead.create',payload);
 begin
   perform public.sales_execute('lead.create',payload||'{"phone":"+234 800 555 0111","email":"other@example.test"}');
   raise exception 'Normalized contact duplicate was admitted';
 exception when unique_violation then null;
 end;
 begin
   perform public.sales_import(jsonb_build_array(
     '{"fullName":"Rollback row","email":"rollback@example.test","source":"referrals"}'::jsonb,
     '{"fullName":"Conflict row","email":"LEAD@EXAMPLE.TEST","source":"calls"}'::jsonb));
   raise exception 'Import with a duplicate was admitted';
 exception when unique_violation then null;
 end;
 assert not exists(select 1 from public.sales_leads where email='rollback@example.test');
 role_key:=public.erp_execute('role.save','{"name":"CRM temporary representative","permissions":["sales.view","sales.edit","workflows.approve"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',rep,'scope','assigned'));
 perform public.sales_execute('lead.assign',jsonb_build_object('id',lead_key,'representativeId',rep));

 perform set_config('request.jwt.claims',other_claims,true);
 assert not exists(select 1 from public.sales_leads where id=lead_key);
 assert (public.sales_dashboard()->>'total')::integer=0;
 begin
   perform public.sales_execute('lead.stage',jsonb_build_object('id',lead_key,'stage','contacted'));
   raise exception 'Unauthorized stage change was admitted';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claims',rep_claims,true);
 assert exists(select 1 from public.notifications where kind='lead_assigned');
 begin
   perform public.sales_execute('lead.stage',jsonb_build_object('id',lead_key,'stage','contacted'));
   raise exception 'Lead reached Contacted without a contact record';
 exception when check_violation then null;
 end;
 perform public.sales_execute('lead.activity',jsonb_build_object('id',lead_key,'kind','call','body','Discussed property preferences'));
 perform public.sales_execute('lead.stage',jsonb_build_object('id',lead_key,'stage','contacted'));
 visit:=public.sales_execute('inspection.book',jsonb_build_object('id',lead_key,'scheduledAt',clock_timestamp()+interval '2 days'));
 begin
   perform public.sales_execute('inspection.finish',jsonb_build_object('id',visit,'attended',true,'outcome','Early outcome'));
   raise exception 'A future inspection accepted an outcome';
 exception when check_violation then null;
 end;
 assert (select status from public.sales_inspections where id=visit)='booked';
 assert not exists(select 1 from public.notifications where kind='inspection_reminder');
 perform public.sales_execute('inspection.reschedule',jsonb_build_object('id',visit,'scheduledAt',clock_timestamp()+interval '1.1 seconds'));
 assert exists(select 1 from public.tasks where title='Conduct sales inspection' and assignee_id=rep);
 assert exists(select 1 from public.notifications where kind='inspection_reminder');
 perform pg_sleep(1.2);
 perform public.sales_execute('inspection.finish',jsonb_build_object('id',visit,'attended',true,'outcome','Viewed lot','followUpNotes','Send plans'));
 begin
   perform public.sales_execute('lead.qualify',jsonb_build_object('id',lead_key,'stage','not_qualified','criterionIds','[]'::jsonb));
   raise exception 'Lead was disqualified without a reason';
 exception when check_violation then null;
 end;
 perform public.sales_execute('lead.qualify',jsonb_build_object('id',lead_key,'stage','qualified','criterionIds',
   (select jsonb_agg(id) from public.sales_criteria where active)));
 begin
   perform public.sales_execute('lead.stage',jsonb_build_object('id',lead_key,'stage','payment','reason','False confirmation'));
   raise exception 'Sales marked a payment';
 exception when check_violation then null;
 end;
 customer_key:=public.sales_execute('lead.convert',jsonb_build_object('id',lead_key));
 assert public.sales_execute('lead.convert',jsonb_build_object('id',lead_key))=customer_key;
 assert exists(select 1 from public.sales_customers where id=customer_key and lead_id=lead_key and email='lead@example.test');

 perform set_config('request.jwt.claims',admin_claims,true);
 perform public.sales_execute('customer.link',jsonb_build_object('id',customer_key,'unitId',unit_key));
 perform public.sales_execute('customer.link',jsonb_build_object('id',customer_key,'unitId',second_unit));
 assert (select count(*) from public.sales_customer_properties where customer_id=customer_key)=2;
 assert (select status from public.property_units where id=unit_key)='available';
 duplicate_key:=public.sales_execute('lead.create','{"fullName":"Same prospect alternate contact","email":"alternate@example.test","source":"walk_ins","notes":"Preserve this note"}');
 perform public.sales_execute('lead.activity',jsonb_build_object('id',duplicate_key,'kind','meeting','body','Met with alternate contact'));
 perform public.sales_execute('lead.merge',jsonb_build_object('id',lead_key,'sourceId',duplicate_key,'reason','Confirmed same customer'));
 assert exists(select 1 from public.sales_activity where original_lead_id=duplicate_key and lead_id=lead_key and kind='meeting');
 assert exists(select 1 from public.sales_activity where original_lead_id=duplicate_key and lead_id=lead_key and body='Preserve this note');
 assert (public.sales_dashboard()->>'total')::integer=1;
 assert (public.sales_dashboard()->>'forecast')::numeric=60000.00;

 version_key:=public.erp_execute('workflow.publish',jsonb_build_object('name','CRM verification offer',
   'steps',jsonb_build_array(jsonb_build_object('name','Review','approverId',rep))));
 perform public.sales_execute('settings.save',jsonb_build_object('threshold',70,'versionId',version_key));
 perform public.sales_execute('lead.offer',jsonb_build_object('id',lead_key,'unitId',unit_key));
 select workflow_id into workflow_key from public.sales_offers where lead_id=lead_key;
 assert (select status from public.workflow_instances where id=workflow_key)='pending_approval';
 begin
   perform public.sales_execute('lead.stage',jsonb_build_object('id',lead_key,'stage','offer_letter'));
   raise exception 'Offer stage advanced before approval';
 exception when check_violation then null;
 end;
 perform set_config('request.jwt.claims',rep_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',workflow_key,'revision',2));
 begin
   perform public.sales_execute('lead.stage',jsonb_build_object('id',lead_key,'stage','offer_letter'));
   raise exception 'Offer stage advanced without an issued letter';
 exception when check_violation then null;
 end;
 assert (select stage from public.sales_leads where id=lead_key)='qualified';
end;
$$;
rollback;
