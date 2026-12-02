insert into public.permissions(code)
select 'finance.' || action from unnest(array['view','manage','record','verify']) action;
insert into public.role_permissions select '00000000-0000-4000-8000-000000000001',code
from public.permissions where code like 'finance.%';
insert into public.departments(name) values ('Finance') on conflict(name) do nothing;
create table erp_private.finance_department(id uuid primary key references public.departments(id));
insert into erp_private.finance_department select id from public.departments where name='Finance';

create table public.finance_settings (
  id boolean primary key default true check(id),
  contract_version_id uuid references public.workflow_versions(id),
  payment_version_id uuid references public.workflow_versions(id)
);
insert into public.finance_settings default values;

create table public.finance_methods (
  id uuid primary key default gen_random_uuid(),
  name text not null check(length(btrim(name)) between 1 and 100),
  active boolean not null default true
);
create unique index finance_method_name_idx on public.finance_methods(lower(name));
insert into public.finance_methods(name) values ('Bank transfer');

create table public.finance_purchases (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.sales_customers(id),
  project_id uuid not null references public.projects(id),
  unit_id uuid not null references public.property_units(id),
  representative_id uuid not null references public.staff_profiles(id),
  agreed_price numeric(16,2) not null check(agreed_price>0 and agreed_price<>'NaN'::numeric),
  discount numeric(16,2) not null check(discount>=0 and discount<agreed_price),
  payment_terms text not null check(length(btrim(payment_terms)) between 1 and 2000),
  purchased_on date not null,
  status text not null default 'draft' check(status in ('draft','active','cancelled')),
  workflow_id uuid unique references public.workflow_instances(id),
  created_by uuid not null references public.staff_profiles(id),
  created_at timestamptz not null default now(),
  snapshot jsonb not null
);
create unique index finance_active_purchase_unit_idx on public.finance_purchases(unit_id) where status='active';
create index finance_purchases_customer_idx on public.finance_purchases(customer_id);
create index finance_purchases_project_idx on public.finance_purchases(project_id);

create table public.finance_installments (
  id uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.finance_purchases(id),
  position integer not null check(position between 1 and 60),
  label text not null check(length(btrim(label)) between 1 and 160),
  kind text not null check(kind in ('deposit','installment','full')),
  due_on date not null,
  expected numeric(16,2) not null check(expected>0 and expected<>'NaN'::numeric),
  reminder_id uuid references public.notifications(id),
  unique(purchase_id,position)
);

create sequence erp_private.finance_invoice_number;
create sequence erp_private.finance_receipt_number;
create table public.finance_invoices (
  id uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.finance_purchases(id),
  installment_id uuid not null references public.finance_installments(id),
  number text not null unique,
  issued_on date not null,
  due_on date not null check(due_on>=issued_on),
  status text not null default 'issued' check(status in ('issued','void')),
  amount numeric(16,2) not null check(amount>0),
  lines jsonb not null check(jsonb_typeof(lines)='array'),
  snapshot jsonb not null,
  issued_by uuid not null references public.staff_profiles(id),
  created_at timestamptz not null default now()
);
create unique index finance_invoice_installment_idx on public.finance_invoices(installment_id) where status='issued';

create table public.finance_payments (
  id uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.finance_purchases(id),
  original_id uuid references public.finance_payments(id),
  kind text not null check(kind in ('payment','refund','reversal')),
  amount numeric(16,2) not null check(amount>0 and amount<>'NaN'::numeric),
  paid_on date not null,
  method_id uuid not null references public.finance_methods(id),
  reference text not null check(reference ~ '^[A-Z0-9][A-Z0-9 ._:/-]{0,119}$'),
  reason text check(length(reason)<=1000),
  status text not null default 'pending' check(status in ('pending','verified','rejected')),
  workflow_id uuid unique references public.workflow_instances(id),
  recorded_by uuid not null references public.staff_profiles(id),
  verified_by uuid references public.staff_profiles(id),
  settled_at timestamptz,
  created_at timestamptz not null default now(),
  unique(reference),
  check((kind='payment')=(original_id is null)),
  check(kind='payment' or length(btrim(coalesce(reason,'')))>0),
  check((status='pending')=(verified_by is null and settled_at is null))
);
create index finance_payments_purchase_idx on public.finance_payments(purchase_id,status);
create index finance_payments_original_idx on public.finance_payments(original_id) where original_id is not null;

create table public.finance_receipts (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.finance_payments(id),
  version integer not null check(version>0),
  number text not null unique,
  issuer_id uuid not null references public.staff_profiles(id),
  issuer_name text not null,
  snapshot jsonb not null,
  issue_reason text check(length(issue_reason)<=1000),
  created_at timestamptz not null default now(),
  unique(payment_id,version)
);

create table public.finance_evidence (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.finance_payments(id),
  name text not null check(length(btrim(name)) between 1 and 180),
  mime_type text not null check(mime_type in ('application/pdf','image/jpeg','image/png','image/webp')),
  created_by uuid not null references public.staff_profiles(id),
  ready_at timestamptz
);
create index finance_evidence_payment_idx on public.finance_evidence(payment_id);

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check(kind in (
 'approval_requested','workflow_updated','task_assigned','lead_assigned','inspection_reminder','finance_due','finance_receipt'
));

create function erp_private.finance_has(permission text, project_key uuid default null, rep uuid default null)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.has_permission(permission,(select id from erp_private.finance_department),project_key,coalesce(rep=auth.uid(),false));
$$;
create function erp_private.finance_can_read(purchase_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.finance_purchases p where p.id=purchase_key and (
   erp_private.finance_has('finance.view',p.project_id,p.representative_id)
   or erp_private.finance_has('finance.manage',p.project_id)
   or erp_private.finance_has('finance.record',p.project_id)
   or erp_private.finance_has('finance.verify',p.project_id)
 ));
$$;

alter table public.finance_settings enable row level security;
alter table public.finance_methods enable row level security;
alter table public.finance_purchases enable row level security;
alter table public.finance_installments enable row level security;
alter table public.finance_invoices enable row level security;
alter table public.finance_payments enable row level security;
alter table public.finance_receipts enable row level security;
alter table public.finance_evidence enable row level security;
create policy finance_settings_read on public.finance_settings for select to authenticated using (
 erp_private.any_permission('finance.view') or erp_private.any_permission('finance.manage')
 or erp_private.any_permission('finance.record') or erp_private.any_permission('finance.verify'));
create policy finance_methods_read on public.finance_methods for select to authenticated using (
 erp_private.any_permission('finance.view') or erp_private.any_permission('finance.manage')
 or erp_private.any_permission('finance.record') or erp_private.any_permission('finance.verify'));
create policy finance_purchases_read on public.finance_purchases for select to authenticated using(erp_private.finance_can_read(id));
create policy finance_installments_read on public.finance_installments for select to authenticated using(erp_private.finance_can_read(purchase_id));
create policy finance_invoices_read on public.finance_invoices for select to authenticated using(erp_private.finance_can_read(purchase_id));
create policy finance_payments_read on public.finance_payments for select to authenticated using(erp_private.finance_can_read(purchase_id));
create policy finance_receipts_read on public.finance_receipts for select to authenticated using (
 exists(select 1 from public.finance_payments p where p.id=payment_id));
create policy finance_evidence_read on public.finance_evidence for select to authenticated using (
 ready_at is not null and exists(select 1 from public.finance_payments p where p.id=payment_id));

revoke all on public.finance_settings,public.finance_methods,public.finance_purchases,public.finance_installments,
 public.finance_invoices,public.finance_payments,public.finance_receipts,public.finance_evidence from public,anon,authenticated;
grant select on public.finance_settings,public.finance_methods,public.finance_purchases,public.finance_installments,
 public.finance_invoices,public.finance_payments,public.finance_receipts,public.finance_evidence to authenticated;
revoke all on function erp_private.finance_has(text,uuid,uuid),erp_private.finance_can_read(uuid) from public,anon,authenticated;
grant execute on function erp_private.finance_can_read(uuid) to authenticated;
