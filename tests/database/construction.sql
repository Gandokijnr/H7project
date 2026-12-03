begin;
insert into auth.users(id,email,email_confirmed_at)
 values ('d8000000-0000-4000-8000-000000000001','construction-owner@example.test',now()),
        ('d8000000-0000-4000-8000-000000000002','construction-reviewer@example.test',now()),
        ('d8000000-0000-4000-8000-000000000003','construction-outsider@example.test',now());
insert into auth.sessions(id,user_id,created_at)
 select ('d8100000-0000-4000-8000-'||right(id::text,12))::uuid,id,now() from auth.users where id::text like 'd8000000-%';
insert into public.staff_profiles(id,display_name,department_id)
 select id,email,(select id from public.departments where name='Projects') from auth.users where id::text like 'd8000000-%';
insert into public.role_assignments(role_id,staff_id,scope)
 values ('00000000-0000-4000-8000-000000000001','d8000000-0000-4000-8000-000000000001','global');
insert into public.project_files(id,project_id,name,kind,mime_type,created_by,ready_at)
 select 'd8200000-0000-4000-8000-000000000001',id,'Fixture site photograph','photo','image/png',
 'd8000000-0000-4000-8000-000000000001',now() from public.projects where reference='CAPE';

set local role authenticated;
do $$
declare
 owner_claims constant text:='{"sub":"d8000000-0000-4000-8000-000000000001","session_id":"d8100000-0000-4000-8000-000000000001","role":"authenticated"}';
 reviewer_claims constant text:='{"sub":"d8000000-0000-4000-8000-000000000002","session_id":"d8100000-0000-4000-8000-000000000002","role":"authenticated"}';
 outsider_claims constant text:='{"sub":"d8000000-0000-4000-8000-000000000003","session_id":"d8100000-0000-4000-8000-000000000003","role":"authenticated"}';
 reviewer constant uuid:='d8000000-0000-4000-8000-000000000002';
 owner constant uuid:='d8000000-0000-4000-8000-000000000001';
 photo constant uuid:='d8200000-0000-4000-8000-000000000001';
 project_key uuid; stage_key uuid; first_milestone uuid; second_milestone uuid; role_key uuid; version_key uuid;
 progress_key uuid; weekly_key uuid; repair_key uuid; defect_key uuid; approval uuid;
 day date:=erp_private.finance_today();
 base jsonb; plan_data jsonb; report_data jsonb;
 stored jsonb; revision_file jsonb;
begin
 perform set_config('request.jwt.claims',owner_claims,true);
 select id into project_key from public.projects where reference='CAPE';
 base:=jsonb_build_object('projectId',project_key);
 role_key:=public.erp_execute('role.save','{"name":"Construction verification reviewer","permissions":["construction.view","construction.approve","workflows.approve"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',reviewer,'scope','project','scopeId',project_key));
 version_key:=public.erp_execute('workflow.publish',jsonb_build_object('name','Construction fixture review',
  'steps',jsonb_build_array(jsonb_build_object('name','Site review','approverId',reviewer))));
 perform public.construction_execute('plan.setup',base||jsonb_build_object('versionId',version_key));
 assert (select count(*)=9 from public.construction_stages where project_id=project_key);
 select id into stage_key from public.construction_stages where project_id=project_key and position=1;
 plan_data:=base||jsonb_build_object('stageId',stage_key,'ownerId',owner,'plannedStart',day-1,'plannedFinish',day+1,'weight','3','building','Block A');
 first_milestone:=public.construction_execute('milestone.save',plan_data||'{"name":"Set out Block A"}');
 second_milestone:=public.construction_execute('milestone.save',plan_data||jsonb_build_object('name','Confirm setting out','weight','1','dependencyId',first_milestone));
 begin
  perform public.construction_execute('milestone.save',plan_data||jsonb_build_object('id',first_milestone,'name','Invalid dependency','dependencyId',second_milestone));
  raise exception 'Cyclic construction dependency admitted';
 exception when check_violation then null;
 end;
 report_data:=base||jsonb_build_object('periodStart',day,'periodEnd',day);
 progress_key:=public.construction_execute('submission.create',report_data||jsonb_build_object('kind','progress',
  'title','Measured progress','milestoneId',first_milestone,'details',jsonb_build_object('percent','50','actualStart',day)));
 perform public.construction_execute('submission.submit',base||jsonb_build_object('id',progress_key));
 assert (public.construction_summary(project_key)->>'progress')::numeric=0;
 select workflow_id into approval from public.construction_submissions where id=progress_key;
 perform set_config('request.jwt.claims',outsider_claims,true);
 assert not public.construction_access(project_key);
 assert not exists(select 1 from public.construction_submissions where id=progress_key);
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.construction_execute('submission.finalize',base||jsonb_build_object('id',progress_key));
 assert (public.construction_summary(project_key)->>'progress')::numeric=37.50;
 assert (public.construction_summary(project_key)->'building_progress'->>'Block A')::numeric=37.50;
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.construction_execute('submission.create',report_data||jsonb_build_object('kind','daily','stageId',stage_key,
  'fileId',photo,'title','Daily report','details','{"completed":"Setting out completed"}'::jsonb));
 weekly_key:=public.construction_execute('submission.create',report_data||jsonb_build_object('kind','weekly',
  'title','Weekly report','details','{"summary":"Progress and risks recorded"}'::jsonb));
 perform public.construction_execute('submission.submit',base||jsonb_build_object('id',weekly_key));
 select workflow_id into approval from public.construction_submissions where id=weekly_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.construction_execute('submission.finalize',base||jsonb_build_object('id',weekly_key,'comment','Reviewed weekly risk register'));
 assert (select status='approved' and review_notes='Reviewed weekly risk register' from public.construction_submissions where id=weekly_key);
 perform set_config('request.jwt.claims',owner_claims,true);
 defect_key:=public.construction_execute('defect.create',base||jsonb_build_object('category','Finishes','description','Fixture surface defect',
   'severity','major','ownerId',owner,'dueOn',day+7,'fileId',photo));
 repair_key:=public.construction_execute('submission.create',report_data||jsonb_build_object('kind','repair','defectId',defect_key,
   'title','Repair evidence','fileId',photo,'details','{"evidence":"Repair inspected"}'::jsonb));
 perform public.construction_execute('submission.submit',base||jsonb_build_object('id',repair_key));
 assert (select status='repair_review' from public.construction_defects where id=defect_key);
 select workflow_id into approval from public.construction_submissions where id=repair_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.construction_execute('submission.finalize',base||jsonb_build_object('id',repair_key));
 assert (select status='closed' from public.construction_defects where id=defect_key);
 assert (public.construction_summary(project_key)->>'open_defects')::int=0;

 perform set_config('request.jwt.claims',owner_claims,true);
 stored:=public.construction_file('file.prepare',base||jsonb_build_object(
   'name','Structural plan.pdf','classification','structure','mimeType','application/pdf','size',16384));
 begin
   perform public.construction_file('file.finalize',base||jsonb_build_object('id',stored->>'id'));
   raise exception 'Construction file finalized before upload';
 exception when check_violation then null;
 end;
 insert into storage.objects(bucket_id,name,metadata) values('erp-construction',stored->>'path',
   '{"mimetype":"application/pdf","size":16384}');
 perform public.construction_file('file.finalize',base||jsonb_build_object('id',stored->>'id'));
 revision_file:=public.construction_file('file.prepare',base||jsonb_build_object(
   'name','Structural plan v2.pdf','classification','revised_drawing','mimeType','application/pdf','size',20000,'previousId',stored->>'id'));
 insert into storage.objects(bucket_id,name,metadata) values('erp-construction',revision_file->>'path',
   '{"mimetype":"application/pdf","size":20000}');
 perform public.construction_file('file.finalize',base||jsonb_build_object('id',revision_file->>'id'));
 assert (select file_version=2 and previous_id=(stored->>'id')::uuid from public.project_files where id=(revision_file->>'id')::uuid);
 assert (select count(*)=2 from storage.objects where bucket_id='erp-construction');
 perform set_config('request.jwt.claims',outsider_claims,true);
 assert not exists(select 1 from storage.objects where bucket_id='erp-construction');
end;
$$;
rollback;
