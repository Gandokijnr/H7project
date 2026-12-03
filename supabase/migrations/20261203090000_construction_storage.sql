alter table public.project_files
 add column storage_scope text not null default 'inventory' check(storage_scope in ('inventory','construction')),
 add column classification text check(classification in ('architecture','structure','engineering','site_photo','construction_report','revised_drawing')),
 add column byte_size bigint check(byte_size between 1 and 52428800),
 add column previous_id uuid references public.project_files(id),
 add column file_version integer not null default 1 check(file_version>0);
create unique index construction_file_revision_once on public.project_files(previous_id)
 where storage_scope='construction' and previous_id is not null and ready_at is not null;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('erp-construction','erp-construction',false,52428800,array['application/pdf','image/jpeg','image/png','image/webp']);

alter policy project_files_read on public.project_files using (
 ready_at is not null and case when storage_scope='construction' then public.construction_access(project_id)
   when unit_id is null then erp_private.projects_read(project_id) else erp_private.inventory_read(project_id) end
);
create or replace function erp_private.inventory_file_allowed(object_name text, upload boolean)
returns boolean language sql stable security definer set search_path = '' as $$
 select exists(
   select 1 from public.project_files f join public.projects p on p.id=f.project_id
   where f.storage_scope='inventory' and object_name=('inventory/'||f.project_id||'/'||f.id)
     and case when upload then f.ready_at is null and f.created_by=auth.uid() and p.status<>'archived'
       and erp_private.project_permission(case when f.unit_id is null then 'projects.manage' else 'inventory.manage' end,f.project_id)
     else f.ready_at is not null and case when f.unit_id is null then erp_private.projects_read(f.project_id)
       else erp_private.inventory_read(f.project_id) end end
 );
$$;

create function erp_private.construction_file_allowed(object_name text,uploading boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(
   select 1 from public.project_files f join public.projects p on p.id=f.project_id
   where f.storage_scope='construction' and object_name=(f.project_id||'/'||f.id)
   and case when uploading then p.status<>'archived' and f.ready_at is null and f.created_by=auth.uid()
     and erp_private.project_permission('construction.record',f.project_id)
   else f.ready_at is not null and public.construction_access(f.project_id) end
 );
$$;
revoke all on function erp_private.construction_file_allowed(text,boolean) from public,anon,authenticated;
grant execute on function erp_private.construction_file_allowed(text,boolean) to authenticated;
create policy construction_storage_insert on storage.objects for insert to authenticated
 with check(bucket_id='erp-construction' and erp_private.construction_file_allowed(name,true));
create policy construction_storage_read on storage.objects for select to authenticated
 using(bucket_id='erp-construction' and erp_private.construction_file_allowed(name,false));

create function public.construction_file(action_name text,payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 project_key uuid:=(payload->>'projectId')::uuid;
 unit_key uuid:=(payload->>'unitId')::uuid;
 previous_key uuid:=(payload->>'previousId')::uuid;
 target uuid:=(payload->>'id')::uuid;
 expected_size bigint:=(payload->>'size')::bigint;
 mime text:=payload->>'mimeType';
 category text:=payload->>'classification';
 f public.project_files;
 prior public.project_files;
 path text;
begin
 if not erp_private.project_permission('construction.record',project_key) then raise insufficient_privilege; end if;
 perform 1 from public.projects where id=project_key and status<>'archived' for update;
 if not found then raise check_violation; end if;
 if action_name='file.prepare' then
   if expected_size is null or expected_size not between 1 and 52428800 or category is null
      or mime not in ('application/pdf','image/jpeg','image/png','image/webp')
      or (category='site_photo' and mime='application/pdf') then raise check_violation; end if;
   if unit_key is not null and not exists(select 1 from public.property_units where id=unit_key and project_id=project_key) then raise check_violation; end if;
   if previous_key is not null then
     select * into strict prior from public.project_files where id=previous_key and storage_scope='construction'
       and project_id=project_key and ready_at is not null and unit_id is not distinct from unit_key;
     if exists(select 1 from public.project_files where previous_id=previous_key and ready_at is not null) then raise check_violation; end if;
   end if;
   insert into public.project_files(project_id,unit_id,name,kind,mime_type,created_by,storage_scope,classification,byte_size,previous_id,file_version)
     values(project_key,unit_key,btrim(payload->>'name'),case when mime='application/pdf' then 'document' else 'photo' end,
      mime,auth.uid(),'construction',category,expected_size,previous_key,coalesce(prior.file_version+1,1)) returning * into f;
 elsif action_name='file.finalize' then
   select * into strict f from public.project_files where id=target and project_id=project_key and
     storage_scope='construction' and created_by=auth.uid() for update;
   if f.ready_at is null then
     path:=f.project_id||'/'||f.id;
     if not exists(select 1 from storage.objects o where o.bucket_id='erp-construction' and o.name=path
       and o.metadata->>'mimetype'=f.mime_type and (o.metadata->>'size')::bigint=f.byte_size) then raise check_violation; end if;
     update public.project_files set ready_at=clock_timestamp() where id=f.id;
     perform erp_private.audit('construction.file_finalized','construction_file',f.id,null,
       jsonb_build_object('project_id',project_key,'classification',f.classification,'previous_id',f.previous_id));
   end if;
 else raise invalid_parameter_value;
 end if;
 return jsonb_build_object('id',f.id,'path',f.project_id||'/'||f.id);
end;
$$;
revoke all on function public.construction_file(text,jsonb) from public,anon,authenticated;
grant execute on function public.construction_file(text,jsonb) to authenticated;
