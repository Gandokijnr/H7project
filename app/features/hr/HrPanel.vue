<script setup lang="ts">
import type { Department, Member } from '#shared/contracts/core'
import { staffRequest } from '~/features/auth/session'
import { list, useOperation, usePermissions } from '~/features/core/data'
import DepartmentSelect from '~/features/core/DepartmentSelect.vue'
import MemberSelect from '~/features/core/MemberSelect.vue'
import HrEmployee from './HrEmployee.vue'
import HrPolicies from './HrPolicies.vue'
import HrDevelopment from './HrDevelopment.vue'
import {
  hrCommand,
  hrList,
  nullable,
  type Employee,
  type ProcessItem,
} from './data'
defineProps<{ section: string }>()
const { can, global } = usePermissions()
const { busy, feedback, run } = useOperation()
const tab = ref<
  'employees' | 'policies' | 'dashboard' | 'activities' | 'development'
>('employees')
const employees = ref<Employee[]>([])
const members = ref<Member[]>([])
const departments = ref<Department[]>([])
const assigned = ref<ProcessItem[]>([])
const dashboard = ref<{
  employees: number
  active: number
  departments: Record<string, number>
  onboarding: number
  on_leave: number
  pending_leave: number
  probation_reviews: number
  performance_reviews: number
  training_completed: number
}>()
const selected = ref('')
const query = ref('')
const employee = computed(() =>
  employees.value.find((row) => row.id === selected.value),
)
const visible = computed(() =>
  employees.value.filter((row) =>
    (row.reference + ' ' + row.full_name)
      .toLowerCase()
      .includes(query.value.trim().toLowerCase()),
  ),
)
const adding = ref(false)
const editor = reactive({
  reference: '',
  fullName: '',
  staffId: '',
  departmentId: '',
  managerId: '',
  designation: '',
  employmentType: '',
  startedOn: '',
})
async function load() {
  employees.value = await hrList<Employee>('employees')
}
onMounted(() =>
  run(async () => {
    ;[members.value, departments.value] = await Promise.all([
      list('directory'),
      list('departments'),
    ])
    await load()
  }),
)
function create() {
  return run(async () => {
    const row = await hrCommand('employee.save', {
      ...editor,
      staffId: nullable(editor.staffId),
      managerId: nullable(editor.managerId),
    })
    await load()
    selected.value = row.id
    adding.value = false
    Object.assign(editor, {
      reference: '',
      fullName: '',
      staffId: '',
      departmentId: '',
      managerId: '',
      designation: '',
      employmentType: '',
      startedOn: '',
    })
  }, 'Employee record created.')
}
function metrics() {
  tab.value = 'dashboard'
  return run(async () => {
    dashboard.value = await staffRequest<NonNullable<typeof dashboard.value>>(
      '/api/v1/hr/dashboard',
    )
  })
}
async function loadActivities() {
  assigned.value = await hrList<ProcessItem>('items')
}
function activities() {
  tab.value = 'activities'
  return run(loadActivities)
}
function complete(id: string) {
  return run(async () => {
    await hrCommand('checklist.complete', { id })
    await loadActivities()
  }, 'Checklist activity completed.')
}
</script>
<template>
  <div class="space-y-5">
    <nav aria-label="Human Resources workspace" class="flex flex-wrap gap-2">
      <button
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'employees'"
        @click="tab = 'employees'"
      >
        Employees
      </button>
      <button
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'policies'"
        @click="tab = 'policies'"
      >
        Policies
      </button>
      <button
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'activities'"
        @click="activities"
      >
        Assigned HR activities
      </button>
      <button
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'development'"
        @click="tab = 'development'"
      >
        Development and attendance
      </button>
      <button
        v-if="can('hr.view')"
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'dashboard'"
        @click="metrics"
      >
        Dashboard
      </button>
    </nav>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <HrPolicies
      v-if="tab === 'policies'"
      :employees="employees"
      :members="members"
    />
    <HrDevelopment
      v-else-if="tab === 'development'"
      :employees="employees"
      :members="members"
      :departments="departments"
    />
    <template v-else-if="tab === 'dashboard' && dashboard">
      <dl class="grid gap-3 sm:grid-cols-3 lg:grid-cols-5">
        <div
          v-for="[label, value] in [
            ['Total employees', dashboard.employees],
            ['Active employees', dashboard.active],
            ['Pending onboarding', dashboard.onboarding],
            ['Employees on leave', dashboard.on_leave],
            ['Pending leave approvals', dashboard.pending_leave],
            ['Upcoming probation reviews', dashboard.probation_reviews],
            ['Outstanding performance reviews', dashboard.performance_reviews],
            ['Training completions', dashboard.training_completed],
          ]"
          :key="label"
          class="rounded border border-line bg-surface p-4"
        >
          <dt class="text-sm text-muted">{{ label }}</dt>
          <dd class="text-2xl font-semibold">{{ value }}</dd>
        </div>
      </dl>
      <UiCard
        ><h2 class="erp-heading">Department distribution</h2>
        <ul class="divide-y divide-line">
          <li
            v-for="(count, key) in dashboard.departments"
            :key="key"
            class="py-2"
          >
            {{ departments.find((row) => row.id === key)?.name }} · {{ count }}
          </li>
        </ul></UiCard
      >
    </template>
    <UiCard v-else-if="tab === 'activities'">
      <h2 class="erp-heading">Assigned HR activities</h2>
      <p v-if="!assigned.length" class="text-muted">No visible activities.</p>
      <ul class="divide-y divide-line">
        <li
          v-for="item in assigned"
          :key="item.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <span
            >{{ item.label }} ·
            {{ item.completed_at ? 'Complete' : 'Pending' }}</span
          >
          <button
            v-if="!item.completed_at && item.kind !== 'document'"
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="complete(item.id)"
          >
            Complete activity
          </button>
          <span
            v-if="!item.completed_at && item.kind === 'document'"
            class="text-sm text-muted"
            >HR must confirm filed evidence.</span
          >
        </li>
      </ul>
    </UiCard>
    <template v-else-if="tab === 'employees'">
      <UiCard>
        <div class="flex flex-wrap justify-between gap-3">
          <label class="erp-form"
            >Search employees<input v-model="query"
          /></label>
          <button
            v-if="can('hr.manage')"
            type="button"
            class="erp-button self-end"
            @click="adding = !adding"
          >
            {{ adding ? 'Cancel new employee' : 'Add employee' }}
          </button>
        </div>
        <form
          v-if="adding"
          class="erp-form mt-4 sm:grid-cols-2"
          @submit.prevent="create"
        >
          <label
            >Employee reference<input
              v-model="editor.reference"
              maxlength="40"
              required
          /></label>
          <label
            >Full name<input v-model="editor.fullName" maxlength="160" required
          /></label>
          <label
            >Department<DepartmentSelect
              v-model="editor.departmentId"
              :departments="departments"
          /></label>
          <label
            >Designation<input
              v-model="editor.designation"
              maxlength="160"
              required
          /></label>
          <label
            >Employment type<input
              v-model="editor.employmentType"
              maxlength="80"
              required
          /></label>
          <label
            >Employment start<input
              v-model="editor.startedOn"
              type="date"
              required
          /></label>
          <label v-if="global('staff.manage')"
            >ERP staff account<MemberSelect
              v-model="editor.staffId"
              :members="members"
              optional
          /></label>
          <label
            >Reporting manager<select v-model="editor.managerId">
              <option value="">None</option>
              <option v-for="row in employees" :key="row.id" :value="row.id">
                {{ row.full_name }}
              </option>
            </select></label
          >
          <button class="erp-primary" :disabled="busy">Create employee</button>
        </form>
        <ul class="mt-4 divide-y divide-line">
          <li v-for="row in visible" :key="row.id" class="py-2">
            <button
              type="button"
              class="text-left underline underline-offset-4"
              @click="selected = row.id"
            >
              {{ row.reference }} · {{ row.full_name }}
            </button>
          </li>
        </ul>
        <p v-if="!visible.length" class="text-muted">
          No visible employee records.
        </p>
      </UiCard>
      <HrEmployee
        v-if="employee"
        :key="employee.id"
        :employee="employee"
        :employees="employees"
        :members="members"
        :departments="departments"
        :refresh="load"
      />
    </template>
  </div>
</template>
