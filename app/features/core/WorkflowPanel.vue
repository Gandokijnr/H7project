<script setup lang="ts">
import type {
  Definition,
  Department,
  History,
  Member,
  Reference,
  Step,
  Version,
  Workflow,
} from '#shared/contracts/core'
import type { CommandName } from '#shared/validation/core'
import { useStaffSession } from '~/features/auth/session'
import {
  command,
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from './data'
import DepartmentSelect from './DepartmentSelect.vue'
import MemberSelect from './MemberSelect.vue'

const props = defineProps<{ section: string }>()
const session = useStaffSession()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const workflows = ref<Workflow[]>([])
const definitions = ref<Definition[]>([])
const versions = ref<Version[]>([])
const departments = ref<Department[]>([])
const members = ref<Member[]>([])
const references = ref<Reference[]>([])
const steps = ref<Step[]>([])
const history = ref<History[]>([])
const selected = ref('')
const selectedVersion = ref('')
const item = computed(() =>
  workflows.value.find((workflow) => workflow.id === selected.value),
)
const editor = reactive({
  definitionId: '',
  name: '',
  departmentId: '',
  steps: [{ name: '', approverId: '' }],
})
const draft = reactive({ versionId: '', title: '', referenceId: '' })
const title = ref('')
const inbox = computed(() => props.section === 'approvals')
const actions = computed(() => {
  const workflow = item.value
  const requester = workflow?.requested_by === session.context?.profile.id
  const approver = workflow?.approver_id === session.context?.profile.id
  const available: { name: CommandName; label: string }[] = []
  if (!workflow) return available
  if (requester && can('workflows.submit')) {
    if (['draft', 'returned'].includes(workflow.status))
      available.push({ name: 'workflow.submit', label: 'Submit' })
    if (workflow.status === 'submitted')
      available.push({ name: 'workflow.start', label: 'Start approval' })
  }
  if (workflow.status === 'pending_approval' && approver) {
    if (can('workflows.approve'))
      available.push({ name: 'workflow.approve', label: 'Approve' })
    if (can('workflows.reject'))
      available.push(
        { name: 'workflow.return', label: 'Return for correction' },
        { name: 'workflow.reject', label: 'Reject' },
      )
  }
  if (
    ['approved', 'rejected'].includes(workflow.status) &&
    (can('workflows.manage') || (requester && can('workflows.edit')))
  )
    available.push({ name: 'workflow.complete', label: 'Complete' })
  return available
})

async function load() {
  ;[workflows.value, members.value] = await Promise.all([
    list(inbox.value ? 'approvals' : 'workflows'),
    list('directory'),
  ])
  if (
    !inbox.value &&
    can('workflows.view', 'workflows.create', 'workflows.manage')
  ) {
    ;[definitions.value, versions.value, departments.value, references.value] =
      await Promise.all([
        list('definitions'),
        list('versions'),
        list('departments'),
        list('references'),
      ])
  }
}
onMounted(() => run(load))

function versionName(version: Version) {
  const definition = definitions.value.find(
    (entry) => entry.id === version.definition_id,
  )
  return (definition?.name ?? 'Workflow') + ' · v' + version.version
}
function showVersion(id: string) {
  return run(async () => {
    steps.value = await list('steps', id)
    selectedVersion.value = id
  })
}
function inspect(workflow: Workflow) {
  return run(async () => {
    history.value = await list('history', workflow.id)
    selected.value = workflow.id
    title.value = workflow.title
  })
}
async function refreshSelected() {
  await load()
  if (item.value) history.value = await list('history', selected.value)
}
function publish() {
  return run(async () => {
    await command('workflow.publish', {
      ...editor,
      definitionId: editor.definitionId || null,
      departmentId: editor.departmentId || null,
      name: editor.definitionId
        ? definitions.value.find((entry) => entry.id === editor.definitionId)
            ?.name
        : editor.name,
    })
    Object.assign(editor, {
      definitionId: '',
      name: '',
      departmentId: '',
      steps: [{ name: '', approverId: '' }],
    })
    await load()
  }, 'Workflow version published.')
}
function createDraft() {
  return run(async () => {
    await command('workflow.create', {
      ...draft,
      referenceId: draft.referenceId || null,
    })
    Object.assign(draft, { versionId: '', title: '', referenceId: '' })
    await load()
  }, 'Workflow draft created.')
}
function transition(action: CommandName) {
  const workflow = item.value
  if (!workflow) return
  return run(async () => {
    await command(action, {
      id: workflow.id,
      revision: workflow.revision,
      title: title.value,
    })
    await refreshSelected()
  }, 'Workflow updated.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard v-if="!inbox && can('workflows.manage')">
      <h2 class="erp-heading">Publish a workflow version</h2>
      <form class="erp-form" @submit.prevent="publish">
        <label
          >Definition<select v-model="editor.definitionId">
            <option value="">New workflow definition</option>
            <option
              v-for="definition in definitions"
              :key="definition.id"
              :value="definition.id"
            >
              {{ definition.name }}
            </option>
          </select></label
        >
        <div v-if="!editor.definitionId" class="grid gap-4 sm:grid-cols-2">
          <label
            >Definition name<input
              v-model="editor.name"
              required
              maxlength="120"
          /></label>
          <label
            >Department<DepartmentSelect
              v-model="editor.departmentId"
              :departments="departments"
              optional
          /></label>
        </div>
        <fieldset
          v-for="(step, index) in editor.steps"
          :key="index"
          class="grid gap-3 rounded-lg border border-line p-4 sm:grid-cols-2"
        >
          <legend class="px-2 font-medium">Step {{ index + 1 }}</legend>
          <label
            >Step name<input v-model="step.name" required maxlength="120"
          /></label>
          <label
            >Approver<MemberSelect v-model="step.approverId" :members="members"
          /></label>
          <button
            v-if="editor.steps.length > 1"
            type="button"
            class="erp-button"
            @click="editor.steps.splice(index, 1)"
          >
            Remove step
          </button>
        </fieldset>
        <div class="flex flex-wrap gap-2">
          <button
            type="button"
            class="erp-button"
            :disabled="editor.steps.length >= 20"
            @click="editor.steps.push({ name: '', approverId: '' })"
          >
            Add step
          </button>
          <button class="erp-primary" :disabled="busy">Publish version</button>
        </div>
      </form>
    </UiCard>
    <UiCard v-if="!inbox && versions.length">
      <h2 class="erp-heading">Published versions</h2>
      <ul class="divide-y divide-line">
        <li v-for="version in versions" :key="version.id" class="py-2">
          <button
            class="text-left underline underline-offset-4"
            type="button"
            @click="showVersion(version.id)"
          >
            {{ versionName(version) }}
          </button>
          <ol
            v-if="selectedVersion === version.id"
            class="mt-2 ml-6 list-decimal text-sm"
          >
            <li v-for="step in steps" :key="step.position">
              {{ step.name }} · {{ memberName(members, step.approver_id) }}
            </li>
          </ol>
        </li>
      </ul>
    </UiCard>
    <UiCard v-if="!inbox && can('workflows.create')">
      <h2 class="erp-heading">Create workflow draft</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="createDraft">
        <label
          >Title<input v-model="draft.title" required maxlength="160"
        /></label>
        <label
          >Published version<select v-model="draft.versionId" required>
            <option value="">Select version</option>
            <option
              v-for="version in versions"
              :key="version.id"
              :value="version.id"
            >
              {{ versionName(version) }}
            </option>
          </select></label
        >
        <label v-if="references.length"
          >Related record<select v-model="draft.referenceId">
            <option value="">None</option>
            <option
              v-for="reference in references"
              :key="reference.id"
              :value="reference.id"
            >
              {{ reference.record_type }} · {{ reference.record_id }}
            </option>
          </select></label
        >
        <button
          class="erp-primary sm:col-span-2"
          :disabled="busy || !versions.length"
        >
          Create draft
        </button>
      </form>
    </UiCard>
    <UiCard>
      <h2 v-if="!inbox" class="erp-heading">Workflow instances</h2>
      <p v-if="!workflows.length">
        {{
          busy
            ? 'Loading workflows…'
            : inbox
              ? 'No approvals are assigned to you.'
              : 'No workflows are visible.'
        }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="workflow in workflows"
          :key="workflow.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <button
            class="text-left font-medium underline underline-offset-4"
            type="button"
            @click="inspect(workflow)"
          >
            {{ workflow.title }}
          </button>
          <UiBadge
            :tone="
              workflow.status === 'approved'
                ? 'success'
                : workflow.status === 'pending_approval'
                  ? 'warning'
                  : 'neutral'
            "
            >{{ formatLabel(workflow.status) }}</UiBadge
          >
        </li>
      </ul>
    </UiCard>
    <UiCard v-if="item">
      <h2 class="erp-heading">{{ item.title }}</h2>
      <p class="mb-4 text-sm text-muted">
        Requested by {{ memberName(members, item.requested_by) }}
        <template v-if="item.approver_id"
          >· Step {{ item.current_step }} ·
          {{ memberName(members, item.approver_id) }}</template
        >
      </p>
      <form
        v-if="
          item.requested_by === session.context?.profile.id &&
          ['draft', 'returned'].includes(item.status) &&
          can('workflows.edit')
        "
        class="erp-form mb-4"
        @submit.prevent="transition('workflow.edit')"
      >
        <label>Title<input v-model="title" required maxlength="160" /></label>
        <button class="erp-button" :disabled="busy">Save correction</button>
      </form>
      <div v-if="actions.length" class="mb-6 flex flex-wrap gap-2">
        <button
          v-for="action in actions"
          :key="action.name"
          type="button"
          class="erp-button"
          :disabled="busy"
          @click="transition(action.name)"
        >
          {{ action.label }}
        </button>
      </div>
      <h3 class="font-semibold">History</h3>
      <ol class="mt-2 divide-y divide-line">
        <li v-for="entry in history" :key="entry.id" class="py-2 text-sm">
          {{ formatLabel(entry.action.split('.')[1] ?? entry.action) }} ·
          {{ formatLabel(entry.status) }} ·
          {{ memberName(members, entry.actor_id) }}
          <time class="block text-muted" :datetime="entry.created_at">{{
            new Date(entry.created_at).toLocaleString()
          }}</time>
        </li>
      </ol>
    </UiCard>
  </div>
</template>
