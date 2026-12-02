create table public.workflow_definitions (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (length(btrim(name)) between 1 and 120),
  department_id uuid references public.departments(id)
);
create table public.workflow_versions (
  id uuid primary key default gen_random_uuid(),
  definition_id uuid not null references public.workflow_definitions(id),
  version integer not null check (version > 0),
  created_at timestamptz not null default now(),
  unique (definition_id, version)
);
create table public.workflow_steps (
  version_id uuid not null references public.workflow_versions(id),
  position integer not null check (position between 1 and 20),
  name text not null check (length(btrim(name)) between 1 and 120),
  approver_id uuid not null references public.staff_profiles(id),
  primary key(version_id,position)
);
create table public.workflow_instances (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references public.workflow_versions(id),
  title text not null check (length(btrim(title)) between 1 and 160),
  reference_id uuid references public.record_references(id),
  department_id uuid references public.departments(id),
  project_id uuid,
  requested_by uuid not null references public.staff_profiles(id),
  status text not null default 'draft' check (status in (
    'draft','submitted','pending_approval','approved','rejected','returned','completed'
  )),
  current_step integer,
  approver_id uuid references public.staff_profiles(id),
  revision integer not null default 0,
  created_at timestamptz not null default now(),
  foreign key (version_id,current_step) references public.workflow_steps(version_id,position),
  check ((status = 'pending_approval') = (current_step is not null and approver_id is not null))
);
create index workflow_approver_idx on public.workflow_instances(approver_id) where status='pending_approval';
create index workflow_requester_idx on public.workflow_instances(requested_by);
create table public.workflow_history (
  id uuid primary key default gen_random_uuid(),
  instance_id uuid not null references public.workflow_instances(id),
  actor_id uuid not null references public.staff_profiles(id),
  action text not null,
  previous_status text,
  status text not null,
  step integer,
  revision integer not null,
  created_at timestamptz not null default now(),
  unique(instance_id,revision)
);
alter table public.audit_events add foreign key (workflow_id) references public.workflow_instances(id);

create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(btrim(title)) between 1 and 160),
  assignee_id uuid not null references public.staff_profiles(id),
  created_by uuid not null references public.staff_profiles(id),
  department_id uuid references public.departments(id),
  project_id uuid,
  reference_id uuid references public.record_references(id),
  workflow_id uuid references public.workflow_instances(id),
  priority text not null check (priority in ('low','normal','high','urgent')),
  due_on date,
  status text not null default 'open' check (status in ('open','in_progress','completed','archived')),
  created_at timestamptz not null default now()
);
create index tasks_assignee_idx on public.tasks(assignee_id,status);
create table public.task_comments (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.tasks(id),
  author_id uuid not null references public.staff_profiles(id),
  body text not null check (length(btrim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);
create index task_comments_task_idx on public.task_comments(task_id,created_at);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references public.staff_profiles(id),
  kind text not null check (kind in ('approval_requested','workflow_updated','task_assigned')),
  task_id uuid references public.tasks(id),
  workflow_id uuid references public.workflow_instances(id),
  reference_id uuid references public.record_references(id),
  read_at timestamptz,
  created_at timestamptz not null default now(),
  check (num_nonnulls(task_id,workflow_id,reference_id) >= 1)
);
create index notification_inbox_idx on public.notifications(recipient_id,created_at desc);

create function erp_private.workflow_visible(item public.workflow_instances)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.active_staff() and (
    item.requested_by=auth.uid() or item.approver_id=auth.uid() or
    erp_private.has_permission('workflows.view',item.department_id,item.project_id,false) or
    erp_private.has_permission('workflows.manage',item.department_id,item.project_id,false)
  );
$$;
create function erp_private.definition_visible(department uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.has_permission('workflows.view',department)
    or erp_private.has_permission('workflows.manage',department)
    or erp_private.has_permission('workflows.create',department)
    or (department is null and erp_private.any_permission('workflows.create'));
$$;
create function erp_private.task_visible(item public.tasks)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.active_staff() and (
    auth.uid() in (item.assignee_id,item.created_by) or
    erp_private.has_permission('tasks.view',item.department_id,item.project_id,false) or
    erp_private.has_permission('tasks.manage',item.department_id,item.project_id,false)
  );
$$;

alter table public.workflow_definitions enable row level security;
alter table public.workflow_versions enable row level security;
alter table public.workflow_steps enable row level security;
alter table public.workflow_instances enable row level security;
alter table public.workflow_history enable row level security;
alter table public.tasks enable row level security;
alter table public.task_comments enable row level security;
alter table public.notifications enable row level security;
create policy workflow_definition_read on public.workflow_definitions for select to authenticated
  using (erp_private.definition_visible(department_id));
create policy workflow_version_read on public.workflow_versions for select to authenticated
  using (exists(select 1 from public.workflow_definitions d where d.id=definition_id));
create policy workflow_step_read on public.workflow_steps for select to authenticated
  using (exists(select 1 from public.workflow_versions v where v.id=version_id));
create policy workflow_instance_read on public.workflow_instances for select to authenticated
  using (erp_private.workflow_visible(workflow_instances));
create policy workflow_history_read on public.workflow_history for select to authenticated
  using (exists(select 1 from public.workflow_instances w where w.id=instance_id));
create policy task_read on public.tasks for select to authenticated using (erp_private.task_visible(tasks));
create policy task_comment_read on public.task_comments for select to authenticated
  using (exists(select 1 from public.tasks t where t.id=task_id));
create policy notification_read on public.notifications for select to authenticated
  using (erp_private.active_staff() and recipient_id=auth.uid());

revoke all on public.workflow_definitions, public.workflow_versions, public.workflow_steps,
  public.workflow_instances, public.workflow_history, public.tasks, public.task_comments,
  public.notifications from public, anon, authenticated;
grant select on public.workflow_definitions, public.workflow_versions, public.workflow_steps,
  public.workflow_instances, public.workflow_history, public.tasks, public.task_comments,
  public.notifications to authenticated;
revoke all on function erp_private.workflow_visible(public.workflow_instances),
  erp_private.definition_visible(uuid), erp_private.task_visible(public.tasks) from public, anon, authenticated;
grant execute on function erp_private.workflow_visible(public.workflow_instances),
  erp_private.definition_visible(uuid), erp_private.task_visible(public.tasks) to authenticated;
