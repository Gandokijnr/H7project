create function public.erp_database_ready()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select true;
$$;

revoke all on function public.erp_database_ready() from public;
grant execute on function public.erp_database_ready() to anon, authenticated;

insert into storage.buckets (id, name, public)
values ('erp-private', 'erp-private', false);
