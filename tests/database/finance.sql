begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('f8000000-0000-4000-8000-000000000001','finance-admin@example.test',now()),
 ('f8000000-0000-4000-8000-000000000002','finance-verifier@example.test',now()),
 ('f8000000-0000-4000-8000-000000000003','finance-sales@example.test',now());
insert into auth.sessions(id,user_id,created_at)
select ('f9000000-0000-4000-8000-'||right(id::text,12))::uuid,id,clock_timestamp()
from auth.users where email in ('finance-admin@example.test','finance-verifier@example.test','finance-sales@example.test');
insert into public.staff_profiles(id,display_name,department_id)
select id,email,case when email='finance-verifier@example.test'
  then (select id from public.departments where name='Finance') end from auth.users
where email in ('finance-admin@example.test','finance-verifier@example.test','finance-sales@example.test');
insert into public.role_assignments(role_id,staff_id,scope)
values ('00000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000001','global');

insert into public.sales_leads(id,full_name,email,source,project_id,representative_id,stage)
select 'fa000000-0000-4000-8000-000000000001','Ṣadé Verification','finance-prospect@example.test','website',id,
 'f8000000-0000-4000-8000-000000000003','qualified' from public.projects where reference='CAPE';
insert into public.sales_customers(id,lead_id,full_name,email)
values('fa000000-0000-4000-8000-000000000002','fa000000-0000-4000-8000-000000000001','Ṣadé Verification','finance-prospect@example.test');

set local role authenticated;
do $$
declare
 admin_claims constant text := '{"sub":"f8000000-0000-4000-8000-000000000001","session_id":"f9000000-0000-4000-8000-000000000001","role":"authenticated"}';
 verifier_claims constant text := '{"sub":"f8000000-0000-4000-8000-000000000002","session_id":"f9000000-0000-4000-8000-000000000002","role":"authenticated"}';
 sales_claims constant text := '{"sub":"f8000000-0000-4000-8000-000000000003","session_id":"f9000000-0000-4000-8000-000000000003","role":"authenticated"}';
 verifier constant uuid := 'f8000000-0000-4000-8000-000000000002';
 sales_actor constant uuid := 'f8000000-0000-4000-8000-000000000003';
 customer constant uuid := 'fa000000-0000-4000-8000-000000000002';
 lead_key constant uuid := 'fa000000-0000-4000-8000-000000000001';
 today date := erp_private.finance_today();
 project_key uuid; unit_key uuid; unit_two uuid; type_key uuid; payment_method uuid; version_key uuid;
 purchase_key uuid; purchase_two uuid; verifier_role uuid; sales_role uuid; workflow_key uuid; slot uuid;
 invoice_key uuid; current_payment uuid; first_pay uuid; second_pay uuid; overpay uuid; file jsonb;
 draft jsonb; paid jsonb; unit_payload jsonb; scenario record; check_purchase uuid;
 expected_net numeric; rollup jsonb; finance_department uuid; kpi_id uuid; finance_task uuid;
begin
 perform set_config('request.jwt.claims',admin_claims,true);
 select id into project_key from public.projects where reference='CAPE';
 select id into type_key from public.property_types where name='Land';
 select id into payment_method from public.finance_methods where name='Bank transfer';
 assert exists(select 1 from public.finance_customers() where id=customer);
 unit_payload:=jsonb_build_object('projectId',project_key,'propertyTypeId',type_key,
   'reference','FINANCE-UNIT-1','unitNumber','1','askingPrice','1550.50');
 unit_key:=(public.inventory_execute('unit.save',unit_payload)->>'id')::uuid;
 unit_two:=(public.inventory_execute('unit.save',unit_payload||'{"reference":"FINANCE-UNIT-2","unitNumber":"2"}')->>'id')::uuid;

 verifier_role:=public.erp_execute('role.save','{"name":"Finance test verifier","permissions":["finance.verify","workflows.approve","workflows.reject"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',verifier_role,'staffId',verifier,'scope','global'));
 sales_role:=public.erp_execute('role.save','{"name":"Finance test sales only","permissions":["sales.view","sales.edit"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',sales_role,'staffId',sales_actor,'scope','assigned'));
 version_key:=public.erp_execute('workflow.publish',jsonb_build_object('name','Finance verification approval',
   'steps',jsonb_build_array(jsonb_build_object('name','Verify','approverId',verifier))));
 perform public.finance_execute('settings.save',jsonb_build_object('contractVersionId',version_key,'paymentVersionId',version_key));

 draft:=jsonb_build_object('customerId',customer,'unitId',unit_key,'agreedPrice','1000.29','discount','0.29',
   'terms','Deposit and final installment','purchasedOn',today-2,'schedule',jsonb_build_array(
   jsonb_build_object('label','Deposit','kind','deposit','dueOn',today-1,'amount','300.00'),
   jsonb_build_object('label','Final','kind','installment','dueOn',today+7,'amount','700.00')));
 begin
   perform public.finance_execute('purchase.create',draft||'{"discount":"0.30"}');
   raise exception 'Mismatched purchase schedule admitted';
 exception when check_violation then null;
 end;
 purchase_key:=(public.finance_execute('purchase.create',draft)->>'id')::uuid;
 purchase_two:=(public.finance_execute('purchase.create',draft||jsonb_build_object('unitId',unit_two,
   'agreedPrice','500','discount','0','terms','One scheduled payment','schedule',jsonb_build_array(
    jsonb_build_object('label','Full purchase','kind','full','dueOn',today,'amount','500'))))->>'id')::uuid;
 begin
   perform public.finance_execute('purchase.activate',jsonb_build_object('id',purchase_key));
   raise exception 'Unapproved purchase activated';
 exception when check_violation then null;
 end;
 foreach check_purchase in array array[purchase_key,purchase_two] loop
   perform public.finance_execute('purchase.submit',jsonb_build_object('id',check_purchase));
   select workflow_id into workflow_key from public.finance_purchases where id=check_purchase;
   perform set_config('request.jwt.claims',verifier_claims,true);
   perform public.erp_execute('workflow.approve',jsonb_build_object('id',workflow_key,'revision',2));
   assert public.finance_review_state(workflow_key)='approved';
   perform set_config('request.jwt.claims',admin_claims,true);
   perform public.finance_execute('purchase.activate',jsonb_build_object('id',check_purchase));
 end loop;
 perform public.inventory_execute('unit.save',unit_payload||jsonb_build_object('id',unit_key,'askingPrice','4444.44'));
 assert (select agreed_price from public.finance_balances where id=purchase_key)=1000.29;
 assert (select approved_discount from public.finance_balances where id=purchase_key)=0.29;
 assert (select overdue from public.finance_balances where id=purchase_key)=300.00;
 assert (select count(*) from public.sales_customer_properties where customer_id=customer)=2;
 select id into slot from public.finance_installments where purchase_id=purchase_key and kind='deposit';
 invoice_key:=(public.finance_execute('invoice.create',jsonb_build_object('purchaseId',purchase_key,'installmentId',slot,
   'issuedOn',today,'lines',jsonb_build_array(jsonb_build_object('description','Deposit','amount','280.50'),
     jsonb_build_object('description','Booking balance','amount','19.50'))))->>'id')::uuid;
 assert (select outstanding from public.finance_invoice_balances where id=invoice_key)=300;

 for scenario in select * from (values
   (1,'payment','200.00','verified',200.00,800.00,100.00,0.00),
   (2,'payment','50.00','rejected',200.00,800.00,100.00,0.00),
   (3,'payment','800.00','verified',1000.00,0.00,0.00,0.00),
   (4,'payment','50.00','verified',1050.00,0.00,0.00,50.00),
   (5,'refund','50.00','verified',1000.00,0.00,0.00,0.00),
   (6,'reversal','800.00','verified',200.00,800.00,100.00,0.00),
   (7,'payment','500.00','verified',500.00,0.00,0.00,0.00),
   (8,'reversal','800.00','rejected',200.00,800.00,100.00,0.00)
 ) t(step,kind,amount,outcome,net,outstanding,overdue,credit) loop
   check_purchase:=case when scenario.step=7 then purchase_two else purchase_key end;
   select verified into expected_net from public.finance_balances where id=check_purchase;
   paid:=jsonb_build_object('purchaseId',check_purchase,'kind',scenario.kind,'amount',scenario.amount,
     'paidOn',today,'methodId',payment_method,'reference','FIN-'||scenario.step,
     'originalId',case when scenario.kind='refund' then overpay when scenario.kind='reversal' then second_pay end,
     'reason',case when scenario.kind<>'payment' then 'Controlled adjustment' end);
   current_payment:=(public.finance_execute('payment.record',paid)->>'id')::uuid;
   assert (public.finance_execute('payment.record',paid||jsonb_build_object('reference',' fin-'||scenario.step||' '))->>'id')::uuid=current_payment;
   if scenario.step=1 then
     first_pay:=current_payment;
     begin
       perform public.finance_execute('payment.record',paid||'{"amount":"201"}');
       raise exception 'Conflicting duplicate payment admitted';
     exception when unique_violation then null;
     end;
   elsif scenario.step=3 then second_pay:=current_payment;
   elsif scenario.step=4 then overpay:=current_payment; end if;
   assert (select verified from public.finance_balances where id=check_purchase)=expected_net;
   begin
     perform public.finance_execute('payment.submit',jsonb_build_object('id',current_payment));
     raise exception 'Payment submitted without its evidence';
   exception when check_violation then null;
   end;
   file:=public.finance_execute('evidence.prepare',jsonb_build_object('id',current_payment,'name','Evidence.pdf','mimeType','application/pdf'));
   insert into storage.objects(bucket_id,name,metadata) values('erp-private',file->>'path','{"mimetype":"application/pdf"}');
   perform public.finance_execute('evidence.finalize',jsonb_build_object('id',file->>'id'));
   perform public.finance_execute('payment.submit',jsonb_build_object('id',current_payment));
   select workflow_id into workflow_key from public.finance_payments where id=current_payment;
   begin
     perform public.finance_execute('payment.settle',jsonb_build_object('id',current_payment,'status',scenario.outcome));
     raise exception 'Recorder settled own payment';
   exception when insufficient_privilege then null;
   end;
   perform set_config('request.jwt.claims',verifier_claims,true);
   begin
     perform public.finance_execute('payment.settle',jsonb_build_object('id',current_payment,'status',scenario.outcome));
     raise exception 'Pending approval was bypassed';
   exception when check_violation then null;
   end;
   perform public.erp_execute(case when scenario.outcome='verified' or scenario.step=8 then 'workflow.approve' else 'workflow.reject' end,
     jsonb_build_object('id',workflow_key,'revision',2,'reason','Verification decision'));
   if scenario.step=8 then
     assert not public.finance_can_post(current_payment);
     begin
       perform public.finance_execute('payment.settle',jsonb_build_object('id',current_payment,'status','verified'));
       raise exception 'Stale duplicate reversal was posted';
     exception when check_violation then null;
     end;
   end if;
   perform public.finance_execute('payment.settle',jsonb_build_object('id',current_payment,'status',scenario.outcome));
   perform public.finance_execute('payment.settle',jsonb_build_object('id',current_payment,'status',scenario.outcome));
   perform set_config('request.jwt.claims',admin_claims,true);
   assert (select verified from public.finance_balances where id=check_purchase)=scenario.net;
   assert (select outstanding from public.finance_balances where id=check_purchase)=scenario.outstanding;
   assert (select overdue from public.finance_balances where id=check_purchase)=scenario.overdue;
   assert (select credit from public.finance_balances where id=check_purchase)=scenario.credit;
   if scenario.kind='payment' and scenario.outcome='verified' then
     assert (select count(*) from public.finance_receipts where payment_id=current_payment)=1;
   else assert not exists(select 1 from public.finance_receipts where payment_id=current_payment); end if;
 end loop;
 assert (select completion from public.finance_balances where id=purchase_key)=20;
 assert (select gross from public.finance_balances where id=purchase_key)=1050;
 assert (select refunded from public.finance_balances where id=purchase_key)=50;
 assert (select reversed from public.finance_balances where id=purchase_key)=800;
 assert (select completion from public.finance_balances where id=purchase_two)=100;
 assert (select outstanding from public.finance_invoice_balances where id=invoice_key)=100;
 assert (select stage from public.sales_leads where id=lead_key)='payment';
 assert (public.finance_dashboard(project_key,today,today)->>'collected')::numeric=700;
 assert (public.finance_dashboard(project_key,today-2,today)->>'contracted')::numeric=1500;
 select id into finance_department from public.departments where name='Finance';
 finance_task:=public.erp_execute('task.create',jsonb_build_object('title','Review collections',
   'assigneeId',verifier,'priority','normal','dueOn',today+1));
 rollup:=public.management_report(today-2,today,project_key,finance_department,sales_actor,type_key);
 assert (rollup->>'previousFrom')::date=today-5;
 assert (rollup->>'previousTo')::date=today-3;
 assert (select (m->>'current')::numeric=1500 and (m->>'previous')::numeric=0
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='contracted');
 assert (select (m->>'current')::numeric=700
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='collections');
 assert (select (m->>'current')::numeric=800 and m->>'previous' is null
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='outstanding');
 assert not exists(select 1 from jsonb_array_elements(rollup->'metrics') m where m->>'code'='leads');
 rollup:=public.management_report(today,today,project_key,finance_department,sales_actor,type_key,'rejected');
 assert (select (m->>'current')::numeric=2
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='payment_count');
 assert (select (m->>'current')::numeric=0
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='collections');
 kpi_id:=public.save_reporting_kpi(jsonb_build_object('name','Collections target',
   'description','Net cash receipts for the reporting period','metric','collections','target','650',
   'direction','at_least','departmentId',finance_department,'from',today,'to',today));
 rollup:=public.management_report(today,today,department_key=>finance_department);
 assert (select k->>'status'='met' and (k->>'actual')::numeric=700
   from jsonb_array_elements(rollup->'kpis') k where (k->>'id')::uuid=kpi_id);
 rollup:=public.management_report(today,today,report_section=>'Finance');
 assert exists(select 1 from jsonb_array_elements(rollup->'work') t where (t->>'id')::uuid=finance_task);
 begin
   perform public.management_report(today,today-1);
   raise exception 'Reversed reporting period admitted';
 exception when invalid_parameter_value then null;
 end;
 rollup:=public.management_report(today,today,project_key);
 assert (select (m->>'current')::numeric=1
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='conversions');
 assert (select (m->>'current')::numeric=2
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='units');
 verifier_role:=public.erp_execute('role.save',
   '{"name":"Reporting test viewer","permissions":["reporting.view"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',verifier_role,'staffId',sales_actor,'scope','global'));
 perform public.finance_execute('receipt.reissue',jsonb_build_object('id',first_pay,'reason','Customer copy replaced'));
 assert (select count(*) from public.finance_receipts where payment_id=first_pay)=2;
 begin
   perform public.finance_execute('receipt.reissue',jsonb_build_object('id',second_pay,'reason','Reversed original'));
   raise exception 'Reversed payment received a fresh receipt';
 exception when check_violation then null;
 end;
 perform set_config('request.jwt.claims',sales_claims,true);
 rollup:=public.management_report(today,today,project_key);
 assert not exists(select 1 from jsonb_array_elements(rollup->'metrics') m where m->>'section'='Finance');
 assert (select (m->>'current')::numeric=1
   from jsonb_array_elements(rollup->'metrics') m where m->>'code'='leads');
 assert public.management_report(today,today,report_section=>'Finance')->'work'='[]'::jsonb;
 begin
   perform public.save_reporting_kpi('{}');
   raise exception 'Read-only report user changed KPI definitions';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claims',verifier_claims,true);
 begin
   perform public.management_report(today,today);
   raise exception 'Report admitted without reporting.view';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claims',sales_claims,true);
 assert not exists(select 1 from public.finance_balances where id=purchase_key);
 assert not exists(select 1 from public.finance_history(purchase_key));
 begin
   perform public.finance_execute('payment.settle',jsonb_build_object('id',first_pay,'status','verified'));
   raise exception 'Sales personnel settled a payment';
 exception when insufficient_privilege then null;
 end;
 begin
   update public.finance_payments set amount=0 where id=first_pay;
   raise exception 'Direct financial changes admitted';
 exception when insufficient_privilege then null;
 end;
end;
$$;
rollback;
