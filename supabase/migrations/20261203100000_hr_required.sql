insert into public.permissions(code) values ('hr.view'),('hr.manage'),('hr.confidential'),('hr.discipline'),('hr.finalize')
 on conflict (code) do nothing;
insert into public.role_permissions(role_id,permission_code)
 select r.id,p.code from public.roles r cross join public.permissions p where r.system_role
   and p.code in ('hr.view','hr.manage','hr.confidential','hr.discipline','hr.finalize')
 on conflict (role_id,permission_code) do nothing;

create table public.hr_employees(
 id uuid primary key default gen_random_uuid(),
 reference text not null unique check(length(btrim(reference)) between 1 and 40),
 full_name text not null check(length(btrim(full_name)) between 1 and 160),
 staff_id uuid unique references public.staff_profiles(id),
 department_id uuid not null references public.departments(id),
 manager_id uuid references public.hr_employees(id),
 designation text not null check(length(btrim(designation)) between 1 and 160),
 employment_type text not null check(length(btrim(employment_type)) between 1 and 80),
 started_on date not null,
 status text not null default 'active' check(status in ('active','exiting','exited')),
 exited_on date,
 check(id is distinct from manager_id)
);
create table public.hr_employee_private(
 employee_id uuid primary key references public.hr_employees(id),
 personal_email text check(length(personal_email)<=254),
 phone text check(length(phone)<=80),
 address text check(length(address)<=500),
 birth_date date
);
create table public.hr_settings(
 singleton boolean primary key default true check(singleton),
 leave_workflow uuid references public.workflow_versions(id),
 discipline_workflow uuid references public.workflow_versions(id),
 exit_workflow uuid references public.workflow_versions(id),
 policy_workflow uuid references public.workflow_versions(id)
);
insert into public.hr_settings default values;

create table public.hr_leave_types(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 120),
 day_basis text not null check(day_basis in ('calendar','weekdays')),
 prevent_overlap boolean not null,
 active boolean not null default true
);
create table public.hr_entitlements(
 employee_id uuid not null references public.hr_employees(id),
 leave_type_id uuid not null references public.hr_leave_types(id),
 entitlement_year integer not null check(entitlement_year between 1900 and 9999),
 days integer not null check(days between 0 and 366),
 primary key(employee_id,leave_type_id,entitlement_year)
);
create table public.hr_leave(
 id uuid primary key default gen_random_uuid(),
 employee_id uuid not null references public.hr_employees(id),
 leave_type_id uuid not null references public.hr_leave_types(id),
 starts_on date not null,
 ends_on date not null,
 days integer not null check(days between 1 and 366),
 day_basis text not null check(day_basis in ('calendar','weekdays')),
 blocks_overlap boolean not null,
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 requested_by uuid not null references public.staff_profiles(id),
 workflow_id uuid unique references public.workflow_instances(id),
 created_at timestamptz not null default now(),
 check(starts_on<=ends_on and extract(year from starts_on)=extract(year from ends_on))
);
create index hr_leave_employee_dates on public.hr_leave(employee_id,starts_on,ends_on);

create table public.hr_policy_categories(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 120)
);
create table public.hr_policies(
 id uuid primary key default gen_random_uuid(),
 category_id uuid not null references public.hr_policy_categories(id),
 name text not null unique check(length(btrim(name)) between 1 and 160)
);
create table public.hr_policy_versions(
 id uuid primary key default gen_random_uuid(),
 policy_id uuid not null references public.hr_policies(id),
 version integer not null check(version>0),
 effective_on date not null,
 body text not null check(length(btrim(body)) between 1 and 50000),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 author_id uuid not null references public.staff_profiles(id),
 workflow_id uuid unique references public.workflow_instances(id),
 unique(policy_id,version)
);
create table public.hr_acknowledgments(
 id uuid primary key default gen_random_uuid(),
 employee_id uuid not null references public.hr_employees(id),
 version_id uuid not null references public.hr_policy_versions(id),
 recorded_by uuid not null references public.staff_profiles(id),
 acknowledged_at timestamptz not null default clock_timestamp(),
 unique(employee_id,version_id)
);

create table public.hr_checklists(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 160),
 kind text not null check(kind in ('onboarding','exit')),
 items jsonb not null check(jsonb_typeof(items)='array' and jsonb_array_length(items) between 1 and 40)
);
create table public.hr_processes(
 id uuid primary key default gen_random_uuid(),
 employee_id uuid not null references public.hr_employees(id),
 kind text not null check(kind in ('onboarding','exit')),
 checklist_id uuid not null references public.hr_checklists(id),
 status text not null default 'open' check(status in ('open','pending','approved','completed','rejected')),
 reason text check(length(reason)<=4000),
 effective_on date,
 created_by uuid not null references public.staff_profiles(id),
 workflow_id uuid unique references public.workflow_instances(id),
 completed_at timestamptz
);
create unique index hr_one_active_process on public.hr_processes(employee_id,kind) where status in ('open','pending','approved');
create table public.hr_exit_interviews(
 process_id uuid primary key references public.hr_processes(id),
 employee_id uuid not null references public.hr_employees(id),
 notes text not null check(length(btrim(notes)) between 1 and 8000),
 recorded_by uuid not null references public.staff_profiles(id)
);
create table public.hr_process_items(
 id uuid primary key default gen_random_uuid(),
 process_id uuid not null references public.hr_processes(id),
 label text not null check(length(btrim(label)) between 1 and 160),
 kind text not null check(kind in ('orientation','document','policy','clearance','asset','knowledge','task')),
 policy_version_id uuid references public.hr_policy_versions(id),
 assignee_id uuid not null references public.staff_profiles(id),
 task_id uuid not null references public.tasks(id),
 completed_by uuid references public.staff_profiles(id),
 completed_at timestamptz
);

create table public.hr_discipline(
 id uuid primary key default gen_random_uuid(),
 employee_id uuid not null references public.hr_employees(id),
 incident_on date not null,
 title text not null check(length(btrim(title)) between 1 and 160),
 narrative text not null check(length(btrim(narrative)) between 1 and 8000),
 investigator_id uuid not null references public.staff_profiles(id),
 reviewer_id uuid not null references public.staff_profiles(id),
 created_by uuid not null references public.staff_profiles(id),
 outcome text check(length(outcome)<=8000),
 status text not null default 'open' check(status in ('open','pending','approved','rejected')),
 workflow_id uuid unique references public.workflow_instances(id),
 check(investigator_id<>reviewer_id and created_by<>reviewer_id)
);
create table public.hr_employee_files(
 id uuid primary key default gen_random_uuid(),
 employee_id uuid not null references public.hr_employees(id),
 case_id uuid references public.hr_discipline(id),
 name text not null check(length(btrim(name)) between 1 and 180),
 mime_type text not null check(mime_type in ('application/pdf','image/png','image/jpeg','image/webp')),
 created_by uuid not null references public.staff_profiles(id),
 ready_at timestamptz
);
alter table public.hr_process_items add column file_id uuid references public.hr_employee_files(id);
alter table public.hr_acknowledgments add column evidence_id uuid references public.hr_employee_files(id);

create function erp_private.hr_has(permission text,employee_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.hr_employees e where e.id=employee_key and
   erp_private.has_permission(permission,e.department_id));
$$;
create function erp_private.hr_self(employee_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.active_staff() and exists(
   select 1 from public.hr_employees e where e.id=employee_key and e.staff_id=auth.uid()
 );
$$;
create function erp_private.hr_case_visible(c public.hr_discipline)
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() in (c.investigator_id,c.reviewer_id,c.created_by) and erp_private.hr_has('hr.discipline',c.employee_id);
$$;
create function erp_private.hr_file_visible(f public.hr_employee_files)
returns boolean language sql stable security definer set search_path='' as $$
 select case when f.case_id is null then erp_private.hr_has('hr.confidential',f.employee_id)
 else exists(select 1 from public.hr_discipline c where c.id=f.case_id and erp_private.hr_case_visible(c)) end;
$$;

alter table public.hr_employees enable row level security;
alter table public.hr_employee_private enable row level security;
alter table public.hr_settings enable row level security;
alter table public.hr_leave_types enable row level security;
alter table public.hr_entitlements enable row level security;
alter table public.hr_leave enable row level security;
alter table public.hr_policy_categories enable row level security;
alter table public.hr_policies enable row level security;
alter table public.hr_policy_versions enable row level security;
alter table public.hr_acknowledgments enable row level security;
alter table public.hr_checklists enable row level security;
alter table public.hr_processes enable row level security;
alter table public.hr_exit_interviews enable row level security;
alter table public.hr_process_items enable row level security;
alter table public.hr_discipline enable row level security;
alter table public.hr_employee_files enable row level security;

create policy hr_employee_read on public.hr_employees for select to authenticated using(erp_private.hr_has('hr.view',id) or erp_private.hr_self(id));
create policy hr_private_read on public.hr_employee_private for select to authenticated using(erp_private.hr_has('hr.confidential',employee_id));
create policy hr_settings_read on public.hr_settings for select to authenticated using(erp_private.any_permission('hr.manage'));
create policy hr_leave_type_read on public.hr_leave_types for select to authenticated using(erp_private.active_staff());
create policy hr_entitlement_read on public.hr_entitlements for select to authenticated using(erp_private.hr_has('hr.view',employee_id) or erp_private.hr_self(employee_id));
create policy hr_leave_read on public.hr_leave for select to authenticated using(erp_private.hr_has('hr.view',employee_id) or erp_private.hr_self(employee_id));
create policy hr_policy_category_read on public.hr_policy_categories for select to authenticated using(erp_private.active_staff());
create policy hr_policy_read on public.hr_policies for select to authenticated using(erp_private.active_staff());
create policy hr_policy_version_read on public.hr_policy_versions for select to authenticated using(erp_private.active_staff()
 and ((status='approved' and effective_on<=erp_private.finance_today())
  or erp_private.has_permission('hr.manage') or erp_private.has_permission('hr.finalize')));
create policy hr_ack_read on public.hr_acknowledgments for select to authenticated using(erp_private.hr_has('hr.view',employee_id) or erp_private.hr_self(employee_id));
create policy hr_checklist_read on public.hr_checklists for select to authenticated using(erp_private.any_permission('hr.manage'));
create policy hr_process_read on public.hr_processes for select to authenticated using(erp_private.hr_has('hr.view',employee_id));
create policy hr_exit_interview_read on public.hr_exit_interviews for select to authenticated using(erp_private.hr_has('hr.confidential',employee_id));
create policy hr_process_item_read on public.hr_process_items for select to authenticated using(
 exists(select 1 from public.hr_processes p where p.id=process_id) or (assignee_id=auth.uid() and erp_private.active_staff()));
create policy hr_discipline_read on public.hr_discipline for select to authenticated using(erp_private.hr_case_visible(hr_discipline));
create policy hr_file_read on public.hr_employee_files for select to authenticated using(ready_at is not null and erp_private.hr_file_visible(hr_employee_files));

revoke all on function erp_private.hr_has(text,uuid),erp_private.hr_self(uuid),erp_private.hr_case_visible(public.hr_discipline),
 erp_private.hr_file_visible(public.hr_employee_files) from public,anon,authenticated;
grant execute on function erp_private.hr_has(text,uuid),erp_private.hr_self(uuid),erp_private.hr_case_visible(public.hr_discipline),
 erp_private.hr_file_visible(public.hr_employee_files) to authenticated;
do $$
declare t text;
begin
 foreach t in array array['hr_employees','hr_employee_private','hr_settings','hr_leave_types','hr_entitlements','hr_leave',
  'hr_policy_categories','hr_policies','hr_policy_versions','hr_acknowledgments','hr_checklists','hr_processes','hr_exit_interviews','hr_process_items','hr_discipline','hr_employee_files']
 loop
   execute format('revoke all on public.%I from public,anon,authenticated',t);
   execute format('grant select on public.%I to authenticated',t);
 end loop;
end;
$$;
