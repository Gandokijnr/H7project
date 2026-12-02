create or replace function public.erp_authorize(action_name text, payload jsonb)
returns boolean language plpgsql stable security definer set search_path = '' as $$
begin
  if action_name like 'workflow.%' then
    return erp_private.workflow_authorized(action_name,payload);
  elsif action_name like 'task.%' then
    return erp_private.task_authorized(action_name,payload);
  elsif action_name='notification.read' then
    return erp_private.active_staff() and exists(
      select 1 from public.notifications where id=(payload->>'id')::uuid and recipient_id=auth.uid() and deliver_at<=now());
  end if;
  return erp_private.staff_authorized(action_name,payload);
end;
$$;

create function public.sales_dashboard()
returns jsonb language sql stable security invoker set search_path='' as $$
 with lead as (
   select id,stage,source,representative_id,created_at,stage_at,follow_up_at,estimated_value
   from public.sales_leads
 ), summary as (
   select count(*) total,
     count(*) filter(where created_at>=now()-interval '7 days') new_leads,
     count(*) filter(where representative_id is not null) assigned,
     count(*) filter(where follow_up_at<now() and lead.stage not in ('payment','not_qualified')) overdue,
     count(*) filter(where lead.stage in ('qualified','offer_letter','payment')) qualified,
     count(*) filter(where lead.stage='not_qualified') disqualified,
     count(*) filter(where stage_at>=now()-interval '7 days') age_0_7,
     count(*) filter(where stage_at<now()-interval '7 days' and stage_at>=now()-interval '30 days') age_8_30,
     count(*) filter(where stage_at<now()-interval '30 days') age_over_30,
     coalesce(round(sum(estimated_value*probability/100) filter(where lead.stage not in ('payment','not_qualified')),2),0)::text forecast
   from lead left join public.sales_forecast_probabilities p on p.stage=lead.stage
 )
 select to_jsonb(summary) || jsonb_build_object(
   'upcoming',(select count(*) from public.sales_inspections where status='booked' and scheduled_at>=now()),
   'funnel',coalesce((select jsonb_object_agg(stage,total) from (select stage,count(*) total from lead group by stage) f),'{}'),
   'sources',coalesce((select jsonb_agg(to_jsonb(s) order by source) from (
     select source,count(*) total,count(*) filter(where stage in ('qualified','offer_letter','payment')) qualified from lead group by source
   ) s),'[]'),
   'representatives',coalesce((select jsonb_agg(to_jsonb(r) order by representative_id) from (
     select representative_id,count(*) total,count(*) filter(where stage in ('qualified','offer_letter','payment')) qualified,
       count(*) filter(where follow_up_at<now() and stage not in ('payment','not_qualified')) overdue
     from lead where representative_id is not null group by representative_id
   ) r),'[]')
 ) from summary;
$$;
revoke all on function public.sales_dashboard() from public,anon,authenticated;
grant execute on function public.sales_dashboard() to authenticated;
