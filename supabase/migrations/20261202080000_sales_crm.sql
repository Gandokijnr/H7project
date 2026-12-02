insert into public.permissions(code)
select 'sales.' || action from unnest(array['view','create','edit','manage']) action;
insert into public.role_permissions select '00000000-0000-4000-8000-000000000001',code
from public.permissions where code like 'sales.%';
insert into public.departments(name) values ('Marketing and Sales') on conflict(name) do nothing;
create table erp_private.sales_department (id uuid primary key references public.departments(id));
insert into erp_private.sales_department select id from public.departments where name='Marketing and Sales';

create table public.sales_leads (
 id uuid primary key default gen_random_uuid(),
 full_name text not null check(length(btrim(full_name)) between 1 and 160),
 phone text check(length(phone)<=40),
 email text check(length(email)<=254),
 phone_key text generated always as (
  case when regexp_replace(phone,'[^0-9]','','g') ~ '^0[0-9]{10}$'
    then '234'||substring(regexp_replace(phone,'[^0-9]','','g') from 2)
    else regexp_replace(phone,'[^0-9]','','g') end
 ) stored,
 email_key text generated always as (lower(btrim(email))) stored,
 source text not null check(source in ('website','meta_ads','whatsapp','calls','walk_ins','referrals','events')),
 project_id uuid references public.projects(id),
 property_type_id uuid references public.property_types(id),
 unit_id uuid references public.property_units(id),
 budget numeric(16,2) check(budget>=0 and budget<>'NaN'::numeric),
 estimated_value numeric(16,2) check(estimated_value>=0 and estimated_value<>'NaN'::numeric),
 representative_id uuid references public.staff_profiles(id),
 score integer not null default 0 check(score>=0),
 criterion_ids uuid[] not null default array[]::uuid[],
 stage text not null default 'lead_generated' check(stage in ('lead_generated','contacted','inspection_booked','inspection_conducted','qualified','not_qualified','offer_letter','payment')),
 follow_up_at timestamptz,
 last_contacted_at timestamptz,
 notes text check(length(notes)<=4000),
 merged_into uuid references public.sales_leads(id),
 created_at timestamptz not null default now(),
 stage_at timestamptz not null default now(),
 check(phone is not null or email is not null),
 check(phone_key is null or phone_key ~ '^[0-9]{8,15}$'),
 check(email_key is null or email_key ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
 check(id is distinct from merged_into)
);
create unique index sales_lead_phone_key on public.sales_leads(phone_key) where merged_into is null and phone_key is not null;
create unique index sales_lead_email_key on public.sales_leads(email_key) where merged_into is null and email_key is not null;
create index sales_lead_rep_idx on public.sales_leads(representative_id) where merged_into is null;
create table public.sales_activity (
 id uuid primary key default gen_random_uuid(),
 lead_id uuid not null references public.sales_leads(id),
 original_lead_id uuid not null references public.sales_leads(id),
 actor_id uuid not null references public.staff_profiles(id),
 kind text not null check(kind in ('call','whatsapp','email','meeting','inspection','follow_up','assignment','stage','merge','qualification','offer','conversion','created')),
 body text not null check(length(btrim(body)) between 1 and 4000),
 details jsonb,
 created_at timestamptz not null default now()
);
create index sales_activity_lead_idx on public.sales_activity(lead_id,created_at desc,id);
create table public.sales_inspections (
 id uuid primary key default gen_random_uuid(),
 lead_id uuid not null references public.sales_leads(id),
 project_id uuid not null references public.projects(id),
 representative_id uuid not null references public.staff_profiles(id),
 scheduled_at timestamptz not null,
 status text not null default 'booked' check(status in ('booked','conducted','cancelled','no_show')),
 attended boolean,
 outcome text check(length(outcome)<=4000),
 follow_up_notes text check(length(follow_up_notes)<=4000),
 task_id uuid not null references public.tasks(id),
 reminder_id uuid references public.notifications(id),
 check((status='conducted' and attended is true) or (status='no_show' and attended is false) or (status in ('booked','cancelled') and attended is null))
);
create index sales_inspections_due_idx on public.sales_inspections(scheduled_at) where status='booked';
create unique index sales_one_open_inspection on public.sales_inspections(lead_id) where status='booked';
create table public.sales_criteria (
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 120),
 points integer not null check(points between 1 and 100),
 active boolean not null default true
);
insert into public.sales_criteria(name,points) values ('Budget confirmed',40),('Purchase timeline confirmed',30),('Property requirements confirmed',30);
create table public.sales_settings (
 id boolean primary key default true check(id),
 qualification_threshold integer not null check(qualification_threshold between 1 and 10000),
 offer_version_id uuid references public.workflow_versions(id)
);
insert into public.sales_settings(qualification_threshold) values(70);
create table public.sales_forecast_probabilities (
 stage text primary key check(stage in ('lead_generated','contacted','inspection_booked','inspection_conducted','qualified','not_qualified','offer_letter','payment')),
 probability integer not null check(probability between 0 and 100)
);
insert into public.sales_forecast_probabilities values ('lead_generated',10),('contacted',20),('inspection_booked',30),
 ('inspection_conducted',40),('qualified',60),('not_qualified',0),('offer_letter',80),('payment',100);
create table public.sales_offers (
 id uuid primary key default gen_random_uuid(),
 lead_id uuid not null references public.sales_leads(id),
 unit_id uuid not null references public.property_units(id),
 workflow_id uuid not null unique references public.workflow_instances(id),
 created_at timestamptz not null default now()
);
create index sales_offers_lead_idx on public.sales_offers(lead_id);
create table public.sales_customers (
 id uuid primary key default gen_random_uuid(),
 lead_id uuid not null unique references public.sales_leads(id),
 full_name text not null,
 phone text,
 email text,
 created_at timestamptz not null default now()
);
create table public.sales_customer_properties (
 customer_id uuid not null references public.sales_customers(id),
 unit_id uuid not null references public.property_units(id),
 created_at timestamptz not null default now(),
 primary key(customer_id,unit_id)
);

alter table public.notifications add column deliver_at timestamptz not null default now();
alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check(kind in (
 'approval_requested','workflow_updated','task_assigned','lead_assigned','inspection_reminder'
));
drop policy notification_read on public.notifications;
create policy notification_read on public.notifications for select to authenticated
 using(erp_private.active_staff() and recipient_id=auth.uid() and deliver_at<=now());

create function erp_private.sales_permission(permission text, project_key uuid, rep uuid default null)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.has_permission(permission,(select id from erp_private.sales_department),project_key,coalesce(rep=auth.uid(),false));
$$;
create function erp_private.sales_visible(lead_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.sales_leads l where l.id=lead_key and l.merged_into is null
  and (erp_private.sales_permission('sales.view',l.project_id,l.representative_id)
   or erp_private.sales_permission('sales.manage',l.project_id,l.representative_id)));
$$;

alter table public.sales_leads enable row level security;
alter table public.sales_activity enable row level security;
alter table public.sales_inspections enable row level security;
alter table public.sales_criteria enable row level security;
alter table public.sales_settings enable row level security;
alter table public.sales_forecast_probabilities enable row level security;
alter table public.sales_offers enable row level security;
alter table public.sales_customers enable row level security;
alter table public.sales_customer_properties enable row level security;
create policy sales_lead_read on public.sales_leads for select to authenticated using(erp_private.sales_visible(id));
create policy sales_activity_read on public.sales_activity for select to authenticated using(erp_private.sales_visible(lead_id));
create policy sales_inspections_read on public.sales_inspections for select to authenticated using(erp_private.sales_visible(lead_id));
create policy sales_offers_read on public.sales_offers for select to authenticated using(erp_private.sales_visible(lead_id));
create policy sales_customers_read on public.sales_customers for select to authenticated using(erp_private.sales_visible(lead_id));
create policy sales_customer_properties_read on public.sales_customer_properties for select to authenticated
 using(exists(select 1 from public.sales_customers c where c.id=customer_id));
create policy sales_criteria_read on public.sales_criteria for select to authenticated using(erp_private.any_permission('sales.view') or erp_private.any_permission('sales.manage'));
create policy sales_settings_read on public.sales_settings for select to authenticated using(erp_private.any_permission('sales.view') or erp_private.any_permission('sales.manage'));
create policy sales_forecast_read on public.sales_forecast_probabilities for select to authenticated using(erp_private.any_permission('sales.view') or erp_private.any_permission('sales.manage'));

revoke all on public.sales_leads,public.sales_activity,public.sales_inspections,public.sales_criteria,
 public.sales_settings,public.sales_forecast_probabilities,public.sales_offers,public.sales_customers,public.sales_customer_properties
 from public,anon,authenticated;
grant select on public.sales_activity,public.sales_inspections,public.sales_criteria,public.sales_settings,
 public.sales_forecast_probabilities,public.sales_offers,public.sales_customers,public.sales_customer_properties to authenticated;
grant select (id,full_name,phone,email,source,project_id,property_type_id,unit_id,budget,estimated_value,
 representative_id,score,criterion_ids,stage,follow_up_at,last_contacted_at,notes,created_at,stage_at)
 on public.sales_leads to authenticated;
revoke all on function erp_private.sales_permission(text,uuid,uuid),erp_private.sales_visible(uuid)
 from public,anon,authenticated;
grant execute on function erp_private.sales_visible(uuid) to authenticated;
