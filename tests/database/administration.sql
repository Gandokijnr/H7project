begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('fc000000-0000-4000-8000-000000000001','mvp-admin@example.test',now()),
 ('fc000000-0000-4000-8000-000000000002','mvp-review@example.test',now()),
 ('fc000000-0000-4000-8000-000000000003','mvp-view@example.test',now());
insert into auth.sessions(id,user_id,created_at)
select ('fd000000-0000-4000-8000-'||right(id::text,12))::uuid,id,clock_timestamp()
from auth.users where email in ('mvp-admin@example.test','mvp-review@example.test','mvp-view@example.test');
insert into public.staff_profiles(id,display_name) select id,email from auth.users
where email in ('mvp-admin@example.test','mvp-review@example.test','mvp-view@example.test');
insert into public.role_assignments(role_id,staff_id,scope)
values ('00000000-0000-4000-8000-000000000001','fc000000-0000-4000-8000-000000000001','global');

set local role authenticated;
do $$
declare
 owner_claims constant text:='{"sub":"fc000000-0000-4000-8000-000000000001","session_id":"fd000000-0000-4000-8000-000000000001","role":"authenticated"}';
 reviewer_claims constant text:='{"sub":"fc000000-0000-4000-8000-000000000002","session_id":"fd000000-0000-4000-8000-000000000002","role":"authenticated"}';
 viewer_claims constant text:='{"sub":"fc000000-0000-4000-8000-000000000003","session_id":"fd000000-0000-4000-8000-000000000003","role":"authenticated"}';
 reviewer constant uuid:='fc000000-0000-4000-8000-000000000002';
 viewer constant uuid:='fc000000-0000-4000-8000-000000000003';
 clock_date date:=erp_private.finance_today();
 project_key uuid; property_type uuid; unit_key uuid; lead_key uuid; customer_key uuid; visit uuid; workflow_version uuid;
 approval uuid; offer_key uuid; template_key uuid; template_version uuid; document_key uuid; purchase_key uuid;
 payment_key uuid; payment_method uuid; allocation_key uuid; kyc_type uuid; old_file uuid; new_file uuid;
 receipt_key uuid; handover_key uuid; role_key uuid; upload jsonb; template_payload jsonb; original_body text;
 agreement_key uuid; revision_key uuid;
 acknowledgment_key uuid; handover_payload jsonb;
begin
 perform set_config('request.jwt.claims',owner_claims,true);
 select id into project_key from public.projects where reference='CAPE';
 select id into property_type from public.property_types where name='Land';
 select id into payment_method from public.finance_methods where name='Bank transfer';
 role_key:=public.erp_execute('role.save','{"name":"MVP independent reviewer","permissions":["workflows.approve","finance.verify","admin.kyc_review"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',reviewer,'scope','global'));
 role_key:=public.erp_execute('role.save','{"name":"MVP portfolio viewer","permissions":["admin.view"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',viewer,'scope','global'));
 workflow_version:=public.erp_execute('workflow.publish',jsonb_build_object('name','MVP verification workflow',
   'steps',jsonb_build_array(jsonb_build_object('name','Review','approverId',reviewer))));
 perform public.sales_execute('settings.save',jsonb_build_object('threshold',70,'versionId',workflow_version));
 perform public.finance_execute('settings.save',jsonb_build_object('contractVersionId',workflow_version,'paymentVersionId',workflow_version));

 unit_key:=(public.inventory_execute('unit.save',jsonb_build_object('projectId',project_key,'propertyTypeId',property_type,
   'reference','MVP-UNIT-1','unitNumber','MVP-1','askingPrice','1500'))->>'id')::uuid;
 lead_key:=public.sales_execute('lead.create',jsonb_build_object('fullName','MVP verification prospect','email','mvp-lead@example.test',
   'source','website','projectId',project_key,'unitId',unit_key));
 perform public.sales_execute('lead.assign',jsonb_build_object('id',lead_key,'representativeId',reviewer));
 perform public.sales_execute('lead.activity',jsonb_build_object('id',lead_key,'kind','call','body','Confirmed inspection interest'));
 perform public.sales_execute('lead.stage',jsonb_build_object('id',lead_key,'stage','contacted'));
 visit:=public.sales_execute('inspection.book',jsonb_build_object('id',lead_key,'scheduledAt',clock_timestamp()+interval '1 second'));
 perform pg_sleep(1.10);
 perform public.sales_execute('inspection.finish',jsonb_build_object('id',visit,'attended',true,'outcome','Inspection completed'));
 perform public.sales_execute('lead.qualify',jsonb_build_object('id',lead_key,'stage','qualified','criterionIds',
   (select jsonb_agg(id) from public.sales_criteria where active)));
 customer_key:=public.sales_execute('lead.convert',jsonb_build_object('id',lead_key));
 perform public.admin_execute('customer.address',jsonb_build_object('id',customer_key,'address','Verification address'));
 offer_key:=public.sales_execute('lead.offer',jsonb_build_object('id',lead_key,'unitId',unit_key,
   'quotedPrice','1234.56','quotedTerms','Verification fixture terms'));
 select workflow_id into approval from public.sales_offers where id=offer_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));

 perform set_config('request.jwt.claims',owner_claims,true);
 assert jsonb_array_length(public.admin_portfolio(customer_key)->'offers')=1;
 template_payload:=jsonb_build_object('name','Test offer template','kind','offer_letter',
   'body','{{customer_name}} | {{ customer_address }} | {{purchase_price}} | {{payment_terms}} | {{document_reference}}',
   'prefix','MVP','yearFormat','yyyy','padding',4,'workflowVersionId',workflow_version,'signatoryId',reviewer);
 begin
   perform public.admin_execute('template.publish',template_payload||'{"body":"{{not_supported}}"}');
   raise exception 'An unsupported template field was admitted';
 exception when check_violation then null;
 end;
 template_version:=(public.admin_execute('template.publish',template_payload)->>'id')::uuid;
 select template_id into template_key from public.admin_template_versions where id=template_version;
 document_key:=(public.admin_execute('document.draft',jsonb_build_object('customerId',customer_key,'versionId',template_version,
   'offerId',offer_key,'documentDate',clock_date))->>'id')::uuid;
 select body into original_body from public.admin_documents where id=document_key;
 assert original_body like '%1234.56%Verification fixture terms%';
 assert (select reference from public.admin_documents where id=document_key)='MVP/'||to_char(clock_date,'yyyy')||'/0001';
 perform set_config('request.jwt.claims',viewer_claims,true);
 assert not exists(select 1 from public.admin_documents where id=document_key);
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.admin_execute('document.submit',jsonb_build_object('id',document_key));
 begin
   perform public.admin_execute('document.issue',jsonb_build_object('id',document_key));
   raise exception 'Unapproved document was issued';
 exception when check_violation then null;
 end;
 select workflow_id into approval from public.admin_documents where id=document_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.admin_execute('document.issue',jsonb_build_object('id',document_key));
 assert (select stage from public.sales_leads where id=lead_key)='offer_letter';
 perform public.admin_execute('template.publish',template_payload||jsonb_build_object('id',template_key,'body','Revised fixture {{customer_name}}'));
 perform public.admin_execute('customer.address',jsonb_build_object('id',customer_key,'address','Updated verification address'));
 assert (select body from public.admin_documents where id=document_key)=original_body;
 begin
   update public.admin_documents set body='tampered' where id=document_key;
   raise exception 'Direct edit of an issued document succeeded';
 exception when insufficient_privilege then null;
 end;

 purchase_key:=(public.finance_execute('purchase.create',jsonb_build_object('customerId',customer_key,'unitId',unit_key,
   'agreedPrice','1234.56','terms','Verification fixture terms','purchasedOn',clock_date,'schedule',
   jsonb_build_array(jsonb_build_object('label','Balance','kind','full','dueOn',clock_date+30,'amount','1234.56'))))->>'id')::uuid;
 perform public.finance_execute('purchase.submit',jsonb_build_object('id',purchase_key));
 select workflow_id into approval from public.finance_purchases where id=purchase_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.finance_execute('purchase.activate',jsonb_build_object('id',purchase_key));
 perform public.admin_execute('rule.save',jsonb_build_object('projectId',project_key,'minimumPaidPercent','30.00',
   'requireKyc',true,'workflowVersionId',workflow_version));
 begin
   perform public.admin_execute('allocation.request',jsonb_build_object('id',purchase_key));
   raise exception 'Allocation was admitted with no payments or KYC';
 exception when check_violation then null;
 end;

 payment_key:=(public.finance_execute('payment.record',jsonb_build_object('purchaseId',purchase_key,'kind','payment','amount','500.00',
   'paidOn',clock_date,'reference','MVP-FINANCE-1','methodId',payment_method))->>'id')::uuid;
 upload:=public.finance_execute('evidence.prepare',jsonb_build_object('id',payment_key,'name','Fixture payment.pdf','mimeType','application/pdf'));
 insert into storage.objects(bucket_id,name,metadata) values('erp-private',upload->>'path','{"mimetype":"application/pdf"}');
 perform public.finance_execute('evidence.finalize',jsonb_build_object('id',upload->>'id'));
 perform public.finance_execute('payment.submit',jsonb_build_object('id',payment_key));
 select workflow_id into approval from public.finance_payments where id=payment_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.finance_execute('payment.settle',jsonb_build_object('id',payment_key,'status','verified'));
 perform set_config('request.jwt.claims',owner_claims,true);
 select id into receipt_key from public.finance_receipts where payment_id=payment_key;
 assert receipt_key is not null;
 assert (select outstanding from public.finance_balances where id=purchase_key)=734.56;
 assert (select stage from public.sales_leads where id=lead_key)='payment';

 kyc_type:=(public.admin_execute('type.save','{"name":"Fixture ID type","required":true,"active":true}')->>'id')::uuid;
 upload:=public.admin_execute('kyc.prepare',jsonb_build_object('customerId',customer_key,'typeId',kyc_type,
   'name','Fixture ID.pdf','mimeType','application/pdf'));
 old_file:=(upload->>'id')::uuid;
 insert into storage.objects(bucket_id,name,metadata) values('erp-private',upload->>'path','{"mimetype":"application/pdf"}');
 perform public.admin_execute('kyc.finalize',jsonb_build_object('id',old_file));
 begin
   perform public.admin_execute('kyc.review',jsonb_build_object('id',old_file,'status','verified'));
   raise exception 'Uploader verified their own KYC';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.admin_execute('kyc.review',jsonb_build_object('id',old_file,'status','rejected','reason','Fixture replacement required'));
 perform set_config('request.jwt.claims',owner_claims,true);
 upload:=public.admin_execute('kyc.prepare',jsonb_build_object('customerId',customer_key,'typeId',kyc_type,
   'name','Fixture replacement.pdf','mimeType','application/pdf'));
 new_file:=(upload->>'id')::uuid;
 insert into storage.objects(bucket_id,name,metadata) values('erp-private',upload->>'path','{"mimetype":"application/pdf"}');
 perform public.admin_execute('kyc.finalize',jsonb_build_object('id',new_file));
 assert (select previous_id from public.admin_kyc_files where id=new_file)=old_file;
 assert (select current_version from public.admin_kyc_files where id=old_file)=false;
 perform set_config('request.jwt.claims',viewer_claims,true);
 assert (public.admin_portfolio(customer_key)->'customer'->>'full_name')='MVP verification prospect';
 assert exists(select 1 from public.admin_documents where id=document_key);
 assert not exists(select 1 from public.admin_kyc_files where id=new_file);
 assert not exists(select 1 from storage.objects where name=upload->>'path');
 assert not exists(select 1 from public.finance_balances where id=purchase_key);
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.admin_execute('kyc.review',jsonb_build_object('id',new_file,'status','verified'));
 perform set_config('request.jwt.claims',owner_claims,true);
 allocation_key:=(public.admin_execute('allocation.request',jsonb_build_object('id',purchase_key))->>'id')::uuid;
 begin
   perform public.admin_execute('allocation.request',jsonb_build_object('id',purchase_key));
   raise exception 'Duplicate active allocation request admitted';
 exception when unique_violation then null;
 end;
 begin
   perform public.inventory_execute('unit.status',jsonb_build_object('id',unit_key,'status','allocated'));
   raise exception 'Inventory allocation bypassed Administration';
 exception when insufficient_privilege then null;
 end;
 begin
   perform public.admin_execute('allocation.resolve',jsonb_build_object('id',allocation_key,'status','allocated'));
   raise exception 'Unapproved allocation completed';
 exception when check_violation then null;
 end;
 select workflow_id into approval from public.admin_allocations where id=allocation_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.admin_execute('allocation.resolve',jsonb_build_object('id',allocation_key,'status','allocated'));
 assert (select status from public.property_units where id=unit_key)='allocated';
 assert (select count(*) from public.unit_allocations where unit_id=unit_key and handed_over_at is null)=1;
 assert (select outstanding from public.finance_balances where id=purchase_key)=734.56;
 assert (public.admin_dashboard()->>'completed')::int=1;

 handover_key:=(public.admin_execute('handover.save',jsonb_build_object('id',allocation_key,'status','planned','scheduledOn',clock_date+10))->>'id')::uuid;
 perform public.admin_execute('handover.save',jsonb_build_object('id',allocation_key,'status','ready','scheduledOn',clock_date+10));
 assert (select status from public.admin_handovers where id=handover_key)='ready';
 perform public.admin_execute('document.archive',jsonb_build_object('id',document_key,'reason','MVP archive verification'));
 assert (select body from public.admin_documents where id=document_key)=original_body;
 assert exists(select 1 from public.admin_history(customer_key) where action='admin.allocation_allocated');
 template_version:=(public.admin_execute('template.publish',template_payload||jsonb_build_object(
   'name','Legal verification template','kind','legal_agreement','prefix','LAW'))->>'id')::uuid;
 select template_id into template_key from public.admin_template_versions where id=template_version;
 agreement_key:=(public.admin_execute('document.draft',jsonb_build_object('customerId',customer_key,'versionId',template_version,
   'purchaseId',purchase_key,'documentDate',clock_date))->>'id')::uuid;
 perform public.admin_execute('document.submit',jsonb_build_object('id',agreement_key));
 select workflow_id into approval from public.admin_documents where id=agreement_key;
 perform set_config('request.jwt.claims',viewer_claims,true);
 assert not exists(select 1 from public.erp_legal_review(approval));
 perform set_config('request.jwt.claims',reviewer_claims,true);
 assert exists(select 1 from public.erp_legal_review(approval) where id=agreement_key);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 assert not exists(select 1 from public.erp_legal_review(approval));
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.admin_execute('document.issue',jsonb_build_object('id',agreement_key));
 template_version:=(public.admin_execute('template.publish',template_payload||jsonb_build_object(
   'id',template_key,'prefix','LAW','body','Revised verification fixture {{customer_name}}'))->>'id')::uuid;
 revision_key:=(public.admin_execute('document.draft',jsonb_build_object('customerId',customer_key,'versionId',template_version,
   'purchaseId',purchase_key,'supersedesId',agreement_key,'documentDate',clock_date))->>'id')::uuid;
 assert (select supersedes_id=agreement_key and status='draft' from public.admin_document_details where id=revision_key);
 assert (select body_sha256=encode(sha256(convert_to(body,'UTF8')),'hex') and status='issued'
   from public.admin_document_details where id=agreement_key);
 assert (select body_sha256 from public.admin_documents where id=agreement_key)
   <> (select body_sha256 from public.admin_documents where id=revision_key);

 perform public.admin_execute('handover.save',jsonb_build_object('id',allocation_key,'status','ready','scheduledOn',clock_date));
 role_key:=public.erp_execute('role.save','{"name":"Construction handover verification","permissions":["construction.approve","construction.view","admin.handover","inventory.view","finance.view"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',reviewer,'scope','global'));
 handover_payload:=jsonb_build_object('projectId',project_key,'id',handover_key,'allocationId',allocation_key,
   'checked',jsonb_build_array('Inspect unit'));
 perform public.construction_handover('handover.policy',handover_payload||jsonb_build_object('minimumPaidPercent','90.00',
   'checklist',jsonb_build_array('Inspect unit'),'requiredDocumentKinds',jsonb_build_array('legal_agreement'),'versionId',workflow_version));
 begin
   perform public.construction_handover('handover.submit',handover_payload);
   raise exception 'Below-threshold handover admitted';
 exception when check_violation then null;
 end;
 assert not public.inventory_authorize('unit.status',jsonb_build_object('id',unit_key,'status','handed_over'));
 perform public.construction_handover('handover.policy',handover_payload||jsonb_build_object('minimumPaidPercent','30.00',
   'checklist',jsonb_build_array('Inspect unit'),'requiredDocumentKinds',jsonb_build_array('legal_agreement'),'versionId',workflow_version));
 perform public.construction_handover('handover.submit',handover_payload);
 select construction_workflow_id into approval from public.admin_handovers where id=handover_key;
 upload:=public.inventory_execute('document.prepare',jsonb_build_object('projectId',project_key,'unitId',unit_key,
   'name','Filed acknowledgment','kind','document','mimeType','application/pdf'));
 acknowledgment_key:=(upload->>'id')::uuid;
 insert into storage.objects(bucket_id,name,metadata)
   values('erp-private',upload->>'path','{"mimetype":"application/pdf"}');
 perform public.inventory_execute('document.finalize',jsonb_build_object('id',acknowledgment_key));
 handover_payload:=handover_payload||jsonb_build_object('fileId',acknowledgment_key);
 perform set_config('request.jwt.claims',reviewer_claims,true);
 begin
   perform public.construction_handover('handover.complete',handover_payload);
   raise exception 'Handover completed without approval';
 exception when check_violation then null;
 end;
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.construction_handover('handover.complete',handover_payload);
 perform set_config('request.jwt.claims',owner_claims,true);
 assert (select status from public.property_units where id=unit_key)='handed_over';
 assert (select status='recorded' and acknowledgment_file_id=acknowledgment_key from public.admin_handovers where id=handover_key);
 assert (select outstanding from public.finance_balances where id=purchase_key)=734.56;
end;
$$;
rollback;
