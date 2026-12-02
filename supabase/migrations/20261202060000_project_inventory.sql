insert into public.permissions(code)
select module || '.' || action from unnest(array['projects','inventory','property_types']) module
cross join unnest(array['view','create','edit','archive','manage']) action;
insert into public.role_permissions(role_id,permission_code)
select '00000000-0000-4000-8000-000000000001',code from public.permissions
where split_part(code,'.',1) in ('projects','inventory','property_types');

create table public.projects (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique check (reference ~ '^[A-Z0-9][A-Z0-9-]{0,39}$'),
  name text not null check (length(btrim(name)) between 1 and 160),
  location text check (length(location) <= 180),
  description text check (length(description) <= 4000),
  category text check (length(category) <= 120),
  parent_id uuid references public.projects(id),
  manager_id uuid references public.staff_profiles(id),
  department_id uuid not null references public.departments(id),
  status text not null default 'active' check (status in ('active','inactive','completed','archived')),
  confirmed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (id is distinct from parent_id)
);
create index projects_parent_idx on public.projects(parent_id);
create table public.property_types (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 100),
  active boolean not null default true
);
create unique index property_types_casefold_idx on public.property_types(lower(name));

create table public.property_units (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique check (reference ~ '^[A-Z0-9][A-Z0-9-]{0,39}$'),
  project_id uuid not null references public.projects(id),
  property_type_id uuid not null references public.property_types(id),
  unit_number text not null check (length(btrim(unit_number)) between 1 and 80),
  building text check (length(building) <= 100),
  floor text check (length(floor) <= 40),
  area_sqm numeric(12,2) check (area_sqm > 0 and area_sqm <> 'NaN'::numeric),
  bedrooms integer check (bedrooms between 0 and 100),
  asking_price numeric(16,2) not null check (asking_price >= 0 and asking_price <> 'NaN'::numeric),
  status text not null default 'available' check (status in ('available','reserved','sold','allocated','handed_over','unavailable')),
  notes text check (length(notes) <= 4000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index property_units_project_status_idx on public.property_units(project_id,status);
create index property_units_type_idx on public.property_units(property_type_id);

create table public.unit_reservations (
  id uuid primary key default gen_random_uuid(),
  unit_id uuid not null references public.property_units(id),
  created_by uuid not null references public.staff_profiles(id),
  status text not null default 'active' check (status in ('active','cancelled','expired','converted')),
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  check ((status='active')=(closed_at is null)),
  check (expires_at is null or expires_at > created_at)
);
create unique index unit_single_active_reservation on public.unit_reservations(unit_id) where status='active';
create index unit_reservation_history_idx on public.unit_reservations(unit_id,created_at desc);
create table public.unit_allocations (
  id uuid primary key default gen_random_uuid(),
  unit_id uuid not null references public.property_units(id),
  created_by uuid not null references public.staff_profiles(id),
  created_at timestamptz not null default now(),
  handed_over_at timestamptz
);
create unique index unit_single_active_allocation on public.unit_allocations(unit_id) where handed_over_at is null;

create table public.project_files (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id),
  unit_id uuid references public.property_units(id),
  name text not null check (length(btrim(name)) between 1 and 180),
  kind text not null check (kind in ('photo','document')),
  mime_type text not null check (mime_type in ('application/pdf','image/jpeg','image/png','image/webp')),
  created_by uuid not null references public.staff_profiles(id),
  created_at timestamptz not null default now(),
  ready_at timestamptz,
  check (kind <> 'photo' or mime_type <> 'application/pdf')
);
create index project_files_project_idx on public.project_files(project_id,unit_id);

insert into public.property_types(name) values
  ('Land'),('Apartments'),('Townhouses'),('Detached houses'),('Semi-detached houses'),('Commercial units'),('Retail spaces');

insert into public.departments(name) values ('Projects') on conflict(name) do nothing;
create table erp_private.portfolio_department (
  singleton boolean primary key default true check(singleton),
  department_id uuid not null references public.departments(id)
);
insert into erp_private.portfolio_department(department_id) select id from public.departments where name='Projects';
revoke all on erp_private.portfolio_department from public,anon,authenticated;

insert into public.projects(reference,name,location,category,status,department_id)
select p.reference,p.name,p.location,p.category,p.status,d.id from (values
  ('CAPE','The Cape','Apo Saraji',null,'active'),
  ('FRONTLINE','Frontline Retail Center','Jabi',null,'active'),
  ('GREY','Grey Residence','Mbora District',null,'active'),
  ('BRIDGE','Bridge Apartment and Town Houses',null,null,'active'),
  ('BRIDGE-GARNET','Bridge Garnet','Galadimawa','House and Land','active'),
  ('BRIDGE-PERIDOT','Bridge Peridot','Mbora','House','active'),
  ('PINION','The Pinion','Gaduwa',null,'active'),
  ('TRENTE','Trente','Guzape',null,'active'),
  ('BROOKSHORE','Brookshore Residence','Karsana South',null,'active'),
  ('VOSTRA','Vostra Park','Airport Road',null,'inactive'),
  ('IMPERIAL','Imperial Vista','Life Camp',null,'active'),
  ('YONA','Yona',null,null,'active')
) p(reference,name,location,category,status) cross join public.departments d where d.name='Projects';
update public.projects set parent_id=(select id from public.projects where reference='BRIDGE')
where reference in ('BRIDGE-GARNET','BRIDGE-PERIDOT');

insert into public.record_references(record_type,record_id,department_id,project_id)
select 'project',id,department_id,id from public.projects;
insert into public.audit_events(action, record_type, record_id, updated_values)
select 'project.seed','project',id,jsonb_build_object('reference',reference,'status',status,'confirmed',false)
from public.projects;

create function erp_private.project_permission(permission text, project_key uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select erp_private.has_permission(permission,p.department_id,p.id,p.manager_id=auth.uid())
    from public.projects p where p.id=project_key),false);
$$;

create function erp_private.inventory_read(project_key uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.project_permission('inventory.view',project_key)
    or erp_private.project_permission('inventory.manage',project_key);
$$;

create function erp_private.projects_read(project_key uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select erp_private.project_permission('projects.view',project_key)
    or erp_private.project_permission('projects.manage',project_key)
    or erp_private.inventory_read(project_key);
$$;

alter table public.projects enable row level security;
alter table public.property_types enable row level security;
alter table public.property_units enable row level security;
alter table public.unit_reservations enable row level security;
alter table public.unit_allocations enable row level security;
alter table public.project_files enable row level security;
create policy projects_read on public.projects for select to authenticated using (erp_private.projects_read(id));
create policy property_types_read on public.property_types for select to authenticated using (
  erp_private.any_permission('property_types.view') or erp_private.has_permission('property_types.manage')
  or erp_private.any_permission('inventory.view') or erp_private.any_permission('inventory.manage')
);
create policy property_units_read on public.property_units for select to authenticated using (erp_private.inventory_read(project_id));
create policy reservations_read on public.unit_reservations for select to authenticated using (
  exists(select 1 from public.property_units u where u.id=unit_id)
);
create policy allocations_read on public.unit_allocations for select to authenticated using (
  exists(select 1 from public.property_units u where u.id=unit_id)
);
create policy project_files_read on public.project_files for select to authenticated using (
  ready_at is not null and case when unit_id is null then erp_private.projects_read(project_id)
    else erp_private.inventory_read(project_id) end
);

create view public.project_availability with (security_invoker=true) as
select p.id as project_id, count(*) filter(where u.status='available') as available,
  count(*) filter(where u.status='reserved') as reserved,
  count(*) filter(where u.status in ('sold','allocated','handed_over')) as sold,
  count(*) filter(where u.status='unavailable') as unavailable
from public.projects p left join public.property_units u on u.project_id=p.id
where erp_private.inventory_read(p.id) group by p.id;

revoke all on public.projects,public.property_types,public.property_units,public.unit_reservations,
  public.unit_allocations,public.project_files,public.project_availability from public,anon,authenticated;
grant select on public.projects,public.property_types,public.property_units,public.unit_reservations,
  public.unit_allocations,public.project_files,public.project_availability to authenticated;
revoke all on function erp_private.project_permission(text,uuid),
  erp_private.inventory_read(uuid),erp_private.projects_read(uuid) from public,anon,authenticated;
grant execute on function erp_private.inventory_read(uuid),erp_private.projects_read(uuid),
  erp_private.any_permission(text),erp_private.has_permission(text,uuid,uuid,boolean) to authenticated;
