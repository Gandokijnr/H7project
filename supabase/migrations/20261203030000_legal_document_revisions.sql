alter table public.admin_templates drop constraint admin_templates_kind_check;
alter table public.admin_templates add constraint admin_templates_kind_check check(kind in (
  'offer_letter','application_form','allocation_letter','payment_acknowledgment','legal_agreement','other'
));

alter table public.admin_documents
  add column supersedes_id uuid unique references public.admin_documents(id),
  add column body_sha256 text;
update public.admin_documents set body_sha256=encode(sha256(convert_to(body,'UTF8')),'hex');
alter table public.admin_documents alter column body_sha256 set not null;

create function erp_private.admin_preserve_document()
returns trigger language plpgsql set search_path='' as $$
begin
  if tg_op='INSERT' then
    new.body_sha256:=encode(sha256(convert_to(new.body,'UTF8')),'hex');
  elsif (to_jsonb(new)-array['status','workflow_id','issued_at','issued_by','archived_at','supersedes_id'])
    <> (to_jsonb(old)-array['status','workflow_id','issued_at','issued_by','archived_at','supersedes_id'])
    or (new.supersedes_id is distinct from old.supersedes_id and (old.status<>'draft' or old.supersedes_id is not null))
    or (old.issued_at is not null and (
      new.issued_at is distinct from old.issued_at or new.issued_by is distinct from old.issued_by
      or new.workflow_id is distinct from old.workflow_id or new.status not in ('issued','archived')
    )) then
    raise check_violation;
  end if;
  return new;
end;
$$;
create trigger admin_document_snapshot before insert or update on public.admin_documents
for each row execute function erp_private.admin_preserve_document();
revoke all on function erp_private.admin_preserve_document() from public,anon,authenticated;

alter function erp_private.admin_draft(jsonb) rename to admin_create_document_snapshot;
create function erp_private.admin_draft(payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  prior_key uuid := (payload->>'supersedesId')::uuid;
  prior_doc public.admin_documents;
  next_doc public.admin_documents;
  target uuid;
begin
  if prior_key is not null then
    select * into strict prior_doc from public.admin_documents where id=prior_key for update;
    if not erp_private.admin_customer_has('admin.documents',prior_doc.customer_id,prior_doc.project_id) then
      raise insufficient_privilege;
    end if;
    if prior_doc.kind<>'legal_agreement' or prior_doc.status not in ('issued','archived','rejected') then
      raise check_violation;
    end if;
  end if;
  target:=erp_private.admin_create_document_snapshot(payload);
  if prior_key is not null then
    select * into strict next_doc from public.admin_documents where id=target;
    if next_doc.kind<>prior_doc.kind or next_doc.customer_id<>prior_doc.customer_id
      or next_doc.project_id is distinct from prior_doc.project_id
      or next_doc.unit_id is distinct from prior_doc.unit_id
      or next_doc.purchase_id is distinct from prior_doc.purchase_id then
      raise check_violation;
    end if;
    update public.admin_documents set supersedes_id=prior_key where id=target;
    perform erp_private.audit('admin.document_revision_created','admin_document',target,null,
      jsonb_build_object('supersedes_id',prior_key,'body_sha256',next_doc.body_sha256));
  end if;
  return target;
end;
$$;
revoke all on function erp_private.admin_draft(jsonb) from public,anon,authenticated;

create or replace view public.admin_document_details with (security_invoker=true) as
select d.id,d.customer_id,d.project_id,d.unit_id,d.purchase_id,d.offer_id,d.allocation_id,d.payment_id,
  d.version_id,d.kind,d.title,d.reference,d.body,d.document_date,d.author_id,d.workflow_id,d.status,
  d.created_at,d.issued_at,d.issued_by,d.archived_at,public.admin_review_state(d.workflow_id) as review_status,
  d.supersedes_id,d.body_sha256
from public.admin_documents d;

create function public.erp_legal_review(workflow_key uuid)
returns table(id uuid, reference text, title text, body text, body_sha256 text)
language sql stable security definer set search_path='' as $$
  select d.id,d.reference,d.title,d.body,d.body_sha256
  from public.admin_documents d join public.workflow_instances w on w.id=d.workflow_id
  where w.id=workflow_key and d.kind='legal_agreement' and d.status='submitted'
    and w.status='pending_approval' and (
      erp_private.workflow_authorized('workflow.approve',jsonb_build_object('id',w.id))
      or erp_private.workflow_authorized('workflow.reject',jsonb_build_object('id',w.id))
    );
$$;
revoke all on function public.erp_legal_review(uuid) from public,anon,authenticated;
grant execute on function public.erp_legal_review(uuid) to authenticated;

create or replace function public.admin_dashboard()
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
  'legal_reviews',(select count(*) from public.admin_document_details
    where kind='legal_agreement' and status='submitted' and review_status in ('submitted','pending_approval')),
  'pending_approvals',(select count(*) from public.admin_document_details
    where status='submitted' and review_status in ('submitted','pending_approval')),
  'overdue_approvals',(select count(*) from public.admin_document_details d
    join public.workflow_instances w on w.id=d.workflow_id
    where d.status='submitted' and w.status='pending_approval' and w.approval_due_at<=now()),
  'documents',(select count(*) from public.admin_documents where status in ('draft','submitted')),
  'kyc',(select count(*) from public.admin_kyc_files where current_version and status='pending'),
  'issued',(select count(*) from public.admin_document_details
    where status in ('issued','archived') or (status='submitted' and review_status='approved')),
  'allocations',(select count(*) from public.admin_allocations where status='pending'),
  'completed',(select count(*) from public.admin_allocations where status='allocated'),
  'attention',(select count(*) from (
    select customer_id from public.admin_documents where status='submitted'
    union select customer_id from public.admin_kyc_files where current_version and status in ('pending','rejected')
    union select customer_id from public.admin_allocations where status='pending'
    union select customer_id from public.finance_balances where overdue>0 and customer_id in(select id from public.admin_customers())
    union select id from public.admin_missing_kyc()
  ) scoped)
 );
$$;
