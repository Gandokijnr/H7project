begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('f4000000-0000-4000-8000-000000000001','inventory-admin@example.test',now()),
 ('f4000000-0000-4000-8000-000000000002','inventory-reader@example.test',now());
insert into auth.sessions(id,user_id,created_at)
select ('f5000000-0000-4000-8000-' || right(id::text,12))::uuid,id,clock_timestamp()
from auth.users where email in ('inventory-admin@example.test','inventory-reader@example.test');
insert into public.staff_profiles(id,display_name)
select id,case when email='inventory-admin@example.test' then 'Inventory test administrator' else 'Inventory test reader' end
from auth.users where email in ('inventory-admin@example.test','inventory-reader@example.test');
insert into public.role_assignments(role_id,staff_id,scope)
values ('00000000-0000-4000-8000-000000000001','f4000000-0000-4000-8000-000000000001','global');

set local role authenticated;
do $$
declare
  admin constant uuid := 'f4000000-0000-4000-8000-000000000001';
  reader constant uuid := 'f4000000-0000-4000-8000-000000000002';
  admin_claims constant text := '{"sub":"f4000000-0000-4000-8000-000000000001","session_id":"f5000000-0000-4000-8000-000000000001","role":"authenticated"}';
  reader_claims constant text := '{"sub":"f4000000-0000-4000-8000-000000000002","session_id":"f5000000-0000-4000-8000-000000000002","role":"authenticated"}';
  project_payload jsonb := '{"name":"Verification inventory project","reference":"TEST-INVENTORY","status":"active","confirmed":true}';
  project_key uuid;
  child_key uuid;
  inactive_key uuid;
  type_key uuid;
  unit_payload jsonb;
  unit_key uuid;
  second_unit uuid;
  role_key uuid;
  file_payload jsonb;
  file_key uuid;
  file_path text;
begin
  perform set_config('request.jwt.claims',admin_claims,true);
  assert (select count(*) from public.projects where not confirmed)=12;
  select id into inactive_key from public.projects where reference='VOSTRA' and status='inactive';
  assert inactive_key is not null;
  assert (select count(*) from public.projects where parent_id=(select id from public.projects where reference='BRIDGE'))=2;
  type_key := (public.inventory_execute('type.save','{"name":"Verification type","active":true}')->>'id')::uuid;
  project_payload := project_payload || jsonb_build_object('managerId',admin);
  project_key := (public.inventory_execute('project.save',project_payload)->>'id')::uuid;
  assert public.inventory_authorize('project.save',jsonb_build_object('id',project_key));
  assert (public.inventory_execute('project.save',project_payload ||
    jsonb_build_object('id',project_key,'name','Updated verification project'))->>'id')::uuid=project_key;
  assert (select name from public.projects where id=project_key)='Updated verification project';
  assert exists(select 1 from public.inventory_activity(project_key,null)
    where action='project.edit' and updated_values->>'name'='Updated verification project');
  child_key := (public.inventory_execute('project.save',project_payload || jsonb_build_object(
    'reference','TEST-CHILD','name','Child inventory project','parentId',project_key))->>'id')::uuid;
  begin
    perform public.inventory_execute('project.save',project_payload || jsonb_build_object('id',project_key,'parentId',child_key));
    raise exception 'Project cycle was accepted';
  exception when check_violation then null;
  end;
  unit_payload := jsonb_build_object('projectId',project_key,'propertyTypeId',type_key,'reference','TEST-UNIT',
    'unitNumber','12A','askingPrice','99999999999999.99','areaSqm','40.33');
  begin
    perform public.inventory_execute('unit.save',unit_payload || jsonb_build_object('projectId',inactive_key));
    raise exception 'Unit was created in an inactive project';
  exception when check_violation then null;
  end;
  begin
    perform public.inventory_execute('unit.save',unit_payload || '{"askingPrice":"100.001"}'::jsonb);
    raise exception 'Excess monetary precision was silently rounded';
  exception when check_violation then null;
  end;
  unit_key := (public.inventory_execute('unit.save',unit_payload)->>'id')::uuid;
  assert (select asking_price from public.property_units where id=unit_key)=99999999999999.99;
  perform public.inventory_execute('unit.save',unit_payload || jsonb_build_object('id',unit_key,'askingPrice','150.25'));
  assert exists(select 1 from public.inventory_activity(project_key,unit_key)
    where previous_values->>'asking_price'='99999999999999.99' and updated_values->>'asking_price'='150.25');
  assert (select available from public.project_availability where project_id=project_key)=1;

  perform public.inventory_execute('project.save',project_payload || jsonb_build_object('id',project_key,'status','inactive'));
  begin
    perform public.inventory_execute('unit.reserve',jsonb_build_object('id',unit_key));
    raise exception 'Inactive project accepted a reservation';
  exception when check_violation then null;
  end;
  perform public.inventory_execute('project.save',project_payload || jsonb_build_object('id',project_key));
  perform public.inventory_execute('unit.reserve',jsonb_build_object('id',unit_key));
  begin
    perform public.inventory_execute('unit.reserve',jsonb_build_object('id',unit_key));
    raise exception 'Duplicate reservation succeeded';
  exception when check_violation or unique_violation then null;
  end;
  begin
    perform public.inventory_execute('project.archive',jsonb_build_object('id',project_key));
    raise exception 'Project with an open reservation was archived';
  exception when check_violation then null;
  end;
  assert (select reserved from public.project_availability where project_id=project_key)=1;
  perform public.inventory_execute('unit.cancel',jsonb_build_object('id',unit_key));
  perform public.inventory_execute('unit.reserve',jsonb_build_object('id',unit_key,'expiresAt',clock_timestamp()+interval '1 second'));
  perform pg_sleep(1.05);
  begin
    perform public.inventory_execute('unit.status',jsonb_build_object('id',unit_key,'status','sold'));
    raise exception 'Expired reservation converted to sale';
  exception when check_violation then null;
  end;
  assert (public.inventory_execute('reservation.expire',jsonb_build_object('projectId',project_key))->>'expired')::int=1;
  assert (public.inventory_execute('reservation.expire',jsonb_build_object('projectId',project_key))->>'expired')::int=0;
  perform public.inventory_execute('unit.reserve',jsonb_build_object('id',unit_key));
  perform public.inventory_execute('unit.status',jsonb_build_object('id',unit_key,'status','sold'));
  perform public.inventory_execute('unit.status',jsonb_build_object('id',unit_key,'status','allocated'));
  begin
    perform public.inventory_execute('unit.status',jsonb_build_object('id',unit_key,'status','allocated'));
    raise exception 'Duplicate allocation succeeded';
  exception when check_violation or unique_violation then null;
  end;
  perform public.inventory_execute('unit.status',jsonb_build_object('id',unit_key,'status','handed_over'));
  assert (select sold from public.project_availability where project_id=project_key)=1;

  second_unit := (public.inventory_execute('unit.save',unit_payload || '{"reference":"TEST-UNIT-2"}'::jsonb)->>'id')::uuid;
  perform public.inventory_execute('unit.reserve',jsonb_build_object('id',second_unit));
  perform public.inventory_execute('unit.status',jsonb_build_object('id',second_unit,'status','sold'));
  perform public.inventory_execute('unit.status',jsonb_build_object('id',second_unit,'status','allocated'));
  perform public.inventory_execute('unit.reserve',jsonb_build_object('id',
    (public.inventory_execute('unit.save',unit_payload || '{"reference":"TEST-UNIT-3"}'::jsonb)->>'id')::uuid));

  assert exists(select 1 from public.erp_references() where record_type='property_unit' and record_id=unit_key and project_id=project_key);
  role_key := public.erp_execute('role.save','{"name":"Project inventory observer","permissions":["inventory.view"]}');
  perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',reader,'scope','project','scopeId',project_key));
  file_payload := public.inventory_execute('document.prepare',
    jsonb_build_object('projectId',project_key,'unitId',unit_key,'name','Test plan.pdf','mimeType','application/pdf','kind','document'));
  file_path := file_payload->>'path';
  file_key := (file_payload->>'id')::uuid;
  assert not exists(select 1 from public.project_files where id=file_key);
  begin
    perform public.inventory_execute('document.finalize',jsonb_build_object('id',file_key));
    raise exception 'Missing file was published';
  exception when check_violation then null;
  end;
  insert into storage.objects(bucket_id,name,metadata) values ('erp-private',file_path,'{"mimetype":"application/pdf"}');
  perform public.inventory_execute('document.finalize',jsonb_build_object('id',file_key));
  assert exists(select 1 from public.project_files where id=file_key);

  perform set_config('request.jwt.claims',reader_claims,true);
  assert exists(select 1 from public.projects where id=project_key);
  assert not exists(select 1 from public.projects where id=child_key);
  assert exists(select 1 from public.property_units where id=unit_key);
  assert exists(select 1 from storage.objects where name=file_path);
  begin
    perform public.inventory_execute('unit.reserve',jsonb_build_object('id',unit_key));
    raise exception 'Read-only staff modified inventory';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.property_units set status='available' where id=unit_key;
    raise exception 'Direct inventory write bypassed authorization';
  exception when insufficient_privilege then null;
  end;
end;
$$;

reset role;
do $$
begin
  begin
    insert into public.unit_reservations(unit_id,created_by)
    select unit_id,created_by from public.unit_reservations where status='active'
      and unit_id=(select id from public.property_units where reference='TEST-UNIT-3');
    raise exception 'Database did not reject duplicate active reservation';
  exception when unique_violation then null;
  end;
  begin
    insert into public.unit_allocations(unit_id,created_by)
    select unit_id,created_by from public.unit_allocations where handed_over_at is null
      and unit_id=(select id from public.property_units where reference='TEST-UNIT-2');
    raise exception 'Database did not reject duplicate active allocation';
  exception when unique_violation then null;
  end;
end;
$$;
rollback;
