alter table public.sales_offers add column quoted_price numeric(16,2) check(quoted_price>0 and quoted_price<>'NaN'::numeric),
 add column quoted_terms text check(length(quoted_terms)<=2000);
alter function public.sales_execute(text,jsonb) rename to sales_execute_phase3;
alter function public.sales_execute_phase3(text,jsonb) set schema erp_private;
revoke all on function erp_private.sales_execute_phase3(text,jsonb) from public,anon,authenticated;
create function public.sales_execute(action_name text,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; quote numeric; terms text;
begin
 if not public.sales_authorize(action_name,payload) then raise insufficient_privilege; end if;
 if action_name='lead.stage' and payload->>'stage'='offer_letter' and not exists(
   select 1 from public.admin_documents d join public.sales_offers o on o.id=d.offer_id
    where o.lead_id=(payload->>'id')::uuid and d.issued_at is not null
 ) then raise check_violation; end if;
 if action_name='lead.offer' and (payload->>'quotedPrice' is not null or payload->>'quotedTerms' is not null) then
   quote:=erp_private.finance_amount(payload->>'quotedPrice');
   terms:=nullif(btrim(payload->>'quotedTerms'),'');
   if quote<=0 or terms is null or length(terms)>2000 then raise check_violation; end if;
 end if;
 result:=erp_private.sales_execute_phase3(action_name,payload);
 if action_name='lead.offer' and quote is not null then
   update public.sales_offers set quoted_price=quote,quoted_terms=terms where id=result;
   perform erp_private.audit('sales.offer_terms_recorded','sales_offer',result,null,jsonb_build_object('quoted_price',quote::text));
 end if;
 return result;
end;
$$;
revoke all on function public.sales_execute(text,jsonb) from public,anon,authenticated;
grant execute on function public.sales_execute(text,jsonb) to authenticated;

alter function public.inventory_authorize(text,jsonb) rename to inventory_authorize_phase2;
alter function public.inventory_authorize_phase2(text,jsonb) set schema erp_private;
revoke all on function erp_private.inventory_authorize_phase2(text,jsonb) from public,anon,authenticated;
create function public.inventory_authorize(action_name text,payload jsonb)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.inventory_authorize_phase2(action_name,payload)
   and not (action_name='unit.status' and coalesce(payload->>'status','')='allocated' and exists(
       select 1 from public.finance_purchases p where p.unit_id=(payload->>'id')::uuid and p.status='active'));
$$;
revoke all on function public.inventory_authorize(text,jsonb) from public,anon,authenticated;
grant execute on function public.inventory_authorize(text,jsonb) to authenticated;

create function public.admin_customers()
returns table(id uuid,full_name text)
language sql stable security definer set search_path='' as $$
 select c.id,c.full_name from public.sales_customers c where erp_private.admin_visible(c.id) order by c.full_name,c.id;
$$;

create function public.admin_portfolio(customer_key uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
  'customer',jsonb_build_object('id',c.id,'lead_id',c.lead_id,'full_name',c.full_name,'phone',c.phone,'email',c.email,'address',c.address),
  'lead',case when erp_private.sales_visible(l.id) then jsonb_build_object('id',l.id,'stage',l.stage,'source',l.source,
       'representative_id',l.representative_id,'last_contacted_at',l.last_contacted_at) end,
  'properties',coalesce((select jsonb_agg(jsonb_build_object('id',u.id,'reference',u.reference,'status',u.status,'project',p.name)
       order by p.name,u.reference) from public.sales_customer_properties link
       join public.property_units u on u.id=link.unit_id join public.projects p on p.id=u.project_id
       where link.customer_id=c.id and (
         erp_private.projects_read(p.id) or erp_private.admin_allocation_access(c.id,p.id))), '[]'::jsonb),
  'offers',coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'unit',u.reference,'price',o.quoted_price::text)
       order by o.created_at desc) from public.sales_offers o join public.property_units u on u.id=o.unit_id
       where o.lead_id=l.id and erp_private.finance_outcome(o.workflow_id)='approved'
          and erp_private.admin_customer_has('admin.documents',c.id,u.project_id)), '[]'::jsonb)
 ) from public.sales_customers c join public.sales_leads l on l.id=c.lead_id
 where c.id=customer_key and erp_private.admin_visible(c.id);
$$;

create function public.admin_review_state(workflow_key uuid)
returns text language sql stable security definer set search_path='' as $$
 select case when exists(select 1 from public.admin_documents d where d.workflow_id=workflow_key
   and erp_private.admin_document_access(d.customer_id,d.project_id) and
   (d.status in ('issued','archived') or erp_private.admin_customer_has('admin.documents',d.customer_id,d.project_id)
    or erp_private.admin_customer_has('admin.issue',d.customer_id,d.project_id)))
   or exists(select 1 from public.admin_allocations a where a.workflow_id=workflow_key
   and erp_private.admin_allocation_access(a.customer_id,a.project_id))
  then erp_private.finance_outcome(workflow_key) end;
$$;
create view public.admin_document_details with (security_invoker=true) as
select d.*,public.admin_review_state(d.workflow_id) as review_status
from public.admin_documents d;
create function public.admin_allocation_can_post(allocation_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.admin_allocations a where a.id=allocation_key
   and erp_private.admin_allocation_access(a.customer_id,a.project_id) and erp_private.admin_allocation_ready(a));
$$;
create view public.admin_allocation_details with (security_invoker=true) as
select a.*,public.admin_review_state(a.workflow_id) as review_status,public.admin_allocation_can_post(a.id) as can_post
from public.admin_allocations a;

create function public.admin_history(customer_key uuid)
returns table(id uuid,actor_id uuid,action text,created_at timestamptz)
language sql stable security definer set search_path='' as $$
 select a.id,a.actor_id,a.action,a.created_at from public.audit_events a where erp_private.admin_visible(customer_key)
 and (
  (a.record_type='sales_customer' and a.record_id=customer_key)
  or (a.record_type='sales_lead' and erp_private.sales_visible(a.record_id)
    and exists(select 1 from public.sales_customers c where c.id=customer_key and c.lead_id=a.record_id))
  or (a.record_type='admin_kyc_file' and erp_private.admin_kyc_access(customer_key)
    and exists(select 1 from public.admin_kyc_files f where f.id=a.record_id and f.customer_id=customer_key))
  or (a.record_type='admin_document' and exists(select 1 from public.admin_documents d where d.id=a.record_id
    and d.customer_id=customer_key and erp_private.admin_document_access(d.customer_id,d.project_id)
    and (d.status in ('issued','archived') or erp_private.admin_customer_has('admin.documents',d.customer_id,d.project_id)
      or erp_private.admin_customer_has('admin.issue',d.customer_id,d.project_id))))
  or (a.record_type='admin_allocation' and exists(select 1 from public.admin_allocations x where x.id=a.record_id
    and x.customer_id=customer_key and erp_private.admin_allocation_access(x.customer_id,x.project_id)))
  or (a.record_type='admin_handover' and exists(select 1 from public.admin_handovers h join public.admin_allocations x
    on x.id=h.allocation_id where h.id=a.record_id and x.customer_id=customer_key
      and erp_private.admin_allocation_access(x.customer_id,x.project_id)))
 )
 order by a.created_at desc,a.id desc;
$$;

create function public.admin_missing_kyc()
returns table(id uuid)
language sql stable security definer set search_path='' as $$
 select c.id from public.sales_customers c where erp_private.admin_kyc_access(c.id) and exists(
   select 1 from public.admin_kyc_types t where t.active and t.required and not exists(
     select 1 from public.admin_kyc_files f where f.customer_id=c.id and f.type_id=t.id
       and f.current_version and f.status='verified'));
$$;
revoke all on function public.admin_missing_kyc() from public,anon,authenticated;
grant execute on function public.admin_missing_kyc() to authenticated;

create function public.admin_dashboard()
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
  'documents',(select count(*) from public.admin_documents where status in ('draft','submitted')),
  'kyc',(select count(*) from public.admin_kyc_files where current_version and status='pending'),
  'issued',(select count(*) from public.admin_document_details
    where status in ('issued','archived') or (status='submitted' and review_status='approved')),
  'allocations',(select count(*) from public.admin_allocations where status='pending'),
  'completed',(select count(*) from public.admin_allocations where status='allocated'),
  'attention',(select count(*) from (
    select customer_id from public.admin_documents where status='submitted'
    union select customer_id from public.admin_kyc_files where current_version and status in ('pending','rejected')
    union select customer_id from public.admin_allocations where status='pending'
    union select customer_id from public.finance_balances where overdue>0 and customer_id in(select id from public.admin_customers())
    union select id from public.admin_missing_kyc()
  ) scoped)
 );
$$;
revoke all on function public.admin_customers(),public.admin_portfolio(uuid),public.admin_review_state(uuid),public.admin_allocation_can_post(uuid),
 public.admin_history(uuid),public.admin_dashboard() from public,anon,authenticated;
grant execute on function public.admin_customers(),public.admin_portfolio(uuid),public.admin_review_state(uuid),public.admin_allocation_can_post(uuid),
 public.admin_history(uuid),public.admin_dashboard() to authenticated;
revoke all on public.admin_document_details,public.admin_allocation_details from public,anon,authenticated;
grant select on public.admin_document_details,public.admin_allocation_details to authenticated;

create function public.erp_mvp_ready()
returns boolean language sql stable security invoker set search_path='' as $$
 select to_regclass('public.admin_document_details') is not null
    and to_regclass('public.finance_balances') is not null
    and to_regclass('public.sales_leads') is not null
    and to_regclass('public.property_units') is not null;
$$;
revoke all on function public.erp_mvp_ready() from public,anon,authenticated;
grant execute on function public.erp_mvp_ready() to anon,authenticated;
