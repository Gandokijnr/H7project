insert into public.permissions(code) values ('reporting.view'),('reporting.export'),('reporting.manage') on conflict do nothing;
insert into public.role_permissions(role_id,permission_code)
select '00000000-0000-4000-8000-000000000001',code from public.permissions where code like 'reporting.%'
on conflict do nothing;

create index reporting_sales_lead_date_idx on public.sales_leads(created_at);
create index reporting_finance_payment_date_idx on public.finance_payments(paid_on);
create index reporting_purchases_date_idx on public.finance_purchases(purchased_on) where status='active';
create index reporting_ticket_date_idx on public.relations_tickets(created_at);
create index reporting_tasks_department_date_idx on public.tasks(department_id,created_at);

create table public.reporting_department_sources(
 source text primary key,
 department_id uuid not null unique references public.departments(id)
);
insert into public.reporting_department_sources(source,department_id)
select 'sales',id from erp_private.sales_department
union all select 'finance',id from erp_private.finance_department
union all select 'admin',id from erp_private.admin_department
union all select 'legal',id from public.departments where name='Legal'
union all select 'dc',id from public.departments where name='Document Control'
union all select 'projects',id from public.departments where name='Projects'
union all select 'relations',id from erp_private.relations_department
union all select 'hr',id from public.departments where name='Human Resources';
alter table public.reporting_department_sources enable row level security;
revoke all on public.reporting_department_sources from public,anon,authenticated;
grant select on public.reporting_department_sources to authenticated;
create policy reporting_sources_read on public.reporting_department_sources for select to authenticated
 using(erp_private.has_permission('reporting.view'));

create function public.management_report(
 from_date date,to_date date,project_key uuid default null,department_key uuid default null,
 staff_key uuid default null,type_key uuid default null,payment_status text default null,
 report_section text default null
) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
 previous_from date := from_date-(to_date-from_date+1);
 permissions jsonb;
begin
 if not erp_private.has_permission('reporting.view') then raise insufficient_privilege; end if;
 if from_date is null or to_date is null or to_date<from_date
    or (payment_status is not null and payment_status not in ('pending','verified','rejected')) then
   raise exception using errcode='22023',message='Invalid reporting filters';
 end if;
 permissions := public.erp_context()->'permissions';
 return (
 with bounds as (
   select previous_from::timestamp at time zone 'Africa/Lagos' as previous_start,
     from_date::timestamp at time zone 'Africa/Lagos' as start_at,
     (to_date+1)::timestamp at time zone 'Africa/Lagos' as end_at,
     (now() at time zone 'Africa/Lagos')::date as today
 ), dept as (
   select (department_key is null or source='sales') as sales,
     (department_key is null or source='finance') as finance,
     (department_key is null or source='admin') as admin,
     (department_key is null or source='legal') as legal,
     (department_key is null or source='dc') as dc
   from (select (select d.source from public.reporting_department_sources d where d.department_id=department_key) as source) d
 ), matching_units as (
   select id from public.property_units where property_type_id=type_key
 ), projects as (
 select p.* from public.projects p
 where (project_key is null or p.id=project_key) and (department_key is null or p.department_id=department_key) and (staff_key is null or p.manager_id=staff_key)
 and (type_key is null or exists(select 1 from public.property_units u where u.project_id=p.id and u.property_type_id=type_key))
 ), units as (
 select u.* from public.property_units u join projects p on p.id=u.project_id where type_key is null or u.property_type_id=type_key
 ), leads as (
 select l.created_at, c.id is not null as converted, l.stage,
 coalesce(l.estimated_value * f.probability / 100,0) as forecast
 from public.sales_leads l
 left join public.sales_customers c on c.lead_id=l.id
 left join public.sales_forecast_probabilities f on f.stage=l.stage, bounds,dept
 where l.created_at>=bounds.previous_start and l.created_at<bounds.end_at
 and (project_key is null or l.project_id=project_key) and dept.sales
 and (staff_key is null or l.representative_id=staff_key)
 and (type_key is null or l.property_type_id=type_key or l.unit_id in (select id from matching_units))
 ), purchases as (
 select p.* from public.finance_balances p cross join dept where dept.finance
 and (project_key is null or p.project_id=project_key) and (staff_key is null or p.representative_id=staff_key)
 and (type_key is null or p.unit_id in (select id from matching_units))
 ), payments as (
 select f.status,f.kind,f.amount,f.paid_on
 from public.finance_payments f join public.finance_purchases p on p.id=f.purchase_id cross join dept
 where dept.finance and (project_key is null or p.project_id=project_key)
 and (staff_key is null or p.representative_id=staff_key)
 and (type_key is null or p.unit_id in (select id from matching_units))
 and (payment_status is null or f.status=payment_status)
 ), milestones as (
 select m.* from public.construction_milestones m
 where (project_key is null or m.project_id=project_key)
 and (department_key is null or exists(select 1 from public.projects p where p.id=m.project_id and p.department_id=department_key))
 and (staff_key is null or m.owner_id=staff_key) and (type_key is null or m.unit_id in (select id from matching_units))
 ), documents as (
 select d.kind,d.status,d.issued_at,d.review_status,d.workflow_id
 from public.admin_document_details d
 where (project_key is null or d.project_id=project_key) and (staff_key is null or d.author_id=staff_key)
 and (type_key is null or d.unit_id in (select id from matching_units))
 ), tickets as (
 select t.* from public.relations_tickets t
 where (project_key is null or t.project_id=project_key) and (department_key is null or t.department_id=department_key)
 and (staff_key is null or t.assignee_id=staff_key) and (type_key is null or t.unit_id in (select id from matching_units))
 ), tasks as (
 select t.* from public.tasks t
 where (project_key is null or t.project_id=project_key) and (department_key is null or t.department_id=department_key)
 and (staff_key is null or t.assignee_id=staff_key)
 and type_key is null
 ), approvals as (
 select w.id from public.workflow_instances w
 where w.status='pending_approval' and (project_key is null or w.project_id=project_key)
 and (department_key is null or w.department_id=department_key)
 and (staff_key is null or w.approver_id=staff_key or staff_key=any(w.pending_approver_ids))
 and type_key is null
 ), employees as (
 select h.id,h.status from public.hr_employees h
 where project_key is null and type_key is null
 and (department_key is null or h.department_id=department_key) and (staff_key is null or h.staff_id=staff_key)
 ), employee_kpis as (
 select k.* from public.hr_development k
 where k.kind='kpi' and k.status='approved' and k.employee_id in (select id from employees)
 and k.target_value is not null and k.actual_value is not null
 and (department_key is null or k.department_id=department_key)
 ),
 metric_rows as (
   select m.* from bounds cross join dept cross join lateral (values
     ('Projects','active_projects','Active developments','count',(select count(*) from projects where status='active'),null,permissions ?| array['projects.view','projects.manage','inventory.view','inventory.manage']),
     ('Projects','units','Total property inventory','count',(select count(*) from units),null,permissions ?| array['inventory.view','inventory.manage']),
     ('Projects','available_units','Available units','count',(select count(*) from units where status='available'),null,permissions ?| array['inventory.view','inventory.manage','projects.view','projects.manage']),
     ('Projects','reserved_units','Reserved units','count',(select count(*) from units where status='reserved'),null,permissions ?| array['inventory.view','inventory.manage','projects.view','projects.manage']),
     ('Projects','sold_units','Sold units','count',(select count(*) from units where status='sold'),null,permissions ?| array['inventory.view','inventory.manage','projects.view','projects.manage']),
     ('Projects','allocated_units','Allocated units','count',(select count(*) from units where status='allocated'),null,permissions ?| array['inventory.view','inventory.manage','projects.view','projects.manage']),
     ('Projects','handed_over_units','Handed over units','count',(select count(*) from units where status='handed_over'),null,permissions ?| array['inventory.view','inventory.manage','projects.view','projects.manage']),
     ('Projects','progress','Weighted construction progress','percent',(select round(sum(progress*weight)/nullif(sum(weight),0),2) from milestones),null,permissions ?| array['construction.view','construction.manage']),
     ('Projects','delayed','Delayed milestones','count',(select count(*) from milestones where actual_finish is null and planned_finish<bounds.today),null,permissions ?| array['construction.view','construction.manage']),
     ('Projects','open_defects','Open defects','count',(select count(*) from public.construction_defects f
       where f.status<>'closed' and (project_key is null or f.project_id=project_key)
       and (department_key is null or exists(select 1 from public.projects p where p.id=f.project_id and p.department_id=department_key))
       and (staff_key is null or f.owner_id=staff_key) and (type_key is null or f.unit_id in (select id from matching_units))),
       null,permissions ?| array['construction.view','construction.manage']),
     ('Marketing and Sales','leads','Leads acquired','count',(select count(*) from leads where created_at>=bounds.start_at and created_at<bounds.end_at and true),(select count(*) from leads where created_at>=bounds.previous_start and created_at<bounds.start_at and true),dept.sales and (permissions ?| array['sales.view','sales.manage'])),
     ('Marketing and Sales','conversions','Leads converted to customers','count',(select count(*) from leads where created_at>=bounds.start_at and created_at<bounds.end_at and converted),(select count(*) from leads where created_at>=bounds.previous_start and created_at<bounds.start_at and converted),dept.sales and (permissions ?| array['sales.view','sales.manage'])),
     ('Marketing and Sales','conversion','Lead conversion rate','percent',(select round(100.0*count(*) filter(where converted)/nullif(count(*),0),2) from leads where created_at>=bounds.start_at and created_at<bounds.end_at and true),(select round(100.0*count(*) filter(where converted)/nullif(count(*),0),2) from leads where created_at>=bounds.previous_start and created_at<bounds.start_at and true),dept.sales and (permissions ?| array['sales.view','sales.manage'])),
     ('Marketing and Sales','forecast','Weighted revenue forecast','NGN',(select coalesce(round(sum(forecast),2),0) from leads where created_at>=bounds.start_at and created_at<bounds.end_at and stage not in ('payment','not_qualified')),(select coalesce(round(sum(forecast),2),0) from leads where created_at>=bounds.previous_start and created_at<bounds.start_at and stage not in ('payment','not_qualified')),dept.sales and (permissions ?| array['sales.view','sales.manage'])),
     ('Marketing and Sales','followups','Overdue lead follow-ups','count',(select count(*) from public.sales_leads where stage not in ('payment','not_qualified') and follow_up_at<now() and (project_key is null or project_id=project_key) and (staff_key is null or representative_id=staff_key) and (type_key is null or property_type_id=type_key or unit_id in (select id from matching_units))),null,dept.sales and (permissions ?| array['sales.view','sales.manage'])),
     ('Finance','contracted','Active contracted value','NGN',(select coalesce(sum(contracted),0) from purchases where purchased_on>=from_date and purchased_on<=to_date and true),(select coalesce(sum(contracted),0) from purchases where purchased_on>=previous_from and purchased_on<=from_date-1 and true),dept.finance and (permissions ?| array['finance.view','finance.manage','finance.verify'])),
     ('Finance','collections','Net verified collections','NGN',(select coalesce(sum(case when kind='payment' then amount else -amount end),0) from payments where paid_on>=from_date and paid_on<=to_date and status='verified'),(select coalesce(sum(case when kind='payment' then amount else -amount end),0) from payments where paid_on>=previous_from and paid_on<=from_date-1 and status='verified'),dept.finance and (permissions ?| array['finance.view','finance.manage','finance.verify'])),
     ('Finance','outstanding','Outstanding balances','NGN',(select coalesce(sum(outstanding),0) from purchases),null,dept.finance and (permissions ?| array['finance.view','finance.manage','finance.verify'])),
     ('Finance','overdue','Overdue installments','NGN',(select coalesce(sum(overdue),0) from purchases),null,dept.finance and (permissions ?| array['finance.view','finance.manage','finance.verify'])),
     ('Finance','payment_count','Payment transactions','count',(select count(*) from payments where paid_on>=from_date and paid_on<=to_date and true),(select count(*) from payments where paid_on>=previous_from and paid_on<=from_date-1 and true),dept.finance and (permissions ?| array['finance.view','finance.manage','finance.verify'])),
     ('Finance','pending_payments','Pending payment verifications','count',(select count(*) from payments where status='pending'),null,dept.finance and (permissions ?| array['finance.view','finance.manage','finance.verify'])),
     ('Administration','draft_documents','Draft documents','count',(select count(*) from documents where status='draft'),null,dept.admin and (permissions ?| array['admin.view','admin.manage','admin.documents'])),
     ('Administration','allocations','Pending allocations','count',(select count(*) from public.admin_allocations where status='pending' and (project_key is null or project_id=project_key) and (staff_key is null or recorded_by=staff_key) and (type_key is null or unit_id in (select id from matching_units))),null,dept.admin and (permissions ?| array['admin.view','admin.manage','admin.documents'])),
     ('Legal','legal_reviews','Pending legal reviews','count',(select count(*) from documents where kind='legal_agreement' and status='submitted' and review_status in ('submitted','pending_approval')),null,dept.legal and (permissions ?| array['admin.view','admin.manage','admin.documents'])),
     ('Legal','legal_overdue','Overdue legal approvals','count',(select count(*) from documents d
       join public.workflow_instances w on w.id=d.workflow_id
       where d.kind='legal_agreement' and w.status='pending_approval' and w.approval_due_at<now()),
       null,dept.legal and (permissions ?| array['admin.view','admin.manage','admin.documents'])),
     ('Document Control','archived_documents','Archived documents','count',(select count(*) from documents where status='archived'),null,dept.dc and (permissions ?| array['admin.view','admin.manage','admin.documents'])),
     ('Document Control','document_approvals','Pending document approvals','count',(select count(*) from documents where status='submitted' and review_status in ('submitted','pending_approval')),null,dept.dc and (permissions ?| array['admin.view','admin.manage','admin.documents'])),
     ('Document Control','issued','Documents issued','count',(select count(*) from documents where issued_at>=bounds.start_at and issued_at<bounds.end_at and true),(select count(*) from documents where issued_at>=bounds.previous_start and issued_at<bounds.start_at and true),dept.dc and (permissions ?| array['admin.view','admin.manage','admin.documents'])),
     ('Client Relations','complaints','Complaints received','count',(select count(*) from tickets where created_at>=bounds.start_at and created_at<bounds.end_at and kind='complaint'),(select count(*) from tickets where created_at>=bounds.previous_start and created_at<bounds.start_at and kind='complaint'),permissions ?| array['relations.view','relations.manage']),
     ('Client Relations','open_complaints','Open complaints','count',(select count(*) from tickets where kind='complaint' and status in ('open','assigned','in_progress')),null,permissions ?| array['relations.view','relations.manage']),
     ('Client Relations','overdue_tickets','Overdue tickets','count',(select count(*) from tickets where status in ('open','assigned','in_progress') and resolution_due_at<now()),null,permissions ?| array['relations.view','relations.manage']),
     ('Human Resources','active_employees','Active employees','count',(select count(*) from employees where status='active'),null,project_key is null and type_key is null and (permissions ?| array['hr.view','hr.manage','hr.confidential'])),
     ('Human Resources','approved_employee_kpis','Approved employee KPI results','count',(select count(*) from employee_kpis where ends_on>=from_date and ends_on<=to_date and true),(select count(*) from employee_kpis where ends_on>=previous_from and ends_on<=from_date-1 and true),project_key is null and type_key is null and (permissions ?| array['hr.view','hr.manage','hr.confidential'])),
     ('Human Resources','employee_kpis_at_target','Employee KPIs at or above target','percent',(select round(100.0*count(*) filter(where actual_value>=target_value)/nullif(count(*),0),2) from employee_kpis where ends_on>=from_date and ends_on<=to_date and true),(select round(100.0*count(*) filter(where actual_value>=target_value)/nullif(count(*),0),2) from employee_kpis where ends_on>=previous_from and ends_on<=from_date-1 and true),project_key is null and type_key is null and (permissions ?| array['hr.view','hr.manage','hr.confidential'])),
     ('Operations','pending_approvals','Pending approvals','count',(select count(*) from approvals where true),null,type_key is null),
     ('Operations','open_tasks','Open tasks','count',(select count(*) from tasks where status in ('open','in_progress')),null,type_key is null),
     ('Operations','overdue_tasks','Overdue tasks','count',(select count(*) from tasks where status in ('open','in_progress') and due_on<bounds.today),null,type_key is null),
     ('Operations','task_completion','Task completion rate','percent',(select round(100.0*count(*) filter(where status='completed')/nullif(count(*),0),2) from tasks where created_at>=bounds.start_at and created_at<bounds.end_at and status<>'archived'),(select round(100.0*count(*) filter(where status='completed')/nullif(count(*),0),2) from tasks where created_at>=bounds.previous_start and created_at<bounds.start_at and status<>'archived'),type_key is null)
   ) m(section,code,label,unit,current_value,previous_value,visible)
   where visible
 ), department_work as (
   select d.name,count(*) filter(where t.status in ('open','in_progress')) as open_count,
     count(*) filter(where t.status in ('open','in_progress') and t.due_on<bounds.today) as overdue_count
   from tasks t join public.departments d on d.id=t.department_id cross join bounds
   where t.status in ('open','in_progress') group by d.name
 ), department_queue as (
   select t.id,t.title,t.due_on
   from tasks t
   where t.status in ('open','in_progress') and
     ((department_key is not null and report_section is null) or report_section='Operations' or
       t.department_id=(select d.department_id from public.reporting_department_sources d
         where d.source=case report_section
           when 'Marketing and Sales' then 'sales' when 'Finance' then 'finance'
           when 'Administration' then 'admin' when 'Legal' then 'legal'
           when 'Document Control' then 'dc' when 'Projects' then 'projects'
           when 'Client Relations' then 'relations' when 'Human Resources' then 'hr' end))
   order by t.due_on nulls last,t.id limit 8
 ), kpi_observations as (
   select k.id,k.name,k.description,k.metric,k.target,k.direction,
     case when case m.section
       when 'Marketing and Sales' then erp_private.has_permission('sales.view',department_key)
         or erp_private.has_permission('sales.manage',department_key)
       when 'Finance' then erp_private.has_permission('finance.view',department_key)
         or erp_private.has_permission('finance.manage',department_key)
       when 'Document Control' then erp_private.has_permission('admin.view')
         or erp_private.has_permission('admin.documents') or erp_private.has_permission('admin.manage')
       when 'Client Relations' then erp_private.has_permission('relations.view',department_key)
       when 'Human Resources' then erp_private.has_permission('hr.confidential',department_key)
       when 'Operations' then erp_private.has_permission('tasks.view',department_key)
       else false end then m.current_value end as actual
   from public.reporting_kpis k left join metric_rows m on m.code=k.metric
   where k.department_id=department_key and k.from_date=management_report.from_date
     and k.to_date=management_report.to_date and project_key is null and staff_key is null
     and type_key is null and payment_status is null
 ), kpi_results as (
   select k.*,case when actual is null then 'no_data'
     when direction='at_least' and actual>=target then 'met'
     when direction='at_most' and actual<=target then 'met' else 'missed' end as status
   from kpi_observations k
 )
 select jsonb_build_object(
   'evaluatedAt',now(),'from',from_date,'to',to_date,'previousFrom',previous_from,'previousTo',from_date-1,
   'metrics',coalesce((select jsonb_agg(jsonb_build_object('section',section,'code',code,'label',label,
     'unit',unit,'current',current_value::text,'previous',previous_value::text)
     order by section,code) from metric_rows),'[]'::jsonb),
   'departments',coalesce((select jsonb_agg(jsonb_build_object('name',name,'open',open_count,'overdue',overdue_count)
     order by name) from department_work),'[]'::jsonb),
   'work',coalesce((select jsonb_agg(jsonb_build_object('id',id,'title',title,'dueOn',due_on)
     order by due_on nulls last,id) from department_queue),'[]'::jsonb),
   'kpis',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'description',description,
     'metric',metric,'target',target::text,'direction',direction,'actual',actual::text,'status',status)
     order by name,id) from kpi_results),'[]'::jsonb)
 ));
end;
$$;

revoke all on function public.management_report(date,date,uuid,uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.management_report(date,date,uuid,uuid,uuid,uuid,text,text) to authenticated;

create table public.reporting_kpis(
 id uuid primary key default gen_random_uuid(),
 name text not null check(length(btrim(name)) between 1 and 120),
 description text not null check(length(btrim(description)) between 1 and 500),
 metric text not null check(metric in ('leads','conversions','conversion','contracted','collections','complaints','issued','task_completion','approved_employee_kpis','employee_kpis_at_target')),
 target numeric(24,4) not null check(target not in ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)),
 direction text not null check(direction in ('at_least','at_most')),
 department_id uuid not null references public.departments(id),
 from_date date not null,
 to_date date not null check(to_date>=from_date),
 unique(department_id,name,from_date,to_date)
);
alter table public.reporting_kpis enable row level security;
revoke all on public.reporting_kpis from public,anon,authenticated;
grant select on public.reporting_kpis to authenticated;
create policy reporting_kpis_read on public.reporting_kpis for select to authenticated
 using(erp_private.has_permission('reporting.view'));

create function public.save_reporting_kpi(payload jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare k public.reporting_kpis; old_k public.reporting_kpis; kpi_id uuid := (payload->>'id')::uuid;
begin
 if not erp_private.has_permission('reporting.view') or not erp_private.has_permission('reporting.manage') then
   raise insufficient_privilege;
 end if;
 if kpi_id is null then
   insert into public.reporting_kpis(name,description,metric,target,direction,department_id,from_date,to_date)
   values(btrim(payload->>'name'),btrim(payload->>'description'),payload->>'metric',(payload->>'target')::numeric,
     payload->>'direction',(payload->>'departmentId')::uuid,(payload->>'from')::date,(payload->>'to')::date)
   returning * into k;
 else
   select * into old_k from public.reporting_kpis where id=kpi_id for update;
   if not found then raise no_data_found; end if;
   update public.reporting_kpis set name=btrim(payload->>'name'),description=btrim(payload->>'description'),
     metric=payload->>'metric',target=(payload->>'target')::numeric,direction=payload->>'direction',
     department_id=(payload->>'departmentId')::uuid,from_date=(payload->>'from')::date,to_date=(payload->>'to')::date
   where id=kpi_id returning * into k;
 end if;
 perform erp_private.audit('reporting.kpi.save','reporting_kpis',k.id,to_jsonb(old_k),to_jsonb(k));
 return k.id;
end;
$$;
revoke all on function public.save_reporting_kpi(jsonb) from public,anon,authenticated;
grant execute on function public.save_reporting_kpi(jsonb) to authenticated;
