<script setup lang="ts">
import StaffPanel from '~/features/core/StaffPanel.vue'
import HrPanel from '~/features/hr/HrPanel.vue'
import DepartmentPanel from '~/features/core/DepartmentPanel.vue'
import RolesPanel from '~/features/core/RolesPanel.vue'
import WorkflowPanel from '~/features/core/WorkflowPanel.vue'
import TaskPanel from '~/features/core/TaskPanel.vue'
import AccountPanel from '~/features/core/AccountPanel.vue'
import ProjectPanel from '~/features/inventory/ProjectPanel.vue'
import PropertyTypePanel from '~/features/inventory/PropertyTypePanel.vue'
import SalesPanel from '~/features/sales/SalesPanel.vue'
import FinancePanel from '~/features/finance/FinancePanel.vue'
import AdminPanel from '~/features/administration/AdminPanel.vue'
import RelationsPanel from '~/features/relations/RelationsPanel.vue'
import ReportingPanel from '~/features/reporting/ReportingPanel.vue'
import PortalStaffPanel from '~/features/portal/PortalStaffPanel.vue'
import IntegrationsPanel from '~/features/integrations/IntegrationsPanel.vue'
import StaffOverviewPanel from '~/features/reporting/StaffOverviewPanel.vue'
import { adminAccess } from '#shared/validation/administration'
import { financeAccess } from '#shared/validation/finance'
import { salesAccess } from '#shared/validation/sales'
import { usePermissions } from '~/features/core/data'
import { inventoryAccess, typeAccess } from '#shared/validation/inventory'

definePageMeta({ layout: 'workspace', middleware: 'staff' })
const route = useRoute()
const { can, global } = usePermissions()
const panels = {
  'customer-portal': {
    title: 'Customer portal administration',
    component: PortalStaffPanel,
    allowed: () =>
      global('portal.manage') || can(...financeAccess, 'relations.view'),
  },
  integrations: {
    title: 'Integrations',
    component: IntegrationsPanel,
    allowed: () => global('integrations.manage'),
  },
  reporting: {
    title: 'Management reporting',
    component: ReportingPanel,
    allowed: () => global('reporting.view'),
  },
  'my-work': {
    title: 'My work',
    component: StaffOverviewPanel,
    allowed: () => true,
  },
  hr: { title: 'Human Resources', component: HrPanel, allowed: () => true },
  'client-relations': {
    title: 'Client Relations',
    component: RelationsPanel,
    allowed: () => can('relations.view'),
  },
  administration: {
    title: 'Administration',
    component: AdminPanel,
    allowed: () => can(...adminAccess),
  },
  finance: {
    title: 'Finance',
    component: FinancePanel,
    allowed: () => can(...financeAccess),
  },
  sales: {
    title: 'Marketing and Sales',
    component: SalesPanel,
    allowed: () => can(...salesAccess),
  },
  projects: {
    title: 'Project portfolio',
    component: ProjectPanel,
    allowed: () => can(...inventoryAccess),
  },
  'property-types': {
    title: 'Property types',
    component: PropertyTypePanel,
    allowed: () => can(...typeAccess),
  },
  tasks: { title: 'Assigned tasks', component: TaskPanel, allowed: () => true },
  approvals: {
    title: 'Approval inbox',
    component: WorkflowPanel,
    allowed: () => true,
  },
  workflows: {
    title: 'Workflows',
    component: WorkflowPanel,
    allowed: () =>
      can(
        'workflows.view',
        'workflows.create',
        'workflows.manage',
        'workflows.submit',
      ),
  },
  staff: {
    title: 'Staff management',
    component: StaffPanel,
    allowed: () => can('staff.view', 'staff.manage'),
  },
  departments: {
    title: 'Departments',
    component: DepartmentPanel,
    allowed: () => can('departments.view', 'departments.manage'),
  },
  roles: {
    title: 'Roles and permissions',
    component: RolesPanel,
    allowed: () => global('roles.view', 'roles.manage'),
  },
  settings: {
    title: 'System settings',
    component: AccountPanel,
    allowed: () => global('settings.manage', 'settings.view'),
  },
  audit: {
    title: 'Audit history',
    component: AccountPanel,
    allowed: () => global('audit.view'),
  },
  profile: {
    title: 'Your profile',
    component: AccountPanel,
    allowed: () => true,
  },
  notifications: {
    title: 'Notifications',
    component: AccountPanel,
    allowed: () => true,
  },
}
const section = computed(() => String(route.params.section))
const departmentalReports: Record<string, string> = {
  hr: 'Human Resources',
  'client-relations': 'Client Relations',
  administration: 'Administration',
  finance: 'Finance',
  sales: 'Marketing and Sales',
  projects: 'Projects',
  approvals: 'Legal',
}
const departmentReport = computed(() => departmentalReports[section.value])
const panel = computed(() =>
  Object.hasOwn(panels, section.value)
    ? panels[section.value as keyof typeof panels]
    : null,
)
useHead(() => ({
  title: panel.value ? panel.value.title + ' | Hall 7 ERP' : 'Hall 7 ERP',
}))
</script>

<template>
  <div>
    <h1 class="mb-7 text-3xl font-semibold tracking-tight sm:text-4xl">
      {{ panel?.title ?? 'Page unavailable' }}
    </h1>
    <div
      v-if="panel?.allowed() && departmentReport && global('reporting.view')"
      class="mb-4 flex flex-wrap gap-4 text-sm text-emerald-800 underline"
    >
      <NuxtLink
        :to="{
          path: '/workspace/reporting',
          query: { report: departmentReport },
        }"
        >{{ departmentReport }} report</NuxtLink
      >
      <NuxtLink
        v-if="section === 'administration'"
        :to="{
          path: '/workspace/reporting',
          query: { report: 'Document Control' },
        }"
        >Document Control report</NuxtLink
      >
    </div>
    <component
      :is="panel.component"
      v-if="panel?.allowed()"
      :key="section"
      :section="section"
    />
    <p v-else>This area is unavailable with your current permissions.</p>
  </div>
</template>
