create schema erp_private;
revoke all on schema erp_private from public, anon, authenticated;
grant usage on schema erp_private to authenticated;

create table public.departments (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (length(btrim(name)) between 1 and 120),
  head_id uuid,
  created_at timestamptz not null default now()
);
create table public.staff_profiles (
  id uuid primary key references auth.users(id),
  display_name text not null check (length(btrim(display_name)) between 1 and 120),
  department_id uuid references public.departments(id),
  manager_id uuid references public.staff_profiles(id),
  active boolean not null default true,
  sessions_valid_after timestamptz,
  created_at timestamptz not null default now(),
  check (id is distinct from manager_id)
);
alter table public.departments add foreign key (head_id) references public.staff_profiles(id);
create index staff_department_idx on public.staff_profiles(department_id);
create index staff_manager_idx on public.staff_profiles(manager_id);

create table erp_private.staff_invitations (
  email text primary key,
  id uuid not null unique default gen_random_uuid(),
  display_name text not null check (length(btrim(display_name)) between 1 and 120),
  department_id uuid references public.departments(id),
  invited_by uuid not null references public.staff_profiles(id),
  expires_at timestamptz not null,
  sent_at timestamptz,
  claimed_at timestamptz
);

create table public.roles (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (length(btrim(name)) between 1 and 120),
  system_role boolean not null default false
);
create table public.permissions (
  code text primary key
);
create table public.role_permissions (
  role_id uuid not null references public.roles(id),
  permission_code text not null references public.permissions(code),
  primary key (role_id, permission_code)
);
create table public.role_assignments (
  id uuid primary key default gen_random_uuid(),
  role_id uuid not null references public.roles(id),
  staff_id uuid not null references public.staff_profiles(id),
  scope text not null check (scope in ('global', 'department', 'assigned', 'project')),
  scope_id uuid,
  check ((scope_id is not null) = (scope in ('department', 'project'))),
  unique nulls not distinct (role_id, staff_id, scope, scope_id)
);
create index role_assignments_staff_idx on public.role_assignments(staff_id);

create table public.record_references (
  id uuid primary key default gen_random_uuid(),
  record_type text not null check (record_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  record_id uuid not null,
  department_id uuid references public.departments(id),
  project_id uuid,
  unique (record_type, record_id)
);
create table public.system_settings (
  id boolean primary key default true check (id),
  organization_name text not null check (length(btrim(organization_name)) between 1 and 120)
);
create table public.audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.staff_profiles(id),
  action text not null,
  record_type text not null,
  record_id uuid,
  previous_values jsonb,
  updated_values jsonb,
  workflow_id uuid,
  created_at timestamptz not null default now()
);
create index audit_events_created_idx on public.audit_events(created_at desc);

insert into public.departments(name) values
  ('Executive Management'), ('Marketing and Sales'), ('Client Relations'), ('Projects'),
  ('Finance'), ('Human Resources'), ('Administration'), ('Legal'), ('Document Control'),
  ('IT and System Administration');
insert into public.system_settings(organization_name) values ('Hall 7');
insert into public.permissions(code)
select module || '.' || action
from unnest(array['staff','departments','roles','workflows','tasks','audit','settings']) module
cross join unnest(array['view','create','edit','submit','approve','reject','export','archive','manage']) action;
insert into public.roles(id, name, system_role)
values ('00000000-0000-4000-8000-000000000001', 'System administrator', true);
insert into public.role_permissions
select '00000000-0000-4000-8000-000000000001', code from public.permissions;

create function erp_private.active_staff()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select s.active and exists (
      select 1 from auth.sessions session
      where session.id=(auth.jwt()->>'session_id')::uuid and session.user_id=s.id
        and (s.sessions_valid_after is null or session.created_at >= s.sessions_valid_after)
    )
    from public.staff_profiles s where s.id=auth.uid()
  ), false) and coalesce(auth.jwt()->>'is_anonymous', 'false') = 'false';
$$;

create function erp_private.has_permission(
  permission text, department uuid default null, project uuid default null, assigned boolean default false
)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.active_staff() and exists (
    select 1 from public.role_assignments a
    join public.role_permissions p on p.role_id = a.role_id
    where a.staff_id = auth.uid() and p.permission_code = permission and (
      a.scope = 'global' or (a.scope = 'department' and a.scope_id = department)
      or (a.scope = 'project' and a.scope_id = project) or (a.scope = 'assigned' and assigned)
    )
  );
$$;

create function erp_private.any_permission(permission text)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.active_staff() and exists (
    select 1 from public.role_assignments a join public.role_permissions p on p.role_id = a.role_id
    where a.staff_id = auth.uid() and p.permission_code = permission
  );
$$;

create function erp_private.audit(
  action_name text, entity text, entity_id uuid, old_values jsonb default null,
  new_values jsonb default null, instance_id uuid default null
)
returns void language sql security definer set search_path = '' as $$
  insert into public.audit_events(actor_id, action, record_type, record_id, previous_values, updated_values, workflow_id)
  values (auth.uid(), action_name, entity, entity_id, old_values, new_values, instance_id);
$$;

create function public.erp_context()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'profile', jsonb_build_object('id',s.id,'display_name',s.display_name,
      'department_id',s.department_id,'manager_id',s.manager_id,'active',s.active),
    'permissions', coalesce((
      select jsonb_agg(distinct p.permission_code) from public.role_assignments a
      join public.role_permissions p on p.role_id = a.role_id where a.staff_id = s.id
    ), '[]'::jsonb),
    'globalPermissions', coalesce((
      select jsonb_agg(distinct p.permission_code) from public.role_assignments a
      join public.role_permissions p on p.role_id = a.role_id where a.staff_id = s.id and a.scope = 'global'
    ), '[]'::jsonb)
  )
  from public.staff_profiles s where s.id = auth.uid() and erp_private.active_staff();
$$;

create function public.erp_claim_invitation()
returns void language plpgsql security definer set search_path = '' as $$
declare invitation erp_private.staff_invitations;
begin
  perform pg_advisory_xact_lock_shared(70101);
  if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous','false') = 'true' then
    raise insufficient_privilege;
  end if;
  if erp_private.active_staff() then return; end if;
  if exists(select 1 from public.staff_profiles where id=auth.uid()) then raise insufficient_privilege; end if;
  select i.* into invitation from erp_private.staff_invitations i
  join auth.users u on lower(u.email) = i.email
  where u.id = auth.uid() and u.email_confirmed_at is not null
    and i.sent_at is not null and i.claimed_at is null and i.expires_at > now()
  for update of i;
  if not found then
    if erp_private.active_staff() then return; end if;
    raise insufficient_privilege;
  end if;
  insert into public.staff_profiles(id, display_name, department_id)
    values (auth.uid(), invitation.display_name, invitation.department_id);
  update erp_private.staff_invitations set claimed_at = now() where email = invitation.email;
  perform erp_private.audit('staff.invitation_accepted','staff',auth.uid(),null,
    jsonb_build_object('department_id', invitation.department_id));
end;
$$;

create function public.erp_reserve_invitation(email_address text, staff_name text, department uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare invitation_id uuid;
begin
  perform pg_advisory_xact_lock_shared(70101);
  if not erp_private.has_permission('staff.manage') then raise insufficient_privilege; end if;
  if email_address is null or length(email_address) > 254 or email_address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise invalid_parameter_value;
  end if;
  insert into erp_private.staff_invitations(email,display_name,department_id,invited_by,expires_at)
  values(lower(email_address),staff_name,department,auth.uid(),now()+interval '7 days')
  on conflict(email) do update set display_name=excluded.display_name, department_id=excluded.department_id,
    invited_by=excluded.invited_by, expires_at=excluded.expires_at
  where staff_invitations.claimed_at is null returning id into invitation_id;
  if not found then raise unique_violation; end if;
  perform erp_private.audit('staff.invitation_requested','staff_invitation',invitation_id,null,
    jsonb_build_object('department_id',department));
end;
$$;

create function public.erp_confirm_invitation(email_address text)
returns void language plpgsql security definer set search_path = '' as $$
declare invitation_id uuid;
begin
  perform pg_advisory_xact_lock_shared(70101);
  if not erp_private.has_permission('staff.manage') then raise insufficient_privilege; end if;
  update erp_private.staff_invitations set sent_at=now()
    where email=lower(email_address) and claimed_at is null and expires_at > now()
    returning id into invitation_id;
  if not found then raise no_data_found; end if;
  perform erp_private.audit('staff.invitation_sent','staff_invitation',invitation_id);
end;
$$;

alter table public.departments enable row level security;
alter table public.staff_profiles enable row level security;
alter table public.roles enable row level security;
alter table public.permissions enable row level security;
alter table public.role_permissions enable row level security;
alter table public.role_assignments enable row level security;
alter table public.record_references enable row level security;
alter table public.system_settings enable row level security;
alter table public.audit_events enable row level security;

create policy department_read on public.departments for select to authenticated using (
  erp_private.has_permission('departments.view',id) or erp_private.has_permission('departments.manage',id)
  or erp_private.has_permission('staff.manage') or erp_private.has_permission('roles.manage')
  or erp_private.has_permission('settings.manage') or erp_private.has_permission('workflows.manage',id)
  or exists(select 1 from public.staff_profiles s where s.id=auth.uid() and s.department_id=departments.id)
);
create policy staff_read on public.staff_profiles for select to authenticated using (
  erp_private.active_staff() and (id=auth.uid() or erp_private.has_permission('staff.view',department_id)
  or erp_private.has_permission('staff.manage',department_id))
);
create policy role_read on public.roles for select to authenticated using (
  erp_private.has_permission('roles.view') or erp_private.has_permission('roles.manage')
);
create policy permission_read on public.permissions for select to authenticated using (
  erp_private.has_permission('roles.view') or erp_private.has_permission('roles.manage')
);
create policy role_permission_read on public.role_permissions for select to authenticated using (
  erp_private.has_permission('roles.view') or erp_private.has_permission('roles.manage')
);
create policy assignment_read on public.role_assignments for select to authenticated using (
  erp_private.has_permission('roles.view') or erp_private.has_permission('roles.manage')
);
create policy settings_read on public.system_settings for select to authenticated using (
  erp_private.has_permission('settings.view') or erp_private.has_permission('settings.manage')
);
create policy reference_read on public.record_references for select to authenticated using (
  erp_private.has_permission('settings.manage')
);
create policy audit_read on public.audit_events for select to authenticated using (
  erp_private.has_permission('audit.view')
);

revoke all on public.departments, public.staff_profiles, public.roles, public.permissions,
  public.role_permissions, public.role_assignments, public.system_settings, public.record_references,
  public.audit_events from public, anon, authenticated;
grant select on public.departments, public.roles, public.permissions,
  public.role_permissions, public.role_assignments, public.system_settings, public.record_references,
  public.audit_events to authenticated;
grant select (id,display_name,department_id,manager_id,active,created_at) on public.staff_profiles to authenticated;

revoke execute on all functions in schema erp_private from public, anon, authenticated;
grant execute on function erp_private.active_staff(), erp_private.has_permission(text,uuid,uuid,boolean)
  to authenticated;
revoke all on function public.erp_context(), public.erp_claim_invitation(),
  public.erp_reserve_invitation(text,text,uuid), public.erp_confirm_invitation(text) from public, anon, authenticated;
grant execute on function public.erp_context(), public.erp_claim_invitation(),
  public.erp_reserve_invitation(text,text,uuid), public.erp_confirm_invitation(text) to authenticated;
