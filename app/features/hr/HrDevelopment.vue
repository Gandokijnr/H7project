<script setup lang="ts">
import type {
  Department,
  Member,
  Version,
  Definition,
} from '#shared/contracts/core'
import type { HrAction } from '#shared/validation/hr'
import { useStaffSession } from '~/features/auth/session'
import {
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import DepartmentSelect from '~/features/core/DepartmentSelect.vue'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { financeDate } from '~/features/finance/data'
import { hrCommand, hrList, nullable, type Employee } from './data'

const props = defineProps<{
  employees: Employee[]
  members: Member[]
  departments: Department[]
}>()
interface Template {
  id: string
  name: string
  kind: string
  instructions: string
}
interface Review {
  id: string
  template_id: string
  kind: string
  employee_id: string | null
  department_id: string
  reviewer_id: string
  status: string
  starts_on: string
  ends_on: string
  review_on: string
  target_value: string | null
  actual_value: string | null
  measure_unit: string | null
  assessment: string | null
  feedback: string | null
  outcome: string | null
  certificate: string | null
  expires_on: string | null
  attendance_on: string | null
}
interface Method {
  id: string
  name: string
  policy_reference: string
}
interface Attendance {
  id: string
  employee_id: string
  method_id: string
  attended_on: string
  status: string
}
const session = useStaffSession()
const { can, global } = usePermissions()
const { busy, feedback, run } = useOperation()
const templates = ref<Template[]>([])
const reviews = ref<Review[]>([])
const methods = ref<Method[]>([])
const attendance = ref<Attendance[]>([])
const definitions = ref<Definition[]>([])
const versions = ref<Version[]>([])
const template = reactive({
  name: '',
  kind: 'probation',
  instructions: '',
  versionId: '',
})
const assignment = reactive({
  employeeId: '',
  departmentId: '',
  templateId: '',
  reviewerId: '',
  startsOn: '',
  endsOn: '',
  reviewOn: '',
  targetValue: '',
  measureUnit: '',
})
const method = reactive({ name: '', policyReference: '' })
const entry = reactive({
  employeeId: '',
  methodId: '',
  attendedOn: financeDate(),
  status: 'present',
})
const selected = ref('')
const review = computed(() =>
  reviews.value.find((row) => row.id === selected.value),
)
const assignedTemplate = computed(() =>
  templates.value.find((row) => row.id === assignment.templateId),
)
const reviewer = computed(
  () => review.value?.reviewer_id === session.context?.profile.id,
)
const employeeFeedback = ref('')
const assessment = reactive({
  assessment: '',
  outcome: '',
  actualValue: '',
  attendedOn: '',
  certificate: '',
  expiresOn: '',
})
const versionName = (row: Version) =>
  (definitions.value.find((d) => d.id === row.definition_id)?.name ??
    'Workflow') +
  ' · v' +
  row.version
const employeeName = (id: string | null) =>
  props.employees.find((row) => row.id === id)?.full_name
const departmentName = (id: string) =>
  props.departments.find((row) => row.id === id)?.name
const belongsToMe = (id: string | null) =>
  props.employees.some(
    (row) => row.id === id && row.staff_id === session.context?.profile.id,
  )
async function load() {
  ;[templates.value, reviews.value, methods.value, attendance.value] =
    await Promise.all([
      hrList<Template>('development-templates'),
      hrList<Review>('development'),
      hrList<Method>('attendance-methods'),
      hrList<Attendance>('attendance'),
    ])
}
onMounted(() =>
  run(async () => {
    await load()
    if (
      global('hr.manage') &&
      can('workflows.view', 'workflows.create', 'workflows.manage')
    )
      [versions.value, definitions.value] = await Promise.all([
        list('versions'),
        list('definitions'),
      ])
  }),
)
function inspect(id: string) {
  selected.value = id
  employeeFeedback.value = review.value?.feedback ?? ''
  Object.assign(assessment, {
    assessment: '',
    outcome: '',
    actualValue: '',
    attendedOn: '',
    certificate: '',
    expiresOn: '',
  })
}
function save(action: HrAction, payload: object, after?: () => void) {
  return run(async () => {
    await hrCommand(action, payload)
    after?.()
    await load()
  }, 'HR record saved.')
}
function assign() {
  return save('development.assign', {
    ...assignment,
    employeeId: nullable(assignment.employeeId),
    departmentId: nullable(assignment.departmentId),
    targetValue:
      assignedTemplate.value?.kind === 'kpi' ? assignment.targetValue : null,
    measureUnit:
      assignedTemplate.value?.kind === 'kpi' ? assignment.measureUnit : null,
  })
}
function submit(id: string) {
  return save('development.submit', {
    id,
    ...assessment,
    actualValue: nullable(assessment.actualValue),
    attendedOn: nullable(assessment.attendedOn),
    expiresOn: nullable(assessment.expiresOn),
    certificate: nullable(assessment.certificate),
  })
}
</script>
<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard v-if="global('hr.manage')">
      <h2 class="erp-heading">Development and review templates</h2>
      <form
        class="erp-form sm:grid-cols-2"
        @submit.prevent="
          save('development.template', template, () => {
            template.name = ''
            template.instructions = ''
          })
        "
      >
        <label
          >Template name<input v-model="template.name" maxlength="160" required
        /></label>
        <label
          >Record type<select v-model="template.kind">
            <option value="probation">Probation</option>
            <option value="performance">Performance review</option>
            <option value="kpi">KPI</option>
            <option value="training">Training</option>
          </select></label
        >
        <label
          >Published workflow<select v-model="template.versionId" required>
            <option value="">Select workflow</option>
            <option v-for="row in versions" :key="row.id" :value="row.id">
              {{ versionName(row) }}
            </option>
          </select></label
        >
        <label class="sm:col-span-2"
          >Assessment prompts or requirements<textarea
            v-model="template.instructions"
            required
            maxlength="8000"
          />
        </label>
        <button class="erp-primary" :disabled="busy">Publish template</button>
      </form>
    </UiCard>
    <UiCard v-if="can('hr.manage') && can('hr.confidential')">
      <h2 class="erp-heading">Assign development record</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="assign">
        <label
          >Template<select v-model="assignment.templateId" required>
            <option value="">Select template</option>
            <option v-for="row in templates" :key="row.id" :value="row.id">
              {{ row.name }} · {{ formatLabel(row.kind) }}
            </option>
          </select></label
        >
        <label
          >Employee<select
            v-model="assignment.employeeId"
            :required="assignedTemplate?.kind !== 'kpi'"
          >
            <option value="">Department KPI</option>
            <option
              v-for="row in employees.filter((e) => e.status === 'active')"
              :key="row.id"
              :value="row.id"
            >
              {{ row.full_name }}
            </option>
          </select></label
        >
        <label v-if="!assignment.employeeId"
          >Department<DepartmentSelect
            v-model="assignment.departmentId"
            :departments="departments"
        /></label>
        <label
          >Responsible reviewer<MemberSelect
            v-model="assignment.reviewerId"
            :members="members"
        /></label>
        <label
          >Period start<input
            v-model="assignment.startsOn"
            type="date"
            required
        /></label>
        <label
          >Period end<input v-model="assignment.endsOn" type="date" required
        /></label>
        <label
          >Review date<input v-model="assignment.reviewOn" type="date" required
        /></label>
        <template v-if="assignedTemplate?.kind === 'kpi'">
          <label
            >Target value<input
              v-model="assignment.targetValue"
              inputmode="decimal"
              required
          /></label>
          <label
            >Measurement unit<input
              v-model="assignment.measureUnit"
              maxlength="60"
              required
          /></label>
        </template>
        <button class="erp-primary" :disabled="busy">Assign record</button>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">
        Probation, performance, KPI and training records
      </h2>
      <p v-if="!reviews.length" class="text-muted">
        No visible development records.
      </p>
      <ul class="divide-y divide-line">
        <li
          v-for="row in reviews"
          :key="row.id"
          class="flex flex-wrap justify-between gap-2 py-3"
        >
          <button
            type="button"
            class="underline underline-offset-4"
            @click="inspect(row.id)"
          >
            {{
              templates.find((t) => t.id === row.template_id)?.name ??
              formatLabel(row.kind)
            }}
          </button>
          <span class="text-sm text-muted"
            >{{
              employeeName(row.employee_id) ?? departmentName(row.department_id)
            }}
            · {{ formatLabel(row.status) }} · Review {{ row.review_on }}</span
          >
        </li>
      </ul>
    </UiCard>
    <UiCard v-if="review">
      <h2 class="erp-heading">
        {{
          templates.find((t) => t.id === review?.template_id)?.name ??
          formatLabel(review.kind)
        }}
      </h2>
      <p class="mb-3 text-sm text-muted">
        {{ review.starts_on }} to {{ review.ends_on }} ·
        {{ memberName(members, review.reviewer_id) }} ·
        {{ formatLabel(review.status) }}
      </p>
      <p class="mb-3 whitespace-pre-wrap">
        {{
          templates.find((row) => row.id === review?.template_id)?.instructions
        }}
      </p>
      <p v-if="review.target_value !== null" class="mb-3">
        Target {{ review.target_value }} {{ review.measure_unit
        }}<template v-if="review.actual_value !== null">
          · Actual {{ review.actual_value }}</template
        >
      </p>
      <p v-if="review.assessment" class="mb-3 whitespace-pre-wrap">
        {{ review.assessment }} · {{ formatLabel(review.outcome ?? '') }}
      </p>
      <p v-if="review.feedback" class="mb-3 whitespace-pre-wrap">
        {{ review.feedback }}
      </p>
      <p v-if="review.attendance_on" class="mb-3">
        Training attendance {{ review.attendance_on
        }}<template v-if="review.certificate">
          · {{ review.certificate }}</template
        ><template v-if="review.expires_on">
          · Expires {{ review.expires_on }}</template
        >
      </p>
      <form
        v-if="
          review.kind === 'performance' &&
          review.status === 'open' &&
          belongsToMe(review.employee_id)
        "
        class="erp-form mb-4"
        @submit.prevent="
          save('development.feedback', {
            id: review.id,
            feedback: employeeFeedback,
          })
        "
      >
        <label
          >Employee feedback<textarea
            v-model="employeeFeedback"
            required
            maxlength="8000"
          />
        </label>
        <button class="erp-button" :disabled="busy">Save feedback</button>
      </form>
      <form
        v-if="reviewer && review.status === 'open'"
        class="erp-form sm:grid-cols-2"
        @submit.prevent="submit(review.id)"
      >
        <label class="sm:col-span-2"
          >Assessment<textarea
            v-model="assessment.assessment"
            required
            maxlength="8000"
          />
        </label>
        <label v-if="review.kind === 'probation'"
          >Proposed confirmation outcome<select
            v-model="assessment.outcome"
            required
          >
            <option value="">Select outcome</option>
            <option value="confirmed">Confirmed</option>
            <option value="extended">Extended</option>
            <option value="not_confirmed">Not confirmed</option>
          </select></label
        >
        <label v-else
          >Proposed outcome<input
            v-model="assessment.outcome"
            maxlength="120"
            required
        /></label>
        <label v-if="review.kind === 'kpi'"
          >Actual result<input
            v-model="assessment.actualValue"
            required
            inputmode="decimal"
        /></label>
        <template v-if="review.kind === 'training'">
          <label
            >Training attendance date<input
              v-model="assessment.attendedOn"
              type="date"
              required
          /></label>
          <label
            >Certificate reference<input
              v-model="assessment.certificate"
              maxlength="180"
          /></label>
          <label
            >Certificate expiry<input
              v-model="assessment.expiresOn"
              type="date"
          /></label>
        </template>
        <button class="erp-primary" :disabled="busy">
          Submit assessment for approval
        </button>
      </form>
      <button
        v-if="review.status === 'pending' && !reviewer && can('hr.finalize')"
        class="erp-primary"
        type="button"
        :disabled="busy"
        @click="save('development.finalize', { id: review.id })"
      >
        Apply approval decision
      </button>
    </UiCard>
    <UiCard v-if="global('hr.manage')">
      <h2 class="erp-heading">Company-approved attendance methods</h2>
      <form
        class="erp-form sm:grid-cols-2"
        @submit.prevent="
          save('attendance.method', method, () => {
            method.name = ''
            method.policyReference = ''
          })
        "
      >
        <label
          >Method name<input v-model="method.name" maxlength="120" required
        /></label>
        <label
          >Approved policy reference<input
            v-model="method.policyReference"
            maxlength="180"
            required
        /></label>
        <button class="erp-primary" :disabled="busy">
          Add recording method
        </button>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Attendance</h2>
      <form
        v-if="methods.length && can('hr.manage') && can('hr.confidential')"
        class="erp-form mb-4 sm:grid-cols-2"
        @submit.prevent="save('attendance.record', entry)"
      >
        <label
          >Employee<select v-model="entry.employeeId" required>
            <option value="">Select employee</option>
            <option v-for="row in employees" :key="row.id" :value="row.id">
              {{ row.full_name }}
            </option>
          </select></label
        >
        <label
          >Approved method<select v-model="entry.methodId" required>
            <option value="">Select method</option>
            <option v-for="row in methods" :key="row.id" :value="row.id">
              {{ row.name }} · {{ row.policy_reference }}
            </option>
          </select></label
        >
        <label
          >Attendance date<input
            v-model="entry.attendedOn"
            type="date"
            required
        /></label>
        <label
          >Status<select v-model="entry.status">
            <option value="present">Present</option>
            <option value="absent">Absent</option>
            <option value="excused">Excused</option>
          </select></label
        >
        <button class="erp-primary" :disabled="busy">Record attendance</button>
      </form>
      <ul class="divide-y divide-line">
        <li v-for="row in attendance" :key="row.id" class="py-2">
          {{ employeeName(row.employee_id) }} · {{ row.attended_on }} ·
          {{ formatLabel(row.status) }}
        </li>
      </ul>
      <p v-if="!attendance.length" class="text-muted">
        No visible attendance records.
      </p>
    </UiCard>
  </div>
</template>
