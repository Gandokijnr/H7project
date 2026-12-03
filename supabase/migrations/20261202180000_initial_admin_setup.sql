create function public.erp_admin_bootstrap_available()
returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (
    select 1
    from public.role_assignments a
    join public.roles r on r.id = a.role_id
    where r.system_role
  );
$$;

create function public.erp_bootstrap_administrator(email_address text, staff_name text)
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

  insert into public.staff_profiles(id, display_name, department_id)
    values (staff_id_value, normalized_name, department_id_value);
  insert into public.role_assignments(role_id, staff_id, scope)
    values (
      '00000000-0000-4000-8000-000000000001',
      staff_id_value,
      'global'
    );
  perform erp_private.audit(
    'staff.bootstrap',
    'staff',
    staff_id_value,
    null,
    jsonb_build_object('department_id', department_id_value)
  );
end;
$$;

revoke all on function public.erp_admin_bootstrap_available(),
  public.erp_bootstrap_administrator(text, text) from public, anon, authenticated;
grant execute on function public.erp_admin_bootstrap_available(),
  public.erp_bootstrap_administrator(text, text) to service_role;
