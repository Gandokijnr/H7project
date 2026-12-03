import { setResponseHeader } from 'h3'
import type { StaffOverview } from '../../../../shared/contracts/reporting'
import { apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

export default apiHandler(
  'reporting.me',
  async (event): Promise<StaffOverview> => {
    setResponseHeader(event, 'cache-control', 'private, no-store')
    const { supabase } = await requireUser(event)
    const { profile } = await getStaffContext(supabase)
    const [tasks, approvals, notifications, leads, tickets, employee] =
      await Promise.all([
        supabase
          .from('tasks')
          .select('id,title,due_on')
          .eq('assignee_id', profile.id)
          .in('status', ['open', 'in_progress'])
          .order('due_on', { nullsFirst: false })
          .order('id')
          .limit(10),
        supabase
          .rpc('erp_approval_inbox')
          .select('id,title,approval_due_at')
          .order('approval_due_at', { nullsFirst: false })
          .order('id')
          .limit(10),
        supabase
          .from('notifications')
          .select('id,created_at,kind')
          .eq('recipient_id', profile.id)
          .is('read_at', null)
          .order('created_at', { ascending: false })
          .order('id')
          .limit(10),
        supabase
          .from('sales_leads')
          .select('id,full_name,follow_up_at')
          .eq('representative_id', profile.id)
          .not('stage', 'in', '(payment,not_qualified)')
          .order('follow_up_at', { nullsFirst: false })
          .order('id')
          .limit(10),
        supabase
          .from('relations_tickets')
          .select('id,reference,resolution_due_at')
          .eq('assignee_id', profile.id)
          .in('status', ['assigned', 'in_progress'])
          .order('resolution_due_at')
          .order('id')
          .limit(10),
        supabase
          .from('hr_employees')
          .select('id')
          .eq('staff_id', profile.id)
          .maybeSingle(),
      ])
    const employeeId = databaseResult(employee)?.id
    return {
      tasks: databaseResult(tasks) ?? [],
      approvals:
        (databaseResult(approvals) as StaffOverview['approvals'] | null) ?? [],
      notifications: databaseResult(notifications) ?? [],
      leads: databaseResult(leads) ?? [],
      tickets: databaseResult(tickets) ?? [],
      kpis: employeeId
        ? (databaseResult(
            await supabase
              .from('hr_development')
              .select('actual_value,target_value,measure_unit,ends_on')
              .eq('employee_id', employeeId)
              .eq('kind', 'kpi')
              .eq('status', 'approved')
              .order('ends_on', { ascending: false })
              .order('id')
              .limit(10),
          ) ?? [])
        : [],
    }
  },
)
