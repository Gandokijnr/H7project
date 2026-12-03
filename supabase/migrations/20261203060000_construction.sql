insert into public.permissions(code) values ('construction.view'),('construction.manage'),('construction.record'),('construction.approve');
insert into public.role_permissions(role_id,permission_code)
select r.id,p.code from public.roles r cross join public.permissions p where r.system_role and p.code like 'construction.%';

create table public.construction_plans(
 project_id uuid primary key references public.projects(id),
 workflow_version_id uuid references public.workflow_versions(id),
 updated_at timestamptz not null default now()
);
create table public.construction_stages(
 id uuid primary key default gen_random_uuid(),
 project_id uuid not null references public.projects(id),
 name text not null check(length(btrim(name)) between 1 and 120),
 position smallint not null check(position between 1 and 100),
 unique(project_id,position),
 unique(project_id,id)
);
create table public.construction_milestones(
 id uuid primary key default gen_random_uuid(),
 project_id uuid not null references public.projects(id),
 stage_id uuid not null,
 name text not null check(length(btrim(name)) between 1 and 160),
 building text check(length(building)<=120),
 unit_id uuid references public.property_units(id),
 owner_id uuid not null references public.staff_profiles(id),
 planned_start date not null,
 planned_finish date not null,
 actual_start date,
 actual_finish date,
 dependency_id uuid,
 overlap_approved boolean not null default false,
 weight numeric(10,2) not null check(weight>0 and weight<>'NaN'::numeric),
 progress numeric(5,2) not null default 0 check(progress between 0 and 100),
 foreign key(project_id,stage_id) references public.construction_stages(project_id,id),
 unique(project_id,id),
 foreign key(project_id,dependency_id) references public.construction_milestones(project_id,id),
 check(planned_start<=planned_finish and (actual_finish is null or actual_start<=actual_finish)),
 check(dependency_id is distinct from id)
);
create table public.construction_defects(
 id uuid primary key default gen_random_uuid(),
 project_id uuid not null references public.projects(id),
 unit_id uuid references public.property_units(id),
 category text not null check(length(btrim(category)) between 1 and 120),
 description text not null check(length(btrim(description)) between 1 and 8000),
 severity text not null check(severity in ('minor','major','critical')),
 owner_id uuid not null references public.staff_profiles(id),
 due_on date not null,
 photo_id uuid references public.project_files(id),
 status text not null default 'open' check(status in ('open','repair_review','closed')),
 created_at timestamptz not null default now()
);
create table public.construction_submissions(
 id uuid primary key default gen_random_uuid(),
 project_id uuid not null references public.projects(id),
 stage_id uuid,
 milestone_id uuid,
 defect_id uuid references public.construction_defects(id),
 kind text not null check(kind in ('daily','weekly','progress','repair','update')),
 title text not null check(length(btrim(title)) between 1 and 160),
 period_start date not null,
 period_end date not null,
 details jsonb not null check(jsonb_typeof(details)='object' and length(details::text)<=40000),
 project_file_id uuid references public.project_files(id),
 author_id uuid not null references public.staff_profiles(id),
 reviewer_id uuid references public.staff_profiles(id),
 review_notes text check(length(review_notes)<=4000),
 workflow_id uuid unique references public.workflow_instances(id),
 status text not null default 'draft' check(status in ('draft','submitted','approved','rejected')),
 created_at timestamptz not null default now(),
 reviewed_at timestamptz,
 foreign key(project_id,stage_id) references public.construction_stages(project_id,id),
 foreign key(project_id,milestone_id) references public.construction_milestones(project_id,id),
 check(period_start<=period_end and (kind<>'daily' or period_start=period_end)),
 check((kind='progress')=(milestone_id is not null) and (kind='repair')=(defect_id is not null))
);
create unique index construction_progress_pending on public.construction_submissions(milestone_id) where kind='progress' and status='submitted';
create unique index construction_repair_pending on public.construction_submissions(defect_id) where kind='repair' and status='submitted';
create index construction_milestones_project on public.construction_milestones(project_id,planned_finish);
create index construction_submissions_project on public.construction_submissions(project_id,created_at);
create index construction_defects_project on public.construction_defects(project_id,status);

alter table public.construction_plans enable row level security;
alter table public.construction_stages enable row level security;
alter table public.construction_milestones enable row level security;
alter table public.construction_defects enable row level security;
alter table public.construction_submissions enable row level security;
create function public.construction_access(project_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.project_permission('construction.view',project_key);
$$;
revoke all on function public.construction_access(uuid) from public,anon,authenticated;
grant execute on function public.construction_access(uuid) to authenticated;
create policy construction_plans_read on public.construction_plans for select to authenticated using(public.construction_access(project_id));
create policy construction_stages_read on public.construction_stages for select to authenticated using(public.construction_access(project_id));
create policy construction_milestones_read on public.construction_milestones for select to authenticated using(public.construction_access(project_id));
create policy construction_defects_read on public.construction_defects for select to authenticated using(public.construction_access(project_id));
create policy construction_submissions_read on public.construction_submissions for select to authenticated using(public.construction_access(project_id));
revoke all on public.construction_plans,public.construction_stages,public.construction_milestones,
 public.construction_defects,public.construction_submissions from public,anon,authenticated;
grant select on public.construction_plans,public.construction_stages,public.construction_milestones,
 public.construction_defects,public.construction_submissions to authenticated;
