<script setup lang="ts">
import type { Department, Member } from '#shared/contracts/core'
import type { AdminDocument } from '#shared/contracts/administration'
import type {
  RelationsAttachment,
  RelationsCategory,
  RelationsEscalation,
  RelationsProperty,
  RelationsRule,
  RelationsTicket,
  RelationsTicketHistory,
} from '#shared/contracts/relations'
import type { RelationsAction } from '#shared/validation/relations'
import { priorities } from '#shared/validation/core'
import {
  formatLabel,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import DepartmentSelect from '~/features/core/DepartmentSelect.vue'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { adminPdf } from '~/features/administration/data'
import { optionalTimestamp, relationsCommand, relationsList } from './data'

const props = defineProps<{
  customerId: string
  tickets: RelationsTicket[]
  categories: RelationsCategory[]
  properties: RelationsProperty[]
  departments: Department[]
  members: Member[]
  rules: RelationsRule[]
  documents: AdminDocument[]
  refresh: () => Promise<void>
}>()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const id = ref('')
const ticket = computed(() => props.tickets.find((row) => row.id === id.value))
const draft = reactive({
  kind: 'complaint',
  categoryId: '',
  priority: 'normal',
  description: '',
  departmentId: '',
  unitId: '',
  projectId: '',
  response: '',
  resolution: '',
})
const assignment = reactive({ departmentId: '', staffId: '' })
const notes = ref('')
const reopen = reactive({ response: '', resolution: '' })
const ruleId = ref('')
const documentId = ref('')
const history = ref<RelationsEscalation[]>([])
const ticketHistory = ref<RelationsTicketHistory[]>([])
const attachments = ref<RelationsAttachment[]>([])
const projects = computed(() => [
  ...new Map(
    props.properties.map((row) => [row.project_id, row.project_name]),
  ).entries(),
])
const matchingRules = computed(() => {
  const row = ticket.value
  return row
    ? props.rules.filter(
        (rule) =>
          rule.active &&
          (!rule.department_id || rule.department_id === row.department_id) &&
          (!rule.category_id || rule.category_id === row.category_id) &&
          (!rule.priority || rule.priority === row.priority),
      )
    : []
})
const active = computed(
  () => ticket.value && !['resolved', 'closed'].includes(ticket.value.status),
)
const allowedMembers = computed(() =>
  props.members.filter(
    (entry) => entry.department_id === assignment.departmentId,
  ),
)
async function inspect(key: string) {
  const row = props.tickets.find((entry) => entry.id === key)
  if (!row) return
  id.value = row.id
  assignment.departmentId = row.department_id
  assignment.staffId = row.assignee_id ?? ''
  ruleId.value = ''
  notes.value = ''
  history.value = []
  ticketHistory.value = []
  attachments.value = []
  ;[history.value, attachments.value, ticketHistory.value] = await Promise.all([
    relationsList<RelationsEscalation>('escalations', key),
    relationsList<RelationsAttachment>('attachments', key),
    relationsList<RelationsTicketHistory>('history', key),
  ])
}
function create() {
  return run(async () => {
    const row = await relationsCommand('ticket.create', {
      customerId: props.customerId,
      kind: draft.kind,
      categoryId: draft.categoryId,
      priority: draft.priority,
      description: draft.description,
      departmentId: draft.departmentId || null,
      unitId: draft.unitId || null,
      projectId: draft.projectId || null,
      responseDueAt: optionalTimestamp(draft.response),
      resolutionDueAt: optionalTimestamp(draft.resolution),
    })
    draft.description = ''
    await props.refresh()
    await inspect(row.id)
  }, 'Ticket registered.')
}
function change(action: RelationsAction, payload: object) {
  const row = ticket.value
  if (!row) return
  return run(async () => {
    await relationsCommand(action, {
      id: row.id,
      revision: row.revision,
      ...payload,
    })
    await props.refresh()
    await inspect(row.id)
  }, 'Ticket updated.')
}
function updateStatus(status: string) {
  return change('ticket.status', {
    status,
    notes: notes.value || null,
    responseDueAt:
      status === 'open' ? optionalTimestamp(reopen.response) : null,
    resolutionDueAt:
      status === 'open' ? optionalTimestamp(reopen.resolution) : null,
  })
}
function download(key: string) {
  return run(() => adminPdf(key))
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard v-if="can('relations.edit')">
      <h2 class="erp-heading">Register request or complaint</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="create">
        <label
          >Ticket type<select v-model="draft.kind">
            <option value="complaint">Complaint</option>
            <option value="request">Request</option>
          </select></label
        >
        <label
          >Category<select v-model="draft.categoryId" required>
            <option value="">Select category</option>
            <option
              v-for="item in categories.filter((entry) => entry.active)"
              :key="item.id"
              :value="item.id"
            >
              {{ item.name }}
            </option>
          </select>
        </label>
        <label
          >Priority<select v-model="draft.priority">
            <option v-for="item in priorities" :key="item" :value="item">
              {{ formatLabel(item) }}
            </option>
          </select></label
        >
        <label
          >Responsible department<DepartmentSelect
            v-model="draft.departmentId"
            :departments="departments"
            optional
        /></label>
        <label
          >Related project<select
            v-model="draft.projectId"
            @change="draft.unitId = ''"
          >
            <option value="">None</option>
            <option v-for="[key, name] in projects" :key="key" :value="key">
              {{ name }}
            </option>
          </select>
        </label>
        <label
          >Related unit<select v-model="draft.unitId">
            <option value="">None</option>
            <option
              v-for="unit in properties.filter(
                (row) => !draft.projectId || row.project_id === draft.projectId,
              )"
              :key="unit.id"
              :value="unit.id"
            >
              {{ unit.reference }}
            </option>
          </select>
        </label>
        <label
          >Response deadline<input
            v-model="draft.response"
            type="datetime-local"
        /></label>
        <label
          >Resolution deadline<input
            v-model="draft.resolution"
            type="datetime-local"
            required
        /></label>
        <label class="sm:col-span-2"
          >Description<textarea
            v-model="draft.description"
            maxlength="8000"
            required
          />
        </label>
        <button
          class="erp-primary"
          :disabled="busy || !categories.some((entry) => entry.active)"
        >
          Register ticket
        </button>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Customer tickets</h2>
      <p v-if="!tickets.length" class="text-muted">No visible tickets.</p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="row in tickets"
          :key="row.id"
          class="flex flex-wrap justify-between gap-2 py-3"
        >
          <button
            type="button"
            class="text-left underline underline-offset-4"
            @click="run(() => inspect(row.id))"
          >
            {{ row.reference }} · {{ formatLabel(row.kind) }}
          </button>
          <span
            >{{ formatLabel(row.status) }} ·
            {{ formatLabel(row.priority) }}</span
          >
        </li>
      </ul>
    </UiCard>
    <UiCard v-if="ticket">
      <h2 class="erp-heading">
        {{ ticket.reference }} · {{ formatLabel(ticket.status) }}
      </h2>
      <p class="mb-3 whitespace-pre-wrap">{{ ticket.description }}</p>
      <p class="mb-3 text-sm text-muted">
        {{ departments.find((row) => row.id === ticket?.department_id)?.name }}
        · {{ memberName(members, ticket.assignee_id) }} · Due
        {{ new Date(ticket.resolution_due_at).toLocaleString() }}
      </p>
      <p v-if="ticket.resolution" class="mb-5 whitespace-pre-wrap">
        {{ ticket.resolution }}
      </p>
      <form
        v-if="active && can('relations.manage')"
        class="erp-form mb-5 sm:grid-cols-2"
        @submit.prevent="change('ticket.assign', assignment)"
      >
        <label
          >Assign department<DepartmentSelect
            v-model="assignment.departmentId"
            :departments="departments"
            @update:model-value="assignment.staffId = ''"
        /></label>
        <label
          >Assign staff<MemberSelect
            v-model="assignment.staffId"
            :members="allowedMembers"
        /></label>
        <button class="erp-button" :disabled="busy">Assign ticket</button>
      </form>
      <form
        v-if="active && matchingRules.length && can('relations.manage')"
        class="erp-form mb-5 sm:grid-cols-2"
        @submit.prevent="change('ticket.escalate', { ruleId })"
      >
        <label
          >Escalation rule<select v-model="ruleId" required>
            <option value="">Select rule</option>
            <option
              v-for="rule in matchingRules"
              :key="rule.id"
              :value="rule.id"
            >
              {{ formatLabel(rule.deadline) }} ·
              {{ memberName(members, rule.supervisor_id) }}
            </option>
          </select></label
        >
        <button class="erp-button self-end" :disabled="busy">
          Escalate ticket
        </button>
      </form>
      <div v-if="can('relations.edit')" class="mb-5">
        <button
          v-if="ticket.status === 'assigned'"
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="updateStatus('in_progress')"
        >
          Start work
        </button>
        <form
          v-if="ticket.status === 'in_progress'"
          class="erp-form"
          @submit.prevent="updateStatus('resolved')"
        >
          <label
            >Resolution notes<textarea
              v-model="notes"
              required
              maxlength="8000"
            />
          </label>
          <button class="erp-primary" :disabled="busy">Resolve ticket</button>
        </form>
        <button
          v-if="ticket.status === 'resolved'"
          type="button"
          class="erp-primary mb-4"
          :disabled="busy"
          @click="updateStatus('closed')"
        >
          Close ticket
        </button>
        <form
          v-if="!active"
          class="erp-form sm:grid-cols-2"
          @submit.prevent="updateStatus('open')"
        >
          <label
            >Reason to reopen<textarea
              v-model="notes"
              required
              maxlength="8000"
            />
          </label>
          <label
            >New response deadline<input
              v-model="reopen.response"
              type="datetime-local"
          /></label>
          <label
            >New resolution deadline<input
              v-model="reopen.resolution"
              type="datetime-local"
              required
          /></label>
          <button class="erp-button" :disabled="busy">Reopen ticket</button>
        </form>
      </div>
      <h3 v-if="ticketHistory.length" class="font-semibold">Ticket history</h3>
      <ul class="mb-5 divide-y divide-line">
        <li v-for="event in ticketHistory" :key="event.id" class="py-2 text-sm">
          {{ formatLabel(event.status) }} ·
          {{ memberName(members, event.actor_id) }} ·
          {{ new Date(event.created_at).toLocaleString() }}
          <p v-if="event.notes" class="whitespace-pre-wrap">
            {{ event.notes }}
          </p>
        </li>
      </ul>
      <h3 v-if="history.length" class="font-semibold">Escalation history</h3>
      <ul class="mb-5 divide-y divide-line">
        <li v-for="event in history" :key="event.id" class="py-2 text-sm">
          {{ formatLabel(event.reason) }} ·
          {{ memberName(members, event.recipient_id) }} ·
          {{ new Date(event.created_at).toLocaleString() }}
        </li>
      </ul>
      <button
        v-for="file in attachments"
        :key="file.document_id"
        type="button"
        class="erp-button mb-3 mr-2"
        @click="download(file.document_id)"
      >
        {{
          documents.find((row) => row.id === file.document_id)?.reference ??
          'Open attached document'
        }}
      </button>
      <form
        v-if="can('relations.edit') && documents.length"
        class="erp-form sm:grid-cols-2"
        @submit.prevent="change('ticket.attach', { documentId })"
      >
        <label
          >Attach issued document<select v-model="documentId" required>
            <option value="">Select document</option>
            <option
              v-for="document in documents"
              :key="document.id"
              :value="document.id"
            >
              {{ document.reference }} · {{ document.title }}
            </option>
          </select></label
        >
        <button class="erp-button self-end" :disabled="busy">
          Attach document
        </button>
      </form>
    </UiCard>
  </div>
</template>
