<script setup lang="ts">
import type { Department, Member } from '#shared/contracts/core'
import type { HrAction } from '#shared/validation/hr'
import { useStaffSession } from '~/features/auth/session'
import {
  formatLabel,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import DepartmentSelect from '~/features/core/DepartmentSelect.vue'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { financeDate } from '~/features/finance/data'
import HrFiles from './HrFiles.vue'
import {
  hrCommand,
  hrList,
  nullable,
  type Employee,
  type EmployeePrivate,
  type HrFile,
  type LeaveType,
  type Leave,
  type Balance,
  type Checklist,
  type Process,
  type ProcessItem,
  type ExitInterview,
  type Discipline,
} from './data'

const props = defineProps<{
  employee: Employee
  employees: Employee[]
  members: Member[]
  departments: Department[]
  refresh: () => Promise<void>
}>()
const session = useStaffSession()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const tab = ref<'profile' | 'leave' | 'processes' | 'discipline'>('profile')
const own = computed(
  () => props.employee.staff_id === session.context?.profile.id,
)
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
const contact = reactive({ email: '', phone: '', address: '', birthDate: '' })
const leave = reactive({ leaveTypeId: '', startsOn: '', endsOn: '' })
const entitlement = reactive({
  leaveTypeId: '',
  year: Number(financeDate().slice(0, 4)),
  days: 0,
})
const processDraft = reactive({
  kind: 'onboarding',
  checklistId: '',
  assigneeId: '',
  effectiveOn: '',
  reason: '',
})
const caseDraft = reactive({
  title: '',
  incidentOn: financeDate(),
  narrative: '',
  investigatorId: '',
  reviewerId: '',
})
const fileChoice = reactive<Record<string, string>>({})
const interviews = reactive<Record<string, string>>({})
const outcomes = reactive<Record<string, string>>({})
const files = ref<HrFile[]>([])
const types = ref<LeaveType[]>([])
const balances = ref<Balance[]>([])
const leaves = ref<Leave[]>([])
const templates = ref<Checklist[]>([])
const processes = ref<Process[]>([])
const items = ref<ProcessItem[]>([])
const exits = ref<ExitInterview[]>([])
const cases = ref<Discipline[]>([])
const personalFiles = computed(() => files.value.filter((row) => !row.case_id))
const calendarMonth = ref(financeDate().slice(0, 7))
const calendar = computed(() =>
  leaves.value
    .filter(
      (row) =>
        row.status === 'approved' &&
        row.starts_on <= calendarMonth.value + '-31' &&
        row.ends_on >= calendarMonth.value + '-01',
    )
    .sort((a, b) => a.starts_on.localeCompare(b.starts_on)),
)
function resetEditor() {
  const e = props.employee
  Object.assign(editor, {
    reference: e.reference,
    fullName: e.full_name,
    staffId: e.staff_id ?? '',
    departmentId: e.department_id,
    managerId: e.manager_id ?? '',
    designation: e.designation,
    employmentType: e.employment_type,
    startedOn: e.started_on,
  })
}
async function loadFiles() {
  files.value = await hrList<HrFile>('files', { employee: props.employee.id })
}
async function load() {
  const filter = { employee: props.employee.id }
  let personal: EmployeePrivate[]
  ;[
    types.value,
    balances.value,
    leaves.value,
    templates.value,
    processes.value,
    exits.value,
    cases.value,
    personal,
  ] = await Promise.all([
    hrList<LeaveType>('leave-types'),
    hrList<Balance>('balances', filter),
    hrList<Leave>('leave', filter),
    can('hr.manage') ? hrList<Checklist>('checklists') : [],
    hrList<Process>('processes', filter),
    can('hr.confidential') ? hrList<ExitInterview>('interviews', filter) : [],
    can('hr.discipline') ? hrList<Discipline>('discipline', filter) : [],
    can('hr.confidential') ? hrList<EmployeePrivate>('private', filter) : [],
  ])
  Object.assign(contact, {
    email: personal[0]?.personal_email ?? '',
    phone: personal[0]?.phone ?? '',
    address: personal[0]?.address ?? '',
    birthDate: personal[0]?.birth_date ?? '',
  })
  items.value = (
    await Promise.all(
      processes.value.map((row) =>
        hrList<ProcessItem>('items', { parent: row.id }),
      ),
    )
  ).flat()
  await loadFiles()
}
onMounted(() => {
  resetEditor()
  return run(load)
})
function save(action: HrAction, body: object, after?: () => void) {
  return run(async () => {
    await hrCommand(action, { employeeId: props.employee.id, ...body })
    after?.()
    await props.refresh()
    await load()
  }, 'HR record saved.')
}
function saveEmployee() {
  return save('employee.save', {
    ...editor,
    id: props.employee.id,
    staffId: nullable(editor.staffId),
    managerId: nullable(editor.managerId),
  })
}
function startProcess() {
  return processDraft.kind === 'exit'
    ? save('exit.start', {
        checklistId: processDraft.checklistId,
        assigneeId: nullable(processDraft.assigneeId),
        effectiveOn: processDraft.effectiveOn,
        reason: processDraft.reason,
      })
    : save('onboarding.start', {
        checklistId: processDraft.checklistId,
        assigneeId: nullable(processDraft.assigneeId),
      })
}
</script>
<template>
  <div class="space-y-5">
    <UiCard>
      <h2 class="erp-heading">{{ employee.full_name }}</h2>
      <p class="text-muted">
        {{ employee.reference }} · {{ employee.designation }} ·
        {{ formatLabel(employee.status) }}
      </p>
      <nav aria-label="Employee record" class="mt-4 flex flex-wrap gap-2">
        <button
          v-for="item in [
            'profile',
            'leave',
            'processes',
            'discipline',
          ] as const"
          v-show="item !== 'discipline' || can('hr.discipline')"
          :key="item"
          type="button"
          class="erp-button"
          :aria-pressed="tab === item"
          @click="tab = item"
        >
          {{ formatLabel(item) }}
        </button>
      </nav>
    </UiCard>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <template v-if="tab === 'profile'">
      <UiCard>
        <h2 class="erp-heading">Employment details</h2>
        <p class="mb-3">
          {{ employee.employment_type }} · Started {{ employee.started_on }} ·
          {{
            departments.find((row) => row.id === employee.department_id)?.name
          }}
        </p>
        <p class="mb-4 text-sm text-muted">
          ERP account ·
          {{
            employee.staff_id
              ? memberName(members, employee.staff_id)
              : 'No linked login'
          }}
        </p>
        <form
          v-if="can('hr.manage') && employee.status === 'active'"
          class="erp-form sm:grid-cols-2"
          @submit.prevent="saveEmployee"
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
          <label
            >Department<DepartmentSelect
              v-model="editor.departmentId"
              :departments="departments"
          /></label>
          <label
            >ERP staff account<MemberSelect
              v-model="editor.staffId"
              :members="members"
              optional
          /></label>
          <label
            >Reporting manager<select v-model="editor.managerId">
              <option value="">None</option>
              <option
                v-for="row in employees.filter(
                  (entry) => entry.id !== employee.id,
                )"
                :key="row.id"
                :value="row.id"
              >
                {{ row.full_name }}
              </option>
            </select></label
          >
          <button class="erp-primary" :disabled="busy">
            Save employment details
          </button>
        </form>
      </UiCard>
      <UiCard v-if="can('hr.confidential')">
        <h2 class="erp-heading">Confidential contact details</h2>
        <form
          class="erp-form mb-4 sm:grid-cols-2"
          @submit.prevent="
            save('employee.private', {
              ...contact,
              email: nullable(contact.email),
              birthDate: nullable(contact.birthDate),
            })
          "
        >
          <label
            >Personal email<input v-model="contact.email" type="email"
          /></label>
          <label>Phone<input v-model="contact.phone" maxlength="80" /></label>
          <label
            >Address<input v-model="contact.address" maxlength="500"
          /></label>
          <label
            >Date of birth<input v-model="contact.birthDate" type="date"
          /></label>
          <button class="erp-primary" :disabled="busy">
            Save confidential details
          </button>
        </form>
        <HrFiles
          :employee-id="employee.id"
          :files="personalFiles"
          :refresh="loadFiles"
        />
      </UiCard>
    </template>
    <template v-else-if="tab === 'leave'">
      <UiCard>
        <h2 class="erp-heading">Leave entitlement and balance</h2>
        <ul class="mb-4 divide-y divide-line">
          <li
            v-for="row in balances"
            :key="row.leave_type_id + row.entitlement_year"
            class="py-2"
          >
            {{ types.find((item) => item.id === row.leave_type_id)?.name }} ·
            {{ row.entitlement_year }} · {{ row.entitled }} entitled ·
            {{ row.used }} used · {{ row.reserved }} pending ·
            {{ row.available }} available
          </li>
        </ul>
        <form
          v-if="can('hr.manage')"
          class="erp-form sm:grid-cols-2"
          @submit.prevent="
            save('leave.entitlement', {
              ...entitlement,
              year: Number(entitlement.year),
              days: Number(entitlement.days),
            })
          "
        >
          <label
            >Entitlement type<select v-model="entitlement.leaveTypeId" required>
              <option value="">Select type</option>
              <option v-for="row in types" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <label
            >Year<input
              v-model="entitlement.year"
              type="number"
              min="1900"
              max="9999"
              required
          /></label>
          <label
            >Company-approved days<input
              v-model="entitlement.days"
              type="number"
              min="0"
              max="366"
              required
          /></label>
          <button class="erp-button self-end" :disabled="busy">
            Save entitlement
          </button>
        </form>
      </UiCard>
      <UiCard v-if="(own || can('hr.manage')) && employee.status === 'active'">
        <h2 class="erp-heading">Apply for leave</h2>
        <form
          class="erp-form sm:grid-cols-2"
          @submit.prevent="save('leave.apply', leave)"
        >
          <label
            >Leave type<select v-model="leave.leaveTypeId" required>
              <option value="">Select type</option>
              <option v-for="row in types" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <label
            >Start date<input v-model="leave.startsOn" type="date" required
          /></label>
          <label
            >End date<input v-model="leave.endsOn" type="date" required
          /></label>
          <button class="erp-primary self-end" :disabled="busy">
            Submit leave application
          </button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Leave calendar</h2>
        <label class="erp-form mb-3"
          >Month<input v-model="calendarMonth" type="month"
        /></label>
        <p v-if="!calendar.length" class="mb-4 text-muted">
          No approved leave in this month.
        </p>
        <ol v-else class="mb-4">
          <li v-for="row in calendar" :key="row.id">
            {{ row.starts_on }} to {{ row.ends_on }} ·
            {{ types.find((item) => item.id === row.leave_type_id)?.name }}
          </li>
        </ol>
        <h3 class="font-semibold">Leave history</h3>
        <ul class="divide-y divide-line">
          <li
            v-for="row in leaves"
            :key="row.id"
            class="flex flex-wrap items-center gap-3 py-2"
          >
            <span
              >{{ row.starts_on }} to {{ row.ends_on }} · {{ row.days }} days ·
              {{ formatLabel(row.status) }}</span
            >
            <button
              v-if="
                row.status === 'pending' &&
                !own &&
                row.requested_by !== session.context?.profile.id &&
                can('hr.finalize')
              "
              class="erp-button"
              type="button"
              :disabled="busy"
              @click="save('leave.finalize', { id: row.id })"
            >
              Apply leave decision
            </button>
          </li>
        </ul>
      </UiCard>
    </template>
    <template v-else-if="tab === 'processes'">
      <UiCard v-if="can('hr.manage') && employee.status === 'active'">
        <h2 class="erp-heading">Start onboarding or exit</h2>
        <form class="erp-form sm:grid-cols-2" @submit.prevent="startProcess">
          <label
            >Process<select
              v-model="processDraft.kind"
              @change="processDraft.checklistId = ''"
            >
              <option value="onboarding">Onboarding</option>
              <option value="exit">Exit</option>
            </select></label
          >
          <label
            >Published checklist<select
              v-model="processDraft.checklistId"
              required
            >
              <option value="">Select template</option>
              <option
                v-for="row in templates.filter(
                  (entry) => entry.kind === processDraft.kind,
                )"
                :key="row.id"
                :value="row.id"
              >
                {{ row.name }}
              </option>
            </select></label
          >
          <label
            >Fallback staff assignee<MemberSelect
              v-model="processDraft.assigneeId"
              :members="members"
              optional
          /></label>
          <template v-if="processDraft.kind === 'exit'">
            <label
              >Effective exit date<input
                v-model="processDraft.effectiveOn"
                type="date"
                required
            /></label>
            <label
              >Exit or resignation reason<textarea
                v-model="processDraft.reason"
                maxlength="4000"
                required
              />
            </label>
          </template>
          <button class="erp-primary" :disabled="busy">Start process</button>
        </form>
      </UiCard>
      <UiCard v-for="process in processes" :key="process.id">
        <h2 class="erp-heading">
          {{ formatLabel(process.kind) }} · {{ formatLabel(process.status) }}
        </h2>
        <ul class="divide-y divide-line">
          <li
            v-for="item in items.filter((row) => row.process_id === process.id)"
            :key="item.id"
            class="py-3"
          >
            <p>
              {{ item.label }} · {{ memberName(members, item.assignee_id) }} ·
              {{ item.completed_at ? 'Complete' : 'Pending' }}
            </p>
            <form
              v-if="
                !item.completed_at &&
                ['open', 'approved'].includes(process.status) &&
                (can('hr.manage') ||
                  item.assignee_id === session.context?.profile.id)
              "
              class="erp-form mt-2"
              @submit.prevent="
                save('checklist.complete', {
                  id: item.id,
                  fileId: nullable(fileChoice[item.id] ?? ''),
                })
              "
            >
              <label v-if="item.kind === 'document'"
                >Collected evidence<select
                  v-model="fileChoice[item.id]"
                  required
                >
                  <option value="">Select supporting document</option>
                  <option
                    v-for="file in personalFiles"
                    :key="file.id"
                    :value="file.id"
                  >
                    {{ file.name }}
                  </option>
                </select></label
              >
              <button class="erp-button" :disabled="busy">
                Complete activity
              </button>
            </form>
          </li>
        </ul>
        <button
          v-if="
            process.kind === 'onboarding' &&
            process.status === 'open' &&
            can('hr.manage')
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="save('onboarding.complete', { id: process.id })"
        >
          Complete onboarding
        </button>
        <button
          v-if="
            process.kind === 'exit' &&
            process.status === 'pending' &&
            process.created_by !== session.context?.profile.id &&
            can('hr.finalize')
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="save('exit.review', { id: process.id })"
        >
          Apply exit approval decision
        </button>
        <form
          v-if="
            process.kind === 'exit' &&
            process.status === 'approved' &&
            process.created_by !== session.context?.profile.id &&
            can('hr.finalize') &&
            can('hr.confidential')
          "
          class="erp-form mt-4"
          @submit.prevent="
            save('exit.complete', {
              id: process.id,
              interview: interviews[process.id],
            })
          "
        >
          <label
            >Confidential exit interview<textarea
              v-model="interviews[process.id]"
              maxlength="8000"
              required
            />
          </label>
          <button class="erp-primary" :disabled="busy">
            Complete exit and deactivate linked login
          </button>
        </form>
        <p
          v-if="exits.some((row) => row.process_id === process.id)"
          class="mt-4 whitespace-pre-wrap"
        >
          {{ exits.find((row) => row.process_id === process.id)?.notes }}
        </p>
      </UiCard>
    </template>
    <template v-else-if="can('hr.discipline')">
      <UiCard>
        <h2 class="erp-heading">Register confidential incident</h2>
        <form
          class="erp-form sm:grid-cols-2"
          @submit.prevent="
            save('discipline.create', caseDraft, () => {
              caseDraft.title = ''
              caseDraft.narrative = ''
            })
          "
        >
          <label
            >Incident title<input
              v-model="caseDraft.title"
              maxlength="160"
              required
          /></label>
          <label
            >Incident date<input
              v-model="caseDraft.incidentOn"
              type="date"
              required
          /></label>
          <label
            >Investigator<MemberSelect
              v-model="caseDraft.investigatorId"
              :members="members"
          /></label>
          <label
            >Independent reviewer<MemberSelect
              v-model="caseDraft.reviewerId"
              :members="members"
          /></label>
          <label class="sm:col-span-2"
            >Incident record<textarea
              v-model="caseDraft.narrative"
              maxlength="8000"
              required
            />
          </label>
          <button class="erp-primary" :disabled="busy">
            Register incident
          </button>
        </form>
      </UiCard>
      <UiCard v-for="row in cases" :key="row.id">
        <h2 class="erp-heading">
          {{ row.title }} · {{ formatLabel(row.status) }}
        </h2>
        <p class="mb-3 whitespace-pre-wrap">{{ row.narrative }}</p>
        <HrFiles
          v-if="row.status === 'open'"
          :employee-id="employee.id"
          :case-id="row.id"
          :files="files.filter((file) => file.case_id === row.id)"
          :refresh="loadFiles"
        />
        <ul v-else class="mb-4">
          <li
            v-for="file in files.filter((entry) => entry.case_id === row.id)"
            :key="file.id"
          >
            {{ file.name }}
          </li>
        </ul>
        <p v-if="row.outcome" class="mb-3 whitespace-pre-wrap">
          {{ row.outcome }}
        </p>
        <form
          v-if="
            row.status === 'open' &&
            row.investigator_id === session.context?.profile.id
          "
          class="erp-form"
          @submit.prevent="
            save('discipline.submit', { id: row.id, outcome: outcomes[row.id] })
          "
        >
          <label
            >Proposed review outcome<textarea
              v-model="outcomes[row.id]"
              maxlength="8000"
              required
            />
          </label>
          <button class="erp-primary" :disabled="busy">
            Submit disciplinary review
          </button>
        </form>
        <button
          v-if="
            row.status === 'pending' &&
            row.reviewer_id === session.context?.profile.id
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="save('discipline.finalize', { id: row.id })"
        >
          Apply review decision
        </button>
      </UiCard>
    </template>
  </div>
</template>
