begin;
insert into auth.users(id,email,email_confirmed_at)
values ('d9000000-0000-4000-8000-000000000001','hr-owner@example.test',now()),
 ('d9000000-0000-4000-8000-000000000002','hr-reviewer@example.test',now()),
 ('d9000000-0000-4000-8000-000000000003','hr-employee@example.test',now()),
 ('d9000000-0000-4000-8000-000000000004','hr-outsider@example.test',now());
insert into auth.sessions(id,user_id,created_at)
select ('d9100000-0000-4000-8000-'||right(id::text,12))::uuid,id,clock_timestamp()
from auth.users where id::text like 'd9000000-%';
insert into public.staff_profiles(id,display_name,department_id)
select id,email,(select id from public.departments where name='Human Resources') from auth.users where id::text like 'd9000000-%';
insert into public.role_assignments(role_id,staff_id,scope)
select '00000000-0000-4000-8000-000000000001',id,'global' from auth.users
where id in ('d9000000-0000-4000-8000-000000000001','d9000000-0000-4000-8000-000000000002');

set local role authenticated;
do $$
declare
 owner constant uuid:='d9000000-0000-4000-8000-000000000001';
 reviewer constant uuid:='d9000000-0000-4000-8000-000000000002';
 staff constant uuid:='d9000000-0000-4000-8000-000000000003';
 outsider constant uuid:='d9000000-0000-4000-8000-000000000004';
 owner_claims constant text:='{"sub":"d9000000-0000-4000-8000-000000000001","session_id":"d9100000-0000-4000-8000-000000000001","role":"authenticated"}';
 reviewer_claims constant text:='{"sub":"d9000000-0000-4000-8000-000000000002","session_id":"d9100000-0000-4000-8000-000000000002","role":"authenticated"}';
 staff_claims constant text:='{"sub":"d9000000-0000-4000-8000-000000000003","session_id":"d9100000-0000-4000-8000-000000000003","role":"authenticated"}';
 outsider_claims constant text:='{"sub":"d9000000-0000-4000-8000-000000000004","session_id":"d9100000-0000-4000-8000-000000000004","role":"authenticated"}';
 department uuid; employee uuid; no_login uuid; role_key uuid; version_key uuid; approval uuid; leave_type uuid; leave_key uuid;
 category uuid; policy uuid; policy_version uuid; checklist uuid; process_key uuid; case_key uuid; item_key uuid; file_key uuid;
 upload jsonb; employee_data jsonb;
 template_key uuid; evaluation uuid; development_data jsonb; attendance_method uuid;
begin
 perform set_config('request.jwt.claims',owner_claims,true);
 select id into department from public.departments where name='Human Resources';
 role_key:=public.erp_execute('role.save','{"name":"Employee workflow request","permissions":["workflows.create","workflows.submit"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',staff,'scope','department','scopeId',department));
 role_key:=public.erp_execute('role.save','{"name":"HR visibility fixture","permissions":["hr.view","hr.discipline"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',outsider,'scope','department','scopeId',department));
 employee_data:=jsonb_build_object('departmentId',department,'designation','Verification employee','employmentType','Full time','startedOn','2020-01-01');
 employee:=public.hr_execute('employee.save',employee_data||jsonb_build_object('reference','EMP-HR-01','fullName','HR test employee','staffId',staff));
 no_login:=public.hr_execute('employee.save',employee_data||'{"reference":"EMP-HR-02","fullName":"No login employee"}');
 assert (select staff_id is null from public.hr_employees where id=no_login);
 perform public.hr_execute('employee.private',jsonb_build_object('employeeId',employee,'email','private@example.test'));
 version_key:=public.erp_execute('workflow.publish',jsonb_build_object('name','HR verification review',
   'steps',jsonb_build_array(jsonb_build_object('name','Independent review','approverId',reviewer))));
 perform public.hr_execute('settings.save',jsonb_build_object('leaveWorkflow',version_key,'disciplineWorkflow',version_key,'exitWorkflow',version_key,'policyWorkflow',version_key));
 leave_type:=public.hr_execute('leave.type','{"name":"Configured leave fixture","dayBasis":"weekdays","preventOverlap":true}');
 perform public.hr_execute('leave.entitlement',jsonb_build_object('employeeId',employee,'leaveTypeId',leave_type,'year',2026,'days',6));
 perform set_config('request.jwt.claims',staff_claims,true);
 leave_key:=public.hr_execute('leave.apply',jsonb_build_object('employeeId',employee,'leaveTypeId',leave_type,'startsOn','2026-12-04','endsOn','2026-12-07'));
 assert (select days=2 and status='pending' from public.hr_leave where id=leave_key);
 assert (select used=0 and reserved=2 and available=4 from public.hr_leave_balances where employee_id=employee);
 begin
   perform public.hr_execute('leave.apply',jsonb_build_object('employeeId',employee,'leaveTypeId',leave_type,'startsOn','2026-12-07','endsOn','2026-12-08'));
   raise exception 'Leave overlap admitted';
 exception when check_violation then null;
 end;
 begin
   perform public.hr_execute('leave.apply',jsonb_build_object('employeeId',employee,'leaveTypeId',leave_type,'startsOn','2026-12-14','endsOn','2026-12-18'));
   raise exception 'Leave exceeded annual entitlement';
 exception when check_violation then null;
 end;
 assert not exists(select 1 from public.hr_employee_private where employee_id=employee);
 select workflow_id into approval from public.hr_leave where id=leave_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_execute('leave.finalize',jsonb_build_object('id',leave_key));
 assert (select used=2 and reserved=0 and available=4 from public.hr_leave_balances where employee_id=employee);
 perform set_config('request.jwt.claims',owner_claims,true);
 category:=public.hr_execute('policy.category','{"name":"HR verification policy category"}');
 policy:=public.hr_execute('policy.create',jsonb_build_object('name','HR verification policy','categoryId',category));
 policy_version:=public.hr_execute('policy.publish',jsonb_build_object('id',policy,'body','Verification policy text','effectiveOn',erp_private.finance_today()));
 select workflow_id into approval from public.hr_policy_versions where id=policy_version;
 perform set_config('request.jwt.claims',staff_claims,true);
 assert not exists(select 1 from public.hr_policy_versions where id=policy_version);
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_execute('policy.finalize',jsonb_build_object('id',policy_version));
 perform set_config('request.jwt.claims',staff_claims,true);
 perform public.hr_execute('policy.acknowledge',jsonb_build_object('employeeId',employee,'versionId',policy_version));
 assert exists(select 1 from public.hr_acknowledgments where employee_id=employee and version_id=policy_version);
 perform set_config('request.jwt.claims',owner_claims,true);
 upload:=public.hr_file('file.prepare',jsonb_build_object('employeeId',employee,'name','Supporting evidence','mimeType','application/pdf'));
 file_key:=(upload->>'id')::uuid;
 insert into storage.objects(bucket_id,name,metadata) values('erp-private',upload->>'path','{"mimetype":"application/pdf"}');
 perform public.hr_file('file.finalize',jsonb_build_object('id',file_key));
 checklist:=public.hr_execute('checklist.publish',jsonb_build_object('name','Onboarding fixture','kind','onboarding','items',
   jsonb_build_array(jsonb_build_object('label','Collect evidence','kind','document','assigneeId',owner),
   jsonb_build_object('label','Acknowledge policy','kind','policy','versionId',policy_version))));
 process_key:=public.hr_execute('onboarding.start',jsonb_build_object('employeeId',employee,'checklistId',checklist));
 begin
   perform public.hr_execute('onboarding.complete',jsonb_build_object('id',process_key));
   raise exception 'Incomplete onboarding accepted';
 exception when check_violation then null;
 end;
 select id into item_key from public.hr_process_items where process_id=process_key and kind='document';
 perform public.hr_execute('checklist.complete',jsonb_build_object('id',item_key,'fileId',file_key));
 select id into item_key from public.hr_process_items where process_id=process_key and kind='policy';
 perform public.hr_execute('checklist.complete',jsonb_build_object('id',item_key));
 perform public.hr_execute('onboarding.complete',jsonb_build_object('id',process_key));
 assert not exists(select 1 from public.hr_process_items where process_id=process_key and completed_at is null);
 case_key:=public.hr_execute('discipline.create',jsonb_build_object('employeeId',employee,'title','Verification incident',
  'narrative','Protected incident details','incidentOn',erp_private.finance_today(),'investigatorId',owner,'reviewerId',reviewer));
 perform set_config('request.jwt.claims',outsider_claims,true);
 assert exists(select 1 from public.hr_employees where id=employee);
 assert not exists(select 1 from public.hr_discipline where id=case_key);
 assert not exists(select 1 from public.hr_employee_files where id=file_key);
 assert not exists(select 1 from storage.objects where bucket_id='erp-private' and name=upload->>'path');
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.hr_execute('discipline.submit',jsonb_build_object('id',case_key,'outcome','Verification outcome'));
 select workflow_id into approval from public.hr_discipline where id=case_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_execute('discipline.finalize',jsonb_build_object('id',case_key));
 assert (select status='approved' from public.hr_discipline where id=case_key);
 perform set_config('request.jwt.claims',owner_claims,true);

 development_data:=jsonb_build_object('departmentId',department,'reviewerId',owner,
   'startsOn',erp_private.finance_today()-7,'endsOn',erp_private.finance_today(),'reviewOn',erp_private.finance_today());
 template_key:=public.hr_develop('development.template',jsonb_build_object('name','Probation fixture','kind','probation',
   'instructions','Confirm review outcome','versionId',version_key));
 evaluation:=public.hr_develop('development.assign',development_data||jsonb_build_object('templateId',template_key,'employeeId',no_login));
 assert (public.hr_dashboard()->>'probation_reviews')::int=1;
 perform public.hr_develop('development.submit',jsonb_build_object('id',evaluation,'assessment','Review complete','outcome','confirmed'));
 select workflow_id into approval from public.hr_development where id=evaluation;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_develop('development.finalize',jsonb_build_object('id',evaluation));
 assert (select status='approved' and outcome='confirmed' from public.hr_development where id=evaluation);
 perform set_config('request.jwt.claims',owner_claims,true);
 template_key:=public.hr_develop('development.template',jsonb_build_object('name','Performance fixture','kind','performance',
   'instructions','Assess objectives','versionId',version_key));
 evaluation:=public.hr_develop('development.assign',development_data||jsonb_build_object('templateId',template_key,'employeeId',employee));
 perform set_config('request.jwt.claims',staff_claims,true);
 perform public.hr_develop('development.feedback',jsonb_build_object('id',evaluation,'feedback','Employee feedback fixture'));
 perform set_config('request.jwt.claims',owner_claims,true);
 perform public.hr_develop('development.submit',jsonb_build_object('id',evaluation,'assessment','Assessed objectives','outcome','Completed review'));
 select workflow_id into approval from public.hr_development where id=evaluation;
 perform set_config('request.jwt.claims',staff_claims,true);
 assert not exists(select 1 from public.hr_development where id=evaluation);
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_develop('development.finalize',jsonb_build_object('id',evaluation));
 perform set_config('request.jwt.claims',staff_claims,true);
 assert (select status='approved' and feedback='Employee feedback fixture' from public.hr_development where id=evaluation);
 perform set_config('request.jwt.claims',owner_claims,true);
 template_key:=public.hr_develop('development.template',jsonb_build_object('name','KPI fixture','kind','kpi',
   'instructions','Measure completed reviews','versionId',version_key));
 evaluation:=public.hr_develop('development.assign',development_data||jsonb_build_object('templateId',template_key,'targetValue','12.5','measureUnit','items'));
 perform public.hr_develop('development.submit',jsonb_build_object('id',evaluation,'assessment','Measure recorded','outcome','Target reached','actualValue','12.75'));
 select workflow_id into approval from public.hr_development where id=evaluation;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_develop('development.finalize',jsonb_build_object('id',evaluation));
 assert (select employee_id is null and target_value=12.5 and actual_value=12.75 and status='approved' from public.hr_development where id=evaluation);
 perform set_config('request.jwt.claims',owner_claims,true);
 template_key:=public.hr_develop('development.template',jsonb_build_object('name','Training fixture','kind','training',
   'instructions','Verify training certification','versionId',version_key));
 evaluation:=public.hr_develop('development.assign',development_data||jsonb_build_object('templateId',template_key,'employeeId',no_login));
 perform public.hr_develop('development.submit',jsonb_build_object('id',evaluation,'assessment','Attendance confirmed','outcome','Completed',
   'attendedOn',erp_private.finance_today(),'certificate','Training evidence fixture','expiresOn',erp_private.finance_today()+30));
 select workflow_id into approval from public.hr_development where id=evaluation;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_develop('development.finalize',jsonb_build_object('id',evaluation));
 assert (public.hr_dashboard()->>'training_completed')::int=1;
 perform set_config('request.jwt.claims',owner_claims,true);
 attendance_method:=public.hr_develop('attendance.method','{"name":"Verification register","policyReference":"Approved fixture policy"}');
 perform public.hr_develop('attendance.record',jsonb_build_object('employeeId',employee,'methodId',attendance_method,
   'attendedOn',erp_private.finance_today(),'status','present'));
 perform set_config('request.jwt.claims',outsider_claims,true);
 assert not exists(select 1 from public.hr_attendance where employee_id=employee);
 perform set_config('request.jwt.claims',staff_claims,true);
 assert exists(select 1 from public.hr_attendance where employee_id=employee and status='present');
 perform set_config('request.jwt.claims',owner_claims,true);
 checklist:=public.hr_execute('checklist.publish','{"name":"Exit fixture","kind":"exit","items":[{"label":"Return laptop","kind":"asset"},{"label":"Brief replacement","kind":"knowledge"},{"label":"Department clearance","kind":"clearance"}]}');
 process_key:=public.hr_execute('exit.start',jsonb_build_object('employeeId',employee,'checklistId',checklist,
   'reason','Verification resignation','effectiveOn',erp_private.finance_today()));
 select workflow_id into approval from public.hr_processes where id=process_key;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 perform public.erp_execute('workflow.approve',jsonb_build_object('id',approval,'revision',2));
 perform public.hr_execute('exit.review',jsonb_build_object('id',process_key));
 for item_key in select id from public.hr_process_items where process_id=process_key loop
   perform public.hr_execute('checklist.complete',jsonb_build_object('id',item_key));
 end loop;
 perform public.hr_execute('exit.complete',jsonb_build_object('id',process_key,'interview','Confidential exit interview fixture'));
 assert (select status='exited' and staff_id=staff from public.hr_employees where id=employee);
 assert (select status='completed' from public.hr_processes where id=process_key);
 assert exists(select 1 from public.hr_exit_interviews where process_id=process_key);
 perform set_config('request.jwt.claims',outsider_claims,true);
 assert not exists(select 1 from public.hr_exit_interviews where process_id=process_key);
 perform set_config('request.jwt.claims',staff_claims,true);
 assert public.erp_context() is null;
 assert not exists(select 1 from public.hr_leave where id=leave_key);
end;
$$;
reset role;
do $$begin
 assert exists(select 1 from public.notifications n where n.kind='hr_review_reminder' and deliver_at>now()+interval '1 day');
end;$$;
rollback;
