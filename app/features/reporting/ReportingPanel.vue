<script setup lang="ts">
import {
  reportSections,
  type ManagementReport,
  type ReportingKpi,
} from '#shared/contracts/reporting'
import { kpiMetrics } from '#shared/validation/reporting'
import type { Department, Member } from '#shared/contracts/core'
import { staffRequest } from '~/features/auth/session'
import {
  formatLabel,
  list,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { downloadBlob, financeDate } from '~/features/finance/data'

type Option = { id: string; name: string }
type Section = keyof typeof reportSections
const route = useRoute()
const { global } = usePermissions()
const { busy, feedback, run } = useOperation()
const today = financeDate()
const requestedSection = String(route.query.report ?? '')
const filters = reactive({
  from: today.slice(0, 7) + '-01',
  to: today,
  department: '',
  project: '',
  staff: '',
  type: '',
  status: '',
  section: Object.hasOwn(reportSections, requestedSection)
    ? requestedSection
    : '',
})
const applied = ref('')
const report = ref<ManagementReport>()
const departments = ref<Department[]>([])
const staff = ref<Member[]>([])
const options = ref<{ projects: Option[]; types: Option[] }>({
  projects: [],
  types: [],
})
const groups = computed(() => [
  ...new Set(report.value?.metrics.map((row) => row.section)),
])
const draft = ref({
  id: '',
  name: '',
  description: '',
  metric: 'leads',
  direction: 'at_least',
  target: '',
})
const editing = ref(false)
const canConfigure = computed(
  () =>
    global('reporting.manage') &&
    !!filters.department &&
    !filters.project &&
    !filters.staff &&
    !filters.type &&
    !filters.status,
)
function query() {
  return new URLSearchParams(
    Object.entries(filters).filter(([, value]) => value),
  ).toString()
}
async function refresh() {
  const params = query()
  report.value = await staffRequest<ManagementReport>(
    '/api/v1/reporting?' + params,
  )
  applied.value = params
}
function update() {
  return run(refresh)
}
onMounted(() =>
  run(async () => {
    await refresh()
    const [departmentsData, members, choices] = await Promise.all([
      list('departments'),
      list('directory'),
      staffRequest<typeof options.value>('/api/v1/reporting/options'),
    ])
    departments.value = departmentsData
    staff.value = members
    options.value = choices
  }),
)
function download(format: 'pdf' | 'xlsx' | 'csv') {
  return run(async () => {
    const exported = await staffRequest<{
      filename: string
      mime: string
      content: string
    }>('/api/v1/reporting?' + applied.value + '&format=' + format)
    const bytes = Uint8Array.from(atob(exported.content), (char) =>
      char.charCodeAt(0),
    )
    downloadBlob(exported.filename, new Blob([bytes], { type: exported.mime }))
  })
}
function editKpi(kpi?: ReportingKpi) {
  draft.value = kpi
    ? {
        id: kpi.id,
        name: kpi.name,
        description: kpi.description,
        metric: kpi.metric,
        direction: kpi.direction,
        target: kpi.target,
      }
    : {
        id: '',
        name: '',
        description: '',
        metric: 'leads',
        direction: 'at_least',
        target: '',
      }
  editing.value = true
}
function saveKpi() {
  return run(async () => {
    await staffRequest('/api/v1/reporting/kpis', {
      method: 'POST',
      body: {
        ...draft.value,
        id: draft.value.id || undefined,
        departmentId: filters.department,
        from: filters.from,
        to: filters.to,
      },
    })
    editing.value = false
    await refresh()
  }, 'KPI saved.')
}
function display(value: string | null, unit: string) {
  if (value === null) return '—'
  if (unit === 'percent') return value + '%'
  const [whole, fractional] = value.split('.')
  const grouped = whole!.replace(/\B(?=(\d{3})+(?!\d))/g, ',')
  const amount = fractional === undefined ? grouped : grouped + '.' + fractional
  return unit === 'NGN' ? '₦' + amount : amount
}
const sectionLink = (section: Section) =>
  '/workspace/' + reportSections[section]
</script>

<template>
  <div class="space-y-7">
    <form
      class="grid gap-3 rounded-xl border border-gray-200 bg-white p-4 sm:grid-cols-2 lg:grid-cols-4"
      @submit.prevent="update"
    >
      <label
        >Start date
        <input
          v-model="filters.from"
          class="report-field"
          type="date"
          :max="filters.to"
          required
      /></label>
      <label
        >End date
        <input
          v-model="filters.to"
          class="report-field"
          type="date"
          :min="filters.from"
          required
      /></label>
      <label
        >Report
        <select v-model="filters.section" class="report-field">
          <option value="">Executive summary</option>
          <option v-for="(_, name) in reportSections" :key="name">
            {{ name }}
          </option>
        </select></label
      >
      <label
        >Department
        <select v-model="filters.department" class="report-field">
          <option value="">All departments</option>
          <option
            v-for="department in departments"
            :key="department.id"
            :value="department.id"
          >
            {{ department.name }}
          </option>
        </select></label
      >
      <label
        >Project
        <select v-model="filters.project" class="report-field">
          <option value="">All projects</option>
          <option
            v-for="project in options.projects"
            :key="project.id"
            :value="project.id"
          >
            {{ project.name }}
          </option>
        </select></label
      >
      <label
        >Staff member
        <select v-model="filters.staff" class="report-field">
          <option value="">All staff</option>
          <option v-for="member in staff" :key="member.id" :value="member.id">
            {{ member.display_name }}
          </option>
        </select></label
      >
      <label
        >Property type
        <select v-model="filters.type" class="report-field">
          <option value="">All types</option>
          <option v-for="type in options.types" :key="type.id" :value="type.id">
            {{ type.name }}
          </option>
        </select></label
      >
      <label
        >Payment transaction status
        <select v-model="filters.status" class="report-field">
          <option value="">All statuses</option>
          <option value="pending">Pending verification</option>
          <option value="verified">Verified</option>
          <option value="rejected">Rejected</option>
        </select></label
      >
      <button
        class="rounded-lg bg-emerald-950 px-4 py-2 text-white disabled:opacity-50"
        type="submit"
        :disabled="busy"
      >
        Apply filters
      </button>
    </form>

    <p v-if="feedback" role="status">{{ feedback }}</p>
    <p v-else-if="busy" role="status">Loading report…</p>
    <template v-if="report">
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <p class="font-semibold">{{ report.from }} to {{ report.to }}</p>
          <p class="text-sm text-gray-600">
            Comparison period {{ report.previousFrom }} to
            {{ report.previousTo }} · Updated
            {{
              new Date(report.evaluatedAt).toLocaleString('en-NG', {
                timeZone: 'Africa/Lagos',
              })
            }}
            WAT
          </p>
          <p class="mt-1 text-sm text-gray-600">
            Stock, balances and queues reflect current records. Figures use your
            operational access.
          </p>
        </div>
        <div v-if="global('reporting.export')" class="flex gap-2">
          <button
            v-for="format in ['pdf', 'csv', 'xlsx'] as const"
            :key="format"
            class="rounded-lg border border-gray-300 bg-white px-3 py-2 text-sm disabled:opacity-50"
            :disabled="busy || query() !== applied"
            @click="download(format)"
          >
            {{ format === 'xlsx' ? 'Excel' : format.toUpperCase() }}
          </button>
        </div>
      </div>
      <p v-if="!groups.length">
        No metrics are available for this report and access scope.
      </p>
      <section
        v-for="section in groups"
        :key="section"
        class="overflow-hidden rounded-xl border border-gray-200 bg-white"
      >
        <header
          class="flex items-center justify-between gap-3 border-b border-gray-200 p-4"
        >
          <h2 class="text-lg font-semibold">{{ section }}</h2>
          <NuxtLink
            class="text-sm font-medium text-emerald-800 underline"
            :to="sectionLink(section)"
            >Open workspace</NuxtLink
          >
        </header>
        <table class="w-full text-left text-sm">
          <thead class="bg-gray-50 text-gray-600">
            <tr>
              <th class="p-3" scope="col">Measure</th>
              <th class="p-3 text-right" scope="col">Current</th>
              <th class="p-3 text-right" scope="col">Comparison</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in report.metrics.filter(
                (item) => item.section === section,
              )"
              :key="row.code"
              class="border-t border-gray-100"
            >
              <th class="p-3 font-medium" scope="row">{{ row.label }}</th>
              <td class="p-3 text-right tabular-nums">
                {{ display(row.current, row.unit) }}
              </td>
              <td class="p-3 text-right tabular-nums">
                {{ display(row.previous, row.unit) }}
              </td>
            </tr>
          </tbody>
        </table>
      </section>
      <section
        v-if="report.work.length"
        class="rounded-xl border border-gray-200 bg-white p-4"
      >
        <h2 class="mb-3 text-lg font-semibold">Open tasks</h2>
        <ul class="divide-y divide-gray-100">
          <li
            v-for="task in report.work"
            :key="task.id"
            class="flex flex-wrap justify-between gap-2 py-2"
          >
            <NuxtLink
              :to="{ path: '/workspace/tasks', query: { task: task.id } }"
              class="text-sm text-emerald-800 underline"
              >{{ task.title }}</NuxtLink
            >
            <span v-if="task.dueOn" class="text-sm text-gray-600"
              >Due {{ task.dueOn }}</span
            >
          </li>
        </ul>
      </section>
      <section
        v-if="report.departments.length"
        class="rounded-xl border border-gray-200 bg-white p-4"
      >
        <h2 class="mb-3 text-lg font-semibold">Department workloads</h2>
        <ul class="divide-y divide-gray-100">
          <li
            v-for="department in report.departments"
            :key="department.name"
            class="flex flex-wrap justify-between gap-2 py-2"
          >
            <span>{{ department.name }}</span><span
              >{{ department.open }} open ·
              {{ department.overdue }} overdue</span
            >
          </li>
        </ul>
      </section>
      <section
        v-if="report.kpis.length || global('reporting.manage')"
        class="space-y-3 rounded-xl border border-gray-200 bg-white p-4"
      >
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="text-lg font-semibold">Reporting KPIs</h2>
          <button
            v-if="canConfigure && query() === applied"
            class="text-sm font-medium text-emerald-800 underline"
            @click="editKpi()"
          >
            Add KPI
          </button>
        </div>
        <p v-if="!report.kpis.length" class="text-sm text-gray-600">
          Select a department and the exact KPI period. Clear project, staff,
          property type and transaction status filters to evaluate
          department-wide targets.
        </p>
        <ul v-else class="divide-y divide-gray-100">
          <li v-for="kpi in report.kpis" :key="kpi.id" class="space-y-1 py-3">
            <div class="flex justify-between gap-2">
              <strong>{{ kpi.name }}</strong><button
                v-if="canConfigure && query() === applied"
                class="text-sm text-emerald-800 underline"
                @click="editKpi(kpi)"
              >
                Edit
              </button>
            </div>
            <p class="text-sm text-gray-600">{{ kpi.description }}</p>
            <p class="text-sm">
              {{ kpiMetrics[kpi.metric as keyof typeof kpiMetrics] }} · Actual
              {{ kpi.actual ?? '—' }} · Target
              {{ formatLabel(kpi.direction).toLowerCase() }} {{ kpi.target }} ·
              {{ formatLabel(kpi.status) }}
            </p>
          </li>
        </ul>
        <form
          v-if="editing && canConfigure && query() === applied"
          class="grid gap-3 border-t border-gray-200 pt-4 sm:grid-cols-2"
          @submit.prevent="saveKpi"
        >
          <label
            >Name
            <input
              v-model="draft.name"
              class="report-field"
              maxlength="120"
              required
          /></label>
          <label
            >Description
            <input
              v-model="draft.description"
              class="report-field"
              maxlength="500"
              required
          /></label>
          <label
            >Calculation
            <select v-model="draft.metric" class="report-field">
              <option
                v-for="(label, code) in kpiMetrics"
                :key="code"
                :value="code"
              >
                {{ label }}
              </option>
            </select></label
          >
          <label
            >Target direction
            <select v-model="draft.direction" class="report-field">
              <option value="at_least">At least</option>
              <option value="at_most">At most</option>
            </select></label
          >
          <label
            >Target
            <input
              v-model="draft.target"
              class="report-field"
              inputmode="decimal"
              required
          /></label>
          <div class="flex items-end gap-4">
            <button
              class="rounded-lg bg-emerald-950 px-4 py-2 text-white disabled:opacity-50"
              :disabled="busy"
            >
              Save KPI</button
            ><button type="button" @click="editing = false">Cancel</button>
          </div>
        </form>
      </section>
    </template>
  </div>
</template>

<style scoped>
.report-field {
  display: block;
  width: 100%;
  border: 1px solid #d1d5db;
  border-radius: 0.5rem;
  padding: 0.5rem;
  margin-top: 0.25rem;
  background: white;
}
</style>
