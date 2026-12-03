<script setup lang="ts">
import type { Definition, Member, Version } from '#shared/contracts/core'
import type { HrAction } from '#shared/validation/hr'
import { useStaffSession } from '~/features/auth/session'
import {
  formatLabel,
  list,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { financeDate } from '~/features/finance/data'
import {
  hrCommand,
  hrList,
  nullable,
  type Ack,
  type Category,
  type Checklist,
  type Employee,
  type HrFile,
  type HrSettings,
  type LeaveType,
  type Policy,
  type PolicyVersion,
} from './data'

const props = defineProps<{ employees: Employee[]; members: Member[] }>()
const session = useStaffSession()
const { global, can } = usePermissions()
const { busy, feedback, run } = useOperation()
const mode = ref<'policies' | 'configuration'>('policies')
const settings = reactive({
  leaveWorkflow: '',
  disciplineWorkflow: '',
  exitWorkflow: '',
  policyWorkflow: '',
})
const workflows = ref<Version[]>([])
const definitions = ref<Definition[]>([])
const leaveTypes = ref<LeaveType[]>([])
const checklists = ref<Checklist[]>([])
const categories = ref<Category[]>([])
const policies = ref<Policy[]>([])
const versions = ref<PolicyVersion[]>([])
const acknowledgments = ref<Ack[]>([])
const selected = ref('')
const selectedVersion = computed(() =>
  versions.value.find((row) => row.id === selected.value),
)
const self = computed(() =>
  props.employees.find((e) => e.staff_id === session.context?.profile.id),
)
const leave = reactive({ name: '', dayBasis: 'weekdays', preventOverlap: true })
const category = ref('')
const policy = reactive({ name: '', categoryId: '' })
const draft = reactive({ id: '', effectiveOn: financeDate(), body: '' })
const attestation = reactive({ employeeId: '', fileId: '' })
const evidence = ref<HrFile[]>([])
function checklistItem() {
  return { label: '', kind: 'task', assigneeId: '', versionId: '' }
}
const checklist = reactive({
  name: '',
  kind: 'onboarding',
  items: [checklistItem()],
})
const labelVersion = (row: Version) =>
  (definitions.value.find((entry) => entry.id === row.definition_id)?.name ??
    'Workflow') +
  ' · v' +
  row.version
async function load() {
  ;[categories.value, policies.value, versions.value, acknowledgments.value] =
    await Promise.all([
      hrList<Category>('categories'),
      hrList<Policy>('policies'),
      hrList<PolicyVersion>('versions'),
      self.value
        ? hrList<Ack>('acknowledgments', { employee: self.value.id })
        : [],
    ])
  if (global('hr.manage')) {
    ;[leaveTypes.value, checklists.value] = await Promise.all([
      hrList<LeaveType>('leave-types'),
      hrList<Checklist>('checklists'),
    ])
    const [current] = await hrList<HrSettings>('settings')
    if (current)
      Object.assign(settings, {
        leaveWorkflow: current.leave_workflow ?? '',
        disciplineWorkflow: current.discipline_workflow ?? '',
        exitWorkflow: current.exit_workflow ?? '',
        policyWorkflow: current.policy_workflow ?? '',
      })
  }
}
onMounted(() =>
  run(async () => {
    await load()
    if (
      global('hr.manage') &&
      can('workflows.view', 'workflows.manage', 'workflows.create')
    )
      [workflows.value, definitions.value] = await Promise.all([
        list('versions'),
        list('definitions'),
      ])
  }),
)
function save(action: HrAction, body: object, after?: () => void) {
  return run(async () => {
    await hrCommand(action, body)
    after?.()
    await load()
  }, 'HR record saved.')
}
function saveSettings() {
  return save(
    'settings.save',
    Object.fromEntries(
      Object.entries(settings).map(([key, value]) => [key, nullable(value)]),
    ),
  )
}
function publishChecklist() {
  return save(
    'checklist.publish',
    {
      name: checklist.name,
      kind: checklist.kind,
      items: checklist.items.map((row) => ({
        ...row,
        assigneeId: nullable(row.assigneeId),
        versionId: row.kind === 'policy' ? row.versionId : null,
      })),
    },
    () => {
      checklist.name = ''
      checklist.items = [checklistItem()]
    },
  )
}
function loadEvidence() {
  attestation.fileId = ''
  return run(async () => {
    evidence.value = attestation.employeeId
      ? (
          await hrList<HrFile>('files', { employee: attestation.employeeId })
        ).filter((row) => !row.case_id)
      : []
  })
}
</script>

<template>
  <div class="space-y-5">
    <nav
      class="flex flex-wrap gap-2"
      aria-label="HR policies and configuration"
    >
      <button
        type="button"
        class="erp-button"
        :aria-pressed="mode === 'policies'"
        @click="mode = 'policies'"
      >
        Company policies
      </button>
      <button
        v-if="global('hr.manage')"
        type="button"
        class="erp-button"
        :aria-pressed="mode === 'configuration'"
        @click="mode = 'configuration'"
      >
        HR configuration
      </button>
    </nav>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <template v-if="mode === 'configuration'">
      <UiCard>
        <h2 class="erp-heading">Approval workflows</h2>
        <form class="erp-form sm:grid-cols-2" @submit.prevent="saveSettings">
          <label
            v-for="key in [
              'leaveWorkflow',
              'disciplineWorkflow',
              'exitWorkflow',
              'policyWorkflow',
            ] as const"
            :key="key"
            >{{ key.replace('Workflow', '') }} workflow
            <select v-model="settings[key]">
              <option value="">Select published version</option>
              <option v-for="row in workflows" :key="row.id" :value="row.id">
                {{ labelVersion(row) }}
              </option>
            </select>
          </label>
          <button class="erp-primary" :disabled="busy">
            Save workflow settings
          </button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Leave types</h2>
        <ul class="mb-3">
          <li v-for="row in leaveTypes" :key="row.id">
            {{ row.name }} · {{ formatLabel(row.day_basis)
            }}{{ row.prevent_overlap ? ' · Overlap blocked' : '' }}
          </li>
        </ul>
        <form
          class="erp-form sm:grid-cols-2"
          @submit.prevent="
            save('leave.type', leave, () => {
              leave.name = ''
            })
          "
        >
          <label
            >Leave type name<input
              v-model="leave.name"
              maxlength="120"
              required
          /></label>
          <label
            >Count leave days<select v-model="leave.dayBasis">
              <option value="weekdays">Monday to Friday</option>
              <option value="calendar">Calendar days</option>
            </select></label
          >
          <label class="erp-check"
            ><input v-model="leave.preventOverlap" type="checkbox" /> Prevent
            overlap with other leave</label
          >
          <button class="erp-primary" :disabled="busy">Add leave type</button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Onboarding and exit templates</h2>
        <ul class="mb-3">
          <li v-for="row in checklists" :key="row.id">
            {{ row.name }} · {{ formatLabel(row.kind) }}
          </li>
        </ul>
        <form class="erp-form" @submit.prevent="publishChecklist">
          <label
            >Template name<input
              v-model="checklist.name"
              maxlength="160"
              required
          /></label>
          <label
            >Process<select v-model="checklist.kind">
              <option value="onboarding">Onboarding</option>
              <option value="exit">Exit</option>
            </select></label
          >
          <fieldset
            v-for="(item, index) in checklist.items"
            :key="index"
            class="grid gap-3 rounded-md border border-line p-3 sm:grid-cols-2"
          >
            <label
              >Item label<input v-model="item.label" required maxlength="160"
            /></label>
            <label
              >Activity<select v-model="item.kind">
                <option
                  v-for="kind in [
                    'task',
                    'orientation',
                    'document',
                    'policy',
                    'clearance',
                    'asset',
                    'knowledge',
                  ]"
                  :key="kind"
                  :value="kind"
                >
                  {{ formatLabel(kind) }}
                </option>
              </select></label
            >
            <label
              >Default assignee<MemberSelect
                v-model="item.assigneeId"
                :members="members"
                optional
            /></label>
            <label v-if="item.kind === 'policy'"
              >Policy version<select v-model="item.versionId" required>
                <option value="">Select effective policy</option>
                <option
                  v-for="row in versions.filter(
                    (entry) =>
                      entry.status === 'approved' &&
                      entry.effective_on <= financeDate(),
                  )"
                  :key="row.id"
                  :value="row.id"
                >
                  {{ policies.find((p) => p.id === row.policy_id)?.name }} · v{{
                    row.version
                  }}
                </option>
              </select></label
            >
            <button
              v-if="checklist.items.length > 1"
              type="button"
              class="erp-button"
              @click="checklist.items.splice(index, 1)"
            >
              Remove activity
            </button>
          </fieldset>
          <div class="flex gap-2">
            <button
              type="button"
              class="erp-button"
              :disabled="checklist.items.length >= 40"
              @click="checklist.items.push(checklistItem())"
            >
              Add activity
            </button>
            <button class="erp-primary" :disabled="busy">
              Publish template
            </button>
          </div>
        </form>
      </UiCard>
    </template>
    <template v-else>
      <UiCard v-if="global('hr.manage')">
        <h2 class="erp-heading">Policy catalog</h2>
        <form
          class="erp-form mb-4 sm:grid-cols-[1fr_auto]"
          @submit.prevent="
            save('policy.category', { name: category }, () => {
              category = ''
            })
          "
        >
          <label
            >New category<input v-model="category" required maxlength="120"
          /></label>
          <button class="erp-button self-end" :disabled="busy">
            Create category
          </button>
        </form>
        <form
          class="erp-form mb-4 sm:grid-cols-2"
          @submit.prevent="
            save('policy.create', policy, () => {
              policy.name = ''
            })
          "
        >
          <label
            >Policy name<input v-model="policy.name" required maxlength="160"
          /></label>
          <label
            >Category<select v-model="policy.categoryId" required>
              <option value="">Select category</option>
              <option v-for="row in categories" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <button class="erp-button" :disabled="busy">Create policy</button>
        </form>
        <form
          class="erp-form"
          @submit.prevent="
            save('policy.publish', draft, () => {
              draft.body = ''
            })
          "
        >
          <label
            >Policy<select v-model="draft.id" required>
              <option value="">Select policy</option>
              <option v-for="row in policies" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <label
            >Effective date<input
              v-model="draft.effectiveOn"
              type="date"
              required
          /></label>
          <label
            >Company-approved policy text<textarea
              v-model="draft.body"
              rows="5"
              maxlength="50000"
              required
            />
          </label>
          <button class="erp-primary" :disabled="busy">
            Submit policy version for approval
          </button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Policy library and version history</h2>
        <p v-if="!versions.length">No published policies are visible.</p>
        <ul class="divide-y divide-line">
          <li
            v-for="row in versions"
            :key="row.id"
            class="flex flex-wrap items-center gap-3 py-3"
          >
            <button
              type="button"
              class="underline underline-offset-4"
              @click="selected = row.id"
            >
              {{ policies.find((entry) => entry.id === row.policy_id)?.name }} ·
              v{{ row.version }}
            </button>
            <span class="text-sm text-muted"
              >{{ row.effective_on }} · {{ formatLabel(row.status) }}</span
            >
            <span
              v-if="acknowledgments.some((ack) => ack.version_id === row.id)"
              class="text-sm"
              >Acknowledged
              {{
                new Date(
                  acknowledgments.find((ack) => ack.version_id === row.id)!
                    .acknowledged_at,
                ).toLocaleDateString()
              }}</span
            >
          </li>
        </ul>
      </UiCard>
      <UiCard v-if="selectedVersion">
        <h2 class="erp-heading">
          {{
            policies.find((row) => row.id === selectedVersion?.policy_id)?.name
          }}
          · v{{ selectedVersion.version }}
        </h2>
        <p class="mb-4 whitespace-pre-wrap">{{ selectedVersion.body }}</p>
        <button
          v-if="
            selectedVersion.status === 'pending' &&
            selectedVersion.author_id !== session.context?.profile.id &&
            global('hr.finalize')
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="save('policy.finalize', { id: selectedVersion.id })"
        >
          Apply policy approval decision
        </button>
        <button
          v-if="
            self &&
            selectedVersion.status === 'approved' &&
            selectedVersion.effective_on <= financeDate() &&
            !acknowledgments.some(
              (ack) => ack.version_id === selectedVersion?.id,
            )
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="
            save('policy.acknowledge', {
              employeeId: self.id,
              versionId: selectedVersion.id,
            })
          "
        >
          Acknowledge policy
        </button>
        <form
          v-if="
            can('hr.confidential') &&
            selectedVersion.status === 'approved' &&
            selectedVersion.effective_on <= financeDate()
          "
          class="erp-form mt-4"
          @submit.prevent="
            save('policy.acknowledge', {
              ...attestation,
              versionId: selectedVersion.id,
            })
          "
        >
          <label
            >Employee for offline acknowledgment<select
              v-model="attestation.employeeId"
              required
              @change="loadEvidence"
            >
              <option value="">Select employee</option>
              <option v-for="row in employees" :key="row.id" :value="row.id">
                {{ row.full_name }}
              </option>
            </select></label
          >
          <label
            >Filed acknowledgment evidence<select
              v-model="attestation.fileId"
              required
            >
              <option value="">Select evidence</option>
              <option v-for="row in evidence" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <button class="erp-button" :disabled="busy">
            Record offline acknowledgment
          </button>
        </form>
      </UiCard>
    </template>
  </div>
</template>
