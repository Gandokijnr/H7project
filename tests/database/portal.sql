begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('bf120000-0000-4000-8000-000000000001','portal-admin@example.test',now());
insert into auth.sessions(id,user_id,created_at)
 values('bf130000-0000-4000-8000-000000000001','bf120000-0000-4000-8000-000000000001',clock_timestamp());
insert into public.staff_profiles(id,display_name) values('bf120000-0000-4000-8000-000000000001','Portal test administrator');
insert into public.role_assignments(role_id,staff_id,scope)
 values('00000000-0000-4000-8000-000000000001','bf120000-0000-4000-8000-000000000001','global');
create temporary table portal_test_ids(label text primary key, id uuid not null);
grant select,insert on portal_test_ids to authenticated;

do $$
declare
 admin constant uuid:='bf120000-0000-4000-8000-000000000001';
 buyer uuid; lead uuid; unit uuid; purchase uuid; agreement uuid; installment uuid;
 project uuid; category uuid; type_key uuid; version_key uuid; template_key uuid; workflow_definition uuid;
 workflow_version uuid; questionnaire uuid;
begin
 perform set_config('request.jwt.claims','{"sub":"bf120000-0000-4000-8000-000000000001","session_id":"bf130000-0000-4000-8000-000000000001","role":"authenticated"}',true);
 select id into project from public.projects where reference='CAPE';
 select id into type_key from public.property_types where name='Land';
 insert into public.relations_categories(name) values('Portal complaint fixture') returning id into category;
 insert into public.relations_questionnaires(name,rating_prompt,feedback_prompt)
   values('Portal feedback test','Rate the resolution','Optional feedback') returning id into questionnaire;
 insert into portal_test_ids values('category',category),('questionnaire',questionnaire);
 insert into public.workflow_definitions(name) values('Portal fixture workflow') returning id into workflow_definition;
 insert into public.workflow_versions(definition_id,version)
   values(workflow_definition,1) returning id into workflow_version;
 insert into public.admin_templates(name,kind) values('Portal fixture agreement','legal_agreement') returning id into template_key;
 insert into public.admin_template_versions(template_id,version,body,prefix,year_format,padding,workflow_version_id,signatory_id,approved_by)
  values(template_key,1,'Test agreement','PORTAL','none',3,workflow_version,admin,admin) returning id into version_key;
 for n in 1..2 loop
  insert into public.sales_leads(full_name,email,source,project_id) values
   ('Portal Buyer '||n,'portal-buyer-'||n||'@example.test','website',project) returning id into lead;
  insert into public.sales_customers(lead_id,full_name,email)
   values(lead,'Portal Buyer '||n,'portal-buyer-'||n||'@example.test') returning id into buyer;
  perform public.portal_invitation(buyer);
  insert into auth.users(id,email,email_confirmed_at,invited_at)
   values(('bf120000-0000-4000-8000-00000000000'||(n+1))::uuid,'portal-buyer-'||n||'@example.test',now(),now());
  if n=2 then
    begin
      perform public.portal_bind(buyer,'bf120000-0000-4000-8000-000000000002');
      raise exception 'An invitation was bound to a different buyer';
    exception when check_violation then null; end;
  end if;
  perform public.portal_bind(buyer,('bf120000-0000-4000-8000-00000000000'||(n+1))::uuid);
  insert into auth.sessions(id,user_id,created_at)
   values(('bf130000-0000-4000-8000-00000000000'||(n+1))::uuid,('bf120000-0000-4000-8000-00000000000'||(n+1))::uuid,clock_timestamp());
  insert into public.property_units(reference,project_id,property_type_id,unit_number,asking_price)
   values('PORTAL-UNIT-'||n,project,type_key,'Portal Unit '||n,1000) returning id into unit;
  insert into public.finance_purchases(customer_id,project_id,unit_id,representative_id,agreed_price,discount,payment_terms,purchased_on,status,created_by,snapshot)
   values(buyer,project,unit,admin,1000,0,'Fixture terms',current_date,'active',admin,
     jsonb_build_object('project','Portal Test Project','unit','Portal Unit '||n)) returning id into purchase;
  insert into public.finance_installments(purchase_id,position,label,kind,due_on,expected)
   values(purchase,1,'Full payment','full',current_date+5,1000) returning id into installment;
  insert into public.finance_invoices(purchase_id,installment_id,number,issued_on,due_on,amount,lines,snapshot,issued_by)
   values(purchase,installment,'PORTAL-INV-'||n,current_date,current_date+5,1000,'[{"description":"Full payment","amount":"1000.00"}]',
     jsonb_build_object('project','Portal Test Project','unit','Portal Unit '||n,'customer','Portal Buyer '||n),admin)
   returning id into installment;
  insert into public.admin_documents(customer_id,project_id,unit_id,purchase_id,version_id,kind,title,reference,body,document_date,
    author_id,status,issued_at,issued_by)
   values(buyer,project,unit,purchase,version_key,'legal_agreement','Portal Test Agreement '||n,'PORTAL-DOC-'||n,
     'Approved terms for buyer '||n,current_date,admin,'issued',now(),admin) returning id into agreement;
  perform public.portal_staff('release',jsonb_build_object('id',agreement,'enabled',true));
  insert into portal_test_ids values('buyer'||n,buyer),('purchase'||n,purchase),('invoice'||n,installment),('agreement'||n,agreement);
  insert into public.relations_communications(customer_id,channel,visibility,body,occurred_at,recorded_by)
   values(buyer,'note','internal','Confidential note '||n,now(),admin);
 end loop;
end $$;

set local role authenticated;
do $$
declare
 a constant text:='{"sub":"bf120000-0000-4000-8000-000000000002","session_id":"bf130000-0000-4000-8000-000000000002","role":"authenticated"}';
 b constant text:='{"sub":"bf120000-0000-4000-8000-000000000003","session_id":"bf130000-0000-4000-8000-000000000003","role":"authenticated"}';
 result jsonb; purchase_two uuid; invoice_two uuid; agreement_two uuid; prepared jsonb;
begin
 perform set_config('request.jwt.claims',a,true);
 assert public.portal_session();
 result:=public.portal_dashboard();
 assert result->>'name'='Portal Buyer 1';
 assert jsonb_array_length(result->'purchases')=1;
 assert result->'purchases'->0->>'outstanding'='1000.00';
 assert result->'messages'='[]'::jsonb;
 assert not exists(select 1 from public.finance_purchases);
 assert not exists(select 1 from public.admin_documents);
 assert public.portal_document('invoice',(select id from portal_test_ids where label='invoice1'))->>'number'='PORTAL-INV-1';
 select id into invoice_two from portal_test_ids where label='invoice2';
 select id into agreement_two from portal_test_ids where label='agreement2';
 select id into purchase_two from portal_test_ids where label='purchase2';
 begin
   perform public.portal_document('invoice',invoice_two);
   raise exception 'Other buyer invoice accessed';
 exception when no_data_found then null; end;
 begin
   perform public.portal_document('document',agreement_two);
   raise exception 'Other buyer agreement accessed';
 exception when no_data_found then null; end;
 begin
   perform public.portal_command('upload.prepare',jsonb_build_object('id',purchase_two,'target','purchase','mime','application/pdf'));
   raise exception 'Evidence for other buyer accepted';
 exception when no_data_found then null; end;
 begin
   perform public.portal_staff('directory');
   raise exception 'An authenticated customer accessed the staff directory';
 exception when insufficient_privilege then null; end;
 result:=public.portal_command('ticket',jsonb_build_object('kind','complaint','category',(select id from portal_test_ids where label='category'),
   'description','Customer complaint fixture'));
 insert into portal_test_ids values('ticket1',(result->>'id')::uuid);
 prepared:=public.portal_command('upload.prepare',jsonb_build_object('id',(select id from portal_test_ids where label='purchase1'),
   'target','purchase','mime','application/pdf'));
 insert into portal_test_ids values('upload1',(prepared->>'id')::uuid);
 perform set_config('request.jwt.claims',b,true);
 assert public.portal_dashboard()->>'name'='Portal Buyer 2';
 assert public.portal_dashboard()->'tickets'='[]'::jsonb;
 begin
   perform public.portal_command('upload.prepare',jsonb_build_object('id',(select id from portal_test_ids where label='ticket1'),
     'target','ticket','mime','application/pdf'));
   raise exception 'Cross-customer ticket attachment accepted';
 exception when no_data_found then null; end;
end $$;

reset role;
insert into storage.objects(bucket_id,name,metadata) select 'erp-private','portal/'||id,'{"mimetype":"application/pdf","size":42}'
from portal_test_ids where label='upload1';
select public.portal_signing_set((select id from portal_test_ids where label='agreement1'),'bf120000-0000-4000-8000-000000000001',
 'https://signature.example.test/test',now()+interval '1 hour');

set local role authenticated;
do $$
begin
 perform set_config('request.jwt.claims','{"sub":"bf120000-0000-4000-8000-000000000002","session_id":"bf130000-0000-4000-8000-000000000002","role":"authenticated"}',true);
 perform public.portal_command('upload.submit',jsonb_build_object('id',(select id from portal_test_ids where label='upload1')));
 assert public.portal_dashboard()->'purchases'->0->>'outstanding'='1000.00';
 assert exists(select 1 from storage.objects where name='portal/'||(select id from portal_test_ids where label='upload1'));
 begin
   perform public.portal_command('sign',jsonb_build_object('id',(select id from portal_test_ids where label='agreement1')));
   raise exception 'Signing link returned without affirmative consent';
 exception when check_violation then null; end;
 assert public.portal_command('sign',jsonb_build_object('id',(select id from portal_test_ids where label='agreement1'),'consent',true))->>'url'
   ='https://signature.example.test/test';
 perform set_config('request.jwt.claims','{"sub":"bf120000-0000-4000-8000-000000000003","session_id":"bf130000-0000-4000-8000-000000000003","role":"authenticated"}',true);
 assert not exists(select 1 from storage.objects where name='portal/'||(select id from portal_test_ids where label='upload1'));
 begin
   perform public.portal_command('sign',jsonb_build_object('id',(select id from portal_test_ids where label='agreement1'),'consent',true));
   raise exception 'Other buyer signing link accessed';
 exception when no_data_found then null; end;
end $$;
reset role;
do $$
declare agreement uuid:=(select id from portal_test_ids where label='agreement1'); digest text;
begin
 select body_sha256 into digest from public.admin_documents where id=agreement;
 begin
  perform public.portal_signing_completed(agreement,repeat('0',64),'evidence-test');
  raise exception 'Wrong document digest accepted';
 exception when check_violation then null; end;
 perform public.portal_signing_completed(agreement,digest,'evidence-test');
 perform public.portal_signing_completed(agreement,digest,'evidence-test');
 assert (select signed_at is not null from erp_private.portal_signing_requests where document_id=agreement);
 assert (select count(*) from public.audit_events where record_id=agreement and action='portal.signing_completed')=1;
end $$;

set local role authenticated;
do $$
begin
 perform set_config('request.jwt.claims','{"sub":"bf120000-0000-4000-8000-000000000001","session_id":"bf130000-0000-4000-8000-000000000001","role":"authenticated"}',true);
 assert not public.portal_session();
 perform public.portal_staff('review',jsonb_build_object('id',(select id from portal_test_ids where label='upload1')));
 perform public.portal_staff('access',jsonb_build_object('id',(select id from portal_test_ids where label='buyer1'),'enabled',false));
 perform set_config('request.jwt.claims','{"sub":"bf120000-0000-4000-8000-000000000002","session_id":"bf130000-0000-4000-8000-000000000002","role":"authenticated"}',true);
 assert not public.portal_session();
end $$;
rollback;
