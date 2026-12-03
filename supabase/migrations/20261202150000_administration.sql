insert into public.permissions(code)
select 'admin.'||action from unnest(array['view','manage','kyc','kyc_review','documents','issue','allocate','handover']) action;
insert into public.role_permissions select '00000000-0000-4000-8000-000000000001',code
from public.permissions where code like 'admin.%';
insert into public.departments(name) values ('Administration') on conflict(name) do nothing;
create table erp_private.admin_department(id uuid primary key references public.departments(id));
insert into erp_private.admin_department select id from public.departments where name='Administration';
alter table public.sales_customers add column address text check(length(address)<=1000);

create table public.admin_kyc_types(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 100),
 required boolean not null default true,
 active boolean not null default true
);
create table public.admin_kyc_files(
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.sales_customers(id),
 type_id uuid not null references public.admin_kyc_types(id),
 previous_id uuid references public.admin_kyc_files(id),
 name text not null check(length(btrim(name)) between 1 and 180),
 mime_type text not null check(mime_type in ('application/pdf','image/jpeg','image/png','image/webp')),
 uploaded_by uuid not null references public.staff_profiles(id),
 uploaded_at timestamptz,
 current_version boolean not null default false,
 status text not null default 'pending' check(status in ('pending','verified','rejected')),
 reviewed_by uuid references public.staff_profiles(id),
 reviewed_at timestamptz,
 rejection_reason text check(length(rejection_reason)<=1000),
 check(not current_version or uploaded_at is not null),
 check(status<>'rejected' or length(btrim(coalesce(rejection_reason,'')))>0)
);
create unique index admin_current_kyc_idx on public.admin_kyc_files(customer_id,type_id) where current_version;
create index admin_kyc_customer_idx on public.admin_kyc_files(customer_id,uploaded_at);

create table public.admin_templates(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 120),
 kind text not null check(kind in ('offer_letter','application_form','allocation_letter','payment_acknowledgment','other'))
);
create table public.admin_template_versions(
 id uuid primary key default gen_random_uuid(),
 template_id uuid not null references public.admin_templates(id),
 version integer not null check(version>0),
 body text not null check(length(btrim(body)) between 1 and 20000),
 prefix text not null check(prefix ~ '^[A-Z][A-Z0-9-]{0,15}$'),
 year_format text not null check(year_format in ('none','yy','yyyy')),
 padding integer not null check(padding between 1 and 12),
 workflow_version_id uuid not null references public.workflow_versions(id),
 signatory_id uuid not null references public.staff_profiles(id),
 approved_by uuid not null references public.staff_profiles(id),
 created_at timestamptz not null default now(),
 unique(template_id,version)
);
create table erp_private.admin_document_counters(
 prefix text not null,
 year_key text not null,
 sequence_no bigint not null check(sequence_no>0),
 primary key(prefix,year_key)
);

create table public.admin_allocation_rules(
 project_id uuid primary key references public.projects(id),
 minimum_paid_percent numeric(5,2) not null check(minimum_paid_percent between 0 and 100 and minimum_paid_percent<>'NaN'::numeric),
 require_kyc boolean not null,
 workflow_version_id uuid references public.workflow_versions(id),
 updated_by uuid not null references public.staff_profiles(id),
 updated_at timestamptz not null default now()
);
create table public.admin_allocations(
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.sales_customers(id),
 project_id uuid not null references public.projects(id),
 unit_id uuid not null references public.property_units(id),
 purchase_id uuid not null references public.finance_purchases(id),
 recorded_by uuid not null references public.staff_profiles(id),
 status text not null default 'pending' check(status in ('pending','allocated','rejected')),
 workflow_id uuid unique references public.workflow_instances(id),
 inventory_allocation_id uuid unique references public.unit_allocations(id),
 rule_snapshot jsonb not null,
 created_at timestamptz not null default now(),
 resolved_at timestamptz,
 check((status='allocated')=(inventory_allocation_id is not null))
);
create unique index admin_active_allocation_idx on public.admin_allocations(unit_id) where status in ('pending','allocated');
create index admin_customer_allocations_idx on public.admin_allocations(customer_id);
create table public.admin_handovers(
 id uuid primary key default gen_random_uuid(),
 allocation_id uuid not null unique references public.admin_allocations(id),
 scheduled_on date,
 status text not null default 'planned' check(status in ('planned','ready','recorded','cancelled')),
 notes text check(length(notes)<=2000),
 created_by uuid not null references public.staff_profiles(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);

create table public.admin_documents(
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.sales_customers(id),
 project_id uuid references public.projects(id),
 unit_id uuid references public.property_units(id),
 purchase_id uuid references public.finance_purchases(id),
 offer_id uuid references public.sales_offers(id),
 allocation_id uuid references public.admin_allocations(id),
 payment_id uuid references public.finance_payments(id),
 version_id uuid not null references public.admin_template_versions(id),
 kind text not null,
 title text not null,
 reference text not null unique,
 body text not null check(length(body)<=160000),
 document_date date not null,
 author_id uuid not null references public.staff_profiles(id),
 workflow_id uuid unique references public.workflow_instances(id),
 status text not null default 'draft' check(status in ('draft','submitted','issued','rejected','archived')),
 created_at timestamptz not null default now(),
 issued_at timestamptz,
 issued_by uuid references public.staff_profiles(id),
 archived_at timestamptz
);
create unique index admin_current_offer_letter_idx on public.admin_documents(offer_id)
 where offer_id is not null and status in ('draft','submitted','issued');
create index admin_documents_customer_idx on public.admin_documents(customer_id);

create function erp_private.admin_has(permission text,project_key uuid default null,rep uuid default null)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.has_permission(permission,(select id from erp_private.admin_department),project_key,coalesce(rep=auth.uid(),false));
$$;
create function erp_private.admin_customer_has(permission text,customer_key uuid,project_key uuid default null)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.sales_customers c join public.sales_leads l on l.id=c.lead_id
   where c.id=customer_key and (
    case when project_key is not null then erp_private.admin_has(permission,project_key,l.representative_id)
    else erp_private.admin_has(permission,l.project_id,l.representative_id)
     or exists(select 1 from public.finance_purchases p where p.customer_id=c.id
       and erp_private.admin_has(permission,p.project_id,p.representative_id)) end
   ));
$$;
create function erp_private.admin_visible(customer_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from unnest(array['admin.view','admin.manage','admin.kyc','admin.kyc_review','admin.documents',
   'admin.issue','admin.allocate','admin.handover']) as permission
   where erp_private.admin_customer_has(permission,customer_key));
$$;
create function erp_private.admin_kyc_access(customer_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.admin_customer_has('admin.kyc',customer_key) or erp_private.admin_customer_has('admin.kyc_review',customer_key);
$$;
create function erp_private.admin_document_access(customer_key uuid,project_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.admin_customer_has('admin.view',customer_key,project_key)
 or erp_private.admin_customer_has('admin.documents',customer_key,project_key)
 or erp_private.admin_customer_has('admin.issue',customer_key,project_key);
$$;
create function erp_private.admin_allocation_access(customer_key uuid,project_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.admin_customer_has('admin.view',customer_key,project_key)
 or erp_private.admin_customer_has('admin.allocate',customer_key,project_key)
 or erp_private.admin_customer_has('admin.handover',customer_key,project_key);
$$;

alter table public.admin_kyc_types enable row level security;
alter table public.admin_kyc_files enable row level security;
alter table public.admin_templates enable row level security;
alter table public.admin_template_versions enable row level security;
alter table public.admin_documents enable row level security;
alter table public.admin_allocation_rules enable row level security;
alter table public.admin_allocations enable row level security;
alter table public.admin_handovers enable row level security;
create policy admin_kyc_type_read on public.admin_kyc_types for select to authenticated using(
 erp_private.any_permission('admin.kyc') or erp_private.any_permission('admin.kyc_review') or erp_private.admin_has('admin.manage'));
create policy admin_kyc_read on public.admin_kyc_files for select to authenticated
 using(uploaded_at is not null and erp_private.admin_kyc_access(customer_id));
create policy admin_template_read on public.admin_templates for select to authenticated using(
 erp_private.any_permission('admin.documents') or erp_private.any_permission('admin.issue') or erp_private.admin_has('admin.manage'));
create policy admin_version_read on public.admin_template_versions for select to authenticated
 using(exists(select 1 from public.admin_templates t where t.id=template_id));
create policy admin_documents_read on public.admin_documents for select to authenticated using(
 erp_private.admin_document_access(customer_id,project_id) and
 (status in ('issued','archived') or erp_private.admin_customer_has('admin.documents',customer_id,project_id)
  or erp_private.admin_customer_has('admin.issue',customer_id,project_id)));
create policy admin_rules_read on public.admin_allocation_rules for select to authenticated using(
 erp_private.admin_has('admin.allocate',project_id) or erp_private.admin_has('admin.manage',project_id));
create policy admin_allocations_read on public.admin_allocations for select to authenticated using(
 erp_private.admin_allocation_access(customer_id,project_id));
create policy admin_handover_read on public.admin_handovers for select to authenticated using(
 exists(select 1 from public.admin_allocations a where a.id=allocation_id));

revoke all on public.admin_kyc_types,public.admin_kyc_files,public.admin_templates,public.admin_template_versions,
 public.admin_documents,public.admin_allocation_rules,public.admin_allocations,public.admin_handovers from public,anon,authenticated;
grant select on public.admin_kyc_types,public.admin_kyc_files,public.admin_templates,public.admin_template_versions,
 public.admin_documents,public.admin_allocation_rules,public.admin_allocations,public.admin_handovers to authenticated;
revoke all on function erp_private.admin_has(text,uuid,uuid),erp_private.admin_customer_has(text,uuid,uuid),
 erp_private.admin_visible(uuid),erp_private.admin_kyc_access(uuid),erp_private.admin_document_access(uuid,uuid),
 erp_private.admin_allocation_access(uuid,uuid) from public,anon,authenticated;
grant execute on function erp_private.admin_has(text,uuid,uuid),erp_private.admin_customer_has(text,uuid,uuid),
 erp_private.admin_kyc_access(uuid),erp_private.admin_document_access(uuid,uuid),erp_private.admin_allocation_access(uuid,uuid)
 to authenticated;
