insert into public.permissions(code) values
 ('relations.view'),('relations.edit'),('relations.manage'),('relations.internal');
insert into public.role_permissions(role_id,permission_code)
select id,code from public.roles cross join public.permissions where system_role and code like 'relations.%';

create table erp_private.relations_department(id uuid primary key references public.departments(id));
insert into erp_private.relations_department select id from public.departments where name='Client Relations';

create table public.relations_officers(
 customer_id uuid primary key references public.sales_customers(id),
 staff_id uuid not null references public.staff_profiles(id)
);
create table public.relations_categories(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 120),
 active boolean not null default true
);
create sequence erp_private.relations_ticket_number;
create table public.relations_tickets(
 id uuid primary key default gen_random_uuid(),
 reference text not null unique default ('CR-'||nextval('erp_private.relations_ticket_number')),
 customer_id uuid not null references public.sales_customers(id),
 project_id uuid references public.projects(id),
 unit_id uuid references public.property_units(id),
 kind text not null check(kind in ('request','complaint')),
 category_id uuid not null references public.relations_categories(id),
 description text not null check(length(btrim(description)) between 1 and 8000),
 priority text not null check(priority in ('low','normal','high','urgent')),
 department_id uuid not null references public.departments(id),
 assignee_id uuid references public.staff_profiles(id),
 task_id uuid references public.tasks(id),
 reference_id uuid unique references public.record_references(id),
 status text not null default 'open' check(status in ('open','assigned','in_progress','resolved','closed')),
 response_due_at timestamptz,
 resolution_due_at timestamptz not null,
 responded_at timestamptz,
 resolved_at timestamptz,
 resolution text,
 cycle integer not null default 1,
 cycle_started_at timestamptz not null default clock_timestamp(),
 revision integer not null default 0,
 created_by uuid not null references public.staff_profiles(id),
 created_at timestamptz not null default clock_timestamp()
);
create index relations_ticket_customer_idx on public.relations_tickets(customer_id,created_at desc);
create index relations_ticket_due_idx on public.relations_tickets(resolution_due_at) where status not in ('resolved','closed');
create table public.relations_ticket_history(
 id uuid primary key default gen_random_uuid(),
 ticket_id uuid not null references public.relations_tickets(id),
 revision integer not null,
 status text not null,
 notes text check(length(notes)<=8000),
 actor_id uuid not null references public.staff_profiles(id),
 created_at timestamptz not null default clock_timestamp(),
 unique(ticket_id,revision)
);
create table public.relations_communications(
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.sales_customers(id),
 category_id uuid references public.relations_categories(id),
 channel text not null check(channel in ('call','email','whatsapp','meeting','visit','note')),
 visibility text not null check(visibility in ('internal','customer')),
 body text not null check(length(btrim(body)) between 1 and 8000),
 occurred_at timestamptz not null,
 recorded_by uuid not null references public.staff_profiles(id),
 document_id uuid references public.admin_documents(id),
 check(channel<>'note' or visibility='internal')
);
create table public.relations_rules(
 id uuid primary key default gen_random_uuid(),
 priority text check(priority in ('low','normal','high','urgent')),
 category_id uuid references public.relations_categories(id),
 department_id uuid references public.departments(id),
 deadline text not null check(deadline in ('response','resolution')),
 supervisor_id uuid not null references public.staff_profiles(id),
 workflow_version_id uuid references public.workflow_versions(id),
 active boolean not null default true,
 unique nulls not distinct(priority,category_id,department_id,deadline,supervisor_id)
);
create table public.relations_escalations(
 id uuid primary key default gen_random_uuid(),
 ticket_id uuid not null references public.relations_tickets(id),
 cycle integer not null,
 reason text not null check(reason in ('response','resolution','manual')),
 recipient_id uuid not null references public.staff_profiles(id),
 actor_id uuid references public.staff_profiles(id),
 workflow_id uuid references public.workflow_instances(id),
 created_at timestamptz not null default clock_timestamp(),
 unique(ticket_id,cycle,reason,recipient_id)
);
create table public.relations_questionnaires(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 120),
 rating_prompt text not null check(length(btrim(rating_prompt)) between 1 and 500),
 feedback_prompt text not null check(length(btrim(feedback_prompt)) between 1 and 500)
);
create table public.relations_surveys(
 id uuid primary key default gen_random_uuid(),
 questionnaire_id uuid not null references public.relations_questionnaires(id),
 customer_id uuid not null references public.sales_customers(id),
 ticket_id uuid references public.relations_tickets(id),
 communication_id uuid references public.relations_communications(id),
 purchase_id uuid references public.finance_purchases(id),
 rating smallint not null check(rating between 1 and 5),
 feedback text check(length(feedback)<=8000),
 submitted_at timestamptz not null default clock_timestamp(),
 recorded_by uuid not null references public.staff_profiles(id),
 check(num_nonnulls(ticket_id,communication_id,purchase_id)=1)
);

create function erp_private.relations_has(permission text, customer_key uuid, department_key uuid, project_key uuid, owner_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.has_permission(permission,department_key,project_key,
   coalesce(owner_key=auth.uid(),false) or exists(
     select 1 from public.relations_officers o where o.customer_id=customer_key and o.staff_id=auth.uid()));
$$;
create function erp_private.relations_customer_has(permission text,customer_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.sales_customers c join public.sales_leads l on l.id=c.lead_id
 where c.id=customer_key and (
   erp_private.relations_has(permission,c.id,(select id from erp_private.relations_department),l.project_id,null)
   or exists(select 1 from public.relations_tickets t where t.customer_id=customer_key and
     erp_private.relations_has(permission,c.id,t.department_id,t.project_id,t.assignee_id))));
$$;
create function erp_private.relations_ticket_visible(t public.relations_tickets)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.relations_has('relations.view',t.customer_id,t.department_id,t.project_id,t.assignee_id);
$$;

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check(kind in (
 'approval_requested','workflow_updated','task_assigned','lead_assigned','inspection_reminder','finance_due','finance_receipt','relations_escalation'
));

alter table public.relations_officers enable row level security;
alter table public.relations_categories enable row level security;
alter table public.relations_tickets enable row level security;
alter table public.relations_ticket_history enable row level security;
alter table public.relations_communications enable row level security;
alter table public.relations_rules enable row level security;
alter table public.relations_escalations enable row level security;
alter table public.relations_questionnaires enable row level security;
alter table public.relations_surveys enable row level security;
create policy relations_officers_read on public.relations_officers for select to authenticated using(
 erp_private.relations_customer_has('relations.view',customer_id));
create policy relations_categories_read on public.relations_categories for select to authenticated using(erp_private.any_permission('relations.view'));
create policy relations_tickets_read on public.relations_tickets for select to authenticated using(erp_private.relations_ticket_visible(relations_tickets));
create policy relations_history_read on public.relations_ticket_history for select to authenticated using(
 exists(select 1 from public.relations_tickets t where t.id=ticket_id));
create policy relations_comms_read on public.relations_communications for select to authenticated using(
 erp_private.relations_customer_has('relations.view',customer_id) and
 (visibility='customer' or erp_private.relations_customer_has('relations.internal',customer_id)));
create policy relations_rules_read on public.relations_rules for select to authenticated using(erp_private.has_permission('relations.manage'));
create policy relations_escalations_read on public.relations_escalations for select to authenticated using(
 exists(select 1 from public.relations_tickets t where t.id=ticket_id));
create policy relations_questionnaires_read on public.relations_questionnaires for select to authenticated using(erp_private.any_permission('relations.view'));
create policy relations_surveys_read on public.relations_surveys for select to authenticated using(
 erp_private.relations_customer_has('relations.view',customer_id) and
 (communication_id is null or exists(select 1 from public.relations_communications c where c.id=communication_id)));
revoke all on public.relations_officers,public.relations_categories,public.relations_tickets,public.relations_communications,
 public.relations_rules,public.relations_escalations,public.relations_questionnaires,public.relations_surveys from public,anon,authenticated;
grant select on public.relations_officers,public.relations_categories,public.relations_tickets,public.relations_communications,
 public.relations_rules,public.relations_escalations,public.relations_questionnaires,public.relations_surveys to authenticated;
revoke all on public.relations_ticket_history from public,anon,authenticated;
grant select on public.relations_ticket_history to authenticated;
revoke all on function erp_private.relations_has(text,uuid,uuid,uuid,uuid),erp_private.relations_customer_has(text,uuid),
 erp_private.relations_ticket_visible(public.relations_tickets) from public,anon,authenticated;
grant execute on function erp_private.relations_customer_has(text,uuid),erp_private.relations_ticket_visible(public.relations_tickets) to authenticated;
