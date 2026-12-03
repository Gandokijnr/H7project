create table erp_private.admin_bootstrap_state (
  singleton boolean primary key default true check (singleton),
  completed_at timestamptz not null default now()
);
revoke all on erp_private.admin_bootstrap_state from public, anon, authenticated;

insert into erp_private.admin_bootstrap_state(singleton)
select true
where exists (
  select 1
  from public.role_assignments a
  join public.roles r on r.id = a.role_id
  where r.system_role
)
on conflict do nothing;

create or replace function public.erp_admin_bootstrap_available()
returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (
    select 1 from erp_private.admin_bootstrap_state
  ) and not exists (
    select 1
    from public.role_assignments a
    join public.roles r on r.id = a.role_id
    where r.system_role
  );
$$;

create or replace function public.erp_bootstrap_administrator(email_address text, staff_name text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  staff_id_value uuid;
  department_id_value uuid;
  normalized_email text := lower(btrim(email_address));
  normalized_name text := btrim(staff_name);
begin
  perform pg_advisory_xact_lock(70101);
  if not public.erp_admin_bootstrap_available() then raise check_violation; end if;
  if normalized_email is null or length(normalized_email) > 254
    or normalized_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    or normalized_name is null or length(normalized_name) not between 1 and 120 then
    raise invalid_parameter_value;
  end if;

  select id into staff_id_value from auth.users
    where lower(email) = normalized_email and email_confirmed_at is not null;
  if not found then raise no_data_found; end if;
  if exists(select 1 from public.staff_profiles where id = staff_id_value) then
    raise unique_violation;
  end if;
  select id into department_id_value from public.departments
    where name = 'Executive Management';
  if not found then raise check_violation; end if;
  if not exists (
    select 1 from public.roles
    where id = '00000000-0000-4000-8000-000000000001' and system_role
  ) then raise check_violation; end if;

  insert into public.staff_profiles(id, display_name, department_id)
    values (staff_id_value, normalized_name, department_id_value);
  insert into public.role_assignments(role_id, staff_id, scope)
    values (
      '00000000-0000-4000-8000-000000000001',
      staff_id_value,
      'global'
    );
  insert into erp_private.admin_bootstrap_state default values;
  perform erp_private.audit(
    'staff.bootstrap',
    'staff',
    staff_id_value,
    null,
    jsonb_build_object('department_id', department_id_value)
  );
end;
$$;

create or replace function public.erp_claim_invitation()
returns void language plpgsql security definer set search_path = '' as $$
declare
  invitation erp_private.staff_invitations;
  user_email text;
  email_confirmed_at timestamptz;
  display_name_value text;
  department_id_value uuid;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise insufficient_privilege;
  end if;
  perform pg_advisory_xact_lock(70101);
  if erp_private.active_staff() then return; end if;
  if exists(select 1 from public.staff_profiles where id = auth.uid()) then
    raise insufficient_privilege;
  end if;

  select u.email, u.email_confirmed_at,
      nullif(btrim(u.raw_user_meta_data->>'display_name'), '')
    into user_email, email_confirmed_at, display_name_value
    from auth.users u
    where u.id = auth.uid();
  if not found or email_confirmed_at is null then raise insufficient_privilege; end if;

  if public.erp_admin_bootstrap_available() then
    if display_name_value is null or length(display_name_value) not between 1 and 120 then
      raise invalid_parameter_value;
    end if;
    select id into department_id_value from public.departments
      where name = 'Executive Management';
    if not found then raise check_violation; end if;
    if not exists (
      select 1 from public.roles
      where id = '00000000-0000-4000-8000-000000000001' and system_role
    ) then raise check_violation; end if;

    insert into public.staff_profiles(id, display_name, department_id)
      values (auth.uid(), display_name_value, department_id_value);
    insert into public.role_assignments(role_id, staff_id, scope)
      values (
        '00000000-0000-4000-8000-000000000001',
        auth.uid(),
        'global'
      );
    insert into erp_private.admin_bootstrap_state default values;
    perform erp_private.audit(
      'staff.bootstrap',
      'staff',
      auth.uid(),
      null,
      jsonb_build_object('department_id', department_id_value)
    );
    return;
  end if;

  select i.* into invitation from erp_private.staff_invitations i
    where i.email = lower(user_email)
      and i.sent_at is not null
      and i.claimed_at is null
      and i.expires_at > now()
    for update;
  if not found then raise insufficient_privilege; end if;

  insert into public.staff_profiles(id, display_name, department_id)
    values (auth.uid(), invitation.display_name, invitation.department_id);
  update erp_private.staff_invitations
    set claimed_at = now()
    where email = invitation.email;
  perform erp_private.audit(
    'staff.invitation_accepted',
    'staff',
    auth.uid(),
    null,
    jsonb_build_object('department_id', invitation.department_id)
  );
end;
$$;

revoke all on function public.erp_admin_bootstrap_available(),
  public.erp_bootstrap_administrator(text, text) from public, anon, authenticated;
grant execute on function public.erp_admin_bootstrap_available(),
  public.erp_bootstrap_administrator(text, text) to service_role;

revoke all on function public.erp_claim_invitation() from public, anon, authenticated;
grant execute on function public.erp_claim_invitation() to authenticated;
