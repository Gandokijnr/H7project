create table public.construction_update_purchases(
 submission_id uuid not null references public.construction_submissions(id),
 purchase_id uuid not null references public.finance_purchases(id),
 primary key(submission_id,purchase_id)
);
alter table public.construction_update_purchases enable row level security;
create policy construction_update_links_read on public.construction_update_purchases for select to authenticated using(
 exists(select 1 from public.construction_submissions s where s.id=submission_id) and erp_private.finance_can_read(purchase_id));
revoke all on public.construction_update_purchases from public,anon,authenticated;
grant select on public.construction_update_purchases to authenticated;

create function erp_private.construction_check_file(file_key uuid,project_key uuid,photo_only boolean default false)
returns void language plpgsql stable security definer set search_path='' as $$
begin
 if file_key is not null and not exists(select 1 from public.project_files f where f.id=file_key
  and f.project_id=project_key and f.ready_at is not null and (not photo_only or f.kind='photo')) then raise check_violation; end if;
end;
$$;

create function public.construction_execute(action_name text,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 project_key uuid:=(payload->>'projectId')::uuid;
 target uuid:=(payload->>'id')::uuid;
 stage_key uuid:=(payload->>'stageId')::uuid;
 unit_key uuid:=(payload->>'unitId')::uuid;
 milestone_key uuid:=(payload->>'milestoneId')::uuid;
 defect_key uuid:=(payload->>'defectId')::uuid;
 version_key uuid:=(payload->>'versionId')::uuid;
 owner_key uuid:=(payload->>'ownerId')::uuid;
 dependency_key uuid:=(payload->>'dependencyId')::uuid;
 file_key uuid:=(payload->>'fileId')::uuid;
 kind_value text:=payload->>'kind';
 fields jsonb:=payload->'details';
 percent_value numeric;
 start_value date;
 finish_value date;
 workflow_key uuid;
 ref uuid;
 state_value text;
 required_permission text;
 m public.construction_milestones;
 d public.construction_defects;
 s public.construction_submissions;
begin
 perform pg_advisory_xact_lock_shared(70101);
 required_permission:=case
   when action_name in ('plan.setup','stage.save','milestone.save') then 'construction.manage'
   when action_name='submission.finalize' then 'construction.approve'
   else 'construction.record' end;
 if not erp_private.project_permission(required_permission,project_key) then raise insufficient_privilege; end if;
 perform 1 from public.projects where id=project_key and status<>'archived' for update;
 if not found then raise check_violation; end if;
 if unit_key is not null and not exists(select 1 from public.property_units where id=unit_key and project_id=project_key) then raise check_violation; end if;
 if action_name='plan.setup' then
   insert into public.construction_plans(project_id,workflow_version_id) values(project_key,version_key)
     on conflict(project_id) do update set workflow_version_id=excluded.workflow_version_id,updated_at=clock_timestamp();
   if not exists(select 1 from public.construction_stages where project_id=project_key) then
     insert into public.construction_stages(project_id,name,position)
       select project_key,name,position from unnest(array['Setting Out','Excavation / Foundation','Substructure',
         'Superstructure','Roofing','Mechanical and Electrical Works','Finishing Works','Snagging','Handover'])
         with ordinality as stages(name,position);
   end if;
   target:=project_key;
 elsif action_name='stage.save' then
   if target is null then
     insert into public.construction_stages(project_id,name,position)
       values(project_key,btrim(payload->>'name'),(payload->>'position')::smallint) returning id into target;
   else
     update public.construction_stages set name=btrim(payload->>'name'),position=(payload->>'position')::smallint
       where id=target and project_id=project_key;
     if not found then raise no_data_found; end if;
   end if;
 elsif action_name='milestone.save' then
   if not exists(select 1 from public.staff_profiles where id=owner_key and active) then raise check_violation; end if;
   if target is not null then
     if exists(with recursive parents(id,dependency_id) as (
       select x.id,x.dependency_id from public.construction_milestones x where x.id=dependency_key
       union select x.id,x.dependency_id from public.construction_milestones x join parents a on a.dependency_id=x.id
     ) select 1 from parents where id=target) then raise check_violation; end if;
     select * into strict m from public.construction_milestones where id=target and project_id=project_key;
     if m.progress>0 and (m.stage_id is distinct from stage_key or m.unit_id is distinct from unit_key
       or m.building is distinct from nullif(btrim(payload->>'building'),'')
       or m.dependency_id is distinct from dependency_key
       or m.overlap_approved is distinct from coalesce((payload->>'overlapApproved')::boolean,false)) then raise check_violation; end if;
   end if;
   if target is null then
     insert into public.construction_milestones(project_id,stage_id,name,building,unit_id,owner_id,planned_start,planned_finish,dependency_id,overlap_approved,weight)
       values(project_key,stage_key,btrim(payload->>'name'),nullif(btrim(payload->>'building'),''),unit_key,owner_key,
         (payload->>'plannedStart')::date,(payload->>'plannedFinish')::date,dependency_key,
         coalesce((payload->>'overlapApproved')::boolean,false),(payload->>'weight')::numeric) returning id into target;
   else
     update public.construction_milestones set stage_id=stage_key,name=btrim(payload->>'name'),building=nullif(btrim(payload->>'building'),''),
       unit_id=unit_key,owner_id=owner_key,planned_start=(payload->>'plannedStart')::date,planned_finish=(payload->>'plannedFinish')::date,
       dependency_id=dependency_key,overlap_approved=coalesce((payload->>'overlapApproved')::boolean,false),weight=(payload->>'weight')::numeric
       where id=target;
   end if;
 elsif action_name='defect.create' then
   if not exists(select 1 from public.staff_profiles where id=owner_key and active) then raise check_violation; end if;
   perform erp_private.construction_check_file(file_key,project_key,true);
   insert into public.construction_defects(project_id,unit_id,category,description,severity,owner_id,due_on,photo_id)
     values(project_key,unit_key,btrim(payload->>'category'),btrim(payload->>'description'),payload->>'severity',
       owner_key,(payload->>'dueOn')::date,file_key) returning id into target;
 elsif action_name='submission.create' then
   perform erp_private.construction_check_file(file_key,project_key,kind_value='daily');
   if kind_value='progress' then
     select * into strict m from public.construction_milestones where id=milestone_key and project_id=project_key;
     stage_key:=m.stage_id;
     percent_value:=(fields->>'percent')::numeric;
     start_value:=(fields->>'actualStart')::date;
     finish_value:=(fields->>'actualFinish')::date;
     if percent_value is null or percent_value<>trunc(percent_value,2) or percent_value not between 0 and 100
       or (percent_value>0 and start_value is null) or start_value>erp_private.finance_today()
       or (percent_value=100 and finish_value is null) or (finish_value is not null and
         (percent_value<>100 or finish_value<start_value or finish_value>erp_private.finance_today()))
       then raise check_violation; end if;
   elsif kind_value='repair' then
     select * into strict d from public.construction_defects where id=defect_key and project_id=project_key and status='open';
     if nullif(btrim(fields->>'evidence'),'') is null or file_key is null then raise check_violation; end if;
   elsif kind_value='daily' then
     if stage_key is null or nullif(btrim(fields->>'completed'),'') is null then raise check_violation; end if;
   elsif kind_value='weekly' then
     if nullif(btrim(fields->>'summary'),'') is null then raise check_violation; end if;
   elsif kind_value='update' then
     if nullif(btrim(fields->>'message'),'') is null then raise check_violation; end if;
   end if;
   insert into public.construction_submissions(project_id,stage_id,milestone_id,defect_id,kind,title,period_start,period_end,details,project_file_id,author_id)
     values(project_key,stage_key,milestone_key,defect_key,kind_value,btrim(payload->>'title'),
       (payload->>'periodStart')::date,(payload->>'periodEnd')::date,fields,file_key,auth.uid()) returning id into target;
 elsif action_name in ('submission.submit','submission.finalize') then
   select * into strict s from public.construction_submissions where id=target and project_id=project_key for update;
   if action_name='submission.submit' then
     if s.status<>'draft' or s.author_id<>auth.uid() then raise insufficient_privilege; end if;
     select workflow_version_id into version_key from public.construction_plans where project_id=project_key;
     if version_key is null then raise check_violation; end if;
     if s.kind='repair' then
       update public.construction_defects set status='repair_review' where id=s.defect_id and status='open';
       if not found then raise check_violation; end if;
     end if;
     insert into public.record_references(record_type,record_id,department_id,project_id)
       select 'construction_submission',s.id,p.department_id,p.id from public.projects p where p.id=project_key returning id into ref;
     workflow_key:=erp_private.workflow_command('workflow.create',jsonb_build_object(
       'title',left('Construction · '||s.title,160),'versionId',version_key,'referenceId',ref));
     perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',workflow_key,'revision',0));
     perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',workflow_key,'revision',1));
     update public.construction_submissions set status='submitted',workflow_id=workflow_key where id=s.id;
   else
     if s.status<>'submitted' or s.author_id=auth.uid() then raise check_violation; end if;
     workflow_key:=s.workflow_id;
     state_value:=erp_private.finance_outcome(workflow_key);
     if state_value is null or state_value not in ('approved','rejected','returned') then raise check_violation; end if;
     if state_value='returned' then state_value:='rejected'; end if;
     if s.kind='progress' and state_value='approved' then
       select * into strict m from public.construction_milestones where id=s.milestone_id for update;
       percent_value:=(s.details->>'percent')::numeric;
       start_value:=(s.details->>'actualStart')::date;
       finish_value:=(s.details->>'actualFinish')::date;
       if percent_value<m.progress or (m.actual_start is not null and m.actual_start is distinct from start_value)
         or (m.actual_finish is not null and m.actual_finish is distinct from finish_value)
         or (start_value is not null and m.dependency_id is not null and not m.overlap_approved
           and not exists(select 1 from public.construction_milestones p where p.id=m.dependency_id and p.progress=100 and p.actual_finish<=start_value))
         then raise check_violation; end if;
       update public.construction_milestones set progress=percent_value,actual_start=start_value,actual_finish=finish_value where id=m.id;
     elsif s.kind='repair' then
       update public.construction_defects set status=case when state_value='approved' then 'closed' else 'open' end where id=s.defect_id;
     elsif s.kind='update' and state_value='approved' then
       insert into public.construction_update_purchases(submission_id,purchase_id)
         select s.id,p.id from public.finance_purchases p where p.project_id=project_key and p.status='active';
     end if;
     update public.construction_submissions set status=state_value,reviewer_id=auth.uid(),reviewed_at=clock_timestamp(),
       review_notes=nullif(btrim(payload->>'comment'),'') where id=s.id;
   end if;
 else raise invalid_parameter_value;
 end if;
 perform erp_private.audit('construction.'||action_name,'construction',target,null,
   jsonb_build_object('project_id',project_key,'status',state_value),workflow_key);
 return target;
end;
$$;

create function public.construction_summary(project_key uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
   'progress',round(sum(m.weight*m.progress)/nullif(sum(m.weight),0),2),
   'upcoming',count(*) filter(where m.progress<100 and m.planned_finish between current_date and current_date+14),
   'delayed',count(*) filter(where m.progress<100 and m.planned_finish<current_date),
   'pending_reports',(select count(*) from public.construction_submissions s where s.project_id=project_key and s.kind in ('daily','weekly') and s.status='submitted'),
   'open_defects',(select count(*) from public.construction_defects d where d.project_id=project_key and d.status<>'closed'),
   'stage_progress',(select coalesce(jsonb_object_agg(stage_id,value),'{}'::jsonb) from (
      select stage_id,round(sum(weight*progress)/sum(weight),2) as value from public.construction_milestones
      where project_id=project_key group by stage_id) stages),
   'building_progress',(select coalesce(jsonb_object_agg(building,value),'{}'::jsonb) from (
      select building,round(sum(weight*progress)/sum(weight),2) as value from public.construction_milestones
      where project_id=project_key and building is not null group by building) buildings),
   'unit_progress',(select coalesce(jsonb_object_agg(unit_id,value),'{}'::jsonb) from (
      select unit_id,round(sum(weight*progress)/sum(weight),2) as value from public.construction_milestones
      where project_id=project_key and unit_id is not null group by unit_id) units)
 ) from public.construction_milestones m where m.project_id=project_key;
$$;
revoke all on function erp_private.construction_check_file(uuid,uuid,boolean),public.construction_execute(text,jsonb),
 public.construction_summary(uuid) from public,anon,authenticated;
grant execute on function public.construction_execute(text,jsonb),public.construction_summary(uuid) to authenticated;

create function public.construction_portfolio()
returns table(project_id uuid,progress numeric)
language sql stable security invoker set search_path='' as $$
 select p.id,round(sum(m.weight*m.progress)/nullif(sum(m.weight),0),2)
 from public.construction_plans plan join public.projects p on p.id=plan.project_id
 left join public.construction_milestones m on m.project_id=p.id
 where p.status='active'
 group by p.id order by p.id;
$$;
revoke all on function public.construction_portfolio() from public,anon,authenticated;
grant execute on function public.construction_portfolio() to authenticated;

