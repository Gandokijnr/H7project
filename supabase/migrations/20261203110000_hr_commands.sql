create function erp_private.hr_start(entity text,target uuid,department uuid,version_key uuid,caption text)
returns uuid language plpgsql security definer set search_path='' as $$
declare ref uuid; approval uuid;
begin
 if version_key is null then raise check_violation; end if;
 insert into public.record_references(record_type,record_id,department_id) values(entity,target,department) returning id into ref;
 approval:=erp_private.workflow_command('workflow.create',jsonb_build_object('title',caption,'versionId',version_key,'referenceId',ref));
 perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',approval,'revision',0));
 perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',approval,'revision',1));
 return approval;
end;
$$;

create function public.hr_execute(action_name text,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 target uuid:=(payload->>'id')::uuid;
 employee_key uuid:=(payload->>'employeeId')::uuid;
 department_key uuid:=(payload->>'departmentId')::uuid;
 staff_key uuid:=(payload->>'staffId')::uuid;
 manager_key uuid:=(payload->>'managerId')::uuid;
 type_key uuid:=(payload->>'leaveTypeId')::uuid;
 version_key uuid:=(payload->>'versionId')::uuid;
 file_key uuid:=(payload->>'fileId')::uuid;
 assigned_key uuid:=(payload->>'assigneeId')::uuid;
 starts date:=(payload->>'startsOn')::date;
 ends date:=(payload->>'endsOn')::date;
 year_value int;
 days_value int;
 entitlement int;
 used int;
 task_key uuid;
 ref uuid;
 approval uuid;
 decision text;
 e public.hr_employees;
 l public.hr_leave;
 t public.hr_leave_types;
 c public.hr_discipline;
 template public.hr_checklists;
 p public.hr_processes;
 item public.hr_process_items;
 policy public.hr_policy_versions;
 profile public.staff_profiles;
 settings public.hr_settings;
 element jsonb;
begin
 if action_name='exit.complete' then perform pg_advisory_xact_lock(70101);
 else perform pg_advisory_xact_lock_shared(70101); end if;
 if not erp_private.active_staff() then raise insufficient_privilege; end if;
 select * into strict settings from public.hr_settings where singleton;
 if action_name in ('settings.save','leave.type','checklist.publish','policy.category','policy.create','policy.publish','policy.finalize')
   and not erp_private.has_permission(case when action_name='policy.finalize' then 'hr.finalize' else 'hr.manage' end)
   then raise insufficient_privilege; end if;
 if action_name='settings.save' then
   update public.hr_settings set leave_workflow=(payload->>'leaveWorkflow')::uuid,
     discipline_workflow=(payload->>'disciplineWorkflow')::uuid,exit_workflow=(payload->>'exitWorkflow')::uuid,
     policy_workflow=(payload->>'policyWorkflow')::uuid where singleton;
 elsif action_name='employee.save' then
   perform pg_advisory_xact_lock(70109);
   if not erp_private.has_permission('hr.manage',department_key) or
     (target is not null and not erp_private.hr_has('hr.manage',target)) then raise insufficient_privilege; end if;
   if target is not null and exists(
     with recursive managers(id,manager_id) as (
       select m.id,m.manager_id from public.hr_employees m where m.id=manager_key
       union select m.id,m.manager_id from public.hr_employees m join managers a on a.manager_id=m.id
     ) select 1 from managers where id=target) then raise check_violation; end if;
   if target is null then
     if staff_key is not null and not erp_private.has_permission('staff.manage') then raise insufficient_privilege; end if;
     insert into public.hr_employees(reference,full_name,staff_id,department_id,manager_id,designation,employment_type,started_on)
     values(btrim(payload->>'reference'),btrim(payload->>'fullName'),staff_key,department_key,manager_key,
       btrim(payload->>'designation'),btrim(payload->>'employmentType'),(payload->>'startedOn')::date) returning id into target;
   else
     select * into strict e from public.hr_employees where id=target for update;
     if e.status<>'active' then raise check_violation; end if;
     if staff_key is distinct from e.staff_id and (e.staff_id is not null or not erp_private.has_permission('staff.manage'))
       then raise insufficient_privilege; end if;
     update public.hr_employees set reference=btrim(payload->>'reference'),full_name=btrim(payload->>'fullName'),
       staff_id=staff_key,department_id=department_key,manager_id=manager_key,designation=btrim(payload->>'designation'),
       employment_type=btrim(payload->>'employmentType'),started_on=(payload->>'startedOn')::date where id=target;
   end if;
 elsif action_name='employee.private' then
   if not erp_private.hr_has('hr.confidential',employee_key) then raise insufficient_privilege; end if;
   insert into public.hr_employee_private(employee_id,personal_email,phone,address,birth_date)
   values(employee_key,nullif(btrim(payload->>'email'),''),nullif(btrim(payload->>'phone'),''),nullif(btrim(payload->>'address'),''),(payload->>'birthDate')::date)
   on conflict(employee_id) do update set personal_email=excluded.personal_email,phone=excluded.phone,address=excluded.address,birth_date=excluded.birth_date;
   target:=employee_key;
 elsif action_name='leave.type' then
   insert into public.hr_leave_types(name,day_basis,prevent_overlap)
     values(btrim(payload->>'name'),payload->>'dayBasis',(payload->>'preventOverlap')::boolean) returning id into target;
 elsif action_name in ('leave.entitlement','leave.apply','leave.finalize') then
   if action_name='leave.finalize' then
     select * into strict l from public.hr_leave where id=target for update;
     employee_key:=l.employee_id;
   end if;
   select * into strict e from public.hr_employees where id=employee_key for update;
   if action_name='leave.entitlement' then
     if not erp_private.hr_has('hr.manage',employee_key) then raise insufficient_privilege; end if;
     year_value:=(payload->>'year')::int;
     days_value:=(payload->>'days')::int;
     select coalesce(sum(days),0) into used from public.hr_leave where employee_id=e.id and leave_type_id=type_key
       and extract(year from starts_on)=year_value and status in ('pending','approved');
     if days_value<used then raise check_violation; end if;
     insert into public.hr_entitlements(employee_id,leave_type_id,entitlement_year,days) values(e.id,type_key,year_value,days_value)
       on conflict(employee_id,leave_type_id,entitlement_year) do update set days=excluded.days;
     target:=employee_key;
   elsif action_name='leave.apply' then
     if not (erp_private.hr_self(employee_key) or erp_private.hr_has('hr.manage',employee_key)) then raise insufficient_privilege; end if;
     select * into strict t from public.hr_leave_types where id=type_key and active;
     if e.status<>'active' or starts is null or ends is null or starts>ends or starts<e.started_on or extract(year from starts)<>extract(year from ends)
       then raise check_violation; end if;
     year_value:=extract(year from starts);
     select count(*) into days_value from generate_series(starts::timestamp,ends::timestamp,'1 day') d
       where t.day_basis='calendar' or extract(isodow from d)<6;
     select days into entitlement from public.hr_entitlements where employee_id=e.id and leave_type_id=t.id and entitlement_year=year_value;
     select coalesce(sum(days),0) into used from public.hr_leave where employee_id=e.id and leave_type_id=t.id
       and extract(year from starts_on)=year_value and status in ('pending','approved');
     if entitlement is null or days_value<1 or used+days_value>entitlement or exists(
       select 1 from public.hr_leave x where x.employee_id=e.id and x.status in ('pending','approved')
       and (t.prevent_overlap or x.blocks_overlap) and daterange(x.starts_on,x.ends_on,'[]')&&daterange(starts,ends,'[]')
     ) then raise check_violation; end if;
     if e.staff_id is not null and exists(select 1 from public.workflow_steps s
       where s.version_id=settings.leave_workflow and e.staff_id=any(array[s.approver_id]||s.parallel_approver_ids))
       then raise check_violation; end if;
     insert into public.hr_leave(employee_id,leave_type_id,starts_on,ends_on,days,day_basis,blocks_overlap,requested_by)
       values(e.id,t.id,starts,ends,days_value,t.day_basis,t.prevent_overlap,auth.uid()) returning id into target;
     approval:=erp_private.hr_start('hr_leave',target,e.department_id,settings.leave_workflow,'Employee leave request');
     update public.hr_leave set workflow_id=approval where id=target;
   else
     if not erp_private.hr_has('hr.finalize',employee_key) or auth.uid() in (l.requested_by,coalesce(e.staff_id,l.requested_by)) then raise insufficient_privilege; end if;
     decision:=erp_private.finance_outcome(l.workflow_id);
     if l.status<>'pending' or decision is null or decision not in ('approved','rejected','returned')
       or (decision='approved' and e.status<>'active') then raise check_violation; end if;
     if decision='approved' and exists(select 1 from public.workflow_history
       where instance_id=l.workflow_id and action='workflow.approve' and actor_id=e.staff_id) then raise check_violation; end if;
     update public.hr_leave set status=case when decision='approved' then 'approved' else 'rejected' end where id=l.id;
     approval:=l.workflow_id;
   end if;
 elsif action_name='policy.category' then
   insert into public.hr_policy_categories(name) values(btrim(payload->>'name')) returning id into target;
 elsif action_name='policy.create' then
   insert into public.hr_policies(name,category_id) values(btrim(payload->>'name'),(payload->>'categoryId')::uuid) returning id into target;
 elsif action_name='policy.publish' then
   perform 1 from public.hr_policies where id=target for update;
   if not found then raise no_data_found; end if;
   select coalesce(max(version),0)+1 into days_value from public.hr_policy_versions where policy_id=target;
   insert into public.hr_policy_versions(policy_id,version,effective_on,body,author_id)
     values(target,days_value,(payload->>'effectiveOn')::date,btrim(payload->>'body'),auth.uid()) returning id into target;
   select id into strict department_key from public.departments where name='Human Resources';
   approval:=erp_private.hr_start('hr_policy_version',target,department_key,settings.policy_workflow,'Company policy review');
   update public.hr_policy_versions set workflow_id=approval where id=target;
 elsif action_name='policy.finalize' then
   select * into strict policy from public.hr_policy_versions where id=target for update;
   decision:=erp_private.finance_outcome(policy.workflow_id);
   if policy.author_id=auth.uid() or policy.status<>'pending' or decision is null or decision not in ('approved','rejected','returned') then raise check_violation; end if;
   update public.hr_policy_versions set status=case when decision='approved' then 'approved' else 'rejected' end where id=target;
   approval:=policy.workflow_id;
 elsif action_name='policy.acknowledge' then
   if not erp_private.hr_self(employee_key) and not (
     erp_private.hr_has('hr.confidential',employee_key) and exists(select 1 from public.hr_employee_files f
       where f.id=file_key and f.employee_id=employee_key and f.case_id is null and f.ready_at is not null)
   ) then raise insufficient_privilege; end if;
   select * into strict policy from public.hr_policy_versions where id=version_key and status='approved' and effective_on<=erp_private.finance_today();
   insert into public.hr_acknowledgments(employee_id,version_id,recorded_by,evidence_id)
     values(employee_key,version_key,auth.uid(),case when not erp_private.hr_self(employee_key) then file_key end) returning id into target;
 elsif action_name='checklist.publish' then
   if exists(select 1 from jsonb_array_elements(payload->'items') i where nullif(btrim(i->>'label'),'') is null
     or length(i->>'label')>160 or coalesce(i->>'kind','') not in ('orientation','document','policy','clearance','asset','knowledge','task')
     or ((i->>'kind'='policy') is distinct from (i->>'versionId' is not null))) then raise check_violation; end if;
   insert into public.hr_checklists(name,kind,items) values(btrim(payload->>'name'),payload->>'kind',payload->'items') returning id into target;
 elsif action_name in ('onboarding.start','exit.start') then
   if not erp_private.hr_has('hr.manage',employee_key) then raise insufficient_privilege; end if;
   select * into strict e from public.hr_employees where id=employee_key for update;
   select * into strict template from public.hr_checklists where id=(payload->>'checklistId')::uuid
     and kind=case when action_name='exit.start' then 'exit' else 'onboarding' end;
   if e.status<>'active' or (template.kind='onboarding' and exists(
       select 1 from public.hr_processes where employee_id=e.id and kind='onboarding' and status='completed'))
     or (template.kind='exit' and ((payload->>'effectiveOn') is null or (payload->>'effectiveOn')::date<e.started_on
       or nullif(btrim(payload->>'reason'),'') is null))
     then raise check_violation; end if;
   insert into public.hr_processes(employee_id,kind,checklist_id,status,reason,effective_on,created_by)
     values(e.id,template.kind,template.id,case when template.kind='exit' then 'pending' else 'open' end,
       payload->>'reason',(payload->>'effectiveOn')::date,auth.uid()) returning id into target;
   if template.kind='exit' then
     if e.staff_id is not null and exists(select 1 from public.workflow_steps s
       where s.version_id=settings.exit_workflow and e.staff_id=any(array[s.approver_id]||s.parallel_approver_ids))
       then raise check_violation; end if;
     approval:=erp_private.hr_start('hr_process',target,e.department_id,settings.exit_workflow,'Employee exit approval');
     update public.hr_processes set workflow_id=approval where id=target;
     select id into strict ref from public.record_references where record_type='hr_process' and record_id=target;
   else
     insert into public.record_references(record_type,record_id,department_id)
       values('hr_process',target,e.department_id) returning id into ref;
   end if;
   for element in select value from jsonb_array_elements(template.items) loop
     assigned_key:=coalesce((element->>'assigneeId')::uuid,
       (select id from public.staff_profiles where id=e.staff_id and active),(payload->>'assigneeId')::uuid);
     if not exists(select 1 from public.staff_profiles where id=assigned_key and active) then raise check_violation; end if;
     insert into public.tasks(title,assignee_id,created_by,department_id,reference_id,priority)
       values(left('HR checklist · '||btrim(element->>'label'),160),assigned_key,auth.uid(),e.department_id,ref,'normal') returning id into task_key;
     insert into public.hr_process_items(process_id,label,kind,policy_version_id,assignee_id,task_id)
       values(target,btrim(element->>'label'),element->>'kind',(element->>'versionId')::uuid,assigned_key,task_key);
     insert into public.notifications(recipient_id,kind,task_id,reference_id) values(assigned_key,'task_assigned',task_key,ref);
   end loop;
   if template.kind='exit' then update public.hr_employees set status='exiting' where id=e.id; end if;
 elsif action_name='checklist.complete' then
   select * into strict item from public.hr_process_items where id=target for update;
   select * into strict p from public.hr_processes where id=item.process_id for update;
   if item.assignee_id<>auth.uid() and not erp_private.hr_has('hr.manage',p.employee_id) then raise insufficient_privilege; end if;
   if item.completed_at is not null or p.status not in ('open','approved') then raise check_violation; end if;
   if item.kind='document' and not exists(select 1 from public.hr_employee_files f
     where f.id=file_key and f.employee_id=p.employee_id and f.case_id is null and f.ready_at is not null) then raise check_violation; end if;
   if item.kind='policy' and not exists(select 1 from public.hr_acknowledgments a where a.employee_id=p.employee_id
       and a.version_id=item.policy_version_id) then raise check_violation; end if;
   update public.hr_process_items set completed_at=clock_timestamp(),completed_by=auth.uid(),
     file_id=case when item.kind='document' then file_key end where id=item.id;
   update public.tasks set status='completed' where id=item.task_id and status in ('open','in_progress');
 elsif action_name in ('onboarding.complete','exit.review','exit.complete') then
   select * into strict p from public.hr_processes where id=target for update;
   select * into strict e from public.hr_employees where id=p.employee_id for update;
   if action_name='onboarding.complete' then
     if not erp_private.hr_has('hr.manage',e.id) then raise insufficient_privilege; end if;
     if p.kind<>'onboarding' or p.status<>'open'
       or exists(select 1 from public.hr_process_items where process_id=p.id and completed_at is null) then raise check_violation; end if;
     update public.hr_processes set status='completed',completed_at=clock_timestamp() where id=p.id;
   elsif action_name='exit.review' then
     if not erp_private.hr_has('hr.finalize',e.id) or p.created_by=auth.uid() then raise insufficient_privilege; end if;
     decision:=erp_private.finance_outcome(p.workflow_id);
     if p.kind<>'exit' or p.status<>'pending' or decision is null or decision not in ('approved','rejected','returned') then raise check_violation; end if;
     if decision='approved' and exists(select 1 from public.workflow_history
       where instance_id=p.workflow_id and action='workflow.approve' and actor_id=e.staff_id) then raise check_violation; end if;
     update public.hr_processes set status=case when decision='approved' then 'approved' else 'rejected' end where id=p.id;
     if decision<>'approved' then
       update public.hr_employees set status='active' where id=e.id;
       update public.tasks set status='archived' where id in(select task_id from public.hr_process_items where process_id=p.id)
         and status in ('open','in_progress');
     end if;
   else
     if not erp_private.hr_has('hr.finalize',e.id) or not erp_private.hr_has('hr.confidential',e.id) or p.created_by=auth.uid()
       or e.staff_id=auth.uid() then raise insufficient_privilege; end if;
     if p.kind<>'exit' or p.status<>'approved' or p.effective_on is null or p.effective_on>erp_private.finance_today()
       or exists(select 1 from public.hr_process_items where process_id=p.id and completed_at is null)
       then raise check_violation; end if;
     if e.staff_id is not null then
       select * into strict profile from public.staff_profiles where id=e.staff_id for update;
       if profile.active then
         perform public.erp_execute('staff.edit',jsonb_build_object('id',profile.id,'displayName',profile.display_name,
           'departmentId',profile.department_id,'managerId',profile.manager_id,'active',false));
       end if;
     end if;
     update public.hr_employees set status='exited',exited_on=p.effective_on where id=e.id;
     if nullif(btrim(payload->>'interview'),'') is not null then
       insert into public.hr_exit_interviews(process_id,employee_id,notes,recorded_by)
         values(p.id,e.id,btrim(payload->>'interview'),auth.uid());
     end if;
     update public.hr_processes set status='completed',completed_at=clock_timestamp() where id=p.id;
   end if;
   approval:=p.workflow_id;
 elsif action_name='discipline.create' then
   if not erp_private.hr_has('hr.discipline',employee_key) then raise insufficient_privilege; end if;
   select * into strict e from public.hr_employees where id=employee_key;
   if e.staff_id in ((payload->>'investigatorId')::uuid,(payload->>'reviewerId')::uuid)
     or (select count(*) from public.staff_profiles where active and id in
       ((payload->>'investigatorId')::uuid,(payload->>'reviewerId')::uuid))<>2 then raise check_violation; end if;
   insert into public.hr_discipline(employee_id,incident_on,title,narrative,investigator_id,reviewer_id,created_by)
     values(employee_key,(payload->>'incidentOn')::date,btrim(payload->>'title'),btrim(payload->>'narrative'),
       (payload->>'investigatorId')::uuid,(payload->>'reviewerId')::uuid,auth.uid()) returning id into target;
 elsif action_name in ('discipline.submit','discipline.finalize') then
   select * into strict c from public.hr_discipline where id=target for update;
   if not erp_private.hr_case_visible(c) then raise insufficient_privilege; end if;
   select * into strict e from public.hr_employees where id=c.employee_id;
   if action_name='discipline.submit' then
     if c.status<>'open' or c.investigator_id<>auth.uid() or nullif(btrim(payload->>'outcome'),'') is null then raise check_violation; end if;
     approval:=erp_private.hr_start('hr_discipline',c.id,e.department_id,settings.discipline_workflow,'Confidential HR review');
     update public.hr_discipline set status='pending',outcome=btrim(payload->>'outcome'),workflow_id=approval where id=c.id;
   else
     if c.reviewer_id<>auth.uid() then raise insufficient_privilege; end if;
     decision:=erp_private.finance_outcome(c.workflow_id);
     if c.status<>'pending' or decision is null or decision not in ('approved','rejected','returned') then raise check_violation; end if;
     if decision='approved' and not exists(select 1 from public.workflow_history where instance_id=c.workflow_id
       and actor_id=c.reviewer_id and action='workflow.approve') then raise check_violation; end if;
     update public.hr_discipline set status=case when decision='approved' then 'approved' else 'rejected' end where id=c.id;
     approval:=c.workflow_id;
   end if;
 else raise invalid_parameter_value;
 end if;
 perform erp_private.audit('hr.'||action_name,'hr_record',target,null,null,approval);
 return target;
end;
$$;
revoke all on function erp_private.hr_start(text,uuid,uuid,uuid,text),public.hr_execute(text,jsonb) from public,anon,authenticated;
grant execute on function public.hr_execute(text,jsonb) to authenticated;
