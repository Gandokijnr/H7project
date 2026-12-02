create function erp_private.sales_log(lead_key uuid, event_kind text, message text, metadata jsonb default null, workflow_key uuid default null)
returns void language plpgsql security definer set search_path='' as $$
begin
 insert into public.sales_activity(lead_id,original_lead_id,actor_id,kind,body,details)
 values(lead_key,lead_key,auth.uid(),event_kind,message,metadata);
 perform erp_private.audit('sales.'||event_kind,'sales_lead',lead_key,null,metadata,workflow_key);
end;
$$;

create function public.sales_authorize(action_name text,payload jsonb)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare l public.sales_leads; c uuid; i uuid;
begin
 if not erp_private.active_staff() then return false; end if;
 if action_name in ('criteria.save','settings.save','forecast.save') then return erp_private.sales_permission('sales.manage',null); end if;
 if action_name='lead.create' then return erp_private.sales_permission('sales.create',(payload->>'projectId')::uuid); end if;
 if action_name like 'inspection.%' and action_name<>'inspection.book' then
   select lead_id into i from public.sales_inspections where id=(payload->>'id')::uuid;
 elsif action_name='customer.link' then
   select lead_id into i from public.sales_customers where id=(payload->>'id')::uuid;
 else
   i := (payload->>'id')::uuid;
 end if;
 select * into l from public.sales_leads where id=i and merged_into is null;
 if not found or not erp_private.sales_visible(i) then return false; end if;
 if action_name in ('lead.assign','lead.merge','customer.link') then
   if not erp_private.sales_permission('sales.manage',l.project_id) then return false; end if;
   if action_name='lead.merge' then
     select project_id into c from public.sales_leads where id=(payload->>'sourceId')::uuid and merged_into is null;
     return found and erp_private.sales_permission('sales.manage',c);
   end if;
   return true;
 end if;
 if action_name not in ('lead.edit','lead.activity','lead.stage','lead.qualify','lead.offer','lead.convert',
   'inspection.book','inspection.reschedule','inspection.cancel','inspection.finish') then return false; end if;
 if action_name='lead.edit' and l.project_id is distinct from (payload->>'projectId')::uuid
   and not erp_private.sales_permission('sales.manage',(payload->>'projectId')::uuid) then return false; end if;
 return erp_private.sales_permission('sales.manage',l.project_id)
   or erp_private.sales_permission('sales.edit',l.project_id,l.representative_id);
end;
$$;

create function erp_private.sales_set_stage(l public.sales_leads, next_stage text, reason text)
returns void language plpgsql security definer set search_path='' as $$
begin
 update public.sales_leads set stage=next_stage,stage_at=clock_timestamp() where id=l.id;
 perform erp_private.sales_log(l.id,'stage',reason,jsonb_build_object('from',l.stage,'to',next_stage));
end;
$$;

create function public.sales_execute(action_name text,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 target uuid:=(payload->>'id')::uuid;
 project_key uuid:=(payload->>'projectId')::uuid;
 unit_key uuid:=(payload->>'unitId')::uuid;
 type_key uuid:=(payload->>'propertyTypeId')::uuid;
 rep uuid:=(payload->>'representativeId')::uuid;
 amount numeric:=(payload->>'budget')::numeric;
 estimate numeric:=(payload->>'estimatedValue')::numeric;
 l public.sales_leads;
 saved public.sales_leads;
 source_lead public.sales_leads;
 inspection public.sales_inspections;
 offer_version uuid;
 workflow_key uuid;
 reference_key uuid;
 task_key uuid;
 reminder_key uuid;
 scheduled timestamptz:=(payload->>'scheduledAt')::timestamptz;
 assigned_time timestamptz;
 stage_next text:=payload->>'stage';
 reason text:=nullif(btrim(payload->>'reason'),'');
 criteria uuid[];
 points integer;
 phase_order text[]:=array['lead_generated','contacted','inspection_booked','inspection_conducted','qualified','offer_letter','payment'];
begin
 if not public.sales_authorize(action_name,payload) then raise insufficient_privilege; end if;
 perform pg_advisory_xact_lock_shared(70101);
 perform pg_advisory_xact_lock(70103);
 if not public.sales_authorize(action_name,payload) then raise insufficient_privilege; end if;
 if action_name='criteria.save' then
   if target is null then insert into public.sales_criteria(name,points,active)
     values(btrim(payload->>'name'),(payload->>'points')::integer,(payload->>'active')::boolean) returning id into target;
   else update public.sales_criteria set name=btrim(payload->>'name'),points=(payload->>'points')::integer,
     active=(payload->>'active')::boolean where id=target; if not found then raise no_data_found; end if; end if;
   perform erp_private.audit(action_name,'sales_criterion',target);
   return target;
 elsif action_name='settings.save' then
   offer_version := (payload->>'versionId')::uuid;
   if offer_version is not null and not exists(select 1 from public.workflow_versions v join public.workflow_definitions d on d.id=v.definition_id
     where v.id=offer_version and (d.department_id is null or d.department_id=(select id from erp_private.sales_department))) then raise check_violation; end if;
   update public.sales_settings set qualification_threshold=(payload->>'threshold')::integer,offer_version_id=offer_version where id;
   perform erp_private.audit(action_name,'sales_settings',null);
   return null;
 elsif action_name='forecast.save' then
   update public.sales_forecast_probabilities set probability=(payload->>'probability')::integer where stage=stage_next;
   if not found then raise no_data_found; end if;
   perform erp_private.audit(action_name,'sales_settings',null,null,jsonb_build_object('stage',stage_next,'probability',(payload->>'probability')::integer));
   return null;
 end if;

 if action_name like 'inspection.%' and action_name<>'inspection.book' then
   select * into strict inspection from public.sales_inspections where id=target;
   select * into strict l from public.sales_leads where id=inspection.lead_id;
 elsif action_name='customer.link' then
   select s.* into strict l from public.sales_customers c join public.sales_leads s on s.id=c.lead_id where c.id=target;
 elsif target is not null then select * into strict l from public.sales_leads where id=target; end if;
 select id into reference_key from public.record_references where record_type='sales_lead' and record_id=l.id;

 if action_name in ('lead.create','lead.edit') then
   if amount is distinct from trunc(amount,2) or estimate is distinct from trunc(estimate,2) then raise check_violation; end if;
   if project_key is not null and not erp_private.projects_read(project_key) and project_key is distinct from l.project_id
     then raise insufficient_privilege; end if;
   if unit_key is not null and unit_key is distinct from l.unit_id and not erp_private.inventory_read(project_key)
     then raise insufficient_privilege; end if;
   if unit_key is not null and not exists(select 1 from public.property_units where id=unit_key and project_id=project_key
     and (type_key is null or property_type_id=type_key)) then raise check_violation; end if;
   if action_name='lead.create' then
     insert into public.sales_leads(full_name,phone,email,source,project_id,property_type_id,unit_id,budget,estimated_value,follow_up_at,notes)
     values(btrim(payload->>'fullName'),nullif(btrim(payload->>'phone'),''),nullif(btrim(payload->>'email'),''),payload->>'source',
       project_key,type_key,unit_key,amount,estimate,(payload->>'followUpAt')::timestamptz,payload->>'notes') returning * into saved;
     insert into public.record_references(record_type,record_id,department_id,project_id)
     values('sales_lead',saved.id,(select id from erp_private.sales_department),project_key);
   else
     if project_key is distinct from l.project_id and (l.stage<>'lead_generated' or exists(select 1 from public.sales_inspections where lead_id=l.id))
       then raise check_violation; end if;
     update public.sales_leads set full_name=btrim(payload->>'fullName'),phone=nullif(btrim(payload->>'phone'),''),
       email=nullif(btrim(payload->>'email'),''),source=payload->>'source',project_id=project_key,property_type_id=type_key,
       unit_id=unit_key,budget=amount,estimated_value=estimate,follow_up_at=(payload->>'followUpAt')::timestamptz,notes=payload->>'notes'
       where id=l.id returning * into saved;
     update public.record_references set project_id=project_key where id=reference_key;
   end if;
   if exists(select 1 from public.sales_leads s where s.id<>saved.id and s.merged_into is distinct from saved.id
       and (s.phone_key=saved.phone_key or s.email_key=saved.email_key)) then raise unique_violation; end if;
   perform erp_private.sales_log(saved.id,case when l.id is null then 'created' else 'follow_up' end,
     case when l.id is null then 'Lead registered' else 'Lead details updated' end);
   return saved.id;
 elsif action_name='lead.assign' then
   if rep is not null and not exists(select 1 from public.staff_profiles where id=rep and active) then raise check_violation; end if;
   select * into inspection from public.sales_inspections where lead_id=l.id and status='booked';
   if inspection.id is not null and rep is null then raise check_violation; end if;
   update public.sales_leads set representative_id=rep where id=l.id;
   perform erp_private.sales_log(l.id,'assignment','Lead assignment changed',jsonb_build_object('previous_id',l.representative_id,'representative_id',rep));
   if rep is not null and rep is distinct from l.representative_id then
      insert into public.notifications(recipient_id,kind,reference_id) values(rep,'lead_assigned',reference_key);
      if inspection.id is not null then
        update public.sales_inspections set representative_id=rep where id=inspection.id;
        update public.tasks set assignee_id=rep where id=inspection.task_id;
        update public.notifications set recipient_id=rep,read_at=null where id=inspection.reminder_id;
        insert into public.notifications(recipient_id,kind,task_id,reference_id)
          values(rep,'task_assigned',inspection.task_id,reference_key);
      end if;
   end if;
 elsif action_name='lead.activity' then
   if payload->>'kind' not in ('call','whatsapp','email','meeting','inspection','follow_up') then raise check_violation; end if;
   perform erp_private.sales_log(l.id,payload->>'kind',payload->>'body');
   if payload->>'kind' in ('call','whatsapp','email','meeting') then
     update public.sales_leads set last_contacted_at=clock_timestamp() where id=l.id;
   end if;
 elsif action_name='lead.stage' then
   if stage_next is null or l.stage='payment' or stage_next='payment' or stage_next=l.stage then raise check_violation; end if;
   if stage_next='contacted' and l.stage='lead_generated' and l.last_contacted_at is not null then
     reason:=coalesce(reason,'Contact recorded');
   elsif stage_next='offer_letter' and l.stage='qualified' and exists(
     select 1 from public.sales_offers o join public.workflow_instances w on w.id=o.workflow_id
     where o.lead_id=l.id and (w.status='approved' or (w.status='completed' and exists(
       select 1 from public.workflow_history h where h.instance_id=w.id and h.status='approved')))) then
     reason:=coalesce(reason,'Offer approved');
   elsif stage_next in ('lead_generated','contacted','inspection_conducted') and reason is not null
      and (array_position(phase_order,stage_next)<array_position(phase_order,l.stage) or l.stage='not_qualified')
      and (stage_next<>'inspection_conducted' or exists(select 1 from public.sales_inspections where lead_id=l.id and status='conducted'))
      and not exists(select 1 from public.sales_inspections where lead_id=l.id and status='booked')
      and not exists(select 1 from public.sales_offers o join public.workflow_instances w on w.id=o.workflow_id
        where o.lead_id=l.id and w.status in ('draft','submitted','pending_approval','approved')) then null;
   else raise check_violation; end if;
   perform erp_private.sales_set_stage(l,stage_next,reason);
 elsif action_name='lead.qualify' then
   if l.stage<>'inspection_conducted' or stage_next is null or stage_next not in ('qualified','not_qualified') then raise check_violation; end if;
   select coalesce(array_agg(distinct value::uuid),array[]::uuid[]) into criteria from jsonb_array_elements_text(payload->'criterionIds');
   select coalesce(sum(c.points),0) into points from public.sales_criteria c where c.id=any(criteria) and c.active;
   if cardinality(criteria)<>(select count(*) from public.sales_criteria where id=any(criteria) and active)
     or (stage_next='qualified' and points<(select qualification_threshold from public.sales_settings where id))
     or (stage_next='not_qualified' and reason is null) then raise check_violation; end if;
   update public.sales_leads set score=points,criterion_ids=criteria where id=l.id;
   perform erp_private.sales_log(l.id,'qualification','Qualification assessed',jsonb_build_object('score',points,'criteria',criteria));
   perform erp_private.sales_set_stage(l,stage_next,coalesce(reason,'Qualification threshold met'));
 elsif action_name='lead.merge' then
   select * into strict source_lead from public.sales_leads where id=(payload->>'sourceId')::uuid;
   if source_lead.id=l.id or source_lead.stage in ('offer_letter','payment')
     or exists(select 1 from public.sales_customers where lead_id=source_lead.id)
     or exists(select 1 from public.sales_offers where lead_id=source_lead.id)
     or exists(select 1 from public.sales_inspections where lead_id=source_lead.id and status='booked')
     or reason is null then raise check_violation; end if;
   update public.sales_activity set lead_id=l.id where lead_id=source_lead.id;
   update public.sales_inspections set lead_id=l.id where lead_id=source_lead.id;
   update public.sales_leads set merged_into=l.id where id=source_lead.id or merged_into=source_lead.id;
   update public.sales_leads set last_contacted_at=greatest(last_contacted_at,source_lead.last_contacted_at)
     where id=l.id;
   if nullif(btrim(source_lead.notes),'') is not null then
     insert into public.sales_activity(lead_id,original_lead_id,actor_id,kind,body)
       values(l.id,source_lead.id,auth.uid(),'follow_up',source_lead.notes);
   end if;
   perform erp_private.sales_log(l.id,'merge',reason,jsonb_build_object('source_id',source_lead.id));
 elsif action_name='lead.offer' then
   if l.stage<>'qualified' or not erp_private.inventory_read(l.project_id)
     or not exists(select 1 from public.property_units u join public.projects p on p.id=u.project_id
       where u.id=unit_key and u.project_id=l.project_id and p.status='active' and u.status in ('available','reserved'))
     or exists(select 1 from public.sales_offers o join public.workflow_instances w on w.id=o.workflow_id
       where o.lead_id=l.id and (w.status in ('draft','submitted','pending_approval','approved') or
         (w.status='completed' and exists(select 1 from public.workflow_history h where h.instance_id=w.id and h.status='approved'))))
     then raise check_violation; end if;
   select offer_version_id into offer_version from public.sales_settings where id;
   if offer_version is null then raise check_violation; end if;
   workflow_key:=erp_private.workflow_command('workflow.create',jsonb_build_object('title',
     'Sales offer review · '||(select reference from public.property_units where id=unit_key),
     'versionId',offer_version,'referenceId',reference_key));
   perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',workflow_key,'revision',0));
   perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',workflow_key,'revision',1));
   insert into public.sales_offers(lead_id,unit_id,workflow_id) values(l.id,unit_key,workflow_key) returning id into target;
   perform erp_private.sales_log(l.id,'offer','Offer submitted for approval',jsonb_build_object('offer_id',target,'unit_id',unit_key),workflow_key);
 elsif action_name='lead.convert' then
   if l.stage not in ('qualified','offer_letter','payment') then raise check_violation; end if;
   select id into target from public.sales_customers where lead_id=l.id;
   if found then return target; end if;
   insert into public.sales_customers(lead_id,full_name,phone,email)
     values(l.id,l.full_name,l.phone,l.email) returning id into target;
   perform erp_private.sales_log(l.id,'conversion','Prospect converted to a customer',jsonb_build_object('customer_id',target));
 elsif action_name='customer.link' then
   if not exists(select 1 from public.property_units u where u.id=unit_key and erp_private.inventory_read(u.project_id))
   then raise insufficient_privilege; end if;
   insert into public.sales_customer_properties(customer_id,unit_id) values(target,unit_key) on conflict do nothing;
   if found then perform erp_private.sales_log(l.id,'conversion','Property linked to customer',jsonb_build_object('customer_id',target,'unit_id',unit_key)); end if;
 elsif action_name='inspection.book' then
   if l.stage<>'contacted' or l.project_id is null or not exists(select 1 from public.projects where id=l.project_id and status='active')
     or l.representative_id is null or not exists(select 1 from public.staff_profiles where id=l.representative_id and active)
     or scheduled is null or scheduled<=clock_timestamp() then raise check_violation; end if;
   insert into public.tasks(title,assignee_id,created_by,department_id,project_id,reference_id,priority,due_on)
     values('Conduct sales inspection',l.representative_id,auth.uid(),(select id from erp_private.sales_department),l.project_id,
       reference_key,'normal',(scheduled at time zone 'Africa/Lagos')::date) returning id into task_key;
   insert into public.notifications(recipient_id,kind,task_id,reference_id) values(l.representative_id,'task_assigned',task_key,reference_key);
   assigned_time:=greatest(now(),scheduled-interval '1 day');
   insert into public.notifications(recipient_id,kind,task_id,reference_id,deliver_at)
     values(l.representative_id,'inspection_reminder',task_key,reference_key,assigned_time) returning id into reminder_key;
   insert into public.sales_inspections(lead_id,project_id,representative_id,scheduled_at,task_id,reminder_id)
     values(l.id,l.project_id,l.representative_id,scheduled,task_key,reminder_key) returning id into target;
   perform erp_private.sales_log(l.id,'inspection','Inspection booked',jsonb_build_object('inspection_id',target,'scheduled_at',scheduled));
   perform erp_private.sales_set_stage(l,'inspection_booked','Inspection booked');
 elsif action_name in ('inspection.reschedule','inspection.cancel','inspection.finish') then
   if inspection.status<>'booked' or l.stage<>'inspection_booked' then raise check_violation; end if;
   if action_name='inspection.reschedule' then
     if scheduled is null or scheduled<=clock_timestamp() or not exists(select 1 from public.projects where id=inspection.project_id and status='active')
       then raise check_violation; end if;
     update public.sales_inspections set scheduled_at=scheduled where id=target;
     update public.tasks set due_on=(scheduled at time zone 'Africa/Lagos')::date where id=inspection.task_id;
     update public.notifications set deliver_at=greatest(now(),scheduled-interval '1 day'),read_at=null where id=inspection.reminder_id;
     perform erp_private.sales_log(l.id,'inspection','Inspection rescheduled',jsonb_build_object('inspection_id',target,'scheduled_at',scheduled));
   else
     if action_name='inspection.cancel' then
       if reason is null then raise check_violation; end if;
       stage_next:='cancelled';
     else
       if inspection.scheduled_at>clock_timestamp() or nullif(btrim(payload->>'outcome'),'') is null
         or (payload->>'attended') is null then raise check_violation; end if;
       stage_next:=case when (payload->>'attended')::boolean then 'conducted' else 'no_show' end;
       reason:=case when stage_next='conducted' then 'Attendance confirmed' else 'Prospect did not attend' end;
     end if;
     update public.sales_inspections set status=stage_next,
       attended=case when stage_next<>'cancelled' then (payload->>'attended')::boolean end,
       outcome=payload->>'outcome',follow_up_notes=coalesce(payload->>'followUpNotes',case when stage_next='cancelled' then reason end)
       where id=target;
     update public.tasks set status='completed' where id=inspection.task_id and status in ('open','in_progress');
     update public.notifications set read_at=now() where id=inspection.reminder_id;
     perform erp_private.sales_log(l.id,'inspection',reason,jsonb_build_object('inspection_id',target,'status',stage_next));
     perform erp_private.sales_set_stage(l,case when stage_next='conducted' then 'inspection_conducted' else 'contacted' end,reason);
   end if;
 end if;
 return target;
end;
$$;

create function public.sales_import(rows jsonb)
returns integer language plpgsql security definer set search_path='' as $$
declare entry jsonb; imported integer:=0;
begin
 if jsonb_typeof(rows) is distinct from 'array' or jsonb_array_length(rows) not between 1 and 250 then raise invalid_parameter_value; end if;
 for entry in select value from jsonb_array_elements(rows) loop
   perform public.sales_execute('lead.create',entry);
   imported:=imported+1;
 end loop;
 return imported;
end;
$$;

revoke all on function erp_private.sales_log(uuid,text,text,jsonb,uuid),erp_private.sales_set_stage(public.sales_leads,text,text)
 from public,anon,authenticated;
revoke all on function public.sales_authorize(text,jsonb),public.sales_execute(text,jsonb),public.sales_import(jsonb)
 from public,anon,authenticated;
grant execute on function public.sales_authorize(text,jsonb),public.sales_execute(text,jsonb),public.sales_import(jsonb) to authenticated;
