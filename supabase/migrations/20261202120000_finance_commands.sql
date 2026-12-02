create function erp_private.finance_today()
returns date language sql stable set search_path='' as $$
 select (now() at time zone 'Africa/Lagos')::date;
$$;

create function erp_private.finance_amount(value text)
returns numeric language plpgsql immutable set search_path='' as $$
begin
 if value is null or value !~ '^[0-9]{1,14}(\.[0-9]{1,2})?$' then raise invalid_parameter_value; end if;
 return value::numeric;
end;
$$;

create function erp_private.finance_net(purchase_key uuid)
returns numeric language sql stable security definer set search_path='' as $$
 select coalesce(sum(case when kind='payment' then amount else -amount end),0)
 from public.finance_payments where purchase_id=purchase_key and status='verified';
$$;

create function erp_private.finance_purchase_key(action_name text,payload jsonb)
returns uuid language sql stable security definer set search_path='' as $$
 select case
   when action_name in ('invoice.create','payment.record') then (payload->>'purchaseId')::uuid
   when action_name='invoice.void' then (select purchase_id from public.finance_invoices where id=(payload->>'id')::uuid)
   when action_name='evidence.finalize' then (select p.purchase_id from public.finance_evidence e
     join public.finance_payments p on p.id=e.payment_id where e.id=(payload->>'id')::uuid)
   when action_name like 'payment.%' or action_name in ('receipt.reissue','evidence.prepare') then
     (select purchase_id from public.finance_payments where id=(payload->>'id')::uuid)
   else (payload->>'id')::uuid end;
$$;

create function public.finance_authorize(action_name text,payload jsonb)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare project_key uuid; purchase_key uuid; target uuid:=(payload->>'id')::uuid;
begin
 if not erp_private.active_staff() then return false; end if;
 if action_name in ('method.save','settings.save') then return erp_private.finance_has('finance.manage'); end if;
 if action_name='purchase.create' then
   select project_id into project_key from public.property_units where id=(payload->>'unitId')::uuid;
   return found and erp_private.finance_has('finance.manage',project_key);
 end if;
 purchase_key:=erp_private.finance_purchase_key(action_name,payload);
 select project_id into project_key from public.finance_purchases where id=purchase_key;
 if not found then return false; end if;
 return case
   when action_name in ('purchase.submit','purchase.activate','purchase.cancel','invoice.create','invoice.void','receipt.reissue')
     then erp_private.finance_has('finance.manage',project_key)
   when action_name='payment.settle' then erp_private.finance_has('finance.verify',project_key)
   when action_name='payment.record' then erp_private.finance_has('finance.record',project_key)
   when action_name in ('payment.submit','evidence.prepare') then erp_private.finance_has('finance.record',project_key)
     and exists(select 1 from public.finance_payments where id=target and recorded_by=auth.uid())
   when action_name='evidence.finalize' then erp_private.finance_has('finance.record',project_key)
     and exists(select 1 from public.finance_evidence where id=target and created_by=auth.uid())
   else false end;
end;
$$;

create function erp_private.finance_start_approval(purchase_key uuid, version_key uuid, title_value text)
returns uuid language plpgsql security definer set search_path='' as $$
declare workflow_key uuid; reference_key uuid;
begin
 if version_key is null then raise check_violation; end if;
 select id into strict reference_key from public.record_references where record_type='finance_purchase' and record_id=purchase_key;
 workflow_key:=erp_private.workflow_command('workflow.create',jsonb_build_object('title',title_value,
   'versionId',version_key,'referenceId',reference_key));
 perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',workflow_key,'revision',0));
 perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',workflow_key,'revision',1));
 return workflow_key;
end;
$$;

create function erp_private.finance_outcome(workflow_key uuid)
returns text language sql stable security definer set search_path='' as $$
 select case when status='completed' then
   (select h.status from public.workflow_history h where h.instance_id=w.id and h.status in ('approved','rejected')
     order by h.revision desc limit 1) else status end
 from public.workflow_instances w where w.id=workflow_key;
$$;

create function erp_private.finance_reminders(purchase_key uuid)
returns void language plpgsql security definer set search_path='' as $$
declare
 slot record;
 reference_key uuid;
 notification_key uuid;
 owner_key uuid;
 paid numeric := erp_private.finance_net(purchase_key);
begin
 select created_by into strict owner_key from public.finance_purchases where id=purchase_key;
 select id into strict reference_key from public.record_references where record_type='finance_purchase' and record_id=purchase_key;
 for slot in
   select i.*,sum(i.expected) over(order by due_on,position) cumulative
   from public.finance_installments i where purchase_id=purchase_key
 loop
   if paid>=slot.cumulative then
     update public.notifications set read_at=coalesce(read_at,now()),deliver_at='infinity' where id=slot.reminder_id;
   elsif slot.reminder_id is null then
     insert into public.notifications(recipient_id,kind,reference_id,deliver_at)
       values(owner_key,'finance_due',reference_key,(slot.due_on + time '09:00') at time zone 'Africa/Lagos')
       returning id into notification_key;
     update public.finance_installments set reminder_id=notification_key where id=slot.id;
   else
     update public.notifications set read_at=null,deliver_at=(slot.due_on + time '09:00') at time zone 'Africa/Lagos'
       where id=slot.reminder_id and deliver_at='infinity';
   end if;
 end loop;
end;
$$;

create function erp_private.finance_purchase_create(payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 c public.sales_customers;
 l public.sales_leads;
 u public.property_units;
 p public.projects;
 purchase_key uuid;
 rows jsonb:=payload->'schedule';
 price numeric:=erp_private.finance_amount(payload->>'agreedPrice');
 reduction numeric:=erp_private.finance_amount(coalesce(payload->>'discount','0'));
 transaction_date date:=(payload->>'purchasedOn')::date;
 plan_total numeric;
begin
 select * into strict c from public.sales_customers where id=(payload->>'customerId')::uuid;
 select * into strict l from public.sales_leads where id=c.lead_id and merged_into is null;
 select * into strict u from public.property_units where id=(payload->>'unitId')::uuid;
 select * into strict p from public.projects where id=u.project_id for update;
 select * into strict u from public.property_units where id=u.id;
 if p.status<>'active' or u.status='unavailable' or not erp_private.finance_has('finance.manage',p.id) then raise check_violation; end if;
 if not erp_private.finance_has('finance.manage',l.project_id) and not exists(
   select 1 from public.finance_purchases where customer_id=c.id and project_id=p.id
 ) then raise insufficient_privilege; end if;
 if l.representative_id is null or transaction_date>erp_private.finance_today()
   or jsonb_typeof(rows) is distinct from 'array' or jsonb_array_length(rows) not between 1 and 60
   or (jsonb_array_length(rows)>1 and exists(select 1 from jsonb_array_elements(rows) x where x->>'kind'='full'))
   or (select count(*) from jsonb_array_elements(rows) x where x->>'kind'='deposit')>1
   or exists(select 1 from jsonb_array_elements(rows) x where (x->>'dueOn')::date<transaction_date)
 then raise check_violation; end if;
 select sum(erp_private.finance_amount(x->>'amount')) into plan_total from jsonb_array_elements(rows) x;
 if plan_total is distinct from price-reduction then raise check_violation; end if;
 insert into public.finance_purchases(customer_id,project_id,unit_id,representative_id,agreed_price,discount,payment_terms,
   purchased_on,created_by,snapshot)
 values(c.id,p.id,u.id,l.representative_id,price,reduction,btrim(payload->>'terms'),transaction_date,auth.uid(),
   jsonb_build_object('customer',c.full_name,'email',c.email,'phone',c.phone,'project',p.name,'unit',u.reference))
 returning id into purchase_key;
 insert into public.finance_installments(purchase_id,position,label,kind,due_on,expected)
 select purchase_key,position,btrim(x->>'label'),x->>'kind',(x->>'dueOn')::date,erp_private.finance_amount(x->>'amount')
 from jsonb_array_elements(rows) with ordinality as plan(x,position);
 insert into public.record_references(record_type,record_id,department_id,project_id)
 values('finance_purchase',purchase_key,(select id from erp_private.finance_department),p.id);
 perform erp_private.audit('finance.purchase_created','finance_purchase',purchase_key,null,
   jsonb_build_object('agreed_price',price::text,'proposed_discount',reduction::text,'unit_id',u.id));
 return purchase_key;
end;
$$;

create function erp_private.finance_invoice_create(p public.finance_purchases,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 slot public.finance_installments;
 invoice_key uuid;
 invoice_date date:=(payload->>'issuedOn')::date;
 invoice_due date:=(payload->>'dueOn')::date;
 items jsonb:=payload->'lines';
 line_total numeric;
begin
 select * into strict slot from public.finance_installments where id=(payload->>'installmentId')::uuid and purchase_id=p.id;
 if p.status<>'active' or invoice_date>erp_private.finance_today() or jsonb_typeof(items) is distinct from 'array'
   or jsonb_array_length(items) not between 1 and 30 or exists(select 1 from jsonb_array_elements(items) x
   where coalesce(length(btrim(x->>'description')),0) not between 1 and 180 or erp_private.finance_amount(x->>'amount')<=0)
 then raise check_violation; end if;
 select sum(erp_private.finance_amount(x->>'amount')) into line_total from jsonb_array_elements(items) x;
 if line_total is distinct from slot.expected then raise check_violation; end if;
 insert into public.finance_invoices(purchase_id,installment_id,number,issued_on,due_on,amount,lines,snapshot,issued_by)
 values(p.id,slot.id,'INV-'||nextval('erp_private.finance_invoice_number'),invoice_date,
   coalesce(invoice_due,greatest(invoice_date,slot.due_on)),line_total,
   (select jsonb_agg(jsonb_build_object('description',btrim(x->>'description'),'amount',erp_private.finance_amount(x->>'amount')::text))
    from jsonb_array_elements(items) x),p.snapshot,auth.uid()) returning id into invoice_key;
 perform erp_private.audit('finance.invoice_issued','finance_invoice',invoice_key,null,
   jsonb_build_object('purchase_id',p.id,'installment_id',slot.id,'amount',line_total::text));
 return invoice_key;
end;
$$;

create function erp_private.finance_record(p public.finance_purchases,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 ref text:=upper(btrim(payload->>'reference'));
 prior public.finance_payments;
 payment_key uuid;
 value numeric:=erp_private.finance_amount(payload->>'amount');
 recorded_on date:=(payload->>'paidOn')::date;
 method_key uuid:=(payload->>'methodId')::uuid;
 original_key uuid:=(payload->>'originalId')::uuid;
 kind_value text:=payload->>'kind';
 description text:=nullif(btrim(payload->>'reason'),'');
begin
 select * into prior from public.finance_payments where reference=ref;
 if found then
   if prior.purchase_id=p.id and prior.recorded_by=auth.uid() and prior.amount=value and prior.paid_on=recorded_on
     and prior.method_id=method_key and prior.kind=kind_value and prior.original_id is not distinct from original_key
     and prior.reason is not distinct from description then return prior.id; end if;
   raise unique_violation;
 end if;
 if p.status<>'active' or recorded_on>erp_private.finance_today()
   or not exists(select 1 from public.finance_methods where id=method_key and active)
   or (original_key is not null and not exists(select 1 from public.finance_payments where id=original_key
       and purchase_id=p.id and kind='payment' and status='verified' and paid_on<=recorded_on))
 then raise check_violation; end if;
 insert into public.finance_payments(purchase_id,original_id,kind,amount,paid_on,method_id,reference,reason,recorded_by)
 values(p.id,original_key,kind_value,value,recorded_on,method_key,ref,description,auth.uid()) returning id into payment_key;
 perform erp_private.audit('finance.payment_recorded','finance_payment',payment_key,null,
   jsonb_build_object('purchase_id',p.id,'kind',kind_value,'amount',value::text));
 return payment_key;
end;
$$;

create function erp_private.finance_issue_receipt(p public.finance_purchases,pay public.finance_payments,reason_value text)
returns uuid language plpgsql security definer set search_path='' as $$
declare receipt_key uuid; next_version integer; reference_key uuid;
begin
 select coalesce(max(version),0)+1 into next_version from public.finance_receipts where payment_id=pay.id;
 insert into public.finance_receipts(payment_id,version,number,issuer_id,issuer_name,snapshot,issue_reason)
 select pay.id,next_version,'RCT-'||nextval('erp_private.finance_receipt_number'),auth.uid(),s.display_name,
   p.snapshot||jsonb_build_object('amount',pay.amount::text,'payment_date',pay.paid_on,'payment_reference',pay.reference),reason_value
 from public.staff_profiles s where s.id=auth.uid() returning id into receipt_key;
 perform erp_private.audit(case when next_version=1 then 'finance.receipt_issued' else 'finance.receipt_reissued' end,
   'finance_receipt',receipt_key,null,jsonb_build_object('payment_id',pay.id,'version',next_version));
 select id into strict reference_key from public.record_references where record_type='finance_purchase' and record_id=p.id;
 insert into public.notifications(recipient_id,kind,reference_id) values(pay.recorded_by,'finance_receipt',reference_key);
 return receipt_key;
end;
$$;

create function erp_private.finance_applicable(pay public.finance_payments)
returns boolean language sql stable security definer set search_path='' as $$
 select pay.kind='payment' or exists(
   select 1 from public.finance_payments original
   cross join lateral (
     select original.amount-coalesce(sum(amount),0) as remaining from public.finance_payments
     where original_id=original.id and status='verified'
   ) balance
   where original.id=pay.original_id and original.purchase_id=pay.purchase_id and original.status='verified'
     and pay.amount<=balance.remaining and (pay.kind<>'reversal' or pay.amount=balance.remaining)
 );
$$;

create function erp_private.finance_settle(p public.finance_purchases,pay public.finance_payments,target_status text)
returns uuid language plpgsql security definer set search_path='' as $$
declare lead public.sales_leads; outcome text; can_apply boolean;
begin
 if pay.recorded_by=auth.uid() or target_status is null or target_status not in ('verified','rejected') then raise insufficient_privilege; end if;
 if pay.status=target_status then return pay.id; end if;
 outcome:=erp_private.finance_outcome(pay.workflow_id);
 if pay.status<>'pending' then raise check_violation; end if;
 can_apply:=erp_private.finance_applicable(pay);
 if (target_status='verified' and (outcome is distinct from 'approved' or not can_apply))
   or (target_status='rejected' and not coalesce(outcome='rejected' or (outcome='approved' and not can_apply),false))
 then raise check_violation; end if;
 update public.finance_payments set status=target_status,verified_by=auth.uid(),settled_at=clock_timestamp()
 where id=pay.id returning * into pay;
 perform erp_private.audit('finance.payment_'||target_status,'finance_payment',pay.id,jsonb_build_object('status','pending'),
   jsonb_build_object('status',target_status,'kind',pay.kind,'amount',pay.amount::text,
     'stale_adjustment',not can_apply),pay.workflow_id);
 if target_status='verified' then
   if pay.kind='payment' then
     perform erp_private.finance_issue_receipt(p,pay,null);
     select l.* into strict lead from public.sales_leads l join public.sales_customers c on c.lead_id=l.id where c.id=p.customer_id for update of l;
     if lead.stage<>'payment' then perform erp_private.sales_set_stage(lead,'payment','First verified Finance payment'); end if;
   end if;
   perform erp_private.finance_reminders(p.id);
 end if;
 return pay.id;
end;
$$;

create function public.finance_execute(action_name text,payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 target uuid:=(payload->>'id')::uuid;
 p public.finance_purchases;
 pay public.finance_payments;
 file public.finance_evidence;
 workflow_key uuid;
 purchase_key uuid;
 contract_version uuid;
 payment_version uuid;
 reason_value text:=nullif(btrim(payload->>'reason'),'');
 object_key text;
begin
 if not public.finance_authorize(action_name,payload) then raise insufficient_privilege; end if;
 perform pg_advisory_xact_lock_shared(70101);
 -- Serialize with CRM before changing a customer lead or its workflow context.
 if action_name='payment.settle' then perform pg_advisory_xact_lock(70103); end if;
 purchase_key:=erp_private.finance_purchase_key(action_name,payload);
 if purchase_key is not null and action_name not in ('method.save','settings.save','purchase.create') then
   select * into strict p from public.finance_purchases where id=purchase_key for update;
 end if;
 if not public.finance_authorize(action_name,payload) then raise insufficient_privilege; end if;
 if action_name='settings.save' then
   contract_version:=(payload->>'contractVersionId')::uuid;
   payment_version:=(payload->>'paymentVersionId')::uuid;
   if exists(select 1 from unnest(array[contract_version,payment_version]) key where key is not null
     and not exists(select 1 from public.workflow_versions v join public.workflow_definitions d on d.id=v.definition_id
       where v.id=key and (d.department_id is null or d.department_id=(select id from erp_private.finance_department))))
   then raise check_violation; end if;
   update public.finance_settings set contract_version_id=contract_version,payment_version_id=payment_version where id;
   perform erp_private.audit('finance.settings_updated','finance_settings',null);
 elsif action_name='method.save' then
   if target is null then insert into public.finance_methods(name,active)
     values(btrim(payload->>'name'),(payload->>'active')::boolean) returning id into target;
   else update public.finance_methods set name=btrim(payload->>'name'),active=(payload->>'active')::boolean
     where id=target; if not found then raise no_data_found; end if;
   end if;
   perform erp_private.audit('finance.method_updated','finance_method',target);
 elsif action_name='purchase.create' then
   target:=erp_private.finance_purchase_create(payload);
 elsif action_name='purchase.submit' then
   if p.status<>'draft' or p.created_by<>auth.uid() then raise insufficient_privilege; end if;
   if p.workflow_id is not null then return jsonb_build_object('id',p.id); end if;
   select contract_version_id into contract_version from public.finance_settings where id;
   workflow_key:=erp_private.finance_start_approval(p.id,contract_version,'Property purchase approval · '||(p.snapshot->>'unit'));
   update public.finance_purchases set workflow_id=workflow_key where id=p.id;
   perform erp_private.audit('finance.purchase_submitted','finance_purchase',p.id,null,null,workflow_key);
 elsif action_name='purchase.activate' then
   if p.status='active' then return jsonb_build_object('id',p.id); end if;
   if p.status<>'draft' or erp_private.finance_outcome(p.workflow_id) is distinct from 'approved' then raise check_violation; end if;
   perform 1 from public.projects where id=p.project_id and status='active' for update;
   if not found or exists(select 1 from public.property_units where id=p.unit_id and status='unavailable') then raise check_violation; end if;
   update public.finance_purchases set status='active' where id=p.id;
   insert into public.sales_customer_properties(customer_id,unit_id) values(p.customer_id,p.unit_id) on conflict do nothing;
   perform erp_private.finance_reminders(p.id);
   perform erp_private.audit('finance.purchase_activated','finance_purchase',p.id,null,
     jsonb_build_object('approved_discount',p.discount::text),p.workflow_id);
 elsif action_name='purchase.cancel' then
   if p.status<>'draft' or reason_value is null or (p.workflow_id is not null and
     erp_private.finance_outcome(p.workflow_id) not in ('rejected','returned')) then raise check_violation; end if;
   update public.finance_purchases set status='cancelled' where id=p.id;
   perform erp_private.audit('finance.purchase_cancelled','finance_purchase',p.id,null,jsonb_build_object('reason',reason_value),p.workflow_id);
 elsif action_name='invoice.create' then
   target:=erp_private.finance_invoice_create(p,payload);
 elsif action_name='invoice.void' then
   if reason_value is null or erp_private.finance_net(p.id)<>0 then raise check_violation; end if;
   update public.finance_invoices set status='void' where id=target and status='issued';
   if not found then raise check_violation; end if;
   perform erp_private.audit('finance.invoice_voided','finance_invoice',target,null,jsonb_build_object('reason',reason_value));
 elsif action_name='payment.record' then
   target:=erp_private.finance_record(p,payload);
 elsif action_name='evidence.finalize' then
   select * into strict file from public.finance_evidence where id=target;
   if file.ready_at is not null then return jsonb_build_object('id',target); end if;
   select * into strict pay from public.finance_payments where id=file.payment_id;
   if pay.status<>'pending' or pay.workflow_id is not null then raise check_violation; end if;
   object_key:='finance/'||pay.id||'/'||file.id;
   if not exists(select 1 from storage.objects where bucket_id='erp-private' and name=object_key
     and metadata->>'mimetype'=file.mime_type) then raise check_violation; end if;
   update public.finance_evidence set ready_at=clock_timestamp() where id=target;
   perform erp_private.audit('finance.evidence_uploaded','finance_payment',pay.id,null,jsonb_build_object('evidence_id',target));
 else
   select * into strict pay from public.finance_payments where id=target;
   if action_name='evidence.prepare' then
     if pay.status<>'pending' or pay.workflow_id is not null then raise check_violation; end if;
     insert into public.finance_evidence(payment_id,name,mime_type,created_by)
     values(pay.id,btrim(payload->>'name'),payload->>'mimeType',auth.uid()) returning id into target;
     return jsonb_build_object('id',target,'path','finance/'||pay.id||'/'||target);
   elsif action_name='payment.submit' then
     if pay.workflow_id is not null then return jsonb_build_object('id',pay.id); end if;
     if pay.status<>'pending' or not exists(select 1 from public.finance_evidence where payment_id=pay.id and ready_at is not null)
     then raise check_violation; end if;
     select payment_version_id into payment_version from public.finance_settings where id;
     workflow_key:=erp_private.finance_start_approval(p.id,payment_version,
       'Finance '||pay.kind||' verification · '||(p.snapshot->>'unit'));
     update public.finance_payments set workflow_id=workflow_key where id=pay.id;
     perform erp_private.audit('finance.payment_submitted','finance_payment',pay.id,null,null,workflow_key);
   elsif action_name='payment.settle' then
     target:=erp_private.finance_settle(p,pay,payload->>'status');
   elsif action_name='receipt.reissue' then
     if pay.status<>'verified' or pay.kind<>'payment' or reason_value is null
       or exists(select 1 from public.finance_payments where original_id=pay.id and status='verified')
       then raise check_violation; end if;
     target:=erp_private.finance_issue_receipt(p,pay,reason_value);
   end if;
 end if;
 return jsonb_build_object('id',target);
end;
$$;

create function erp_private.finance_file_allowed(object_name text, uploading boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.finance_evidence f join public.finance_payments pay on pay.id=f.payment_id
   join public.finance_purchases p on p.id=pay.purchase_id
   where object_name='finance/'||pay.id||'/'||f.id
     and case when uploading then f.ready_at is null and f.created_by=auth.uid()
       and pay.status='pending' and pay.workflow_id is null and erp_private.finance_has('finance.record',p.project_id)
       else f.ready_at is not null and erp_private.finance_can_read(p.id) end);
$$;

revoke all on function erp_private.finance_today(),erp_private.finance_amount(text),erp_private.finance_net(uuid),
 erp_private.finance_purchase_key(text,jsonb),erp_private.finance_start_approval(uuid,uuid,text),
 erp_private.finance_outcome(uuid),erp_private.finance_reminders(uuid),erp_private.finance_purchase_create(jsonb),
 erp_private.finance_invoice_create(public.finance_purchases,jsonb),erp_private.finance_record(public.finance_purchases,jsonb),
 erp_private.finance_issue_receipt(public.finance_purchases,public.finance_payments,text),
 erp_private.finance_applicable(public.finance_payments),
 erp_private.finance_settle(public.finance_purchases,public.finance_payments,text),
 erp_private.finance_file_allowed(text,boolean) from public,anon,authenticated;
revoke all on function public.finance_authorize(text,jsonb),public.finance_execute(text,jsonb) from public,anon,authenticated;
grant execute on function public.finance_authorize(text,jsonb),public.finance_execute(text,jsonb),
 erp_private.finance_file_allowed(text,boolean),erp_private.finance_today() to authenticated;
create policy finance_file_upload on storage.objects for insert to authenticated
 with check(bucket_id='erp-private' and erp_private.finance_file_allowed(name,true));
create policy finance_file_read on storage.objects for select to authenticated
 using(bucket_id='erp-private' and erp_private.finance_file_allowed(name,false));
