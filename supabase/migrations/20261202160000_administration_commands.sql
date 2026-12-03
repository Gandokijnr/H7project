create function erp_private.admin_version_allowed(version_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.workflow_versions v join public.workflow_definitions d on d.id=v.definition_id
  where v.id=version_key and (d.department_id is null or d.department_id=(select id from erp_private.admin_department)));
$$;

create function erp_private.admin_start_approval(entity text, entity_key uuid, version_key uuid, caption text)
returns uuid language plpgsql security definer set search_path='' as $$
declare ref uuid; workflow_key uuid;
begin
 select id into strict ref from public.record_references where record_type=entity and record_id=entity_key;
 workflow_key:=erp_private.workflow_command('workflow.create',jsonb_build_object('title',caption,'versionId',version_key,'referenceId',ref));
 perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',workflow_key,'revision',0));
 perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',workflow_key,'revision',1));
 return workflow_key;
end;
$$;

create function erp_private.admin_document_project(payload jsonb)
returns uuid language sql stable security definer set search_path='' as $$
 select coalesce(
   (select p.project_id from public.finance_purchases p where p.id=(payload->>'purchaseId')::uuid),
   (select u.project_id from public.sales_offers o join public.property_units u on u.id=o.unit_id where o.id=(payload->>'offerId')::uuid),
   (select l.project_id from public.sales_customers c join public.sales_leads l on l.id=c.lead_id where c.id=(payload->>'customerId')::uuid)
 );
$$;

create function public.admin_authorize(action_name text,payload jsonb)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare
 target uuid:=(payload->>'id')::uuid;
 customer_key uuid:=(payload->>'customerId')::uuid;
 project_key uuid;
begin
 if not erp_private.active_staff() then return false; end if;
 if action_name in ('type.save','template.publish') then return erp_private.admin_has('admin.manage'); end if;
 if action_name='rule.save' then return erp_private.admin_has('admin.manage',(payload->>'projectId')::uuid); end if;
 if action_name='customer.address' then return erp_private.admin_customer_has('admin.manage',target); end if;
 if action_name='kyc.prepare' then return erp_private.admin_kyc_access(customer_key); end if;
 if action_name in ('kyc.finalize','kyc.review') then
   return exists(select 1 from public.admin_kyc_files f where f.id=target
     and (case when action_name='kyc.finalize' then f.uploaded_by=auth.uid() and erp_private.admin_kyc_access(f.customer_id)
         else f.uploaded_by<>auth.uid() and erp_private.admin_customer_has('admin.kyc_review',f.customer_id) end));
 end if;
 if action_name='document.draft' then
   return erp_private.admin_customer_has('admin.documents',customer_key,erp_private.admin_document_project(payload));
 end if;
 if action_name in ('document.submit','document.issue','document.archive','document.reject') then
   return exists(select 1 from public.admin_documents d where d.id=target and
    case when action_name='document.submit' then d.author_id=auth.uid() and erp_private.admin_customer_has('admin.documents',d.customer_id,d.project_id)
    else erp_private.admin_customer_has('admin.issue',d.customer_id,d.project_id) end);
 end if;
 if action_name='allocation.request' then
   select project_id into project_key from public.finance_purchases where id=target;
   return found and erp_private.admin_has('admin.allocate',project_key);
 end if;
 if action_name in ('allocation.resolve','handover.save') then
   select project_id into project_key from public.admin_allocations where id=target;
   return found and erp_private.admin_has(case when action_name='allocation.resolve' then 'admin.allocate' else 'admin.handover' end,project_key);
 end if;
 return false;
end;
$$;

create function erp_private.admin_template_body_valid(body_value text)
returns boolean language sql immutable set search_path='' as $$
 select body_value is not null and regexp_replace(body_value,
  '\{\{[[:space:]]*(customer_name|customer_address|project_name|property_type|unit_number|purchase_price|payment_terms|amount_paid|outstanding_balance|document_reference|issue_date|authorized_signatory)[[:space:]]*\}\}',
  '', 'g') !~ '\{\{|\}\}';
$$;

create function erp_private.admin_render(body_value text, fields jsonb)
returns text language plpgsql immutable set search_path='' as $$
declare output text:=''; part text[]; value text;
begin
 if not erp_private.admin_template_body_valid(body_value) then raise invalid_parameter_value; end if;
 loop
   part:=regexp_match(body_value,'^(.*?)(\{\{[[:space:]]*([a-z_]+)[[:space:]]*\}\})','s');
   if part is null then return output||body_value; end if;
   value:=nullif(btrim(fields->>part[3]),'');
   if value is null then raise check_violation; end if;
   output:=output||part[1]||value;
   body_value:=substring(body_value from length(part[1])+length(part[2])+1);
 end loop;
end;
$$;

create function erp_private.admin_number(prefix_value text, year_format text, document_date date, width integer)
returns text language plpgsql security definer set search_path='' as $$
declare year_part text; digits text;
begin
 year_part:=case when year_format='none' then '' else to_char(document_date,year_format) end;
 insert into erp_private.admin_document_counters(prefix,year_key,sequence_no) values(prefix_value,year_part,1)
 on conflict(prefix,year_key) do update set sequence_no=admin_document_counters.sequence_no+1
 returning sequence_no::text into digits;
 return prefix_value||'/'||case when year_part='' then '' else year_part||'/' end||lpad(digits,greatest(width,length(digits)),'0');
end;
$$;

create function erp_private.admin_draft(payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 c public.sales_customers; l public.sales_leads; v public.admin_template_versions; t public.admin_templates;
 p public.finance_purchases; o public.sales_offers; a public.admin_allocations; f public.finance_payments;
 u public.property_units; project_key uuid; unit_key uuid; document_key uuid; signatory_name text;
 planned date:=(payload->>'documentDate')::date; number_value text; paid numeric; fields jsonb;
begin
 select * into strict c from public.sales_customers where id=(payload->>'customerId')::uuid;
 select * into strict l from public.sales_leads where id=c.lead_id and merged_into is null;
 select * into strict v from public.admin_template_versions where id=(payload->>'versionId')::uuid;
 select * into strict t from public.admin_templates where id=v.template_id;
 select display_name into strict signatory_name from public.staff_profiles where id=v.signatory_id and active;
 if v.version<>(select max(version) from public.admin_template_versions where template_id=t.id) then raise check_violation; end if;
 if payload->>'purchaseId' is not null then
   select * into strict p from public.finance_purchases where id=(payload->>'purchaseId')::uuid and customer_id=c.id and status='active';
 end if;
 if t.kind='offer_letter' then
   select * into strict o from public.sales_offers where id=(payload->>'offerId')::uuid and lead_id=l.id;
   if erp_private.finance_outcome(o.workflow_id) is distinct from 'approved' or l.stage not in ('qualified','offer_letter','payment')
     or (p.id is not null and p.unit_id<>o.unit_id) then raise check_violation; end if;
 elsif payload->>'offerId' is not null then raise invalid_parameter_value; end if;
 if t.kind='allocation_letter' then
   select * into strict a from public.admin_allocations where id=(payload->>'allocationId')::uuid and customer_id=c.id and status='allocated';
   if p.id is null or a.purchase_id<>p.id then raise check_violation; end if;
 elsif payload->>'allocationId' is not null then raise invalid_parameter_value; end if;
 if t.kind='payment_acknowledgment' then
   select * into strict f from public.finance_payments where id=(payload->>'paymentId')::uuid and purchase_id=p.id
     and status='verified' and kind='payment';
 elsif payload->>'paymentId' is not null then raise invalid_parameter_value; end if;
 unit_key:=coalesce(p.unit_id,o.unit_id,l.unit_id);
 if unit_key is not null then select * into strict u from public.property_units where id=unit_key; end if;
 project_key:=coalesce(u.project_id,l.project_id);
 if not erp_private.admin_customer_has('admin.documents',c.id,project_key) then raise insufficient_privilege; end if;
 if p.id is not null then
   if not erp_private.finance_can_read(p.id) then raise insufficient_privilege; end if;
   paid:=erp_private.finance_net(p.id);
 end if;
 number_value:=erp_private.admin_number(v.prefix,v.year_format,planned,v.padding);
 fields:=jsonb_build_object(
   'customer_name',c.full_name,'customer_address',c.address,
   'project_name',(select name from public.projects where id=project_key),
   'property_type',(select name from public.property_types where id=coalesce(u.property_type_id,l.property_type_id)),
   'unit_number',u.unit_number,'purchase_price',coalesce(p.agreed_price,o.quoted_price)::text,
   'payment_terms',coalesce(p.payment_terms,o.quoted_terms),
   'amount_paid',coalesce(f.amount,paid)::text,'outstanding_balance',
     case when p.id is not null then greatest(p.agreed_price-p.discount-paid,0)::text end,
   'document_reference',number_value,'issue_date',planned::text,'authorized_signatory',signatory_name
 );
 insert into public.admin_documents(customer_id,project_id,unit_id,purchase_id,offer_id,allocation_id,payment_id,
   version_id,kind,title,reference,body,document_date,author_id)
 values(c.id,project_key,unit_key,p.id,o.id,a.id,f.id,v.id,t.kind,t.name,number_value,
   erp_private.admin_render(v.body,fields),planned,auth.uid()) returning id into document_key;
 insert into public.record_references(record_type,record_id,department_id,project_id)
   values('admin_document',document_key,(select id from erp_private.admin_department),project_key);
 perform erp_private.audit('admin.document_drafted','admin_document',document_key,null,jsonb_build_object('version_id',v.id));
 return document_key;
end;
$$;

create function erp_private.admin_eligible(p public.finance_purchases, minimum numeric, require_kyc boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select p.status='active' and erp_private.finance_net(p.id)*100 >= (p.agreed_price-p.discount)*minimum
  and (not require_kyc or (exists(select 1 from public.admin_kyc_types where active and required)
    and not exists(select 1 from public.admin_kyc_types t where t.active and t.required and not exists(
      select 1 from public.admin_kyc_files f where f.customer_id=p.customer_id and f.type_id=t.id and f.current_version and f.status='verified'))));
$$;

create function erp_private.admin_allocation_request(purchase_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare p public.finance_purchases; rule public.admin_allocation_rules; allocation_key uuid; workflow_key uuid;
begin
 select * into strict p from public.finance_purchases where id=purchase_key for update;
 select * into strict rule from public.admin_allocation_rules where project_id=p.project_id;
 if not erp_private.finance_can_read(p.id) then raise insufficient_privilege; end if;
 if not erp_private.admin_eligible(p,rule.minimum_paid_percent,rule.require_kyc) or not exists(
   select 1 from public.property_units u join public.projects project on project.id=u.project_id
   where u.id=p.unit_id and project.status='active' and u.status in ('available','sold')
 ) then raise check_violation; end if;
 insert into public.admin_allocations(customer_id,project_id,unit_id,purchase_id,recorded_by,rule_snapshot)
 values(p.customer_id,p.project_id,p.unit_id,p.id,auth.uid(),jsonb_build_object('minimum_paid_percent',rule.minimum_paid_percent,
   'require_kyc',rule.require_kyc,'workflow_version_id',rule.workflow_version_id)) returning id into allocation_key;
 insert into public.record_references(record_type,record_id,department_id,project_id)
 values('admin_allocation',allocation_key,(select id from erp_private.admin_department),p.project_id);
 if rule.workflow_version_id is not null then
   workflow_key:=erp_private.admin_start_approval('admin_allocation',allocation_key,rule.workflow_version_id,
     'Property allocation · '||(p.snapshot->>'unit'));
   update public.admin_allocations set workflow_id=workflow_key where id=allocation_key;
 end if;
 perform erp_private.audit('admin.allocation_requested','admin_allocation',allocation_key,null,jsonb_build_object('purchase_id',p.id),workflow_key);
 return allocation_key;
end;
$$;

create function erp_private.admin_allocation_ready(a public.admin_allocations)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.finance_purchases p
   join public.projects project on project.id=p.project_id
   join public.property_units u on u.id=p.unit_id
   where p.id=a.purchase_id and project.status='active' and u.status in ('available','sold')
     and erp_private.admin_eligible(p,(a.rule_snapshot->>'minimum_paid_percent')::numeric,
       (a.rule_snapshot->>'require_kyc')::boolean));
$$;

create function erp_private.admin_resolve_allocation(allocation_key uuid, target_status text, reason_value text)
returns void language plpgsql security definer set search_path='' as $$
declare a public.admin_allocations; p public.finance_purchases; project public.projects; u public.property_units; stock_id uuid;
 outcome text; ready boolean;
begin
 select * into strict a from public.admin_allocations where id=allocation_key for update;
 if a.status=target_status then return; end if;
 if a.status<>'pending' or target_status is null or target_status not in ('allocated','rejected') then raise check_violation; end if;
 select * into strict p from public.finance_purchases where id=a.purchase_id for update;
 select * into strict project from public.projects where id=a.project_id for update;
 select * into strict u from public.property_units where id=a.unit_id for update;
 outcome:=erp_private.finance_outcome(a.workflow_id);
 ready:=erp_private.admin_allocation_ready(a);
 if target_status='rejected' then
   if reason_value is null or (a.workflow_id is not null and
       not coalesce(outcome in ('rejected','returned') or (outcome='approved' and not ready),false))
     then raise check_violation; end if;
 else
   if (a.workflow_id is not null and outcome is distinct from 'approved') or not ready
     then raise check_violation; end if;
   if u.status='available' then
     update public.property_units set status='sold',updated_at=clock_timestamp() where id=u.id returning * into u;
     perform erp_private.audit('unit.contract_sale','property_unit',u.id,jsonb_build_object('status','available'),
       jsonb_build_object('status','sold','purchase_id',p.id));
   end if;
   perform erp_private.change_unit('unit.status','{"status":"allocated"}'::jsonb,project,u);
   select id into strict stock_id from public.unit_allocations where unit_id=u.id and handed_over_at is null;
 end if;
 update public.admin_allocations set status=target_status,inventory_allocation_id=stock_id,resolved_at=clock_timestamp() where id=a.id;
 perform erp_private.audit('admin.allocation_'||target_status,'admin_allocation',a.id,jsonb_build_object('status','pending'),
   jsonb_build_object('status',target_status,'reason',reason_value),a.workflow_id);
end;
$$;

create function public.admin_execute(action_name text,payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 target uuid:=(payload->>'id')::uuid;
 customer_key uuid:=(payload->>'customerId')::uuid;
 project_key uuid:=(payload->>'projectId')::uuid;
 version_key uuid:=(payload->>'workflowVersionId')::uuid;
 type_key uuid:=(payload->>'typeId')::uuid;
 reason_value text:=nullif(btrim(payload->>'reason'),'');
 state_value text:=payload->>'status';
 t public.admin_templates;
 f public.admin_kyc_files;
 d public.admin_documents;
 a public.admin_allocations;
 h public.admin_handovers;
 l public.sales_leads;
 previous_key uuid; workflow_key uuid; template_version integer; filename text;
begin
 if not public.admin_authorize(action_name,payload) then raise insufficient_privilege; end if;
 perform pg_advisory_xact_lock_shared(70101);
 if action_name='document.issue' then perform pg_advisory_xact_lock(70103); end if;
 perform pg_advisory_xact_lock(70104);
 if not public.admin_authorize(action_name,payload) then raise insufficient_privilege; end if;
 if action_name='customer.address' then
   update public.sales_customers set address=nullif(btrim(payload->>'address'),'') where id=target;
   perform erp_private.audit(action_name,'sales_customer',target);
 elsif action_name='type.save' then
   if target is null then insert into public.admin_kyc_types(name,required,active)
     values(btrim(payload->>'name'),(payload->>'required')::boolean,(payload->>'active')::boolean) returning id into target;
   else update public.admin_kyc_types set name=btrim(payload->>'name'),required=(payload->>'required')::boolean,
     active=(payload->>'active')::boolean where id=target; if not found then raise no_data_found; end if; end if;
   perform erp_private.audit('admin.kyc_type_saved','admin_kyc_type',target);
 elsif action_name='kyc.prepare' then
   if not exists(select 1 from public.admin_kyc_types where id=type_key and active) then raise check_violation; end if;
   insert into public.admin_kyc_files(customer_id,type_id,name,mime_type,uploaded_by)
     values(customer_key,type_key,btrim(payload->>'name'),payload->>'mimeType',auth.uid()) returning id into target;
   return jsonb_build_object('id',target,'path','administration/kyc/'||target);
 elsif action_name in ('kyc.finalize','kyc.review') then
   select * into strict f from public.admin_kyc_files where id=target for update;
   if action_name='kyc.finalize' then
     if f.uploaded_at is not null then return jsonb_build_object('id',target); end if;
     filename:='administration/kyc/'||f.id;
     if not exists(select 1 from storage.objects where bucket_id='erp-private' and name=filename
       and metadata->>'mimetype'=f.mime_type) then raise check_violation; end if;
     update public.admin_kyc_files set current_version=false where customer_id=f.customer_id and type_id=f.type_id
       and current_version returning id into previous_key;
     update public.admin_kyc_files set current_version=true,uploaded_at=clock_timestamp(),previous_id=previous_key where id=f.id;
   else
     if not f.current_version or f.uploaded_at is null or f.status<>'pending' or
       state_value is null or state_value not in ('verified','rejected') or (state_value='rejected' and reason_value is null)
       then raise check_violation; end if;
     update public.admin_kyc_files set status=state_value,reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),
       rejection_reason=case when state_value='rejected' then reason_value end where id=f.id;
   end if;
   perform erp_private.audit('admin.'||action_name,'admin_kyc_file',f.id,null,
     jsonb_build_object('customer_id',f.customer_id,'status',coalesce(state_value,'pending'),'previous_id',previous_key));
 elsif action_name='template.publish' then
   if not erp_private.admin_template_body_valid(payload->>'body') or not erp_private.admin_version_allowed(version_key)
     or not exists(select 1 from public.staff_profiles where id=(payload->>'signatoryId')::uuid and active)
     then raise check_violation; end if;
   if target is null then
     insert into public.admin_templates(name,kind) values(btrim(payload->>'name'),payload->>'kind') returning * into t;
   else select * into strict t from public.admin_templates where id=target; end if;
   select coalesce(max(version),0)+1 into template_version from public.admin_template_versions where template_id=t.id;
   insert into public.admin_template_versions(template_id,version,body,prefix,year_format,padding,workflow_version_id,signatory_id,approved_by)
     values(t.id,template_version,payload->>'body',upper(btrim(payload->>'prefix')),payload->>'yearFormat',
       (payload->>'padding')::integer,version_key,(payload->>'signatoryId')::uuid,auth.uid()) returning id into target;
   perform erp_private.audit('admin.template_published','admin_template_version',target,null,jsonb_build_object('template_id',t.id));
 elsif action_name='document.draft' then
   target:=erp_private.admin_draft(payload);
 elsif action_name in ('document.submit','document.issue','document.archive','document.reject') then
   select * into strict d from public.admin_documents where id=target for update;
   if action_name='document.submit' then
     if d.status='submitted' then return jsonb_build_object('id',target); end if;
     if d.status<>'draft' then raise check_violation; end if;
     select workflow_version_id into strict version_key from public.admin_template_versions where id=d.version_id;
     workflow_key:=erp_private.admin_start_approval('admin_document',d.id,version_key,'Administrative document · '||d.reference);
     update public.admin_documents set status='submitted',workflow_id=workflow_key where id=d.id;
   elsif action_name='document.issue' then
     if d.status='issued' then return jsonb_build_object('id',target); end if;
     if d.status<>'submitted' or erp_private.finance_outcome(d.workflow_id) is distinct from 'approved'
       or d.document_date>erp_private.finance_today() then raise check_violation; end if;
     update public.admin_documents set status='issued',issued_at=clock_timestamp(),issued_by=auth.uid() where id=d.id;
     if d.offer_id is not null then
       select lead.* into strict l from public.sales_offers o join public.sales_leads lead on lead.id=o.lead_id where o.id=d.offer_id for update of lead;
       if l.stage='qualified' then perform erp_private.sales_set_stage(l,'offer_letter','Approved offer letter issued'); end if;
     end if;
   elsif action_name='document.reject' then
     if d.status<>'submitted' or not coalesce(erp_private.finance_outcome(d.workflow_id) in ('rejected','returned'),false)
       then raise check_violation; end if;
     update public.admin_documents set status='rejected' where id=d.id;
   else
     if d.status<>'issued' or reason_value is null then raise check_violation; end if;
     update public.admin_documents set status='archived',archived_at=clock_timestamp() where id=d.id;
   end if;
   perform erp_private.audit('admin.'||action_name,'admin_document',d.id,jsonb_build_object('status',d.status),
     jsonb_build_object('reason',reason_value),coalesce(workflow_key,d.workflow_id));
 elsif action_name='rule.save' then
   if version_key is not null and not erp_private.admin_version_allowed(version_key) then raise check_violation; end if;
   if (payload->>'minimumPaidPercent')::numeric<>trunc((payload->>'minimumPaidPercent')::numeric,2) then raise check_violation; end if;
   insert into public.admin_allocation_rules(project_id,minimum_paid_percent,require_kyc,workflow_version_id,updated_by)
     values(project_key,(payload->>'minimumPaidPercent')::numeric,(payload->>'requireKyc')::boolean,version_key,auth.uid())
   on conflict(project_id) do update set minimum_paid_percent=excluded.minimum_paid_percent,require_kyc=excluded.require_kyc,
     workflow_version_id=excluded.workflow_version_id,updated_by=excluded.updated_by,updated_at=clock_timestamp();
   target:=project_key;
   perform erp_private.audit('admin.allocation_rule_saved','project',project_key,null,
     jsonb_build_object('minimum_paid_percent',payload->>'minimumPaidPercent','require_kyc',payload->>'requireKyc','workflow_version_id',version_key));
 elsif action_name='allocation.request' then
   target:=erp_private.admin_allocation_request(target);
 elsif action_name='allocation.resolve' then
   perform erp_private.admin_resolve_allocation(target,state_value,reason_value);
 elsif action_name='handover.save' then
   select * into strict a from public.admin_allocations where id=target and status='allocated';
   select * into h from public.admin_handovers where allocation_id=a.id;
   if h.id is null then
     if state_value is distinct from 'planned' then raise check_violation; end if;
     insert into public.admin_handovers(allocation_id,scheduled_on,notes,created_by)
       values(a.id,(payload->>'scheduledOn')::date,payload->>'notes',auth.uid()) returning id into target;
   else
     if not coalesce((h.status='planned' and state_value in ('planned','ready','cancelled'))
         or (h.status='ready' and state_value in ('ready','recorded','cancelled')),false) then raise check_violation; end if;
     update public.admin_handovers set scheduled_on=(payload->>'scheduledOn')::date,status=state_value,
       notes=payload->>'notes',updated_at=clock_timestamp() where id=h.id returning id into target;
   end if;
   perform erp_private.audit('admin.handover_updated','admin_handover',target,null,jsonb_build_object('allocation_id',a.id,'status',state_value));
 end if;
 return jsonb_build_object('id',target);
end;
$$;

create function erp_private.admin_file_allowed(object_name text, uploading boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.admin_kyc_files f where object_name='administration/kyc/'||f.id
   and erp_private.admin_kyc_access(f.customer_id) and
   case when uploading then f.uploaded_at is null and f.uploaded_by=auth.uid() else f.uploaded_at is not null end);
$$;
revoke all on function erp_private.admin_version_allowed(uuid),erp_private.admin_start_approval(text,uuid,uuid,text),
 erp_private.admin_document_project(jsonb),erp_private.admin_template_body_valid(text),erp_private.admin_render(text,jsonb),
 erp_private.admin_number(text,text,date,integer),erp_private.admin_draft(jsonb),
 erp_private.admin_eligible(public.finance_purchases,numeric,boolean),erp_private.admin_allocation_request(uuid),
 erp_private.admin_allocation_ready(public.admin_allocations),erp_private.admin_resolve_allocation(uuid,text,text),
 erp_private.admin_file_allowed(text,boolean) from public,anon,authenticated;
revoke all on function public.admin_authorize(text,jsonb),public.admin_execute(text,jsonb) from public,anon,authenticated;
grant execute on function public.admin_authorize(text,jsonb),public.admin_execute(text,jsonb),
 erp_private.admin_file_allowed(text,boolean) to authenticated;
create policy admin_kyc_upload on storage.objects for insert to authenticated with check(
 bucket_id='erp-private' and erp_private.admin_file_allowed(name,true));
create policy admin_kyc_download on storage.objects for select to authenticated using(
 bucket_id='erp-private' and erp_private.admin_file_allowed(name,false));
