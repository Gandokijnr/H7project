create view public.finance_verified_totals with (security_invoker=true) as
select purchase_id,sum(case when kind='payment' then amount else -amount end) as net,
 sum(amount) filter(where kind='payment') as gross,
 sum(amount) filter(where kind='refund') as refunded,
 sum(amount) filter(where kind='reversal') as reversed
from public.finance_payments where status='verified' group by purchase_id;

create view public.finance_installment_balances with (security_invoker=true) as
with schedule as (
 select i.id,i.purchase_id,i.position,i.label,i.kind,i.due_on,i.expected,
  coalesce(t.net,0) as net,
  coalesce(sum(i.expected) over(partition by i.purchase_id order by i.due_on,i.position
    rows between unbounded preceding and 1 preceding),0) as earlier
 from public.finance_installments i join public.finance_purchases p on p.id=i.purchase_id
 left join public.finance_verified_totals t on t.purchase_id=p.id where p.status='active'
)
select id,purchase_id,position,label,kind,due_on,expected,
 least(expected,greatest(net-earlier,0)) as collected,
 greatest(expected-greatest(net-earlier,0),0) as outstanding,
 due_on<erp_private.finance_today() and net<earlier+expected as overdue
from schedule;

create view public.finance_balances with (security_invoker=true) as
select p.id,p.customer_id,p.project_id,p.unit_id,p.representative_id,p.purchased_on,p.snapshot,
 p.agreed_price,p.discount as approved_discount,p.agreed_price-p.discount as contracted,
 coalesce(t.net,0) as verified,coalesce(t.gross,0) as gross,coalesce(t.refunded,0) as refunded,coalesce(t.reversed,0) as reversed,
 greatest(p.agreed_price-p.discount-coalesce(t.net,0),0) as outstanding,
 greatest(coalesce(t.net,0)-(p.agreed_price-p.discount),0) as credit,
 coalesce((select sum(i.outstanding) from public.finance_installment_balances i where i.purchase_id=p.id and i.overdue),0) as overdue,
 least(round(coalesce(t.net,0)*100/(p.agreed_price-p.discount),2),100) as completion
from public.finance_purchases p left join public.finance_verified_totals t on t.purchase_id=p.id where p.status='active';

create view public.finance_invoice_balances with (security_invoker=true) as
select i.*,
 case when i.status='void' then 'void' when s.outstanding=0 then 'paid'
   when i.due_on<erp_private.finance_today() then 'overdue' when s.collected>0 then 'partially_paid' else 'issued' end as collection_status,
 case when i.status='void' then 0 else s.outstanding end as outstanding
from public.finance_invoices i join public.finance_installment_balances s on s.id=i.installment_id;

revoke all on public.finance_verified_totals,public.finance_installment_balances,public.finance_balances,public.finance_invoice_balances
 from public,anon,authenticated;
grant select on public.finance_verified_totals,public.finance_installment_balances,public.finance_balances,public.finance_invoice_balances
 to authenticated;

create function public.finance_customers()
returns table(id uuid,full_name text)
language sql stable security definer set search_path='' as $$
 select c.id,c.full_name from public.sales_customers c join public.sales_leads l on l.id=c.lead_id
 where erp_private.finance_has('finance.manage',l.project_id)
   or exists(select 1 from public.finance_purchases p where p.customer_id=c.id and erp_private.finance_has('finance.manage',p.project_id))
 order by c.full_name,c.id;
$$;

create function public.finance_units()
returns table(id uuid,summary text)
language sql stable security definer set search_path='' as $$
 select u.id,p.name||' · '||u.reference from public.property_units u
 join public.projects p on p.id=u.project_id
 where p.status='active' and u.status<>'unavailable'
   and not exists(select 1 from public.finance_purchases f where f.unit_id=u.id and f.status='active')
   and erp_private.finance_has('finance.manage',p.id)
 order by p.name,u.reference;
$$;

create function public.finance_dashboard(project_key uuid default null, from_date date default null, to_date date default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 with contracts as (
  select * from public.finance_balances b where (project_key is null or b.project_id=project_key)
   and (from_date is null or b.purchased_on>=from_date) and (to_date is null or b.purchased_on<=to_date)
 ), cash as (
  select f.status,f.kind,f.amount,f.paid_on,p.project_id,p.customer_id,p.snapshot
  from public.finance_payments f join public.finance_purchases p on p.id=f.purchase_id
  where (project_key is null or p.project_id=project_key)
   and (from_date is null or f.paid_on>=from_date) and (to_date is null or f.paid_on<=to_date)
 ), collected as (
  select *,case when kind='payment' then amount else -amount end as net from cash where status='verified'
 ), project_totals as (
  select project_id,max(snapshot->>'project') as label,sum(net)::text as amount from collected group by project_id
 ), customer_totals as (
  select customer_id,max(snapshot->>'customer') as label,sum(net)::text as amount from collected group by customer_id
 ), months as (
  select to_char(paid_on,'YYYY-MM') as month,sum(net)::text as amount from collected group by 1
 )
 select jsonb_build_object(
  'contracted',coalesce((select sum(contracted) from contracts),0)::text,
  'collected',coalesce((select sum(net) from collected),0)::text,
  'outstanding',coalesce((select sum(outstanding) from contracts),0)::text,
  'overdue',coalesce((select sum(overdue) from contracts),0)::text,
  'pending',(select count(*) from cash where status='pending'),
  'projects',coalesce((select jsonb_agg(to_jsonb(p) order by label) from project_totals p),'[]'::jsonb),
  'customers',coalesce((select jsonb_agg(to_jsonb(c) order by label) from customer_totals c),'[]'::jsonb),
  'months',coalesce((select jsonb_agg(to_jsonb(m) order by month) from months m),'[]'::jsonb)
 );
$$;
revoke all on function public.finance_customers(),public.finance_units(),public.finance_dashboard(uuid,date,date)
 from public,anon,authenticated;
grant execute on function public.finance_customers(),public.finance_units(),public.finance_dashboard(uuid,date,date)
 to authenticated;
