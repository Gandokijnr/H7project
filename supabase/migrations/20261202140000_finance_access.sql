create function public.finance_review_state(workflow_key uuid)
returns text language sql stable security definer set search_path='' as $$
 select case when exists(select 1 from public.finance_purchases p where p.workflow_id=workflow_key
   and erp_private.finance_can_read(p.id))
   or exists(select 1 from public.finance_payments f where f.workflow_id=workflow_key
   and erp_private.finance_can_read(f.purchase_id))
   then erp_private.finance_outcome(workflow_key) end;
$$;
create view public.finance_purchase_details with (security_invoker=true) as
select p.*,public.finance_review_state(p.workflow_id) as review_status from public.finance_purchases p;
create function public.finance_can_post(payment_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.finance_payments f where f.id=payment_key
   and erp_private.finance_can_read(f.purchase_id) and erp_private.finance_applicable(f));
$$;
create view public.finance_payment_details with (security_invoker=true) as
select f.*,public.finance_review_state(f.workflow_id) as review_status,public.finance_can_post(f.id) as can_post
from public.finance_payments f;

create function public.finance_history(purchase_key uuid)
returns table(id uuid,actor_id uuid,action text,created_at timestamptz)
language sql stable security definer set search_path='' as $$
 select a.id,a.actor_id,a.action,a.created_at
 from public.audit_events a where erp_private.finance_can_read(purchase_key) and (
   (a.record_type='finance_purchase' and a.record_id=purchase_key)
   or (a.record_type='finance_invoice' and exists(select 1 from public.finance_invoices i where i.id=a.record_id and i.purchase_id=purchase_key))
   or (a.record_type='finance_payment' and exists(select 1 from public.finance_payments f where f.id=a.record_id and f.purchase_id=purchase_key))
   or (a.record_type='finance_receipt' and exists(select 1 from public.finance_receipts r
     join public.finance_payments f on f.id=r.payment_id where r.id=a.record_id and f.purchase_id=purchase_key))
 )
 order by a.created_at desc,a.id desc;
$$;
revoke all on function public.finance_review_state(uuid),public.finance_can_post(uuid),public.finance_history(uuid) from public,anon,authenticated;
grant execute on function public.finance_review_state(uuid),public.finance_can_post(uuid),public.finance_history(uuid) to authenticated;
revoke all on public.finance_purchase_details,public.finance_payment_details from public,anon,authenticated;
grant select on public.finance_purchase_details,public.finance_payment_details to authenticated;
