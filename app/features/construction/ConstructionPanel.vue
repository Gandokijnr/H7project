<script setup lang="ts">
import type { Project, Unit } from '#shared/contracts/inventory'
import ConstructionFiles from './ConstructionFiles.vue'
import type { Definition, Member, Version } from '#shared/contracts/core'
import type { ConstructionAction } from '#shared/validation/construction'
import { documentKinds } from '#shared/validation/administration'
import { staffRequest, useStaffSession } from '~/features/auth/session'
import {
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { inventoryAll } from '~/features/inventory/data'
import { downloadBlob, financeDate } from '~/features/finance/data'
import {
  constructionCommand,
  constructionList,
  type Stage,
  type Milestone,
  type Defect,
  type Submission,
  type Summary,
  type Handover,
  type HandoverPolicy,
  type ConstructionFile,
} from './data'

const props = defineProps<{ project: Project; members: Member[] }>()
const { can } = usePermissions()
const session = useStaffSession()
const { busy, feedback, run } = useOperation()
const tab = ref<'plan' | 'reports' | 'files' | 'defects' | 'handover'>('plan')
const stages = ref<Stage[]>([])
const milestones = ref<Milestone[]>([])
const defects = ref<Defect[]>([])
const submissions = ref<Submission[]>([])
const units = ref<Unit[]>([])
const files = ref<ConstructionFile[]>([])
const handovers = ref<Handover[]>([])
const summary = ref<Summary>()
const versions = ref<Version[]>([])
const definitions = ref<Definition[]>([])
const workflow = ref('')
const policy = ref<HandoverPolicy>()
const stage = reactive({ id: '', name: '', position: 1 })
const milestone = reactive({
  id: '',
  stageId: '',
  name: '',
  building: '',
  unitId: '',
  ownerId: '',
  plannedStart: '',
  plannedFinish: '',
  dependencyId: '',
  overlapApproved: false,
  weight: '1',
})
const defect = reactive({
  unitId: '',
  category: '',
  description: '',
  severity: 'major',
  ownerId: '',
  dueOn: '',
  fileId: '',
})
const report = reactive({
  kind: 'daily',
  title: '',
  periodStart: financeDate(),
  periodEnd: financeDate(),
  stageId: '',
  milestoneId: '',
  defectId: '',
  fileId: '',
  percent: '',
  actualStart: '',
  actualFinish: '',
})
const reportText = ref<Record<string, string>>({})
const review = reactive<Record<string, string>>({})
const handoverForm = reactive({
  minimumPaidPercent: '',
  versionId: '',
  checklist: '',
  requiredDocumentKinds: [] as string[],
})
const checks = reactive<Record<string, string[]>>({})
const proof = reactive<Record<string, string>>({})
const reportFields: Record<
  string,
  { key: string; label: string; required?: boolean }[]
> = {
  daily: [
    { key: 'completed', label: 'Work completed', required: true },
    { key: 'inProgress', label: 'Work in progress' },
    { key: 'observations', label: 'Site observations' },
    { key: 'challenges', label: 'Challenges' },
  ],
  weekly: [
    { key: 'planned', label: 'Planned activities' },
    { key: 'completed', label: 'Completed activities' },
    { key: 'summary', label: 'Progress summary', required: true },
    { key: 'delays', label: 'Delays' },
    { key: 'risks', label: 'Risks and challenges' },
    { key: 'upcoming', label: 'Upcoming activities' },
  ],
  repair: [
    {
      key: 'evidence',
      label: 'Repair inspection and evidence',
      required: true,
    },
  ],
  update: [{ key: 'message', label: 'Project update', required: true }],
  progress: [],
}
const reportDraftFields = computed(() => reportFields[report.kind] ?? [])
const reportFiles = computed(() =>
  report.kind === 'daily'
    ? files.value.filter((file) => file.kind === 'photo')
    : files.value,
)
const availableRepairs = computed(() =>
  defects.value.filter((row) => row.status === 'open'),
)
const readyHandovers = computed(
  () => handovers.value.filter((row) => row.ready_to_complete).length,
)
const nullId = (value: string) => value || null
const unitLabel = (id: string | null) =>
  units.value.find((row) => row.id === id)?.reference
const versionLabel = (version: Version) =>
  (definitions.value.find((row) => row.id === version.definition_id)?.name ??
    'Workflow') +
  ' · v' +
  version.version

async function load() {
  const id = props.project.id
  const [
    stageRows,
    milestoneRows,
    defectRows,
    submissionRows,
    summaryRow,
    planRows,
    policyRows,
  ] = await Promise.all([
    constructionList<Stage>('stages', id),
    constructionList<Milestone>('milestones', id),
    constructionList<Defect>('defects', id),
    constructionList<Submission>('submissions', id),
    staffRequest<Summary>('/api/v1/construction/summary?project=' + id),
    constructionList<{ workflow_version_id: string | null }>('plan', id),
    constructionList<HandoverPolicy>('policy', id),
  ])
  stages.value = stageRows
  milestones.value = milestoneRows
  defects.value = defectRows
  submissions.value = submissionRows
  summary.value = summaryRow
  workflow.value = planRows[0]?.workflow_version_id ?? ''
  policy.value = policyRows[0]
  if (can('admin.handover', 'admin.view'))
    handovers.value = await constructionList<Handover>('handovers', id)
}
onMounted(() =>
  run(async () => {
    await load()
    const id = props.project.id
    ;[units.value, files.value] = await Promise.all([
      can('inventory.view', 'inventory.manage')
        ? inventoryAll('units', { project: id })
        : [],
      constructionList<ConstructionFile>('files', id),
    ])
    if (can('workflows.manage', 'workflows.view', 'workflows.create'))
      [versions.value, definitions.value] = await Promise.all([
        list('versions'),
        list('definitions'),
      ])
  }),
)
async function refreshFiles() {
  files.value = await constructionList<ConstructionFile>(
    'files',
    props.project.id,
  )
}
function save(action: ConstructionAction, body: object, after?: () => void) {
  return run(async () => {
    await constructionCommand(action, props.project.id, body)
    after?.()
    await load()
  }, 'Construction record saved.')
}
function chooseStage(row: Stage) {
  Object.assign(stage, { id: row.id, name: row.name, position: row.position })
}
function chooseMilestone(row: Milestone) {
  Object.assign(milestone, {
    id: row.id,
    stageId: row.stage_id,
    name: row.name,
    building: row.building ?? '',
    unitId: row.unit_id ?? '',
    ownerId: row.owner_id,
    plannedStart: row.planned_start,
    plannedFinish: row.planned_finish,
    dependencyId: row.dependency_id ?? '',
    overlapApproved: row.overlap_approved,
    weight: String(row.weight),
  })
}
function saveMilestone() {
  return save(
    'milestone.save',
    {
      ...milestone,
      id: nullId(milestone.id),
      unitId: nullId(milestone.unitId),
      dependencyId: nullId(milestone.dependencyId),
    },
    () => {
      milestone.id = ''
      milestone.name = ''
    },
  )
}
function setReport(kind: string) {
  report.kind = kind
  report.fileId = ''
}
function createReport() {
  const details =
    report.kind === 'progress'
      ? {
          percent: report.percent,
          actualStart: nullId(report.actualStart),
          actualFinish: nullId(report.actualFinish),
        }
      : Object.fromEntries(
          reportDraftFields.value.map(({ key }) => [
            key,
            reportText.value[key] ?? '',
          ]),
        )
  return save(
    'submission.create',
    {
      kind: report.kind,
      title: report.title,
      periodStart: report.periodStart,
      periodEnd:
        report.kind === 'daily' ? report.periodStart : report.periodEnd,
      stageId: nullId(report.stageId),
      milestoneId: nullId(report.milestoneId),
      defectId: nullId(report.defectId),
      fileId: nullId(report.fileId),
      details,
    },
    () => {
      report.title = ''
      report.fileId = ''
      reportText.value = {}
    },
  )
}
function openRepair(id: string) {
  setReport('repair')
  report.defectId = id
  tab.value = 'reports'
}
function pdf(id: string) {
  return run(async () => {
    const { content, filename } = await staffRequest<{
      content: string
      filename: string
    }>('/api/v1/construction/reports/' + id)
    downloadBlob(
      filename,
      new Blob([Uint8Array.from(atob(content), (char) => char.charCodeAt(0))], {
        type: 'application/pdf',
      }),
    )
  })
}
function submitHandover(h: Handover) {
  return save('handover.submit', {
    id: h.id,
    allocationId: h.allocation_id,
    checked: checks[h.id] ?? [],
  })
}
function completeHandover(h: Handover) {
  return save('handover.complete', {
    id: h.id,
    allocationId: h.allocation_id,
    fileId: proof[h.id],
  })
}
function checkItem(id: string, item: string, value: boolean) {
  const current = checks[id] ?? []
  checks[id] = value
    ? [...current, item]
    : current.filter((entry) => entry !== item)
}
</script>

<template>
  <div class="space-y-5">
    <nav aria-label="Construction workspace" class="flex flex-wrap gap-2">
      <button
        v-for="item in [
          'plan',
          'reports',
          'files',
          'defects',
          'handover',
        ] as const"
        :key="item"
        class="erp-button"
        type="button"
        :aria-pressed="tab === item"
        @click="tab = item"
      >
        {{ formatLabel(item) }}
      </button>
    </nav>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <dl v-if="summary" class="grid gap-3 sm:grid-cols-3 lg:grid-cols-6">
      <div
        v-for="[name, value] in [
          [
            'Overall progress',
            summary.progress == null ? '—' : summary.progress + '%',
          ],
          ['Upcoming milestones', summary.upcoming],
          ['Delayed milestones', summary.delayed],
          ['Pending reports', summary.pending_reports],
          ['Open defects', summary.open_defects],
          ['Handover ready', readyHandovers],
        ]"
        :key="name"
        class="rounded border border-line bg-surface p-3"
      >
        <dt class="text-sm text-muted">{{ name }}</dt>
        <dd class="text-xl font-semibold">{{ value }}</dd>
      </div>
    </dl>
    <template v-if="tab === 'plan'">
      <UiCard v-if="can('construction.manage')">
        <h2 class="erp-heading">Construction plan and approval workflow</h2>
        <form
          class="erp-form sm:grid-cols-[1fr_auto]"
          @submit.prevent="save('plan.setup', { versionId: nullId(workflow) })"
        >
          <label
            >Published workflow<select v-model="workflow">
              <option value="">Select workflow</option>
              <option v-for="v in versions" :key="v.id" :value="v.id">
                {{ versionLabel(v) }}
              </option>
            </select></label
          >
          <button class="erp-primary self-end" :disabled="busy">
            {{
              stages.length
                ? 'Save plan settings'
                : 'Initialize standard stages'
            }}
          </button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Construction stages</h2>
        <ol class="mb-3 divide-y divide-line">
          <li
            v-for="row in stages"
            :key="row.id"
            class="flex items-center justify-between py-2"
          >
            <span
              >{{ row.position }}. {{ row.name }} ·
              {{ summary?.stage_progress[row.id] ?? '—'
              }}{{
                summary?.stage_progress[row.id] !== undefined ? '%' : ''
              }}</span
            >
            <button
              v-if="can('construction.manage')"
              type="button"
              class="erp-button"
              @click="chooseStage(row)"
            >
              Edit stage
            </button>
          </li>
        </ol>
        <form
          v-if="can('construction.manage')"
          class="erp-form sm:grid-cols-3"
          @submit.prevent="
            save(
              'stage.save',
              {
                ...stage,
                id: nullId(stage.id),
                position: Number(stage.position),
              },
              () => {
                stage.id = ''
                stage.name = ''
              },
            )
          "
        >
          <label
            >Stage name<input v-model="stage.name" required maxlength="120"
          /></label>
          <label
            >Position<input
              v-model="stage.position"
              type="number"
              min="1"
              max="100"
              required
          /></label>
          <button class="erp-button self-end" :disabled="busy">
            {{ stage.id ? 'Save stage' : 'Add stage' }}
          </button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Milestones</h2>
        <ul class="mb-4 divide-y divide-line">
          <li
            v-for="row in milestones"
            :key="row.id"
            class="flex flex-wrap items-center justify-between gap-2 py-2"
          >
            <div>
              <p class="font-medium">{{ row.name }} · {{ row.progress }}%</p>
              <p class="text-sm text-muted">
                {{ stages.find((s) => s.id === row.stage_id)?.name }} ·
                {{ memberName(members, row.owner_id) }} ·
                {{ row.planned_start }} to {{ row.planned_finish }}
              </p>
              <p v-if="row.actual_start" class="text-sm text-muted">
                Actual {{ row.actual_start
                }}{{ row.actual_finish ? ' to ' + row.actual_finish : '' }}
              </p>
            </div>
            <button
              v-if="can('construction.manage')"
              type="button"
              class="erp-button"
              @click="chooseMilestone(row)"
            >
              Edit milestone
            </button>
          </li>
        </ul>
        <div
          v-if="
            summary &&
            (Object.keys(summary.building_progress).length ||
              Object.keys(summary.unit_progress).length)
          "
          class="mb-4 flex flex-wrap gap-4"
        >
          <p v-for="(value, name) in summary.building_progress" :key="name">
            {{ name }} · {{ value }}%
          </p>
          <p v-for="(value, key) in summary.unit_progress" :key="key">
            {{ unitLabel(String(key)) ?? 'Related unit' }} · {{ value }}%
          </p>
        </div>
        <form
          v-if="can('construction.manage') && stages.length"
          class="erp-form sm:grid-cols-2"
          @submit.prevent="saveMilestone"
        >
          <label
            >Milestone name<input
              v-model="milestone.name"
              required
              maxlength="160"
          /></label>
          <label
            >Stage<select v-model="milestone.stageId" required>
              <option value="">Select stage</option>
              <option v-for="row in stages" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <label
            >Building or block<input
              v-model="milestone.building"
              maxlength="120"
          /></label>
          <label
            >Property unit<select v-model="milestone.unitId">
              <option value="">Project or block</option>
              <option v-for="row in units" :key="row.id" :value="row.id">
                {{ row.reference }}
              </option>
            </select></label
          >
          <label
            >Responsible staff<MemberSelect
              v-model="milestone.ownerId"
              :members="members"
          /></label>
          <label
            >Progress weight<input
              v-model="milestone.weight"
              required
              inputmode="decimal"
          /></label>
          <label
            >Planned start<input
              v-model="milestone.plannedStart"
              type="date"
              required
          /></label>
          <label
            >Planned completion<input
              v-model="milestone.plannedFinish"
              type="date"
              required
          /></label>
          <label
            >Predecessor<select v-model="milestone.dependencyId">
              <option value="">None</option>
              <option
                v-for="row in milestones.filter(
                  (entry) => entry.id !== milestone.id,
                )"
                :key="row.id"
                :value="row.id"
              >
                {{ row.name }}
              </option>
            </select></label
          >
          <label class="erp-check"
            ><input v-model="milestone.overlapApproved" type="checkbox" />
            Approve overlapping activities</label
          >
          <button class="erp-primary" :disabled="busy">
            {{ milestone.id ? 'Save milestone' : 'Add milestone' }}
          </button>
        </form>
      </UiCard>
    </template>
    <template v-else-if="tab === 'reports'">
      <UiCard v-if="can('construction.record')">
        <h2 class="erp-heading">Draft construction submission</h2>
        <form class="erp-form sm:grid-cols-2" @submit.prevent="createReport">
          <label
            >Submission type<select
              :value="report.kind"
              @change="setReport(($event.target as HTMLSelectElement).value)"
            >
              <option
                v-for="kind in [
                  'daily',
                  'weekly',
                  'progress',
                  'repair',
                  'update',
                ]"
                :key="kind"
                :value="kind"
              >
                {{ formatLabel(kind) }}
              </option>
            </select></label
          >
          <label
            >Title<input v-model="report.title" maxlength="160" required
          /></label>
          <label
            >{{ report.kind === 'daily' ? 'Report date' : 'Period start'
            }}<input v-model="report.periodStart" type="date" required
          /></label>
          <label v-if="report.kind !== 'daily'"
            >Period end<input v-model="report.periodEnd" type="date" required
          /></label>
          <label v-if="['daily', 'weekly', 'update'].includes(report.kind)"
            >Stage<select
              v-model="report.stageId"
              :required="report.kind === 'daily'"
            >
              <option value="">Select stage</option>
              <option v-for="row in stages" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <template v-if="report.kind === 'progress'">
            <label
              >Milestone<select v-model="report.milestoneId" required>
                <option value="">Select milestone</option>
                <option v-for="row in milestones" :key="row.id" :value="row.id">
                  {{ row.name }}
                </option>
              </select></label
            >
            <label
              >Progress percent<input
                v-model="report.percent"
                required
                inputmode="decimal"
            /></label>
            <label
              >Actual start<input v-model="report.actualStart" type="date"
            /></label>
            <label
              >Actual completion<input
                v-model="report.actualFinish"
                type="date"
            /></label>
          </template>
          <label v-if="report.kind === 'repair'"
            >Defect<select v-model="report.defectId" required>
              <option value="">Select defect</option>
              <option
                v-for="row in availableRepairs"
                :key="row.id"
                :value="row.id"
              >
                {{ row.category }} · {{ row.description.slice(0, 70) }}
              </option>
            </select></label
          >
          <label
            >Supporting project file<select
              v-model="report.fileId"
              :required="report.kind === 'repair'"
            >
              <option value="">None</option>
              <option v-for="row in reportFiles" :key="row.id" :value="row.id">
                {{ row.name }}
              </option>
            </select></label
          >
          <label v-for="field in reportDraftFields" :key="field.key"
            >{{ field.label
            }}<textarea
              v-model="reportText[field.key]"
              maxlength="8000"
              :required="field.required"
            />
          </label>
          <button class="erp-primary" :disabled="busy">Save draft</button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Reports and approval history</h2>
        <p v-if="!submissions.length">No construction submissions.</p>
        <ul class="divide-y divide-line">
          <li v-for="row in submissions" :key="row.id" class="py-4">
            <h3 class="font-semibold">
              {{ row.title }} · {{ formatLabel(row.kind) }} ·
              {{ formatLabel(row.status) }}
            </h3>
            <p class="text-sm text-muted">
              {{ row.period_start }} to {{ row.period_end }} ·
              {{ memberName(members, row.author_id) }}
            </p>
            <dl class="my-2">
              <template v-for="(value, key) in row.details" :key="key"
                ><template v-if="value"
                  ><dt class="text-sm text-muted">
                    {{ formatLabel(String(key)) }}
                  </dt>
                  <dd class="mb-2 whitespace-pre-wrap">
                    {{ value }}
                  </dd></template
                ></template
              >
            </dl>
            <p v-if="row.review_notes" class="my-2">{{ row.review_notes }}</p>
            <button
              v-if="
                row.status === 'draft' &&
                row.author_id === session.context?.profile.id &&
                can('construction.record')
              "
              class="erp-button"
              type="button"
              :disabled="busy"
              @click="save('submission.submit', { id: row.id })"
            >
              Submit for approval
            </button>
            <form
              v-if="
                row.status === 'submitted' &&
                row.author_id !== session.context?.profile.id &&
                can('construction.approve')
              "
              class="erp-form sm:grid-cols-[1fr_auto]"
              @submit.prevent="
                save('submission.finalize', {
                  id: row.id,
                  comment: review[row.id] || null,
                })
              "
            >
              <label
                >Management comments<textarea
                  v-model="review[row.id]"
                  maxlength="4000"
                />
              </label>
              <button class="erp-button self-end" :disabled="busy">
                Apply workflow decision
              </button>
            </form>
            <button
              v-if="row.status === 'approved' && row.kind === 'weekly'"
              class="erp-button"
              type="button"
              :disabled="busy"
              @click="pdf(row.id)"
            >
              Download weekly PDF
            </button>
          </li>
        </ul>
      </UiCard>
    </template>
    <template v-else-if="tab === 'defects'">
      <UiCard v-if="can('construction.record')">
        <h2 class="erp-heading">Report defect</h2>
        <form
          class="erp-form sm:grid-cols-2"
          @submit.prevent="
            save(
              'defect.create',
              {
                ...defect,
                unitId: nullId(defect.unitId),
                fileId: nullId(defect.fileId),
              },
              () => {
                defect.description = ''
              },
            )
          "
        >
          <label
            >Category<input v-model="defect.category" maxlength="120" required
          /></label>
          <label
            >Severity<select v-model="defect.severity">
              <option
                v-for="value in ['minor', 'major', 'critical']"
                :key="value"
                :value="value"
              >
                {{ formatLabel(value) }}
              </option>
            </select></label
          >
          <label
            >Property unit<select v-model="defect.unitId">
              <option value="">Project</option>
              <option v-for="row in units" :key="row.id" :value="row.id">
                {{ row.reference }}
              </option>
            </select></label
          >
          <label
            >Responsible staff<MemberSelect
              v-model="defect.ownerId"
              :members="members"
          /></label>
          <label
            >Resolution deadline<input
              v-model="defect.dueOn"
              type="date"
              required
          /></label>
          <label
            >Site photograph<select v-model="defect.fileId">
              <option value="">None</option>
              <option
                v-for="row in files.filter((file) => file.kind === 'photo')"
                :key="row.id"
                :value="row.id"
              >
                {{ row.name }}
              </option>
            </select></label
          >
          <label class="sm:col-span-2"
            >Description<textarea
              v-model="defect.description"
              maxlength="8000"
              required
            />
          </label>
          <button class="erp-primary" :disabled="busy">Register defect</button>
        </form>
      </UiCard>
      <UiCard
        ><h2 class="erp-heading">Defects</h2>
        <p v-if="!defects.length">No recorded defects.</p>
        <ul class="divide-y divide-line">
          <li v-for="row in defects" :key="row.id" class="py-3">
            <h3 class="font-semibold">
              {{ row.category }} · {{ formatLabel(row.severity) }} ·
              {{ formatLabel(row.status) }}
            </h3>
            <p class="whitespace-pre-wrap">{{ row.description }}</p>
            <p class="text-sm text-muted">
              {{ memberName(members, row.owner_id) }} · Due {{ row.due_on }}
            </p>
            <button
              v-if="row.status === 'open' && can('construction.record')"
              class="erp-button mt-2"
              type="button"
              @click="openRepair(row.id)"
            >
              Record repair evidence
            </button>
          </li>
        </ul>
      </UiCard>
    </template>
    <ConstructionFiles
      v-else-if="tab === 'files'"
      :project-id="project.id"
      :units="units"
      :files="files"
      :refresh="refreshFiles"
    />
    <template v-else>
      <UiCard v-if="can('construction.manage')">
        <h2 class="erp-heading">Company handover policy</h2>
        <p v-if="policy" class="mb-3">
          Configured minimum paid {{ policy.minimum_paid_percent }}%
        </p>
        <form
          class="erp-form sm:grid-cols-2"
          @submit.prevent="
            save('handover.policy', {
              minimumPaidPercent: handoverForm.minimumPaidPercent,
              versionId: handoverForm.versionId,
              checklist: handoverForm.checklist
                .split('\n')
                .map((line) => line.trim())
                .filter(Boolean),
              requiredDocumentKinds: handoverForm.requiredDocumentKinds,
            })
          "
        >
          <label
            >Minimum paid percent<input
              v-model="handoverForm.minimumPaidPercent"
              inputmode="decimal"
              required
          /></label>
          <label
            >Handover approval workflow<select
              v-model="handoverForm.versionId"
              required
            >
              <option value="">Select workflow</option>
              <option v-for="v in versions" :key="v.id" :value="v.id">
                {{ versionLabel(v) }}
              </option>
            </select></label
          >
          <label
            >Checklist item per line<textarea
              v-model="handoverForm.checklist"
              required
            />
          </label>
          <fieldset>
            <legend>Required issued documents</legend>
            <label v-for="kind in documentKinds" :key="kind" class="erp-check"
              ><input
                v-model="handoverForm.requiredDocumentKinds"
                type="checkbox"
                :value="kind"
              />
              {{ formatLabel(kind) }}</label
            >
          </fieldset>
          <button class="erp-primary" :disabled="busy">
            Save handover policy
          </button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Handover records</h2>
        <p v-if="!handovers.length">
          No visible administrative handover records.
        </p>
        <ul class="divide-y divide-line">
          <li v-for="row in handovers" :key="row.id" class="py-4">
            <p class="font-semibold">
              {{ unitLabel(row.unit_id) ?? 'Property handover' }}
              · {{ formatLabel(row.status) }}
            </p>
            <p v-if="row.scheduled_on" class="text-sm text-muted">
              Scheduled {{ row.scheduled_on }}
            </p>
            <p v-if="row.review_status" class="text-sm text-muted">
              Approval {{ formatLabel(row.review_status) }}
            </p>
            <form
              v-if="
                policy &&
                ['planned', 'ready'].includes(row.status) &&
                can('construction.record') &&
                (!row.construction_workflow_id ||
                  ['rejected', 'returned'].includes(row.review_status ?? '')) &&
                !row.construction_completed_at
              "
              class="erp-form my-3"
              @submit.prevent="submitHandover(row)"
            >
              <label
                v-for="item in policy.checklist"
                :key="item"
                class="erp-check"
                ><input
                  type="checkbox"
                  :checked="checks[row.id]?.includes(item)"
                  @change="
                    checkItem(
                      row.id,
                      item,
                      ($event.target as HTMLInputElement).checked,
                    )
                  "
                />
                {{ item }}</label
              >
              <button class="erp-button" :disabled="busy">
                Submit readiness for approval
              </button>
            </form>
            <form
              v-if="
                row.ready_to_complete &&
                !row.construction_completed_at &&
                can('construction.approve')
              "
              class="erp-form sm:grid-cols-[1fr_auto]"
              @submit.prevent="completeHandover(row)"
            >
              <label
                >Filed unit acknowledgment<select
                  v-model="proof[row.id]"
                  required
                >
                  <option value="">Select unit document</option>
                  <option
                    v-for="file in files.filter(
                      (f) => f.unit_id === row.unit_id && f.kind === 'document',
                    )"
                    :key="file.id"
                    :value="file.id"
                  >
                    {{ file.name }}
                  </option>
                </select></label
              >
              <button class="erp-primary self-end" :disabled="busy">
                Complete approved handover
              </button>
            </form>
          </li>
        </ul>
      </UiCard>
    </template>
  </div>
</template>
