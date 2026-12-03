create function erp_private.relations_profile_has(permission text,customer_key uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.sales_customers c join public.sales_leads l on l.id=c.lead_id
 where c.id=customer_key and erp_private.relations_has(permission,c.id,
   (select id from erp_private.relations_department),l.project_id,null));
$$;
revoke all on function erp_private.relations_profile_has(text,uuid) from public,anon,authenticated;
grant execute on function erp_private.relations_profile_has(text,uuid) to authenticated;
alter policy relations_comms_read on public.relations_communications using(
 erp_private.relations_profile_has('relations.view',customer_id) and
 (visibility='customer' or erp_private.relations_profile_has('relations.internal',customer_id)));

create function public.relations_customers()
returns table(id uuid, full_name text, officer_id uuid, phone text, email text)
language sql stable security definer set search_path='' as $$
 select c.id,c.full_name,o.staff_id,
   case when erp_private.relations_profile_has('relations.view',c.id) then c.phone end,
   case when erp_private.relations_profile_has('relations.view',c.id) then c.email end
 from public.sales_customers c
 left join public.relations_officers o on o.customer_id=c.id
 where erp_private.relations_customer_has('relations.view',c.id) order by c.full_name,c.id;
$$;

create function erp_private.relations_escalate(t public.relations_tickets, reason_value text, selected_rule uuid default null)
returns integer language plpgsql security definer set search_path='' as $$
declare rule public.relations_rules; escalation_key uuid; workflow_key uuid; sent integer:=0;
begin
 for rule in select r.* from public.relations_rules r
  join public.staff_profiles p on p.id=r.supervisor_id and p.active
  where r.active and (r.priority is null or r.priority=t.priority)
    and (r.category_id is null or r.category_id=t.category_id)
    and (r.department_id is null or r.department_id=t.department_id)
    and (case when selected_rule is null then r.deadline=reason_value else r.id=selected_rule end)
 loop
   insert into public.relations_escalations(ticket_id,cycle,reason,recipient_id,actor_id)
     values(t.id,t.cycle,reason_value,rule.supervisor_id,auth.uid())
     on conflict do nothing returning id into escalation_key;
   if escalation_key is null then continue; end if;
   workflow_key:=null;
   if selected_rule is not null and rule.workflow_version_id is not null then
     workflow_key:=erp_private.workflow_command('workflow.create',jsonb_build_object(
       'title','Client Relations escalation '||t.reference,'versionId',rule.workflow_version_id,'referenceId',t.reference_id));
     perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',workflow_key,'revision',0));
     perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',workflow_key,'revision',1));
     update public.relations_escalations set workflow_id=workflow_key where id=escalation_key;
   end if;
   insert into public.notifications(recipient_id,kind,reference_id,workflow_id)
     values(rule.supervisor_id,'relations_escalation',t.reference_id,workflow_key);
   perform erp_private.audit('relations.escalated','relations_ticket',t.id,null,
     jsonb_build_object('reason',reason_value,'recipient_id',rule.supervisor_id,'rule_id',rule.id),workflow_key);
   sent:=sent+1;
 end loop;
 return sent;
end;
$$;

create function public.relations_escalate_due()
returns integer language plpgsql security definer set search_path='' as $$
declare t public.relations_tickets; sent integer:=0; checked_at timestamptz:=clock_timestamp();
begin
 for t in select ticket.* from public.relations_tickets ticket
   where ticket.status not in ('resolved','closed') and exists(
    select 1 from public.relations_rules r join public.staff_profiles p on p.id=r.supervisor_id and p.active
    where r.active and (r.priority is null or r.priority=ticket.priority)
      and (r.category_id is null or r.category_id=ticket.category_id)
      and (r.department_id is null or r.department_id=ticket.department_id)
      and ((r.deadline='response' and ticket.responded_at is null and ticket.response_due_at<=checked_at)
        or (r.deadline='resolution' and ticket.resolution_due_at<=checked_at))
      and not exists(select 1 from public.relations_escalations e
        where e.ticket_id=ticket.id and e.cycle=ticket.cycle and e.reason=r.deadline and e.recipient_id=r.supervisor_id))
   order by ticket.resolution_due_at,ticket.id limit 200 for update of ticket skip locked
 loop
   if t.responded_at is null and t.response_due_at<=checked_at then
     sent:=sent+erp_private.relations_escalate(t,'response');
   end if;
   if t.resolution_due_at<=checked_at then
     sent:=sent+erp_private.relations_escalate(t,'resolution');
   end if;
 end loop;
 return sent;
end;
$$;

create function public.relations_execute(action_name text,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 target uuid:=(payload->>'id')::uuid;
 customer_key uuid:=(payload->>'customerId')::uuid;
 person uuid:=(payload->>'staffId')::uuid;
 department_key uuid:=(payload->>'departmentId')::uuid;
 project_key uuid:=(payload->>'projectId')::uuid;
 unit_key uuid:=(payload->>'unitId')::uuid;
 category_key uuid:=(payload->>'categoryId')::uuid;
 ticket_key uuid:=(payload->>'ticketId')::uuid;
 communication_key uuid:=(payload->>'communicationId')::uuid;
 purchase_key uuid:=(payload->>'purchaseId')::uuid;
 document_key uuid:=(payload->>'documentId')::uuid;
 response_due timestamptz:=(payload->>'responseDueAt')::timestamptz;
 resolution_due timestamptz:=(payload->>'resolutionDueAt')::timestamptz;
 next_status text:=payload->>'status';
 reason_text text:=nullif(btrim(payload->>'notes'),'');
 visibility_value text:=payload->>'visibility';
 task_key uuid;
 ref uuid;
 t public.relations_tickets;
begin
 perform pg_advisory_xact_lock_shared(70101);
 if not erp_private.active_staff() then raise insufficient_privilege; end if;
 if action_name in ('category.create','questionnaire.create','rule.create','rule.disable') then
   if not erp_private.has_permission('relations.manage') then raise insufficient_privilege; end if;
   if action_name='category.create' then
     insert into public.relations_categories(name) values(btrim(payload->>'name')) returning id into target;
   elsif action_name='questionnaire.create' then
     insert into public.relations_questionnaires(name,rating_prompt,feedback_prompt)
     values(btrim(payload->>'name'),btrim(payload->>'ratingPrompt'),btrim(payload->>'feedbackPrompt')) returning id into target;
   elsif action_name='rule.disable' then
     update public.relations_rules set active=false where id=target;
     if not found then raise no_data_found; end if;
   else
     if not exists(select 1 from public.staff_profiles where id=person and active) then raise check_violation; end if;
     insert into public.relations_rules(priority,category_id,department_id,deadline,supervisor_id,workflow_version_id)
     values(payload->>'priority',category_key,department_key,payload->>'deadline',person,(payload->>'versionId')::uuid)
     returning id into target;
   end if;
 elsif action_name='officer.assign' then
   if not erp_private.relations_profile_has('relations.manage',customer_key) then raise insufficient_privilege; end if;
   if not exists(select 1 from public.staff_profiles where id=person and active) then raise check_violation; end if;
   insert into public.relations_officers(customer_id,staff_id) values(customer_key,person)
     on conflict(customer_id) do update set staff_id=excluded.staff_id;
   target:=customer_key;
 elsif action_name='communication.record' then
   if not erp_private.relations_profile_has('relations.edit',customer_key)
     or (visibility_value='internal' and not erp_private.relations_profile_has('relations.internal',customer_key))
     then raise insufficient_privilege; end if;
   if document_key is not null and not exists(select 1 from public.admin_documents d
     where d.id=document_key and d.customer_id=customer_key and d.status in ('issued','archived')
       and erp_private.admin_document_access(d.customer_id,d.project_id)) then raise insufficient_privilege; end if;
   if document_key is not null and visibility_value<>'internal' then raise check_violation; end if;
   insert into public.relations_communications(customer_id,category_id,channel,visibility,body,occurred_at,recorded_by,document_id)
     values(customer_key,category_key,payload->>'channel',visibility_value,btrim(payload->>'body'),
       (payload->>'occurredAt')::timestamptz,auth.uid(),document_key) returning id into target;
 elsif action_name='survey.record' then
   if not erp_private.relations_profile_has('relations.edit',customer_key) then raise insufficient_privilege; end if;
   if ticket_key is not null and not exists(select 1 from public.relations_tickets x
       where x.id=ticket_key and x.customer_id=customer_key and x.status in ('resolved','closed') and erp_private.relations_ticket_visible(x))
     or communication_key is not null and not exists(select 1 from public.relations_communications c
       where c.id=communication_key and c.customer_id=customer_key and c.visibility='customer')
     or purchase_key is not null and not exists(select 1 from public.finance_purchases p
       where p.id=purchase_key and p.customer_id=customer_key and p.status='active'
         and erp_private.finance_can_read(p.id) and erp_private.finance_net(p.id)>=p.agreed_price-p.discount)
     then raise check_violation; end if;
   insert into public.relations_surveys(questionnaire_id,customer_id,ticket_id,communication_id,purchase_id,rating,feedback,recorded_by)
     values((payload->>'questionnaireId')::uuid,customer_key,ticket_key,communication_key,purchase_key,
       (payload->>'rating')::smallint,payload->>'feedback',auth.uid()) returning id into target;
 elsif action_name='ticket.create' then
   if not erp_private.relations_profile_has('relations.edit',customer_key) then raise insufficient_privilege; end if;
   department_key:=coalesce(department_key,(select id from erp_private.relations_department));
   if unit_key is not null then
     select u.project_id into strict project_key from public.property_units u
       join public.sales_customer_properties c on c.unit_id=u.id where c.customer_id=customer_key and u.id=unit_key;
   end if;
   if not erp_private.relations_has('relations.edit',customer_key,department_key,project_key,null)
     and not erp_private.has_permission('relations.manage') then raise insufficient_privilege; end if;
   if project_key is not null and not exists(select 1 from public.sales_customers c join public.sales_leads l on l.id=c.lead_id
       where c.id=customer_key and l.project_id=project_key)
     and not exists(select 1 from public.sales_customer_properties p join public.property_units u on u.id=p.unit_id
       where p.customer_id=customer_key and u.project_id=project_key) then raise check_violation; end if;
   if resolution_due is null or resolution_due<=clock_timestamp() or response_due>resolution_due or response_due<=clock_timestamp()
     or not exists(select 1 from public.relations_categories where id=category_key and active) then raise check_violation; end if;
   insert into public.relations_tickets(customer_id,project_id,unit_id,kind,category_id,description,priority,department_id,
       response_due_at,resolution_due_at,created_by)
     values(customer_key,project_key,unit_key,payload->>'kind',category_key,btrim(payload->>'description'),
       payload->>'priority',department_key,response_due,resolution_due,auth.uid()) returning id into target;
   insert into public.record_references(record_type,record_id,department_id,project_id)
     values('relations_ticket',target,department_key,project_key) returning id into ref;
   update public.relations_tickets set reference_id=ref where id=target;
 elsif action_name in ('ticket.assign','ticket.status','ticket.escalate','ticket.attach') then
   select * into strict t from public.relations_tickets where id=target for update;
   if not erp_private.relations_has(case when action_name in ('ticket.assign','ticket.escalate') then 'relations.manage'
       else 'relations.edit' end,t.customer_id,t.department_id,t.project_id,t.assignee_id) then raise insufficient_privilege; end if;
   if (payload->>'revision')::integer is distinct from t.revision then raise check_violation; end if;
   if action_name='ticket.assign' then
     if t.status not in ('open','assigned','in_progress') or not erp_private.relations_has('relations.manage',t.customer_id,department_key,t.project_id,null)
       or not exists(select 1 from public.staff_profiles where id=person and active and department_id=department_key)
       then raise check_violation; end if;
     if t.task_id is not null then update public.tasks set status='archived' where id=t.task_id; end if;
     insert into public.tasks(title,assignee_id,created_by,department_id,project_id,reference_id,priority,due_on)
       values('Respond to '||t.reference,person,auth.uid(),department_key,t.project_id,t.reference_id,t.priority,
         (t.resolution_due_at at time zone 'Africa/Lagos')::date) returning id into task_key;
     update public.record_references set department_id=department_key where id=t.reference_id;
     update public.relations_tickets set department_id=department_key,assignee_id=person,task_id=task_key,
       status='assigned',revision=revision+1 where id=t.id;
     insert into public.notifications(recipient_id,kind,task_id,reference_id) values(person,'task_assigned',task_key,t.reference_id);
   elsif action_name='ticket.status' then
     if not coalesce((t.status='assigned' and next_status='in_progress')
       or (t.status='in_progress' and next_status='resolved' and reason_text is not null)
       or (t.status='resolved' and next_status='closed')
       or (t.status in ('resolved','closed') and next_status='open' and reason_text is not null
         and resolution_due>clock_timestamp() and (response_due is null or response_due between clock_timestamp() and resolution_due)),false)
       then raise check_violation; end if;
     update public.relations_tickets set status=next_status,revision=revision+1,
       assignee_id=case when next_status<>'open' then t.assignee_id end,
       task_id=case when next_status<>'open' then t.task_id end,
       cycle=t.cycle+case when next_status='open' then 1 else 0 end,
       cycle_started_at=case when next_status='open' then clock_timestamp() else t.cycle_started_at end,
       response_due_at=case when next_status='open' then response_due else t.response_due_at end,
       resolution_due_at=case when next_status='open' then resolution_due else t.resolution_due_at end,
       responded_at=case when next_status='open' then null when next_status='in_progress' then coalesce(t.responded_at,clock_timestamp()) else t.responded_at end,
       resolved_at=case when next_status='open' then null when next_status='resolved' then clock_timestamp() else t.resolved_at end,
       resolution=case when next_status='open' then null when next_status='resolved' then reason_text else t.resolution end
       where id=t.id;
     if next_status in ('in_progress','resolved') then
       update public.tasks set status=case when next_status='resolved' then 'completed' else 'in_progress' end where id=t.task_id and status in ('open','in_progress');
     end if;
   elsif action_name='ticket.escalate' then
     if t.status in ('resolved','closed') or payload->>'ruleId' is null
       or erp_private.relations_escalate(t,'manual',(payload->>'ruleId')::uuid)=0 then raise check_violation; end if;
     update public.relations_tickets set revision=revision+1 where id=t.id;
   else
     if not exists(select 1 from public.admin_documents d where d.id=document_key and d.customer_id=t.customer_id
       and d.status in ('issued','archived') and erp_private.admin_document_access(d.customer_id,d.project_id))
       then raise insufficient_privilege; end if;
     insert into public.relations_ticket_documents(ticket_id,document_id) values(t.id,document_key);
     update public.relations_tickets set revision=revision+1 where id=t.id;
   end if;
 else raise invalid_parameter_value;
 end if;
 if action_name in ('ticket.create','ticket.assign','ticket.status') then
   insert into public.relations_ticket_history(ticket_id,revision,status,notes,actor_id)
     select id,revision,status,case when action_name='ticket.status' then reason_text end,auth.uid()
     from public.relations_tickets where id=target;
 end if;
 perform erp_private.audit('relations.'||action_name,case when action_name like 'ticket.%' then 'relations_ticket' else 'relations' end,
   target,case when t.id is not null then jsonb_build_object('status',t.status,'revision',t.revision) end,
   case when action_name='ticket.status' then jsonb_build_object('status',next_status) end);
 return target;
end;
$$;

create table public.relations_ticket_documents(
 ticket_id uuid not null references public.relations_tickets(id),
 document_id uuid not null references public.admin_documents(id),
 primary key(ticket_id,document_id)
);
alter table public.relations_ticket_documents enable row level security;
create policy relations_ticket_documents_read on public.relations_ticket_documents for select to authenticated using(
 exists(select 1 from public.relations_tickets t where t.id=ticket_id)
 and exists(select 1 from public.admin_documents d where d.id=document_id));
revoke all on public.relations_ticket_documents from public,anon,authenticated;
grant select on public.relations_ticket_documents to authenticated;

create function public.relations_properties(customer_key uuid)
returns table(id uuid, reference text, project_id uuid, project_name text, status text)
language sql stable security definer set search_path='' as $$
 select u.id,u.reference,p.id,p.name,u.status from public.sales_customer_properties link
 join public.property_units u on u.id=link.unit_id join public.projects p on p.id=u.project_id
 where link.customer_id=customer_key and erp_private.relations_has('relations.view',customer_key,
   (select id from erp_private.relations_department),p.id,null)
 order by u.reference;
$$;

create function public.relations_dashboard()
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
 'open_complaints',count(*) filter(where kind='complaint' and status not in ('resolved','closed')),
 'unassigned',count(*) filter(where assignee_id is null and status='open'),
 'overdue',count(*) filter(where status not in ('resolved','closed') and
    (resolution_due_at<=now() or (responded_at is null and response_due_at<=now()))),
 'resolved_complaints',count(*) filter(where kind='complaint' and status in ('resolved','closed')),
 'escalated_complaints',count(*) filter(where kind='complaint' and exists(
    select 1 from public.relations_escalations e where e.ticket_id=t.id)),
 'response_hours',round(avg(extract(epoch from (responded_at-cycle_started_at))/3600),2),
 'resolution_hours',round(avg(extract(epoch from (resolved_at-cycle_started_at))/3600),2),
 'satisfaction', (select round(avg(rating),2) from public.relations_surveys)
 ) from public.relations_tickets t;
$$;

revoke all on function erp_private.relations_escalate(public.relations_tickets,text,uuid) from public,anon,authenticated;
revoke all on function public.relations_escalate_due(),public.relations_execute(text,jsonb),public.relations_customers(),
 public.relations_properties(uuid),public.relations_dashboard() from public,anon,authenticated;
grant execute on function public.relations_escalate_due() to service_role;
grant execute on function public.relations_execute(text,jsonb),public.relations_customers(),
 public.relations_properties(uuid),public.relations_dashboard() to authenticated;

do $$
begin
 if to_regprocedure('cron.schedule(text,text,text)') is not null then
   execute 'select cron.schedule($1,$2,$3)' using
     'hall7-relations-escalation','*/5 * * * *','select public.relations_escalate_due()';
 end if;
end;
$$;
