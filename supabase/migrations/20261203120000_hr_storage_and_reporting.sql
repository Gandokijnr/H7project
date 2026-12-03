create function erp_private.hr_storage_allowed(object_name text,uploading boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.hr_employee_files f where object_name='hr/'||f.id
  and erp_private.hr_file_visible(f)
  and case when uploading then f.ready_at is null and f.created_by=auth.uid() else f.ready_at is not null end);
$$;
revoke all on function erp_private.hr_storage_allowed(text,boolean) from public,anon,authenticated;
grant execute on function erp_private.hr_storage_allowed(text,boolean) to authenticated;
create policy hr_storage_insert on storage.objects for insert to authenticated
 with check(bucket_id='erp-private' and erp_private.hr_storage_allowed(name,true));
create policy hr_storage_read on storage.objects for select to authenticated
 using(bucket_id='erp-private' and erp_private.hr_storage_allowed(name,false));

create function public.hr_file(action_name text,payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare employee_key uuid:=(payload->>'employeeId')::uuid; case_key uuid:=(payload->>'caseId')::uuid;
 file_key uuid:=(payload->>'id')::uuid; f public.hr_employee_files;
begin
 if action_name='file.prepare' then
   if case_key is null then
     if not erp_private.hr_has('hr.confidential',employee_key) then raise insufficient_privilege; end if;
   elsif not exists(select 1 from public.hr_discipline c where c.id=case_key and c.employee_id=employee_key
       and c.status='open' and erp_private.hr_case_visible(c)) then raise insufficient_privilege;
   end if;
   insert into public.hr_employee_files(employee_id,case_id,name,mime_type,created_by)
     values(employee_key,case_key,btrim(payload->>'name'),payload->>'mimeType',auth.uid()) returning * into f;
 elsif action_name='file.finalize' then
   select * into strict f from public.hr_employee_files where id=file_key and created_by=auth.uid() for update;
   if not erp_private.hr_file_visible(f) then raise insufficient_privilege; end if;
   if f.ready_at is null then
     if f.case_id is not null then
       perform 1 from public.hr_discipline where id=f.case_id and status='open' for update;
       if not found then raise check_violation; end if;
     end if;
     if not exists(select 1 from storage.objects where bucket_id='erp-private' and name='hr/'||f.id and metadata->>'mimetype'=f.mime_type)
       then raise check_violation; end if;
     update public.hr_employee_files set ready_at=clock_timestamp() where id=f.id;
     perform erp_private.audit('hr.file_finalized','hr_record',f.id);
   end if;
 else raise invalid_parameter_value;
 end if;
 return jsonb_build_object('id',f.id,'path','hr/'||f.id);
end;
$$;
revoke all on function public.hr_file(text,jsonb) from public,anon,authenticated;
grant execute on function public.hr_file(text,jsonb) to authenticated;

create view public.hr_leave_balances with (security_invoker=true) as
 select e.employee_id,e.leave_type_id,e.entitlement_year,e.days as entitled,
   coalesce(sum(l.days) filter(where l.status='approved'),0)::integer as used,
   coalesce(sum(l.days) filter(where l.status='pending'),0)::integer as reserved,
   (e.days-coalesce(sum(l.days) filter(where l.status in ('approved','pending')),0))::integer as available
 from public.hr_entitlements e left join public.hr_leave l on l.employee_id=e.employee_id and l.leave_type_id=e.leave_type_id
  and extract(year from l.starts_on)=e.entitlement_year
 group by e.employee_id,e.leave_type_id,e.entitlement_year,e.days;
revoke all on public.hr_leave_balances from public,anon,authenticated;
grant select on public.hr_leave_balances to authenticated;

create function public.hr_dashboard()
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
 'employees',(select count(*) from public.hr_employees),
 'active',(select count(*) from public.hr_employees where status='active'),
 'departments',(select coalesce(jsonb_object_agg(department_id,total),'{}') from
   (select department_id,count(*) total from public.hr_employees where status<>'exited' group by department_id) d),
 'onboarding',(select count(*) from public.hr_processes where kind='onboarding' and status='open'),
 'on_leave',(select count(distinct employee_id) from public.hr_leave where status='approved'
   and erp_private.finance_today() between starts_on and ends_on
   and (day_basis='calendar' or extract(isodow from erp_private.finance_today())<6)),
 'pending_leave',(select count(*) from public.hr_leave where status='pending')
 );
$$;
revoke all on function public.hr_dashboard() from public,anon,authenticated;
grant execute on function public.hr_dashboard() to authenticated;
