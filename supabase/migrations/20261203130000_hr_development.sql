create table public.hr_development_templates(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 160),
 kind text not null check(kind in ('probation','performance','kpi','training')),
 instructions text not null check(length(btrim(instructions)) between 1 and 8000),
 workflow_version_id uuid not null references public.workflow_versions(id)
);
create table public.hr_development(
 id uuid primary key default gen_random_uuid(),
 template_id uuid not null references public.hr_development_templates(id),
 kind text not null check(kind in ('probation','performance','kpi','training')),
 employee_id uuid references public.hr_employees(id),
 department_id uuid not null references public.departments(id),
 reviewer_id uuid not null references public.staff_profiles(id),
 created_by uuid not null references public.staff_profiles(id),
 task_id uuid references public.tasks(id),
 reference_id uuid unique references public.record_references(id),
 workflow_id uuid unique references public.workflow_instances(id),
 starts_on date not null,
 ends_on date not null,
 review_on date not null,
 target_value numeric(16,4),
 actual_value numeric(16,4),
 measure_unit text check(length(measure_unit)<=60),
 assessment text check(length(assessment)<=8000),
 feedback text check(length(feedback)<=8000),
 outcome text check(length(outcome)<=120),
 attendance_on date,
 certificate text check(length(certificate)<=180),
 expires_on date,
 status text not null default 'open' check(status in ('open','pending','approved','rejected')),
 created_at timestamptz not null default now(),
 check(starts_on<=ends_on and review_on>=starts_on),
 check(employee_id is not null or kind='kpi'),
 check((kind='kpi')=(target_value is not null and measure_unit is not null)),
 check(target_value is null or target_value<>'NaN'::numeric),
 check(actual_value is null or actual_value<>'NaN'::numeric)
);
create table public.hr_attendance_methods(
 id uuid primary key default gen_random_uuid(),
 name text not null unique check(length(btrim(name)) between 1 and 120),
 policy_reference text not null check(length(btrim(policy_reference)) between 1 and 180)
);
create table public.hr_attendance(
 id uuid primary key default gen_random_uuid(),
 employee_id uuid not null references public.hr_employees(id),
 method_id uuid not null references public.hr_attendance_methods(id),
 attended_on date not null,
 status text not null check(status in ('present','absent','excused')),
 recorded_by uuid not null references public.staff_profiles(id),
 recorded_at timestamptz not null default now(),
 unique(employee_id,attended_on)
);

alter table public.hr_development_templates enable row level security;
alter table public.hr_development enable row level security;
alter table public.hr_attendance_methods enable row level security;
alter table public.hr_attendance enable row level security;
create policy hr_development_templates_read on public.hr_development_templates for select to authenticated using(
 erp_private.any_permission('hr.view') or erp_private.any_permission('hr.manage')
 or exists(select 1 from public.hr_development d where d.template_id=hr_development_templates.id));
create policy hr_development_read on public.hr_development for select to authenticated using(
 erp_private.active_staff() and (reviewer_id=auth.uid() or erp_private.has_permission('hr.confidential',department_id)
   or (employee_id is not null and status in ('open','approved') and erp_private.hr_self(employee_id))));
create policy hr_attendance_methods_read on public.hr_attendance_methods for select to authenticated using(erp_private.any_permission('hr.manage'));
create policy hr_attendance_read on public.hr_attendance for select to authenticated using(
 erp_private.hr_has('hr.confidential',employee_id) or erp_private.hr_self(employee_id));
revoke all on public.hr_development_templates,public.hr_development,public.hr_attendance_methods,public.hr_attendance from public,anon,authenticated;
grant select on public.hr_development_templates,public.hr_development,public.hr_attendance_methods,public.hr_attendance to authenticated;

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check(kind in (
 'approval_requested','workflow_updated','task_assigned','lead_assigned','inspection_reminder','finance_due','finance_receipt','relations_escalation','hr_review_reminder'
));

create function public.hr_develop(action_name text,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 target uuid:=(payload->>'id')::uuid;
 employee_key uuid:=(payload->>'employeeId')::uuid;
 department_key uuid:=(payload->>'departmentId')::uuid;
 reviewer_key uuid:=(payload->>'reviewerId')::uuid;
 template_key uuid:=(payload->>'templateId')::uuid;
 kind_value text;
 starts date:=(payload->>'startsOn')::date;
 ends date:=(payload->>'endsOn')::date;
 review_on date:=(payload->>'reviewOn')::date;
 expires date:=(payload->>'expiresOn')::date;
 attended date:=(payload->>'attendedOn')::date;
 ref uuid;
 task_key uuid;
 approval uuid;
 decision text;
 e public.hr_employees;
 template public.hr_development_templates;
 r public.hr_development;
begin
 perform pg_advisory_xact_lock_shared(70101);
 if not erp_private.active_staff() then raise insufficient_privilege; end if;
 if action_name in ('development.template','attendance.method') and not erp_private.has_permission('hr.manage') then raise insufficient_privilege; end if;
 if action_name='development.template' then
   insert into public.hr_development_templates(name,kind,instructions,workflow_version_id)
    values(btrim(payload->>'name'),payload->>'kind',btrim(payload->>'instructions'),(payload->>'versionId')::uuid) returning id into target;
 elsif action_name='attendance.method' then
   insert into public.hr_attendance_methods(name,policy_reference)
    values(btrim(payload->>'name'),btrim(payload->>'policyReference')) returning id into target;
 elsif action_name='attendance.record' then
   if not erp_private.hr_has('hr.manage',employee_key) or not erp_private.hr_has('hr.confidential',employee_key) then raise insufficient_privilege; end if;
   select * into strict e from public.hr_employees where id=employee_key for update;
   if attended>erp_private.finance_today() or attended<e.started_on or attended>e.exited_on then raise check_violation; end if;
   insert into public.hr_attendance(employee_id,method_id,attended_on,status,recorded_by)
     values(e.id,(payload->>'methodId')::uuid,attended,payload->>'status',auth.uid()) returning id into target;
 elsif action_name='development.assign' then
   select * into strict template from public.hr_development_templates where id=template_key;
   if employee_key is not null then
     select * into strict e from public.hr_employees where id=employee_key and status='active';
     department_key:=e.department_id;
   end if;
   if not erp_private.has_permission('hr.manage',department_key) or not erp_private.has_permission('hr.confidential',department_key)
     then raise insufficient_privilege; end if;
   if not exists(select 1 from public.staff_profiles where id=reviewer_key and active)
     or reviewer_key is not distinct from e.staff_id then raise check_violation; end if;
   insert into public.hr_development(template_id,kind,employee_id,department_id,reviewer_id,created_by,starts_on,ends_on,review_on,target_value,measure_unit)
     values(template.id,template.kind,e.id,department_key,reviewer_key,auth.uid(),starts,ends,review_on,
       (payload->>'targetValue')::numeric,nullif(btrim(payload->>'measureUnit'),'')) returning id into target;
   insert into public.record_references(record_type,record_id,department_id) values('hr_development',target,department_key) returning id into ref;
   insert into public.tasks(title,assignee_id,created_by,department_id,reference_id,priority,due_on)
     values(left('HR review · '||template.name,160),reviewer_key,auth.uid(),department_key,ref,'normal',review_on) returning id into task_key;
   update public.hr_development set task_id=task_key,reference_id=ref where id=target;
   insert into public.notifications(recipient_id,kind,task_id,reference_id,deliver_at)
     values(reviewer_key,'task_assigned',task_key,ref,clock_timestamp()),
       (reviewer_key,'hr_review_reminder',task_key,ref,greatest(clock_timestamp(),(review_on+time '09:00') at time zone 'Africa/Lagos'));
 elsif action_name in ('development.feedback','development.submit','development.finalize') then
   select * into strict r from public.hr_development where id=target for update;
   select * into strict template from public.hr_development_templates where id=r.template_id;
   kind_value:=r.kind;
   if action_name='development.feedback' then
     if r.status<>'open' or kind_value<>'performance' or not erp_private.hr_self(r.employee_id) then raise insufficient_privilege; end if;
     update public.hr_development set feedback=nullif(btrim(payload->>'feedback'),'') where id=r.id;
   elsif action_name='development.submit' then
     if r.status<>'open' or r.reviewer_id<>auth.uid() then raise insufficient_privilege; end if;
     if nullif(btrim(payload->>'assessment'),'') is null or nullif(btrim(payload->>'outcome'),'') is null
       or (kind_value='kpi' and (payload->>'actualValue') is null)
       or (kind_value='training' and (attended is null or attended>erp_private.finance_today() or attended<r.starts_on
            or (expires is not null and (expires<=attended or nullif(btrim(payload->>'certificate'),'') is null))))
       or (kind_value='probation' and (payload->>'outcome') not in ('confirmed','extended','not_confirmed'))
       then raise check_violation; end if;
     approval:=erp_private.workflow_command('workflow.create',jsonb_build_object('title','HR record review',
       'versionId',template.workflow_version_id,'referenceId',r.reference_id));
     perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',approval,'revision',0));
     perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',approval,'revision',1));
     update public.hr_development set status='pending',workflow_id=approval,assessment=btrim(payload->>'assessment'),
       outcome=btrim(payload->>'outcome'),actual_value=case when kind_value='kpi' then (payload->>'actualValue')::numeric end,
       attendance_on=case when kind_value='training' then attended end,
       certificate=case when kind_value='training' then nullif(btrim(payload->>'certificate'),'') end,
       expires_on=case when kind_value='training' then expires end where id=r.id;
   else
     if not erp_private.has_permission('hr.finalize',r.department_id) or r.reviewer_id=auth.uid() then raise insufficient_privilege; end if;
     decision:=erp_private.finance_outcome(r.workflow_id);
     if r.status<>'pending' or decision is null or decision not in ('approved','rejected','returned') then raise check_violation; end if;
     update public.hr_development set status=case when decision='approved' then 'approved' else 'rejected' end where id=r.id;
     update public.tasks set status='completed' where id=r.task_id and status in ('open','in_progress');
     approval:=r.workflow_id;
     if decision='approved' and r.expires_on is not null then
       insert into public.notifications(recipient_id,kind,reference_id,deliver_at)
         values(r.reviewer_id,'hr_review_reminder',r.reference_id,
           greatest(clock_timestamp(),(r.expires_on+time '09:00') at time zone 'Africa/Lagos'));
     end if;
   end if;
 else raise invalid_parameter_value;
 end if;
 perform erp_private.audit('hr.'||action_name,'hr_record',target,null,null,approval);
 return target;
end;
$$;
revoke all on function public.hr_develop(text,jsonb) from public,anon,authenticated;
grant execute on function public.hr_develop(text,jsonb) to authenticated;

create or replace function public.hr_dashboard()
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
 'pending_leave',(select count(*) from public.hr_leave where status='pending'),
 'probation_reviews',(select count(*) from public.hr_development where kind='probation' and status in ('open','pending')
   and review_on between erp_private.finance_today() and erp_private.finance_today()+30),
 'performance_reviews',(select count(*) from public.hr_development where kind='performance' and status in ('open','pending')),
 'training_completed',(select count(*) from public.hr_development where kind='training' and status='approved')
 );
$$;
