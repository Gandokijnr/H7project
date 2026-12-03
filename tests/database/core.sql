begin;

insert into auth.users(id,email,email_confirmed_at) values
 ('f1000000-0000-4000-8000-000000000001','phase1-admin@example.test',now()),
 ('f1000000-0000-4000-8000-000000000002','phase1-approver@example.test',now()),
 ('f1000000-0000-4000-8000-000000000003','phase1-other@example.test',now()),
 ('f1000000-0000-4000-8000-000000000004','phase1-outside@example.test',now());
insert into auth.sessions(id,user_id,created_at)
select ('f2000000-0000-4000-8000-' || right(id::text,12))::uuid,id,clock_timestamp()
from auth.users where email like 'phase1-%@example.test';
insert into public.staff_profiles(id,display_name,department_id)
select id,'Verification administrator',(select id from public.departments where name='Executive Management')
from auth.users where email='phase1-admin@example.test';
insert into public.role_assignments(role_id,staff_id,scope)
values ('00000000-0000-4000-8000-000000000001','f1000000-0000-4000-8000-000000000001','global');

set local role authenticated;

do $$
declare
  admin constant uuid := 'f1000000-0000-4000-8000-000000000001';
  approver constant uuid := 'f1000000-0000-4000-8000-000000000002';
  other constant uuid := 'f1000000-0000-4000-8000-000000000003';
  outsider constant uuid := 'f1000000-0000-4000-8000-000000000004';
  admin_claims constant text := '{"sub":"f1000000-0000-4000-8000-000000000001","session_id":"f2000000-0000-4000-8000-000000000001","role":"authenticated"}';
  approver_claims constant text := '{"sub":"f1000000-0000-4000-8000-000000000002","session_id":"f2000000-0000-4000-8000-000000000002","role":"authenticated"}';
  other_claims constant text := '{"sub":"f1000000-0000-4000-8000-000000000003","session_id":"f2000000-0000-4000-8000-000000000003","role":"authenticated"}';
  outsider_claims constant text := '{"sub":"f1000000-0000-4000-8000-000000000004","session_id":"f2000000-0000-4000-8000-000000000004","role":"authenticated"}';
  finance uuid;
  verification_department uuid;
  approval_role uuid;
  project_role uuid;
  project_id_value constant uuid := 'f3000000-0000-4000-8000-000000000001';
  reference_id_value uuid;
  version_id_value uuid;
  workflow_id_value uuid;
  rejected_id uuid;
  parallel_id uuid;
  parallel_definition uuid;
  task_id_value uuid;
  notification_id_value uuid;
begin
  perform set_config('request.jwt.claims',admin_claims,true);
  assert public.erp_context()->'profile'->>'id'=admin::text;
  select id into finance from public.departments where name='Finance';
  verification_department := public.erp_execute('department.save','{"name":"Verification department"}');
  perform public.erp_reserve_invitation('phase1-approver@example.test','Verification approver',finance);
  perform public.erp_reserve_invitation('phase1-other@example.test','Verification alternative approver',finance);
  perform public.erp_reserve_invitation('phase1-outside@example.test','Verification outsider',verification_department);
  perform public.erp_confirm_invitation('phase1-other@example.test');
  perform public.erp_confirm_invitation('phase1-outside@example.test');

  perform set_config('request.jwt.claims',approver_claims,true);
  assert public.erp_context() is null;
  begin
    perform public.erp_claim_invitation();
    raise exception 'An unsent invitation was claimed';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims',admin_claims,true);
  perform public.erp_confirm_invitation('phase1-approver@example.test');
  perform set_config('request.jwt.claims',approver_claims,true);
  perform public.erp_claim_invitation();
  assert public.erp_context()->'profile'->>'department_id'=finance::text;
  begin
    perform public.erp_execute('department.save','{"name":"Forbidden department"}');
    raise exception 'Non-administrator created a department';
  exception when insufficient_privilege then null;
  end;

  perform set_config('request.jwt.claims',other_claims,true);
  perform public.erp_claim_invitation();
  perform set_config('request.jwt.claims',outsider_claims,true);
  perform public.erp_claim_invitation();
  perform set_config('request.jwt.claims',admin_claims,true);
  perform public.erp_execute('department.save',jsonb_build_object('id',finance,'name','Finance','headId',approver));
  assert (select head_id from public.departments where id=finance)=approver;
  perform public.erp_execute('staff.edit',jsonb_build_object('id',other,'displayName','Verification alternative approver',
    'departmentId',finance,'managerId',approver,'active',true));
  begin
    perform public.erp_execute('staff.edit',jsonb_build_object('id',approver,'displayName','Verification approver',
      'departmentId',finance,'managerId',other,'active',true));
    raise exception 'Reporting cycle was accepted';
  exception when check_violation then null;
  end;
  approval_role := public.erp_execute('role.save',
    '{"name":"Verification approver role","permissions":["workflows.approve","workflows.reject","tasks.edit"]}');
  perform public.erp_execute('role.assign',jsonb_build_object('roleId',approval_role,'staffId',approver,'scope','assigned'));
  perform public.erp_execute('role.assign',jsonb_build_object('roleId',approval_role,'staffId',other,'scope','department','scopeId',finance));

  reference_id_value := public.erp_execute('reference.create',jsonb_build_object('recordType','verification_record',
    'recordId',project_id_value,'departmentId',finance,'projectId',project_id_value));
  project_role := public.erp_execute('role.save','{"name":"Verification project role","permissions":["tasks.view","tasks.create"]}');
  perform public.erp_execute('role.assign',jsonb_build_object('roleId',project_role,'staffId',outsider,'scope','project','scopeId',project_id_value));

  version_id_value := public.erp_execute('workflow.publish',jsonb_build_object('name','Verification approval','departmentId',finance,
    'steps',jsonb_build_array(jsonb_build_object('name','First review','approverId',approver),
      jsonb_build_object('name','Second review','approverId',other))));
  workflow_id_value := public.erp_execute('workflow.create',jsonb_build_object('versionId',version_id_value,'title','Verification instance'));
  assert (select status from public.workflow_instances where id=workflow_id_value)='draft';
  begin
    perform public.erp_execute('workflow.start',jsonb_build_object('id',workflow_id_value,'revision',0));
    raise exception 'Workflow started before submission';
  exception when check_violation then null;
  end;
  perform public.erp_execute('workflow.submit',jsonb_build_object('id',workflow_id_value,'revision',0));
  assert (select status from public.workflow_instances where id=workflow_id_value)='submitted';
  perform public.erp_execute('workflow.start',jsonb_build_object('id',workflow_id_value,'revision',1));
  assert (select approver_id from public.workflow_instances where id=workflow_id_value)=approver;
  assert not public.erp_authorize('workflow.approve',jsonb_build_object('id',workflow_id_value));

  perform set_config('request.jwt.claims',other_claims,true);
  begin
    perform public.erp_execute('workflow.approve',jsonb_build_object('id',workflow_id_value,'revision',2));
    raise exception 'Out-of-order approval succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.workflow_instances set status='approved' where id=workflow_id_value;
    raise exception 'Direct workflow write succeeded';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims',approver_claims,true);
  assert (select count(*) from public.notifications where workflow_id=workflow_id_value)=1;
  perform public.erp_execute('workflow.return',jsonb_build_object('id',workflow_id_value,'revision',2));
  perform set_config('request.jwt.claims',admin_claims,true);
  assert (select status from public.workflow_instances where id=workflow_id_value)='returned';
  perform public.erp_execute('workflow.edit',jsonb_build_object('id',workflow_id_value,'revision',3,'title','Corrected verification instance'));
  perform public.erp_execute('workflow.submit',jsonb_build_object('id',workflow_id_value,'revision',4));
  perform public.erp_execute('workflow.start',jsonb_build_object('id',workflow_id_value,'revision',5));
  perform set_config('request.jwt.claims',approver_claims,true);
  begin
    perform public.erp_execute('workflow.approve',jsonb_build_object('id',workflow_id_value,'revision',2));
    raise exception 'Stale workflow revision approved';
  exception when check_violation then null;
  end;
  perform public.erp_execute('workflow.approve',jsonb_build_object('id',workflow_id_value,'revision',6));
  perform set_config('request.jwt.claims',other_claims,true);
  perform public.erp_execute('workflow.approve',jsonb_build_object('id',workflow_id_value,'revision',7));
  perform set_config('request.jwt.claims',admin_claims,true);
  assert (select status from public.workflow_instances where id=workflow_id_value)='approved';
  perform public.erp_execute('workflow.complete',jsonb_build_object('id',workflow_id_value,'revision',8));
  assert (select count(*) from public.workflow_history where instance_id=workflow_id_value)=10;
  assert (select count(*) from public.audit_events where workflow_id=workflow_id_value)=10;

  rejected_id := public.erp_execute('workflow.create',jsonb_build_object('versionId',version_id_value,'title','Rejected instance'));
  perform public.erp_execute('workflow.submit',jsonb_build_object('id',rejected_id,'revision',0));
  perform public.erp_execute('workflow.start',jsonb_build_object('id',rejected_id,'revision',1));
  perform set_config('request.jwt.claims',approver_claims,true);
  perform public.erp_execute('workflow.reject',jsonb_build_object('id',rejected_id,'revision',2));
  perform set_config('request.jwt.claims',admin_claims,true);
  assert (select status from public.workflow_instances where id=rejected_id)='rejected';
  perform public.erp_execute('workflow.complete',jsonb_build_object('id',rejected_id,'revision',3));
  assert (select status from public.workflow_instances where id=rejected_id)='completed';

  perform public.erp_execute('role.assign',jsonb_build_object('roleId',approval_role,'staffId',outsider,'scope','assigned'));
  version_id_value:=public.erp_execute('workflow.publish',jsonb_build_object('name','Parallel verification',
    'departmentId',finance,'steps',jsonb_build_array(
      jsonb_build_object('name','Dual approval','approverId',approver,'parallelApproverIds',jsonb_build_array(other),'deadlineHours',4),
      jsonb_build_object('name','Final review','approverId',other))));
  parallel_id:=public.erp_execute('workflow.create',jsonb_build_object('versionId',version_id_value,'title','Parallel instance'));
  perform public.erp_execute('workflow.submit',jsonb_build_object('id',parallel_id,'revision',0));
  perform public.erp_execute('workflow.start',jsonb_build_object('id',parallel_id,'revision',1));
  assert (select approval_due_at>now() and cardinality(pending_approver_ids)=2 from public.workflow_instances where id=parallel_id);
  select definition_id into parallel_definition from public.workflow_versions where id=version_id_value;
  perform public.erp_execute('workflow.publish',jsonb_build_object('definitionId',parallel_definition,
    'steps',jsonb_build_array(jsonb_build_object('name','Future review','approverId',outsider))));
  assert (select version_id=version_id_value and cardinality(pending_approver_ids)=2 from public.workflow_instances where id=parallel_id);
  perform set_config('request.jwt.claims',other_claims,true);
  assert exists(select 1 from public.erp_approval_inbox() where id=parallel_id);
  perform public.erp_execute('workflow.approve',jsonb_build_object('id',parallel_id,'revision',2,'comment','Independent first vote'));
  assert not exists(select 1 from public.erp_approval_inbox() where id=parallel_id);
  perform set_config('request.jwt.claims',admin_claims,true);
  assert (select current_step=1 and status='pending_approval' from public.workflow_instances where id=parallel_id);
  perform public.erp_execute('workflow.reassign',jsonb_build_object('id',parallel_id,'revision',3,
    'replacedApproverId',approver,'replacementApproverId',outsider,'comment','Approved reassignment'));
  perform set_config('request.jwt.claims',approver_claims,true);
  assert not public.erp_authorize('workflow.approve',jsonb_build_object('id',parallel_id));
  perform set_config('request.jwt.claims',outsider_claims,true);
  begin
    perform public.erp_execute('workflow.approve',jsonb_build_object('id',parallel_id,'revision',3));
    raise exception 'Stale parallel decision was accepted';
  exception when check_violation then null;
  end;
  perform public.erp_execute('workflow.approve',jsonb_build_object('id',parallel_id,'revision',4));
  perform set_config('request.jwt.claims',other_claims,true);
  perform public.erp_execute('workflow.approve',jsonb_build_object('id',parallel_id,'revision',5));
  perform set_config('request.jwt.claims',admin_claims,true);
  assert (select status='approved' from public.workflow_instances where id=parallel_id);
  assert exists(select 1 from public.workflow_history where instance_id=parallel_id and comment='Independent first vote');

  task_id_value := public.erp_execute('task.create',jsonb_build_object('title','Verification task','assigneeId',approver,
    'priority','high','dueOn','2026-12-20','referenceId',reference_id_value));
  perform set_config('request.jwt.claims',outsider_claims,true);
  assert exists(select 1 from public.tasks where id=task_id_value);
  assert not public.erp_authorize('task.create',jsonb_build_object('assigneeId',approver));
  assert not public.erp_authorize('task.status',jsonb_build_object('id',task_id_value));
  assert not exists(select 1 from public.workflow_instances where id=workflow_id_value);
  assert not exists(select 1 from public.notifications where task_id=task_id_value);
  perform set_config('request.jwt.claims',approver_claims,true);
  perform public.erp_execute('task.status',jsonb_build_object('id',task_id_value,'status','in_progress'));
  perform public.erp_execute('task.comment',jsonb_build_object('id',task_id_value,'body','Verification comment'));
  assert exists(select 1 from public.task_comments where task_id=task_id_value);
  select id into notification_id_value from public.notifications where task_id=task_id_value;
  perform public.erp_execute('notification.read',jsonb_build_object('id',notification_id_value));
  assert (select read_at from public.notifications where id=notification_id_value) is not null;
  begin
    delete from public.audit_events;
    raise exception 'Audit history could be deleted';
  exception when insufficient_privilege then null;
  end;

  perform set_config('request.jwt.claims',admin_claims,true);
  perform public.erp_execute('staff.edit',jsonb_build_object('id',approver,'displayName','Verification approver',
    'departmentId',finance,'active',false));
  assert (select head_id from public.departments where id=finance) is null;
  perform set_config('request.jwt.claims',approver_claims,true);
  assert public.erp_context() is null;
  assert not exists(select 1 from public.tasks where id=task_id_value);
  assert not public.erp_authorize('task.comment',jsonb_build_object('id',task_id_value));
  perform set_config('request.jwt.claims',admin_claims,true);
  perform public.erp_execute('staff.edit',jsonb_build_object('id',approver,'displayName','Verification approver',
    'departmentId',finance,'active',true));
  perform set_config('request.jwt.claims',approver_claims,true);
  assert public.erp_context() is null, 'Reactivation revived an old session';
end;
$$;

rollback;
