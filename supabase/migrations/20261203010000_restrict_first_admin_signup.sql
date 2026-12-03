create table erp_private.first_admin_email (
  singleton boolean primary key default true check (singleton),
  email text not null check (
    email = lower(btrim(email)) and length(email) <= 254
    and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  )
);
alter table erp_private.first_admin_email enable row level security;
revoke all on erp_private.first_admin_email from public, anon, authenticated;

alter function public.erp_claim_invitation() set schema erp_private;
revoke all on function erp_private.erp_claim_invitation() from public, anon, authenticated;

create function public.erp_claim_invitation()
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(70101);
  if public.erp_admin_bootstrap_available()
    and not exists (
      select 1
      from auth.users u
      join erp_private.first_admin_email a on a.email = lower(u.email)
      where u.id = auth.uid() and u.email_confirmed_at is not null
    )
  then
    raise insufficient_privilege;
  end if;
  perform erp_private.erp_claim_invitation();
end;
$$;
revoke all on function public.erp_claim_invitation() from public, anon, authenticated;
grant execute on function public.erp_claim_invitation() to authenticated;
