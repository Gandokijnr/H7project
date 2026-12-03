begin;
insert into auth.users(id,email,email_confirmed_at)
values ('d7000000-0000-4000-8000-000000000001','relations-owner@example.test',now()),
 ('d7000000-0000-4000-8000-000000000002','relations-reviewer@example.test',now()),
 ('d7000000-0000-4000-8000-000000000003','relations-outsider@example.test',now());
insert into auth.sessions(id,user_id,created_at)
select ('d7100000-0000-4000-8000-'||right(id::text,12))::uuid,id,now() from auth.users where id::text like 'd7000000-%';
insert into public.staff_profiles(id,display_name,department_id)
select id,email,(select id from public.departments where name='Client Relations') from auth.users where id::text like 'd7000000-%';
insert into public.role_assignments(role_id,staff_id,scope)
values ('00000000-0000-4000-8000-000000000001','d7000000-0000-4000-8000-000000000001','global');
insert into public.sales_leads(id,full_name,email,source,stage)
values ('d7200000-0000-4000-8000-000000000001','Relations verification customer','relations-customer@example.test','website','qualified');
insert into public.sales_customers(id,lead_id,full_name)
values ('d7300000-0000-4000-8000-000000000001','d7200000-0000-4000-8000-000000000001','Relations verification customer');

set local role authenticated;
do $$
declare
 owner_claims constant text:='{"sub":"d7000000-0000-4000-8000-000000000001","session_id":"d7100000-0000-4000-8000-000000000001","role":"authenticated"}';
 reviewer_claims constant text:='{"sub":"d7000000-0000-4000-8000-000000000002","session_id":"d7100000-0000-4000-8000-000000000002","role":"authenticated"}';
 outsider_claims constant text:='{"sub":"d7000000-0000-4000-8000-000000000003","session_id":"d7100000-0000-4000-8000-000000000003","role":"authenticated"}';
 reviewer constant uuid:='d7000000-0000-4000-8000-000000000002';
 customer constant uuid:='d7300000-0000-4000-8000-000000000001';
 category uuid; ticket uuid; rule uuid; role_key uuid; version_key uuid; department uuid;
begin
 perform set_config('request.jwt.claims',owner_claims,true);
 select id into department from public.departments where name='Client Relations';
 role_key:=public.erp_execute('role.save','{"name":"Client Relations verification worker","permissions":["relations.view","relations.edit","workflows.approve"]}');
 perform public.erp_execute('role.assign',jsonb_build_object('roleId',role_key,'staffId',reviewer,'scope','assigned'));
 perform public.relations_execute('officer.assign',jsonb_build_object('customerId',customer,'staffId',reviewer));
 category:=public.relations_execute('category.create','{"name":"Verification complaint category"}');
 version_key:=public.erp_execute('workflow.publish',jsonb_build_object('name','Complaint review fixture',
   'steps',jsonb_build_array(jsonb_build_object('name','Review complaint','approverId',reviewer))));
 rule:=public.relations_execute('rule.create',jsonb_build_object('staffId',reviewer,'deadline','response',
   'priority','high','categoryId',category,'departmentId',department,'versionId',version_key));
 ticket:=public.relations_execute('ticket.create',jsonb_build_object('customerId',customer,'categoryId',category,
   'kind','complaint','description','Verification complaint','priority','high','responseDueAt',clock_timestamp()+interval '1 second',
   'resolutionDueAt',clock_timestamp()+interval '1 day'));
 perform set_config('erp.test_relations_ticket',ticket::text,true);
 assert (select status='open' from public.relations_tickets where id=ticket);
 perform public.relations_execute('ticket.assign',jsonb_build_object('id',ticket,'revision',0,'departmentId',department,'staffId',reviewer));
 assert (select status='assigned' and task_id is not null from public.relations_tickets where id=ticket);
 perform public.relations_execute('ticket.escalate',jsonb_build_object('id',ticket,'revision',1,'ruleId',rule));
 assert exists(select 1 from public.relations_escalations where ticket_id=ticket and workflow_id is not null and reason='manual');
 perform public.relations_execute('communication.record',jsonb_build_object('customerId',customer,'channel','note','visibility','internal',
   'body','Restricted verification note','occurredAt',clock_timestamp()));
 perform public.relations_execute('communication.record',jsonb_build_object('customerId',customer,'channel','call','visibility','customer',
   'body','Verification call','occurredAt',clock_timestamp()));
 perform set_config('request.jwt.claims',outsider_claims,true);
 assert not exists(select 1 from public.relations_customers() where id=customer);
 assert not exists(select 1 from public.relations_tickets where id=ticket);
 begin
   perform public.relations_execute('ticket.status',jsonb_build_object('id',ticket,'revision',2,'status','in_progress'));
   raise exception 'Unrelated staff changed a ticket';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claims',reviewer_claims,true);
 assert (select count(*)=1 from public.relations_communications where customer_id=customer);
 assert not exists(select 1 from public.relations_communications where visibility='internal');
 assert exists(select 1 from public.notifications where kind='task_assigned');
 assert exists(select 1 from public.notifications where kind='relations_escalation');
end;
$$;

reset role;
select pg_sleep(1.1);
set local role service_role;
do $$begin
 assert public.relations_escalate_due()=1;
 assert public.relations_escalate_due()=0;
end;$$;
reset role;

set local role authenticated;
do $$
declare
 reviewer_claims constant text:='{"sub":"d7000000-0000-4000-8000-000000000002","session_id":"d7100000-0000-4000-8000-000000000002","role":"authenticated"}';
 owner_claims constant text:='{"sub":"d7000000-0000-4000-8000-000000000001","session_id":"d7100000-0000-4000-8000-000000000001","role":"authenticated"}';
 customer constant uuid:='d7300000-0000-4000-8000-000000000001';
 ticket uuid:=current_setting('erp.test_relations_ticket')::uuid;
 questionnaire uuid;
begin
 perform set_config('request.jwt.claims',reviewer_claims,true);
 assert exists(select 1 from public.relations_escalations where ticket_id=ticket and reason='response');
 begin
   perform public.relations_execute('ticket.status',jsonb_build_object('id',ticket,'revision',2,'status','closed'));
   raise exception 'Ticket closed from assigned state';
 exception when check_violation then null;
 end;
 perform public.relations_execute('ticket.status',jsonb_build_object('id',ticket,'revision',2,'status','in_progress'));
 perform public.relations_execute('ticket.status',jsonb_build_object('id',ticket,'revision',3,'status','resolved','notes','Verified resolution'));
 perform public.relations_execute('ticket.status',jsonb_build_object('id',ticket,'revision',4,'status','closed'));
 assert (select status='closed' and responded_at is not null and resolved_at is not null from public.relations_tickets where id=ticket);
 assert (select status='completed' from public.tasks where id=(select task_id from public.relations_tickets where id=ticket));
 perform set_config('request.jwt.claims',owner_claims,true);
 questionnaire:=public.relations_execute('questionnaire.create','{"name":"Verification feedback","ratingPrompt":"How satisfied were you?","feedbackPrompt":"What could we improve?"}');
 perform public.relations_execute('survey.record',jsonb_build_object('customerId',customer,'ticketId',ticket,
   'questionnaireId',questionnaire,'rating',5,'feedback','Verified'));
 assert (public.relations_dashboard()->>'resolved_complaints')::integer=1;
 assert (public.relations_dashboard()->>'escalated_complaints')::integer=1;
 assert (public.relations_dashboard()->>'satisfaction')::numeric=5;
 perform public.relations_execute('ticket.status',jsonb_build_object('id',ticket,'revision',5,'status','open',
   'notes','Additional request','resolutionDueAt',clock_timestamp()+interval '1 day'));
 assert (select status='open' and cycle=2 and assignee_id is null from public.relations_tickets where id=ticket);
 assert exists(select 1 from public.relations_ticket_history where ticket_id=ticket and status='resolved' and notes='Verified resolution');
end;
$$;
rollback;
