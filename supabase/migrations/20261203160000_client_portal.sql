insert into public.permissions(code) values ('portal.manage') on conflict do nothing;
insert into public.role_permissions(role_id,permission_code)
values ('00000000-0000-4000-8000-000000000001','portal.manage') on conflict do nothing;

create table erp_private.portal_accounts (
 customer_id uuid primary key references public.sales_customers(id),
 email text not null unique,
 user_id uuid unique references auth.users(id),
 invited_at timestamptz not null default now(),
 sessions_valid_after timestamptz,
 active boolean not null default true
);
create function public.portal_invitation(customer_key uuid)
returns text language plpgsql security definer set search_path='' as $$
declare invite_email text;
begin
 if not erp_private.has_permission('portal.manage') then raise insufficient_privilege; end if;
 select lower(btrim(email)) into invite_email from public.sales_customers where id=customer_key for update;
 if nullif(invite_email,'') is null then raise check_violation; end if;
 if exists(select 1 from public.sales_customers c where lower(btrim(c.email))=invite_email and c.id<>customer_key)
   or exists(select 1 from erp_private.portal_accounts a where a.customer_id=customer_key and a.user_id is not null)
   then raise check_violation; end if;
 if exists(select 1 from auth.users u where lower(u.email)=invite_email) then raise check_violation; end if;
 insert into erp_private.portal_accounts(customer_id,email) values(customer_key,invite_email)
 on conflict(customer_id) do update set email=excluded.email,invited_at=now(),active=true;
 perform erp_private.audit('portal.invite','sales_customer',customer_key);
 return invite_email;
end;
$$;
create function public.portal_bind(customer_key uuid, account_key uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 update erp_private.portal_accounts a set user_id=account_key where a.customer_id=customer_key
  and a.user_id is null and a.active and exists(select 1 from auth.users u
   where u.id=account_key and lower(u.email)=a.email and u.invited_at is not null)
  and not exists(select 1 from public.staff_profiles s where s.id=account_key);
 if not found then raise check_violation; end if;
end;
$$;
create function erp_private.portal_customer()
returns uuid language sql stable security definer set search_path='' as $$
 select a.customer_id from erp_private.portal_accounts a
 join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and lower(u.email)=a.email
 join public.sales_customers c on c.id=a.customer_id and lower(btrim(c.email))=a.email
 join auth.sessions s on s.user_id=u.id and s.id=(auth.jwt()->>'session_id')::uuid
 where a.user_id=auth.uid() and a.active and s.created_at>=a.invited_at
   and (a.sessions_valid_after is null or s.created_at>=a.sessions_valid_after)
   and coalesce(auth.jwt()->>'is_anonymous','false')='false'
   and not exists(select 1 from public.staff_profiles p where p.id=u.id);
$$;

create table erp_private.portal_document_release(
 document_id uuid primary key references public.admin_documents(id),
 active boolean not null default true
);
create table erp_private.portal_signing_requests(
 document_id uuid primary key references public.admin_documents(id),
 body_sha256 text not null,
 provider_url text not null,
 expires_at timestamptz not null,
 consented_at timestamptz,
 consented_by uuid references auth.users(id),
 signed_at timestamptz,
 evidence_id text unique
);
alter table public.relations_tickets alter column created_by drop not null,
 add column portal_created boolean not null default false,
 add check ((created_by is null)=portal_created);
alter table public.relations_communications alter column recorded_by drop not null,
 add column portal_reply_to uuid references public.relations_communications(id),
 add check ((recorded_by is null)=(portal_reply_to is not null));
alter table public.relations_communications drop constraint relations_communications_channel_check;
alter table public.relations_communications add check(channel in ('call','email','whatsapp','meeting','visit','note','portal'));
alter table public.relations_surveys alter column recorded_by drop not null,
 add column portal_submitted boolean not null default false,
 add check ((recorded_by is null)=portal_submitted);
create unique index portal_single_survey on public.relations_surveys(ticket_id) where portal_submitted;

create table erp_private.portal_uploads(
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.sales_customers(id),
 purchase_id uuid references public.finance_purchases(id),
 ticket_id uuid references public.relations_tickets(id),
 mime_type text not null check(mime_type in ('application/pdf','image/png','image/jpeg')),
 submitted_at timestamptz,
 reviewed_at timestamptz,
 reviewed_by uuid references public.staff_profiles(id),
 created_at timestamptz not null default now(),
 check(num_nonnulls(purchase_id,ticket_id)=1)
);
create index portal_upload_purchase_idx on erp_private.portal_uploads(purchase_id);
create index portal_upload_ticket_idx on erp_private.portal_uploads(ticket_id);

create function public.portal_dashboard() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare customer uuid:=erp_private.portal_customer();
begin
 if customer is null then raise insufficient_privilege; end if;
 return jsonb_build_object(
 'name',(select full_name from public.sales_customers where id=customer),
 'purchases',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'project',p.snapshot->>'project',
    'unit',p.snapshot->>'unit','type',property_type.name,'area',u.area_sqm,'location',project.location,
    'contracted',p.contracted::text,'verified',p.verified::text,'outstanding',p.outstanding::text,
    'allocation',a.status,'handover',h.status,'handoverDate',h.scheduled_on,
    'handoverDocument',case when h.status='recorded' and h.acknowledgment_file_id is not null then h.id end,
    'installments',coalesce((select jsonb_agg(jsonb_build_object('due',i.due_on,'label',i.label,
       'expected',i.expected::text,'outstanding',i.outstanding::text) order by i.due_on,i.position)
       from public.finance_installment_balances i where i.purchase_id=p.id),'[]'::jsonb),
    'payments',coalesce((select jsonb_agg(jsonb_build_object('date',f.paid_on,'kind',f.kind,'amount',f.amount::text,
       'reference',f.reference) order by f.paid_on desc,f.id)
       from public.finance_payments f where f.purchase_id=p.id and f.status='verified'),'[]'::jsonb)))
    from public.finance_balances p
    join public.property_units u on u.id=p.unit_id join public.property_types property_type on property_type.id=u.property_type_id
    join public.projects project on project.id=p.project_id
    left join public.admin_allocations a on a.purchase_id=p.id and a.customer_id=customer and a.status='allocated'
    left join public.admin_handovers h on h.allocation_id=a.id where p.customer_id=customer),'[]'::jsonb),
 'documents',coalesce((select jsonb_agg(to_jsonb(d) order by d.date desc,d.id) from (
   select a.id,a.title,a.kind,'document' as type,a.document_date as date,
     exists(select 1 from erp_private.portal_signing_requests q where q.document_id=a.id
       and q.body_sha256=a.body_sha256 and q.expires_at>now() and q.signed_at is null) as signing,
     (select q.signed_at from erp_private.portal_signing_requests q where q.document_id=a.id
       and q.body_sha256=a.body_sha256) as signed_at
   from public.admin_documents a join erp_private.portal_document_release r on r.document_id=a.id and r.active
   where a.customer_id=customer and a.status='issued'
   union all
   select i.id,i.number,'Invoice','invoice',i.issued_on,false,null from public.finance_invoices i
   join public.finance_purchases p on p.id=i.purchase_id where p.customer_id=customer and p.status='active' and i.status='issued'
   union all
   select r.id,r.number,'Receipt','receipt',r.created_at::date,false,null from public.finance_receipts r
   join public.finance_payments f on f.id=r.payment_id join public.finance_purchases p on p.id=f.purchase_id
   where p.customer_id=customer and f.status='verified' and not exists(
     select 1 from public.finance_receipts newer where newer.payment_id=r.payment_id and newer.version>r.version)
 ) d),'[]'::jsonb),
 'tickets',coalesce((select jsonb_agg(jsonb_build_object('id',id,'reference',reference,'kind',kind,'status',status,
    'description',description,'createdAt',created_at) order by created_at desc) from (
    select * from public.relations_tickets where customer_id=customer order by created_at desc limit 100
 ) t),'[]'::jsonb),
 'messages',coalesce((select jsonb_agg(to_jsonb(m) order by m.occurred_at desc) from (
    select id,body,occurred_at,portal_reply_to,recorded_by is not null as "canReply" from public.relations_communications
    where customer_id=customer and visibility='customer' order by occurred_at desc limit 100
 ) m),'[]'::jsonb),
 'categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name) order by c.name)
    from public.relations_categories c where c.active),'[]'::jsonb),
 'questionnaires',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'prompt',q.rating_prompt))
    from public.relations_questionnaires q),'[]'::jsonb),
 'uploads',coalesce((select jsonb_agg(jsonb_build_object('id',u.id,'purchase',u.purchase_id,'ticket',u.ticket_id,
    'submitted',u.submitted_at,'reviewed',u.reviewed_at) order by u.created_at desc)
    from erp_private.portal_uploads u where u.customer_id=customer and u.submitted_at is not null),'[]'::jsonb),
 'updates',coalesce((select jsonb_agg(to_jsonb(v) order by v.date desc) from (
   select s.id,s.title,s.period_end as date,s.details->>'message' as summary
   from public.construction_submissions s where s.kind='update' and s.status='approved'
    and exists(select 1 from public.construction_update_purchases l join public.finance_purchases p on p.id=l.purchase_id
       where l.submission_id=s.id and p.customer_id=customer and p.status='active')
   order by s.period_end desc limit 20
 ) v),'[]'::jsonb));
end;
$$;

create function public.portal_session() returns boolean
language sql stable security definer set search_path='' as $$
 select erp_private.portal_customer() is not null;
$$;

create function public.portal_document(kind_key text, record_key uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare customer uuid:=erp_private.portal_customer(); result jsonb;
begin
 if customer is null then raise insufficient_privilege; end if;
 if kind_key='document' then
   select jsonb_build_object('number',a.reference,'title',a.title,'date',a.document_date,'body',a.body,'issuedAt',a.issued_at)
    into result from public.admin_documents a join erp_private.portal_document_release r on r.document_id=a.id and r.active
    where a.id=record_key and a.customer_id=customer and a.status='issued';
 elsif kind_key='invoice' then
   select jsonb_build_object('number',i.number,'date',i.issued_on,'due',i.due_on,'amount',i.amount::text,
     'snapshot',jsonb_build_object('project',i.snapshot->>'project','unit',i.snapshot->>'unit','customer',i.snapshot->>'customer'),
     'lines',i.lines) into result from public.finance_invoices i join public.finance_purchases p on p.id=i.purchase_id
    where i.id=record_key and p.customer_id=customer and p.status='active' and i.status='issued';
 elsif kind_key='receipt' then
   select jsonb_build_object('number',r.number,'date',r.snapshot->>'payment_date','amount',r.snapshot->>'amount',
     'snapshot',jsonb_build_object('project',r.snapshot->>'project','unit',r.snapshot->>'unit','customer',r.snapshot->>'customer'),
     'reference',r.snapshot->>'payment_reference','issuer',r.issuer_name,'version',r.version) into result
    from public.finance_receipts r join public.finance_payments f on f.id=r.payment_id
    join public.finance_purchases p on p.id=f.purchase_id
    where r.id=record_key and p.customer_id=customer and f.status='verified' and not exists(
      select 1 from public.finance_receipts newer where newer.payment_id=r.payment_id and newer.version>r.version);
 end if;
 if result is null then raise no_data_found; end if;
 return result;
end;
$$;

create table erp_private.portal_support_policy(
 singleton boolean primary key default true check(singleton),
 response_hours integer not null check(response_hours between 1 and 720),
 resolution_hours integer not null check(resolution_hours between response_hours and 2160)
);
insert into erp_private.portal_support_policy(response_hours,resolution_hours) values(24,72);

create function public.portal_command(action_name text,data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare customer uuid:=erp_private.portal_customer(); target uuid:=(data->>'id')::uuid;
 dept uuid; ref uuid; project uuid; unit uuid; policy erp_private.portal_support_policy; item erp_private.portal_uploads;
 signing erp_private.portal_signing_requests;
begin
 if customer is null then raise insufficient_privilege; end if;
 if action_name='ticket' then
   perform pg_advisory_xact_lock(hashtextextended('portal-ticket:'||customer,0));
   select id into dept from erp_private.relations_department;
   select * into policy from erp_private.portal_support_policy;
   if not exists(select 1 from public.relations_categories c where c.id=(data->>'category')::uuid and c.active)
     then raise check_violation; end if;
   if data ? 'purchase' then
    select p.project_id,p.unit_id into project,unit from public.finance_purchases p
    where p.id=(data->>'purchase')::uuid and p.customer_id=customer and p.status='active';
    if not found then raise no_data_found; end if;
   end if;
   if (select count(*) from public.relations_tickets t where t.customer_id=customer and t.portal_created
       and t.created_at>now()-interval '1 hour')>=10 then raise check_violation; end if;
   insert into public.relations_tickets(customer_id,project_id,unit_id,kind,category_id,description,priority,department_id,
      response_due_at,resolution_due_at,portal_created)
    values(customer,project,unit,data->>'kind',(data->>'category')::uuid,btrim(data->>'description'),'normal',dept,
      now()+make_interval(hours=>policy.response_hours),now()+make_interval(hours=>policy.resolution_hours),true)
    returning id into target;
   insert into public.record_references(record_type,record_id,department_id,project_id)
    values('relations_ticket',target,dept,project) returning id into ref;
   update public.relations_tickets set reference_id=ref where id=target;
 elsif action_name='reply' then
   if not exists(select 1 from public.relations_communications c where c.id=target and c.customer_id=customer
     and c.visibility='customer' and c.recorded_by is not null) then raise no_data_found; end if;
   insert into public.relations_communications(customer_id,channel,visibility,body,occurred_at,portal_reply_to)
     values(customer,'portal','customer',btrim(data->>'body'),now(),target) returning id into target;
 elsif action_name='survey' then
   if not exists(select 1 from public.relations_tickets t where t.id=target and t.customer_id=customer
      and t.status in ('resolved','closed')) then raise no_data_found; end if;
   insert into public.relations_surveys(questionnaire_id,customer_id,ticket_id,rating,feedback,portal_submitted)
   values((data->>'questionnaire')::uuid,customer,target,(data->>'rating')::smallint,data->>'feedback',true)
   returning id into target;
 elsif action_name='upload.prepare' then
   perform pg_advisory_xact_lock(hashtextextended('portal-upload:'||customer,0));
   if (select count(*) from erp_private.portal_uploads f where f.customer_id=customer
        and f.created_at>now()-interval '1 hour')>=20 then raise check_violation; end if;
   if data->>'target'='purchase' then
     if not exists(select 1 from public.finance_purchases p where p.id=target and p.customer_id=customer and p.status='active')
       then raise no_data_found; end if;
     insert into erp_private.portal_uploads(customer_id,purchase_id,mime_type)
     values(customer,target,data->>'mime') returning * into item;
   elsif data->>'target'='ticket' then
     if not exists(select 1 from public.relations_tickets t where t.id=target and t.customer_id=customer
       and t.status not in ('resolved','closed')) then raise no_data_found; end if;
     insert into erp_private.portal_uploads(customer_id,ticket_id,mime_type)
     values(customer,target,data->>'mime') returning * into item;
   else raise invalid_parameter_value; end if;
   return jsonb_build_object('id',item.id,'path','portal/'||item.id);
 elsif action_name='upload.submit' then
   update erp_private.portal_uploads f set submitted_at=now()
   where f.id=target and f.customer_id=customer and f.submitted_at is null and exists(
     select 1 from storage.objects o where o.bucket_id='erp-private' and o.name='portal/'||f.id
     and o.metadata->>'mimetype'=f.mime_type and (o.metadata->>'size')::bigint between 1 and 5242880)
   returning id into target;
   if not found then raise no_data_found; end if;
 elsif action_name='sign' then
   if data->>'consent' is distinct from 'true' then raise check_violation; end if;
   update erp_private.portal_signing_requests s set consented_at=coalesce(consented_at,now()),
      consented_by=auth.uid()
   where s.document_id=target and s.expires_at>now() and s.signed_at is null and exists(
     select 1 from public.admin_documents d join erp_private.portal_document_release r on r.document_id=d.id and r.active
     where d.id=s.document_id and d.customer_id=customer and d.status='issued' and d.body_sha256=s.body_sha256)
   returning * into signing;
   if not found then raise no_data_found; end if;
   insert into public.audit_events(action,record_type,record_id,updated_values)
   values('portal.signing_consent','admin_document',target,
      jsonb_build_object('customer_id',customer,'body_sha256',signing.body_sha256));
   return jsonb_build_object('url',signing.provider_url);
 else raise invalid_parameter_value; end if;
 -- Customer auth IDs are represented in the entity and metadata. The shared staff audit actor is nullable.
 insert into public.audit_events(action,record_type,record_id,updated_values)
 values('portal.'||action_name,'customer_portal',target,jsonb_build_object('customer_id',customer));
 return jsonb_build_object('id',target);
end;
$$;

create function erp_private.portal_file_allowed(object_name text)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from erp_private.portal_uploads f where object_name='portal/'||f.id
  and f.submitted_at is not null and (
    f.customer_id=erp_private.portal_customer()
    or (f.purchase_id is not null and erp_private.finance_can_read(f.purchase_id))
    or exists(select 1 from public.relations_tickets t where t.id=f.ticket_id and erp_private.relations_ticket_visible(t))));
$$;
create policy portal_attachment_read on storage.objects for select to authenticated
 using(bucket_id='erp-private' and erp_private.portal_file_allowed(name));

create function public.portal_staff(action_name text,data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare target uuid:=(data->>'id')::uuid;
begin
 if action_name='directory' then
   if not erp_private.has_permission('portal.manage') then raise insufficient_privilege; end if;
   return jsonb_build_object('customers',coalesce((select jsonb_agg(to_jsonb(v) order by v.full_name) from (
    select c.id,c.full_name,c.email,a.active,a.user_id is not null as invited
    from public.sales_customers c left join erp_private.portal_accounts a on a.customer_id=c.id
    where data->>'query' is null or position(lower(data->>'query') in lower(c.full_name||' '||coalesce(c.email,'')))>0
    order by c.full_name,c.id limit 100) v),'[]'::jsonb),
   'documents',coalesce((select jsonb_agg(to_jsonb(v) order by v.title) from (
    select d.id,d.title,d.kind,d.reference,coalesce(r.active,false) as released from public.admin_documents d
    left join erp_private.portal_document_release r on r.document_id=d.id
    where d.customer_id=(data->>'customer')::uuid and d.status='issued'
      and d.kind in ('offer_letter','application_form','legal_agreement','allocation_letter','handover','handover_document')
    order by d.issued_at desc,d.id limit 100) v),'[]'::jsonb));
 elsif action_name='uploads' then
   if not erp_private.active_staff() then raise insufficient_privilege; end if;
   return coalesce((select jsonb_agg(to_jsonb(v) order by v.submitted_at desc)
    from (select f.id,f.purchase_id,f.ticket_id,f.submitted_at,f.reviewed_at,c.full_name
       from erp_private.portal_uploads f join public.sales_customers c on c.id=f.customer_id
       where erp_private.portal_file_allowed('portal/'||f.id)
       order by f.submitted_at desc limit 100) v),'[]'::jsonb);
 elsif action_name='review' then
   update erp_private.portal_uploads f set reviewed_at=now(),reviewed_by=auth.uid()
    where f.id=target and f.submitted_at is not null and f.reviewed_at is null and (
     exists(select 1 from public.finance_purchases p where p.id=f.purchase_id and erp_private.finance_has('finance.record',p.project_id))
     or exists(select 1 from public.relations_tickets t where t.id=f.ticket_id
       and erp_private.relations_has('relations.edit',t.customer_id,t.department_id,t.project_id,t.assignee_id)));
   if not found then raise no_data_found; end if;
 elsif action_name in ('release','access','sla') then
   if not erp_private.has_permission('portal.manage') then raise insufficient_privilege; end if;
   if action_name='access' then
     update erp_private.portal_accounts set active=(data->>'enabled')::boolean,sessions_valid_after=now()
     where customer_id=target and active is distinct from (data->>'enabled')::boolean;
     if not found then raise no_data_found; end if;
   elsif action_name='sla' then
     update erp_private.portal_support_policy set response_hours=(data->>'response')::integer,
       resolution_hours=(data->>'resolution')::integer where singleton;
   else
     if not exists(select 1 from public.admin_documents d where d.id=target and d.status='issued'
       and d.kind in ('offer_letter','application_form','legal_agreement','allocation_letter','handover','handover_document'))
       then raise no_data_found; end if;
     insert into erp_private.portal_document_release values(target,(data->>'enabled')::boolean)
     on conflict(document_id) do update set active=excluded.active;
   end if;
 else raise invalid_parameter_value; end if;
 perform erp_private.audit('portal.'||action_name,'customer_portal',target);
 return jsonb_build_object('id',target);
end;
$$;

create function public.portal_signing_set(record_key uuid, actor uuid, link text, deadline timestamptz)
returns text language plpgsql security definer set search_path='' as $$
declare digest text;
begin
 if not exists(select 1 from public.role_assignments a join public.role_permissions p on p.role_id=a.role_id
  join public.staff_profiles s on s.id=a.staff_id and s.active
  where a.staff_id=actor and a.scope='global' and p.permission_code='portal.manage') then raise insufficient_privilege; end if;
 select d.body_sha256 into digest from public.admin_documents d
 join erp_private.portal_document_release r on r.document_id=d.id and r.active
 where d.id=record_key and d.status='issued' and d.kind='legal_agreement';
 if digest is null or deadline<=now() or link not like 'https://%' then raise check_violation; end if;
 insert into erp_private.portal_signing_requests(document_id,body_sha256,provider_url,expires_at)
 values(record_key,digest,link,deadline)
 on conflict(document_id) do update set body_sha256=excluded.body_sha256,provider_url=excluded.provider_url,
   expires_at=excluded.expires_at,consented_at=null,consented_by=null
 where erp_private.portal_signing_requests.signed_at is null;
 if not found then raise check_violation; end if;
 insert into public.audit_events(actor_id,action,record_type,record_id,updated_values)
 values(actor,'portal.signing_request','admin_document',record_key,jsonb_build_object('body_sha256',digest));
 return digest;
end;
$$;
create function public.portal_signing_completed(record_key uuid,digest text,evidence text)
returns void language plpgsql security definer set search_path='' as $$
begin
 update erp_private.portal_signing_requests s set signed_at=now(),evidence_id=evidence
 where s.document_id=record_key and s.body_sha256=digest and s.consented_at is not null
   and s.signed_at is null and s.expires_at>now() and exists(
     select 1 from public.admin_documents d join erp_private.portal_document_release r on r.document_id=d.id and r.active
     join erp_private.portal_accounts a on a.customer_id=d.customer_id and a.user_id=s.consented_by and a.active
     where d.id=s.document_id and d.status='issued' and d.body_sha256=digest);
 if found then
   insert into public.audit_events(action,record_type,record_id,updated_values)
    values('portal.signing_completed','admin_document',record_key,jsonb_build_object('body_sha256',digest,'evidence',evidence));
 elsif not exists(select 1 from erp_private.portal_signing_requests s
     where s.document_id=record_key and s.body_sha256=digest and s.evidence_id=evidence) then
   raise check_violation;
 end if;
end;
$$;

create function public.portal_handover_file(record_key uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
   'bucket',case when f.storage_scope='construction' then 'erp-construction' else 'erp-private' end,
   'path',case when f.storage_scope='construction' then f.project_id||'/'||f.id else 'inventory/'||f.project_id||'/'||f.id end)
 from public.admin_handovers h join public.admin_allocations a on a.id=h.allocation_id
 join public.finance_purchases p on p.id=a.purchase_id
 join public.project_files f on f.id=h.acknowledgment_file_id
 where h.id=record_key and h.status='recorded' and f.ready_at is not null
   and p.customer_id=erp_private.portal_customer() and a.customer_id=p.customer_id and p.unit_id=a.unit_id
   and f.project_id=p.project_id and f.unit_id=p.unit_id;
$$;

revoke all on function erp_private.portal_customer(),erp_private.portal_file_allowed(text) from public,anon,authenticated;
grant execute on function erp_private.portal_file_allowed(text) to authenticated;
revoke all on function public.portal_invitation(uuid),public.portal_bind(uuid,uuid),public.portal_dashboard(),
 public.portal_document(text,uuid),public.portal_command(text,jsonb),public.portal_staff(text,jsonb),
 public.portal_session() from public,anon,authenticated;
grant execute on function public.portal_invitation(uuid),public.portal_dashboard(),public.portal_document(text,uuid),
 public.portal_command(text,jsonb),public.portal_staff(text,jsonb),public.portal_session() to authenticated;
grant execute on function public.portal_bind(uuid,uuid) to service_role;
revoke all on function public.portal_signing_set(uuid,uuid,text,timestamptz),public.portal_signing_completed(uuid,text,text),
 public.portal_handover_file(uuid) from public,anon,authenticated;
grant execute on function public.portal_signing_set(uuid,uuid,text,timestamptz),public.portal_signing_completed(uuid,text,text) to service_role;
grant execute on function public.portal_handover_file(uuid) to authenticated;
