insert into public.permissions(code) values ('integrations.manage') on conflict do nothing;
insert into public.role_permissions(role_id,permission_code)
values ('00000000-0000-4000-8000-000000000001','integrations.manage') on conflict do nothing;

create table erp_private.integration_rules (
  kind text not null,
  channel text not null check (channel in ('email','whatsapp','calendar','lead')),
  enabled boolean not null default false,
  template text not null default '' check (length(template)<=2000),
  subject text not null default '' check (length(subject)<=160),
  delay_minutes integer not null default 0 check (delay_minutes between 0 and 10080),
  representative_id uuid references public.staff_profiles(id),
  enabled_at timestamptz not null default now(),
  primary key(kind,channel)
);
insert into erp_private.integration_rules(kind,channel) values
 ('approval_requested','email'),('inspection_confirmed','email'),('inspection_reminder','email'),
 ('offer_issued','email'),('invoice_issued','email'),('finance_receipt','email'),('finance_due','email'),
 ('complaint_update','email'),('signing_requested','email'),('project_update','email'),
 ('relations_escalation','email'),('hr_review_reminder','email'),('overdue_approval','email'),
 ('sales_followup','email'),('construction_deadline','email'),
 ('inspection_confirmed','whatsapp'),('inspection_reminder','whatsapp'),('offer_issued','whatsapp'),
 ('invoice_issued','whatsapp'),('finance_receipt','whatsapp'),('finance_due','whatsapp'),
 ('complaint_update','whatsapp'),('project_update','whatsapp'),
 ('inspection','calendar'),('meeting','calendar'),('milestone','calendar'),('handover','calendar'),
 ('hr_event','calendar'),('website','lead'),('meta_ads','lead'),('whatsapp','lead'),('events','lead');

create table erp_private.integration_jobs (
  id uuid primary key default gen_random_uuid(),
  channel text not null check(channel in ('email','whatsapp','calendar','lead')),
  kind text not null,
  event_key text not null,
  payload jsonb not null default '{}',
  state text not null default 'pending' check(state in ('pending','running','sent','failed')),
  attempts integer not null default 0,
  started_at timestamptz,
  available_at timestamptz not null default now(),
  lease uuid,
  lease_until timestamptz,
  provider_ref text,
  error_code text,
  delivery_status text,
  delivery_at timestamptz,
  created_at timestamptz not null default now(),
  unique(channel,event_key)
);
create index integration_jobs_ready on erp_private.integration_jobs(available_at,id)
  where state='pending';
create index integration_jobs_leased on erp_private.integration_jobs(lease_until)
  where state='running';
create index integration_jobs_provider on erp_private.integration_jobs(provider_ref)
  where provider_ref is not null;

create table erp_private.integration_history (
  id bigint generated always as identity primary key,
  job_id uuid not null references erp_private.integration_jobs(id),
  action text not null,
  at timestamptz not null default now()
);
create table erp_private.integration_webhooks (
  source text not null, event_id text not null, received_at timestamptz not null default now(),
  external_id text, outcome text, occurred_at timestamptz,
  primary key(source,event_id)
);
create index integration_webhook_delivery_idx on erp_private.integration_webhooks(source,external_id,occurred_at desc)
  where external_id is not null;
create table erp_private.integration_health (
  worker text primary key, last_run_at timestamptz not null
);
create table erp_private.integration_limits (
  source text not null, bucket timestamptz not null, hits integer not null,
  primary key(source,bucket)
);
create table erp_private.integration_consent (
  customer_id uuid not null references public.sales_customers(id),
  channel text not null check(channel in ('email','whatsapp')),
  allowed boolean not null,
  evidence text not null check(length(btrim(evidence)) between 1 and 300),
  primary key(customer_id,channel)
);
create table erp_private.integration_lead_consent (
  lead_id uuid not null references public.sales_leads(id),
  channel text not null check(channel in ('email','whatsapp')),
  allowed boolean not null,
  evidence text not null check(length(btrim(evidence)) between 1 and 300),
  primary key(lead_id,channel)
);

create function erp_private.integration_enqueue(channel_key text,kind_key text,event_id text, data jsonb, due timestamptz default now())
returns void language sql set search_path='' as $$
  insert into erp_private.integration_jobs(channel,kind,event_key,payload,available_at)
  select channel_key,kind_key,event_id,data,greatest(now(),due)+make_interval(mins=>r.delay_minutes)
  from erp_private.integration_rules r where r.kind=kind_key and r.channel=channel_key and r.enabled
  on conflict(channel,event_key) do nothing;
$$;

create function public.integration_claim()
returns setof erp_private.integration_jobs language plpgsql security definer set search_path='' as $$
begin
  -- A timeout after a WhatsApp send has an unknown outcome. Do not send it twice.
  update erp_private.integration_jobs set state='failed',error_code='outcome_unknown',lease=null,lease_until=null
  where state='running' and lease_until<now() and (channel='whatsapp' or attempts>=5);
  update erp_private.integration_jobs set state='failed',error_code='outcome_unknown',lease=null,lease_until=null
  where channel='email' and started_at<now()-interval '23 hours'
    and (state='pending' or (state='running' and lease_until<now()));
  return query
  with selected as (
    select j.id from erp_private.integration_jobs j
    join erp_private.integration_rules r on r.channel=j.channel and r.kind=j.kind and r.enabled
    where ((j.state='pending' and j.available_at<=now()) or (j.state='running' and j.lease_until<now()))
    and not (j.channel='calendar' and exists(
      select 1 from erp_private.integration_jobs p where p.channel=j.channel
      and p.payload->>'recordId'=j.payload->>'recordId' and p.payload->>'group'=j.payload->>'group'
      and (p.created_at,p.id)<(j.created_at,j.id) and p.state in ('pending','running')))
    order by j.available_at,j.created_at,j.id limit 5 for update of j skip locked
  ), claimed as (
    update erp_private.integration_jobs j set state='running',attempts=j.attempts+1,
      started_at=coalesce(j.started_at,now()),
      lease=gen_random_uuid(),lease_until=now()+interval '2 minutes'
    from selected where j.id=selected.id returning j.*
  ), logged as (
    insert into erp_private.integration_history(job_id,action) select id,'claimed' from claimed
  )
  select * from claimed;
end;
$$;

create function public.integration_finish(job uuid, token uuid, external_ref text, failure text, retryable boolean)
returns void language plpgsql security definer set search_path='' as $$
declare next_state text;
begin
  if external_ref is not null then
    perform pg_advisory_xact_lock(hashtextextended('integration-email:'||external_ref,0));
  end if;
  update erp_private.integration_jobs j set state=case when failure is null then 'sent'
    when retryable and attempts<5 then 'pending' else 'failed' end,
    available_at=now()+make_interval(mins=>power(2,least(attempts,5))::integer),
    lease=null,lease_until=null,error_code=failure,provider_ref=external_ref
  where id=job and lease=token and state='running' returning state into next_state;
  if found then
    insert into erp_private.integration_history(job_id,action) values(job,next_state);
    if external_ref is not null then
      update erp_private.integration_jobs j set delivery_status=d.outcome,delivery_at=d.occurred_at
      from (select distinct on (h.source) h.source,h.outcome,h.occurred_at from erp_private.integration_webhooks h
        where h.external_id=external_ref order by h.source,h.occurred_at desc) d
      where j.id=job and ((j.channel='email' and d.source='resend') or
        (j.channel='whatsapp' and d.source='whatsapp_delivery'))
        and (j.delivery_at is null or j.delivery_at<d.occurred_at);
    end if;
  end if;
end;
$$;

create function public.integration_intake(source_key text,event_id text,data jsonb)
returns text language plpgsql security definer set search_path='' as $$
declare total integer; signing_customer uuid;
begin
  if source_key not in ('website','meta_ads','whatsapp','events','operations','signing') or length(event_id) not between 1 and 160 then
    raise invalid_parameter_value;
  end if;
  if not exists(select 1 from erp_private.integration_rules where enabled and (
      (kind=source_key and channel='lead') or
      (source_key='operations' and kind=data->>'group' and channel='calendar') or
      (source_key='signing' and kind='signing_requested' and channel='email'))) then
    raise insufficient_privilege;
  end if;
  insert into erp_private.integration_limits values(source_key,date_trunc('minute',now()),1)
  on conflict(source,bucket) do update set hits=erp_private.integration_limits.hits+1 returning hits into total;
  if total>60 then return 'limited'; end if;
  insert into erp_private.integration_webhooks(source,event_id) values(source_key,event_id) on conflict do nothing;
  if not found then return 'duplicate'; end if;
  if source_key='operations' then
    perform erp_private.integration_enqueue('calendar',data->>'group','operations:'||event_id,data);
  elsif source_key='signing' then
    select d.customer_id into signing_customer from public.admin_documents d
      where d.id=(data->>'documentId')::uuid and d.kind='legal_agreement' and d.status='issued';
    if not found then return 'ineligible'; end if;
    perform erp_private.integration_enqueue('email','signing_requested','signing:'||event_id,
      jsonb_build_object('customer',signing_customer,'signingDocument',data->>'documentId'));
  else
    perform erp_private.integration_enqueue('lead',source_key,source_key||':'||event_id,data);
  end if;
  return 'accepted';
end;
$$;

create function public.integration_capture(job uuid, token uuid, normalized jsonb default null)
returns text language plpgsql security definer set search_path='' as $$
declare item erp_private.integration_jobs; input jsonb; lead uuid; rep uuid; ref uuid;
begin
  select * into item from erp_private.integration_jobs where id=job and lease=token and channel='lead' for update;
  if not found then raise insufficient_privilege; end if;
  input:=coalesce(normalized,item.payload);
  select s.id into rep from erp_private.integration_rules r join public.staff_profiles s on s.id=r.representative_id
  where r.kind=item.kind and r.channel='lead' and s.active;
  insert into public.sales_leads(full_name,phone,email,source,representative_id)
  values(input->>'name',input->>'phone',input->>'email',item.kind,rep)
  on conflict do nothing returning id into lead;
  if lead is not null and rep is not null then
    insert into public.record_references(record_type,record_id,department_id)
      values('sales_lead',lead,(select id from erp_private.sales_department)) returning id into ref;
    insert into public.notifications(recipient_id,kind,reference_id) values(rep,'lead_assigned',ref);
  end if;
  if lead is not null then
    perform erp_private.audit('integration.lead_capture','sales_lead',lead,null,jsonb_build_object('source',item.kind));
  end if;
  perform public.integration_finish(job,token,lead::text,null,false);
  update erp_private.integration_jobs set payload='{}', delivery_status=case when lead is null then 'duplicate_contact' else 'captured' end
    where id=job;
  return coalesce(lead::text,'duplicate_contact');
end;
$$;

create function public.integration_delivery(event_id text, external_id text, outcome text, occurred_at timestamptz, provider text default 'resend')
returns void language plpgsql security definer set search_path='' as $$
begin
  if provider not in ('resend','whatsapp_delivery') then raise invalid_parameter_value; end if;
  perform pg_advisory_xact_lock(hashtextextended('integration-email:'||external_id,0));
  insert into erp_private.integration_webhooks(source,event_id,external_id,outcome,occurred_at)
    values(provider,event_id,external_id,outcome,occurred_at) on conflict do nothing;
  if not found then return; end if;
  update erp_private.integration_jobs set delivery_status=outcome,delivery_at=occurred_at
  where channel=case provider when 'resend' then 'email' else 'whatsapp' end
    and provider_ref=external_id and (delivery_at is null or delivery_at<occurred_at);
end;
$$;

create function public.integration_admin(action text, data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if not erp_private.has_permission('integrations.manage') then raise insufficient_privilege; end if;
  if action='status' then
    return jsonb_build_object(
      'rules',(select jsonb_agg(to_jsonb(r) order by channel,kind) from erp_private.integration_rules r),
      'lastRun',(select last_run_at from erp_private.integration_health where worker='outbound'),
      'counts',(select jsonb_object_agg(state,total) from
        (select state,count(*) total from erp_private.integration_jobs group by state) counts),
      'jobs',coalesce((select jsonb_agg(to_jsonb(j) order by created_at desc) from (
       select id,channel,kind,state,attempts,created_at,error_code,delivery_status,
        (select jsonb_agg(h.action order by h.id) from erp_private.integration_history h where h.job_id=q.id) as history
       from erp_private.integration_jobs q order by created_at desc,id limit 100) j),'[]'::jsonb));
  elsif action='rule' then
    update erp_private.integration_rules set enabled=(data->>'enabled')::boolean,
      enabled_at=case when not enabled and (data->>'enabled')::boolean then now() else enabled_at end,
      template=data->>'template',subject=data->>'subject',delay_minutes=(data->>'delay')::integer,
      representative_id=(data->>'representative')::uuid
    where channel=data->>'channel' and kind=data->>'kind'
    returning to_jsonb(integration_rules) into result;
  elsif action='retry' then
    update erp_private.integration_jobs j set state='pending',attempts=0,available_at=now(),error_code=null
    where j.id=(data->>'id')::uuid and state='failed' and error_code is distinct from 'outcome_unknown'
      and (channel<>'email' or started_at>now()-interval '23 hours')
      and not (channel='calendar' and exists(select 1 from erp_private.integration_jobs p
        where p.channel=j.channel and p.payload->>'recordId'=j.payload->>'recordId'
          and p.payload->>'group'=j.payload->>'group' and (p.created_at,p.id)>(j.created_at,j.id)))
    returning jsonb_build_object('id',j.id) into result;
    if found then insert into erp_private.integration_history(job_id,action) values((data->>'id')::uuid,'manual_retry'); end if;
  elsif action='consent' then
    if data->>'subjectType'='lead' then
      insert into erp_private.integration_lead_consent(lead_id,channel,allowed,evidence)
      values((data->>'subjectId')::uuid,data->>'channel',(data->>'allowed')::boolean,data->>'evidence')
      on conflict(lead_id,channel) do update set allowed=excluded.allowed,evidence=excluded.evidence;
    else
      insert into erp_private.integration_consent(customer_id,channel,allowed,evidence)
      values((data->>'subjectId')::uuid,data->>'channel',(data->>'allowed')::boolean,data->>'evidence')
      on conflict(customer_id,channel) do update set allowed=excluded.allowed,evidence=excluded.evidence;
    end if;
    result:='{}';
  else raise invalid_parameter_value;
  end if;
  if result is null then raise no_data_found; end if;
  perform erp_private.audit('integration.'||action,'integration',null,null,
    jsonb_build_object('kind',data->>'kind','channel',data->>'channel','job',data->>'id'));
  return result;
end;
$$;

create function public.integration_schedule()
returns void language plpgsql security definer set search_path='' as $$
declare row_data record; day_start timestamptz := date_trunc('day',now(),'Africa/Lagos');
begin
  insert into erp_private.integration_health values('outbound',now())
  on conflict(worker) do update set last_run_at=excluded.last_run_at;
  delete from erp_private.integration_limits where bucket<now()-interval '1 day';
  -- Existing in-app reminders remain the authoritative source.
  for row_data in
    select n.id,n.kind,n.recipient_id,n.deliver_at from public.notifications n
    join erp_private.integration_rules r on r.channel='email' and r.kind=n.kind and r.enabled
    where n.deliver_at between greatest(r.enabled_at,now()-interval '7 days') and now()
      and not exists(select 1 from erp_private.integration_jobs j where j.channel='email'
        and j.event_key='notice:'||n.id||':'||extract(epoch from n.deliver_at))
    order by n.deliver_at,n.id limit 500
  loop
    perform erp_private.integration_enqueue('email',row_data.kind,
      'notice:'||row_data.id||':'||extract(epoch from row_data.deliver_at),
      jsonb_build_object('staff',row_data.recipient_id,'notice',row_data.id,'due',row_data.deliver_at));
  end loop;
  for row_data in
    select r.channel,i.id,i.due_on,p.customer_id from public.finance_installment_balances i
    join public.finance_purchases p on p.id=i.purchase_id
    join erp_private.integration_rules r on r.kind='finance_due' and r.channel in ('email','whatsapp') and r.enabled
    where i.outstanding>0 and ((i.due_on + time '09:00') at time zone 'Africa/Lagos')
      between greatest(r.enabled_at,now()-interval '7 days') and now()
    and not exists(select 1 from erp_private.integration_jobs j where j.channel=r.channel
      and j.event_key='installment:'||i.id||':'||i.due_on)
    order by i.due_on,i.id,r.channel limit 250
  loop
    perform erp_private.integration_enqueue(row_data.channel,'finance_due',
      'installment:'||row_data.id||':'||row_data.due_on,
      jsonb_build_object('customer',row_data.customer_id,'installment',row_data.id));
  end loop;
  for row_data in
    select v.* from (
      select 'sales_followup' as kind,l.id,l.representative_id as staff,l.follow_up_at as due
      from public.sales_leads l where l.merged_into is null and l.stage not in ('payment','not_qualified')
      union all
      select 'overdue_approval',w.id,x.staff,w.approval_due_at from public.workflow_instances w
      cross join lateral unnest(case when cardinality(w.pending_approver_ids)>0
        then w.pending_approver_ids else array[w.approver_id] end) x(staff)
      where w.status='pending_approval'
      union all
      select 'construction_deadline',m.id,m.owner_id,
        (m.planned_finish::timestamp at time zone 'Africa/Lagos')
      from public.construction_milestones m where m.actual_finish is null
      union all
      select 'construction_deadline',s.id,s.author_id,
        ((s.period_end+1)::timestamp at time zone 'Africa/Lagos')
      from public.construction_submissions s where s.kind in ('daily','weekly')
        and s.status in ('draft','submitted')
    ) v join erp_private.integration_rules r on r.channel='email' and r.kind=v.kind and r.enabled
    where v.staff is not null and v.due<=now()
      and not exists(select 1 from erp_private.integration_jobs j where j.channel='email'
        and j.event_key=v.kind||':'||v.id||':'||v.staff||':'||extract(epoch from day_start))
    order by v.due,v.id limit 250
  loop
    perform erp_private.integration_enqueue('email',row_data.kind,
      row_data.kind||':'||row_data.id||':'||row_data.staff||':'||extract(epoch from day_start),
      jsonb_build_object('staff',row_data.staff,'recordId',row_data.id));
  end loop;
end;
$$;

create function public.integration_render(job uuid, token uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j erp_private.integration_jobs; contact text; r erp_private.integration_rules;
begin
  select * into j from erp_private.integration_jobs where id=job and lease=token and state='running';
  if not found then return null; end if;
  select * into r from erp_private.integration_rules where channel=j.channel and kind=j.kind and enabled;
  if not found then return null; end if;
  if j.channel='calendar' then return j.payload; end if;
  if j.payload ? 'notice' and not exists(select 1 from public.notifications n
     where n.id=(j.payload->>'notice')::uuid and n.deliver_at=(j.payload->>'due')::timestamptz
       and n.deliver_at<=now() and n.read_at is null) then return null; end if;
  if j.payload ? 'installment' and not exists(select 1 from public.finance_installment_balances i
     where i.id=(j.payload->>'installment')::uuid and i.outstanding>0) then return null; end if;
  if j.payload ? 'inspection' and not exists(select 1 from public.sales_inspections i
     where i.id=(j.payload->>'inspection')::uuid and i.status='booked'
       and i.scheduled_at=(j.payload->>'scheduled')::timestamptz and i.scheduled_at>now()) then return null; end if;
  if j.payload ? 'signingDocument' and not exists(select 1 from public.admin_documents d
     where d.id=(j.payload->>'signingDocument')::uuid and d.status='issued') then return null; end if;
  if j.payload ? 'staff' and j.channel='email' then
    select u.email into contact from public.staff_profiles s join auth.users u on u.id=s.id
    where s.id=(j.payload->>'staff')::uuid and s.active;
  elsif j.payload ? 'customer' then
    select case when j.channel='email' then c.email else regexp_replace(c.phone,'[^0-9]','','g') end
    into contact from public.sales_customers c join erp_private.integration_consent consent
      on consent.customer_id=c.id and consent.channel=j.channel and consent.allowed
    where c.id=(j.payload->>'customer')::uuid;
  elsif j.payload ? 'lead' then
    select case when j.channel='email' then l.email else l.phone_key end into contact
    from public.sales_leads l join erp_private.integration_lead_consent consent
      on consent.lead_id=l.id and consent.channel=j.channel and consent.allowed
    where l.id=(j.payload->>'lead')::uuid and l.merged_into is null;
  end if;
  if j.channel='whatsapp' and contact ~ '^0[0-9]{10}$' then contact:='234'||substring(contact from 2); end if;
  if j.channel='whatsapp' and coalesce(contact,'') !~ '^[1-9][0-9]{7,14}$' then return null; end if;
  if nullif(contact,'') is null or nullif(r.template,'') is null then return null; end if;
  return jsonb_build_object('contact',contact,'template',r.template,'subject',r.subject);
end;
$$;

create function erp_private.integration_customer_event(kind_key text, event_id text, customer uuid)
returns void language plpgsql set search_path='' as $$
begin
  if customer is null then return; end if;
  perform erp_private.integration_enqueue('email',kind_key,event_id,jsonb_build_object('customer',customer));
  perform erp_private.integration_enqueue('whatsapp',kind_key,event_id,jsonb_build_object('customer',customer));
end;
$$;

create function erp_private.integration_customer_trigger()
returns trigger language plpgsql security definer set search_path='' as $$
declare customer uuid; event_kind text; event_id text := to_jsonb(new)->>'id';
begin
  case tg_table_name
   when 'finance_invoices' then
     select p.customer_id into customer from public.finance_purchases p where p.id=new.purchase_id;
     event_kind:='invoice_issued';
   when 'finance_receipts' then
     select p.customer_id into customer from public.finance_payments f
     join public.finance_purchases p on p.id=f.purchase_id where f.id=new.payment_id;
     event_kind:='finance_receipt';
   when 'admin_documents' then
     if new.issued_at is null or old.issued_at is not null or new.kind<>'offer_letter' then return new; end if;
     customer:=new.customer_id; event_kind:='offer_issued';
   when 'relations_tickets' then
     if tg_op='UPDATE' and new.status=old.status then return new; end if;
     customer:=new.customer_id; event_kind:='complaint_update'; event_id:=event_id||':'||new.revision;
   when 'construction_update_purchases' then
     select p.customer_id into customer from public.finance_purchases p where p.id=new.purchase_id;
     event_kind:='project_update'; event_id:=new.submission_id||':'||customer;
  end case;
  perform erp_private.integration_customer_event(event_kind,event_kind||':'||event_id,customer);
  return new;
end;
$$;
create trigger integration_invoice after insert on public.finance_invoices
 for each row execute function erp_private.integration_customer_trigger();
create trigger integration_receipt after insert on public.finance_receipts
 for each row execute function erp_private.integration_customer_trigger();
create trigger integration_offer after update of issued_at on public.admin_documents
 for each row execute function erp_private.integration_customer_trigger();
create trigger integration_complaint after insert or update of status on public.relations_tickets
 for each row execute function erp_private.integration_customer_trigger();
create trigger integration_project_update after insert on public.construction_update_purchases
 for each row execute function erp_private.integration_customer_trigger();

create function erp_private.integration_inspection_trigger()
returns trigger language plpgsql security definer set search_path='' as $$
declare customer uuid; cancelled boolean := new.status='cancelled'; contact jsonb; channel_key text;
begin
  if new.status in ('conducted','no_show') then return new; end if;
  if tg_op='UPDATE' and new.status=old.status and new.scheduled_at=old.scheduled_at then return new; end if;
  perform erp_private.integration_enqueue('calendar','inspection',
    'inspection:'||new.id||':'||txid_current(),
    jsonb_build_object('recordId',new.id,'group','inspection','title','Property inspection',
      'start',new.scheduled_at,'end',new.scheduled_at+interval '1 hour','cancel',cancelled));
  if not cancelled then
    select c.id into customer from public.sales_customers c where c.lead_id=new.lead_id;
    contact:=jsonb_build_object('inspection',new.id,'scheduled',new.scheduled_at) ||
      case when customer is null then jsonb_build_object('lead',new.lead_id)
      else jsonb_build_object('customer',customer) end;
    foreach channel_key in array array['email','whatsapp'] loop
      perform erp_private.integration_enqueue(channel_key,'inspection_confirmed',
        'inspection-confirmed:'||new.id||':'||extract(epoch from new.scheduled_at),contact);
      perform erp_private.integration_enqueue(channel_key,'inspection_reminder',
        'inspection-reminder:'||new.id||':'||extract(epoch from new.scheduled_at),contact,
        new.scheduled_at-interval '1 day');
    end loop;
  end if;
  return new;
end;
$$;
create trigger integration_inspection after insert or update of status,scheduled_at on public.sales_inspections
 for each row execute function erp_private.integration_inspection_trigger();

create function erp_private.integration_project_calendar()
returns trigger language plpgsql security definer set search_path='' as $$
declare item jsonb:=to_jsonb(new); group_key text; title text; start_on date; finish_on date; cancelled boolean;
begin
  if tg_table_name='construction_milestones' then
    if tg_op='UPDATE' and (new.planned_start,new.planned_finish) is not distinct from
      (old.planned_start,old.planned_finish) then return new; end if;
    group_key:='milestone'; title:='Project milestone';
    start_on:=new.planned_start; finish_on:=new.planned_finish; cancelled:=false;
  else
    if tg_op='UPDATE' and (new.scheduled_on,new.status) is not distinct from
      (old.scheduled_on,old.status) then return new; end if;
    if new.scheduled_on is null and tg_op='INSERT' then return new; end if;
    start_on:=coalesce(new.scheduled_on,old.scheduled_on);
    if start_on is null then return new; end if;
    group_key:='handover'; title:='Property handover'; finish_on:=start_on;
    cancelled:=new.scheduled_on is null or new.status='cancelled';
  end if;
  perform erp_private.integration_enqueue('calendar',group_key,
    group_key||':'||(item->>'id')||':'||txid_current(),
    jsonb_build_object('recordId',item->>'id','group',group_key,'title',title,'cancel',cancelled,
      'start',start_on::timestamp at time zone 'Africa/Lagos',
      'end',(finish_on+1)::timestamp at time zone 'Africa/Lagos'));
  return new;
end;
$$;
create trigger integration_milestone_calendar after insert or update of planned_start,planned_finish on public.construction_milestones
 for each row execute function erp_private.integration_project_calendar();
create trigger integration_handover_calendar after insert or update of scheduled_on,status on public.admin_handovers
 for each row execute function erp_private.integration_project_calendar();

revoke all on function public.integration_schedule(),public.integration_render(uuid,uuid),
 erp_private.integration_customer_event(text,text,uuid),erp_private.integration_customer_trigger(),
 erp_private.integration_inspection_trigger(),erp_private.integration_project_calendar() from public,anon,authenticated;
grant execute on function public.integration_schedule(),public.integration_render(uuid,uuid) to service_role;

revoke all on function erp_private.integration_enqueue(text,text,text,jsonb,timestamptz) from public,anon,authenticated;
revoke all on function public.integration_claim(),public.integration_finish(uuid,uuid,text,text,boolean),
 public.integration_intake(text,text,jsonb),public.integration_capture(uuid,uuid,jsonb),
 public.integration_delivery(text,text,text,timestamptz,text),public.integration_admin(text,jsonb)
 from public,anon,authenticated;
grant execute on function public.integration_claim(),public.integration_finish(uuid,uuid,text,text,boolean),
 public.integration_intake(text,text,jsonb),public.integration_capture(uuid,uuid,jsonb),
 public.integration_delivery(text,text,text,timestamptz,text) to service_role;
grant execute on function public.integration_admin(text,jsonb) to authenticated;
