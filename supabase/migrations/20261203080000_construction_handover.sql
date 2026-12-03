create table public.construction_handover_policies(
 project_id uuid primary key references public.projects(id),
 minimum_paid_percent numeric(5,2) not null check(minimum_paid_percent between 0 and 100),
 checklist text[] not null check(cardinality(checklist) between 1 and 30),
 required_document_kinds text[] not null default '{}',
 workflow_version_id uuid not null references public.workflow_versions(id)
);
alter table public.construction_handover_policies enable row level security;
create policy construction_handover_policy_read on public.construction_handover_policies for select to authenticated
 using (public.construction_access(project_id));
revoke all on public.construction_handover_policies from public,anon,authenticated;
grant select on public.construction_handover_policies to authenticated;

alter table public.admin_handovers
 add column construction_workflow_id uuid unique references public.workflow_instances(id),
 add column readiness_snapshot jsonb,
 add column acknowledgment_file_id uuid references public.project_files(id),
 add column construction_completed_at timestamptz;

create function erp_private.preserve_construction_handover()
returns trigger language plpgsql set search_path='' as $$
begin
 if old.construction_workflow_id is not null and new.construction_workflow_id=old.construction_workflow_id
   and (new.scheduled_on is distinct from old.scheduled_on
     or (new.status is distinct from old.status and new.construction_completed_at is null)
     or (old.construction_completed_at is not null and new is distinct from old))
   then raise check_violation; end if;
 return new;
end;
$$;
create trigger preserve_construction_handover before update on public.admin_handovers
for each row execute function erp_private.preserve_construction_handover();
revoke all on function erp_private.preserve_construction_handover() from public,anon,authenticated;

create function erp_private.construction_handover_eligible(a public.admin_allocations, threshold numeric, kinds text[])
returns boolean language sql stable security definer set search_path='' as $$
 select a.status='allocated' and exists (
   select 1 from public.unit_allocations ia join public.property_units u on u.id=ia.unit_id
   where ia.id=a.inventory_allocation_id and u.id=a.unit_id and u.status='allocated' and ia.handed_over_at is null
 ) and exists (
   select 1 from public.finance_purchases p where p.id=a.purchase_id and p.status='active'
     and erp_private.finance_net(p.id)*100 >= (p.agreed_price-p.discount)*threshold
 ) and not exists(
   select 1 from public.construction_defects d where d.project_id=a.project_id
     and (d.unit_id is null or d.unit_id=a.unit_id) and d.status<>'closed'
 ) and not exists(
   select 1 from unnest(kinds) k(kind) where not exists(
     select 1 from public.admin_documents d where d.purchase_id=a.purchase_id and d.customer_id=a.customer_id
       and d.unit_id=a.unit_id and d.kind=k.kind and d.status='issued'
   )
 );
$$;

create function public.construction_handover(action_name text,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 project_key uuid:=(payload->>'projectId')::uuid;
 handover_key uuid:=(payload->>'id')::uuid;
 file_key uuid:=(payload->>'fileId')::uuid;
 review_key uuid;
 reference_key uuid;
 p public.projects;
 u public.property_units;
 a public.admin_allocations;
 h public.admin_handovers;
 policy public.construction_handover_policies;
 checked text[];
 kinds text[];
 threshold numeric;
 outcome text;
begin
 perform pg_advisory_xact_lock_shared(70101);
 if not erp_private.project_permission(case action_name when 'handover.policy' then 'construction.manage'
  when 'handover.complete' then 'construction.approve' else 'construction.record' end,project_key) then
   raise insufficient_privilege;
 end if;
 if action_name='handover.policy' then
   select array_agg(distinct btrim(value)) into checked from jsonb_array_elements_text(payload->'checklist');
   select coalesce(array_agg(distinct value),'{}') into kinds from jsonb_array_elements_text(coalesce(payload->'requiredDocumentKinds','[]'));
   if exists(select 1 from unnest(checked) item where length(item) not between 1 and 180)
     or exists(select 1 from unnest(kinds) k where k not in ('offer_letter','application_form','allocation_letter',
       'payment_acknowledgment','legal_agreement','other')) then raise check_violation; end if;
   insert into public.construction_handover_policies(project_id,minimum_paid_percent,checklist,required_document_kinds,workflow_version_id)
     values(project_key,(payload->>'minimumPaidPercent')::numeric,checked,kinds,(payload->>'versionId')::uuid)
     on conflict(project_id) do update set minimum_paid_percent=excluded.minimum_paid_percent,checklist=excluded.checklist,
       required_document_kinds=excluded.required_document_kinds,workflow_version_id=excluded.workflow_version_id;
   perform erp_private.audit('construction.handover_policy','project',project_key);
   return project_key;
 end if;
 select * into strict a from public.admin_allocations where id=(payload->>'allocationId')::uuid and project_id=project_key;
 perform 1 from public.finance_purchases where id=a.purchase_id for update;
 select * into strict p from public.projects where id=project_key and status='active' for update;
 select * into strict u from public.property_units where id=a.unit_id for update;
 select * into strict h from public.admin_handovers where id=handover_key and allocation_id=a.id for update;
 if not erp_private.admin_customer_has('admin.handover',a.customer_id,project_key) then raise insufficient_privilege; end if;
 if action_name='handover.submit' then
   select * into strict policy from public.construction_handover_policies where project_id=project_key;
   select array_agg(distinct value) into checked from jsonb_array_elements_text(payload->'checked');
   if h.status not in ('planned','ready') or h.scheduled_on is null or (h.construction_workflow_id is not null
       and not coalesce(erp_private.finance_outcome(h.construction_workflow_id) in ('rejected','returned'),false))
     or not coalesce(checked @> policy.checklist,false)
     or not erp_private.construction_handover_eligible(a,policy.minimum_paid_percent,policy.required_document_kinds)
     then raise check_violation; end if;
   insert into public.record_references(record_type,record_id,department_id,project_id)
     values('construction_handover',h.id,p.department_id,p.id) on conflict(record_type,record_id) do nothing;
   select id into strict reference_key from public.record_references
     where record_type='construction_handover' and record_id=h.id;
   review_key:=erp_private.workflow_command('workflow.create',jsonb_build_object('title','Handover · '||u.reference,
    'versionId',policy.workflow_version_id,'referenceId',reference_key));
   perform erp_private.workflow_command('workflow.submit',jsonb_build_object('id',review_key,'revision',0));
   perform erp_private.workflow_command('workflow.start',jsonb_build_object('id',review_key,'revision',1));
   update public.admin_handovers set construction_workflow_id=review_key,status='ready',
     readiness_snapshot=jsonb_build_object('checklist',policy.checklist,'minimumPaidPercent',policy.minimum_paid_percent,
      'requiredDocumentKinds',policy.required_document_kinds,'scheduledOn',h.scheduled_on,'submittedBy',auth.uid())
   where id=h.id;
 elsif action_name='handover.complete' then
   review_key:=h.construction_workflow_id;
   outcome:=erp_private.finance_outcome(review_key);
   if h.construction_completed_at is not null then return h.id; end if;
   if h.status<>'ready' or outcome is distinct from 'approved'
     or h.readiness_snapshot->>'submittedBy'=auth.uid()::text
     or h.scheduled_on is distinct from (h.readiness_snapshot->>'scheduledOn')::date
     or h.scheduled_on>erp_private.finance_today()
     or not exists(select 1 from public.project_files f where f.id=file_key and f.project_id=project_key
       and f.unit_id=a.unit_id and f.ready_at is not null and f.kind='document')
     then raise check_violation; end if;
   threshold:=(h.readiness_snapshot->>'minimumPaidPercent')::numeric;
   select coalesce(array_agg(value),'{}') into kinds from jsonb_array_elements_text(h.readiness_snapshot->'requiredDocumentKinds');
   if threshold is null or not erp_private.construction_handover_eligible(a,threshold,kinds) then raise check_violation; end if;
   perform erp_private.change_unit('unit.status',jsonb_build_object('status','handed_over'),p,u);
   update public.admin_handovers set status='recorded',acknowledgment_file_id=file_key,construction_completed_at=clock_timestamp()
     where id=h.id;
 else raise invalid_parameter_value;
 end if;
 perform erp_private.audit('construction.'||action_name,'admin_handover',h.id,null,null,review_key);
 return h.id;
end;
$$;

alter function public.inventory_authorize(text,jsonb) rename to construction_inventory_authorize_previous;
alter function public.construction_inventory_authorize_previous(text,jsonb) set schema erp_private;
revoke all on function erp_private.construction_inventory_authorize_previous(text,jsonb) from public,anon,authenticated;
create function public.inventory_authorize(action_name text,payload jsonb)
returns boolean language sql stable security definer set search_path='' as $$
 select erp_private.construction_inventory_authorize_previous(action_name,payload)
 and not (action_name='unit.status' and coalesce(payload->>'status','')='handed_over'
  and exists(select 1 from public.admin_allocations where unit_id=(payload->>'id')::uuid and status='allocated'));
$$;
revoke all on function public.inventory_authorize(text,jsonb) from public,anon,authenticated;
grant execute on function public.inventory_authorize(text,jsonb) to authenticated;
revoke all on function erp_private.construction_handover_eligible(public.admin_allocations,numeric,text[]),
 public.construction_handover(text,jsonb) from public,anon,authenticated;
grant execute on function public.construction_handover(text,jsonb) to authenticated;

create function public.construction_handovers(project_key uuid)
returns table(id uuid,allocation_id uuid,scheduled_on date,status text,construction_workflow_id uuid,
 construction_completed_at timestamptz,unit_id uuid,review_status text,ready_to_complete boolean)
language sql stable security definer set search_path='' as $$
 select h.id,a.id,h.scheduled_on,h.status,h.construction_workflow_id,h.construction_completed_at,a.unit_id,
   erp_private.finance_outcome(h.construction_workflow_id),
   coalesce(h.status='ready' and h.scheduled_on<=erp_private.finance_today()
      and h.scheduled_on=(h.readiness_snapshot->>'scheduledOn')::date
      and erp_private.finance_outcome(h.construction_workflow_id)='approved'
      and erp_private.construction_handover_eligible(a,(h.readiness_snapshot->>'minimumPaidPercent')::numeric,
        array(select jsonb_array_elements_text(h.readiness_snapshot->'requiredDocumentKinds'))),false)
 from public.admin_handovers h join public.admin_allocations a on a.id=h.allocation_id
 where a.project_id=project_key and public.construction_access(project_key)
   and (erp_private.admin_customer_has('admin.handover',a.customer_id,project_key)
     or erp_private.admin_customer_has('admin.view',a.customer_id,project_key))
 order by h.scheduled_on,h.id;
$$;
revoke all on function public.construction_handovers(uuid) from public,anon,authenticated;
grant execute on function public.construction_handovers(uuid) to authenticated;
