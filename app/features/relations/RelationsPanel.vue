<script setup lang="ts">
import type { Department, Member } from '#shared/contracts/core'
import type { AdminDocument } from '#shared/contracts/administration'
import type { Balance, Purchase } from '#shared/contracts/finance'
import type {
  RelationsCategory,
  RelationsCommunication,
  RelationsCustomer,
  RelationsProperty,
  RelationsQuestionnaire,
  RelationsRule,
  RelationsSurvey,
  RelationsTicket,
} from '#shared/contracts/relations'
import type { RelationsAction } from '#shared/validation/relations'
import { staffRequest } from '~/features/auth/session'
import {
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { adminList, adminPdf } from '~/features/administration/data'
import { financeList } from '~/features/finance/data'
import { money } from '~/features/inventory/data'
import RelationsSettings from './RelationsSettings.vue'
import RelationsTickets from './RelationsTickets.vue'
import { optionalTimestamp, relationsCommand, relationsList } from './data'

defineProps<{ section: string }>()
const { can, global } = usePermissions()
const { busy, feedback, run } = useOperation()
const tab = ref<'workspace' | 'dashboard' | 'settings'>('workspace')
const customers = ref<RelationsCustomer[]>([])
const selected = ref('')
const customer = computed(() =>
  customers.value.find((row) => row.id === selected.value),
)
const officer = ref('')
const search = ref('')
const customersFound = computed(() =>
  customers.value.filter((row) =>
    row.full_name.toLowerCase().includes(search.value.trim().toLowerCase()),
  ),
)
const departments = ref<Department[]>([])
const members = ref<Member[]>([])
const categories = ref<RelationsCategory[]>([])
const rules = ref<RelationsRule[]>([])
const questionnaires = ref<RelationsQuestionnaire[]>([])
const tickets = ref<RelationsTicket[]>([])
const communications = ref<RelationsCommunication[]>([])
const surveys = ref<RelationsSurvey[]>([])
const properties = ref<RelationsProperty[]>([])
const purchases = ref<Purchase[]>([])
const balances = ref<Balance[]>([])
const documents = ref<AdminDocument[]>([])
const dashboard = ref<Record<string, number | null>>()
const communication = reactive({
  channel: 'call',
  visibility: 'customer',
  categoryId: '',
  body: '',
  occurredAt: '',
  documentId: '',
})
const response = reactive({
  questionnaireId: '',
  source: 'ticket',
  sourceId: '',
  rating: 5,
  feedback: '',
})
const questionnaire = computed(() =>
  questionnaires.value.find((row) => row.id === response.questionnaireId),
)
const surveySources = computed(() => {
  if (response.source === 'communication')
    return communications.value
      .filter((row) => row.visibility === 'customer')
      .map((row) => ({
        id: row.id,
        label:
          formatLabel(row.channel) +
          ' · ' +
          new Date(row.occurred_at).toLocaleString(),
      }))
  if (response.source === 'purchase')
    return purchases.value
      .filter((row) =>
        balances.value.some(
          (balance) =>
            balance.id === row.id && Number(balance.outstanding) === 0,
        ),
      )
      .map((row) => ({ id: row.id, label: row.id }))
  return tickets.value
    .filter((row) => row.status === 'resolved' || row.status === 'closed')
    .map((row) => ({ id: row.id, label: row.reference }))
})
const metrics = {
  open_complaints: 'Open complaints',
  unassigned: 'Unassigned tickets',
  overdue: 'Overdue tickets',
  resolved_complaints: 'Resolved complaints',
  escalated_complaints: 'Escalated complaints',
  response_hours: 'Average response time (hours)',
  resolution_hours: 'Average resolution time (hours)',
  satisfaction: 'Average satisfaction (out of 5)',
}
async function configuration() {
  ;[categories.value, rules.value, questionnaires.value] = await Promise.all([
    relationsList<RelationsCategory>('categories'),
    relationsList<RelationsRule>('rules'),
    relationsList<RelationsQuestionnaire>('questionnaires'),
  ])
}
async function directory() {
  customers.value = await relationsList<RelationsCustomer>('customers')
}
onMounted(() =>
  run(async () => {
    ;[members.value, departments.value] = await Promise.all([
      list('directory'),
      list('departments'),
      configuration(),
      directory(),
    ])
  }),
)
async function loadCustomer() {
  const id = selected.value
  if (!id) return
  ;[
    tickets.value,
    communications.value,
    surveys.value,
    properties.value,
    documents.value,
    purchases.value,
    balances.value,
  ] = await Promise.all([
    relationsList<RelationsTicket>('tickets', id),
    relationsList<RelationsCommunication>('communications', id),
    relationsList<RelationsSurvey>('surveys', id),
    relationsList<RelationsProperty>('properties', id),
    can('admin.view', 'admin.documents', 'admin.issue')
      ? adminList('documents', { parent: id }).then((rows) =>
          rows.filter((row) => ['issued', 'archived'].includes(row.status)),
        )
      : [],
    can('finance.view', 'finance.manage', 'finance.record', 'finance.verify')
      ? financeList('purchases', { customer: id })
      : [],
    can('finance.view', 'finance.manage', 'finance.record', 'finance.verify')
      ? financeList('balances', { customer: id })
      : [],
  ])
}
function open(id: string) {
  return run(async () => {
    tickets.value = []
    communications.value = []
    surveys.value = []
    properties.value = []
    documents.value = []
    purchases.value = []
    balances.value = []
    selected.value = id
    officer.value = customer.value?.officer_id ?? ''
    Object.assign(communication, { body: '', occurredAt: '', documentId: '' })
    response.sourceId = ''
    await loadCustomer()
  })
}
function showDashboard() {
  tab.value = 'dashboard'
  return run(async () => {
    dashboard.value = await staffRequest<Record<string, number | null>>(
      '/api/v1/relations/dashboard',
    )
  })
}
function save(action: RelationsAction, data: object, cleanup?: () => void) {
  return run(async () => {
    await relationsCommand(action, { customerId: selected.value, ...data })
    cleanup?.()
    if (action === 'officer.assign') await directory()
    await loadCustomer()
  }, 'Customer record updated.')
}
function changeChannel() {
  if (communication.channel === 'note') communication.visibility = 'internal'
}
function recordCommunication() {
  return save(
    'communication.record',
    {
      ...communication,
      categoryId: communication.categoryId || null,
      documentId: communication.documentId || null,
      occurredAt: optionalTimestamp(communication.occurredAt),
    },
    () => {
      communication.body = ''
      communication.documentId = ''
    },
  )
}
function recordSurvey() {
  return save(
    'survey.record',
    {
      questionnaireId: response.questionnaireId,
      rating: Number(response.rating),
      feedback: response.feedback,
      ticketId: response.source === 'ticket' ? response.sourceId : null,
      communicationId:
        response.source === 'communication' ? response.sourceId : null,
      purchaseId: response.source === 'purchase' ? response.sourceId : null,
    },
    () => {
      response.feedback = ''
      response.sourceId = ''
    },
  )
}
</script>

<template>
  <div class="space-y-5">
    <nav aria-label="Client Relations workspace" class="flex flex-wrap gap-2">
      <button
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'workspace'"
        @click="tab = 'workspace'"
      >
        Customer workspace
      </button>
      <button
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'dashboard'"
        @click="showDashboard"
      >
        Dashboard
      </button>
      <button
        v-if="global('relations.manage')"
        type="button"
        class="erp-button"
        :aria-pressed="tab === 'settings'"
        @click="tab = 'settings'"
      >
        Settings
      </button>
    </nav>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <dl
      v-if="tab === 'dashboard' && dashboard"
      class="grid gap-4 sm:grid-cols-2 lg:grid-cols-4"
    >
      <div
        v-for="(name, key) in metrics"
        :key="key"
        class="rounded-lg border border-line bg-surface p-4"
      >
        <dt class="text-sm text-muted">{{ name }}</dt>
        <dd class="text-3xl font-semibold">{{ dashboard[key] ?? '—' }}</dd>
      </div>
    </dl>
    <RelationsSettings
      v-else-if="tab === 'settings'"
      :categories="categories"
      :rules="rules"
      :departments="departments"
      :members="members"
      :refresh="configuration"
    />
    <template v-else-if="tab === 'workspace'">
      <UiCard>
        <form class="erp-form sm:grid-cols-2" @submit.prevent>
          <label>Search customers<input v-model="search" /></label>
          <label
            >Customer<select
              :value="selected"
              :disabled="busy"
              @change="open(($event.target as HTMLSelectElement).value)"
            >
              <option value="" disabled>Select customer</option>
              <option
                v-for="row in customersFound"
                :key="row.id"
                :value="row.id"
              >
                {{ row.full_name }}
              </option>
            </select></label
          >
        </form>
      </UiCard>
      <template v-if="customer">
        <UiCard>
          <h2 class="erp-heading">{{ customer.full_name }}</h2>
          <p
            v-if="customer.phone || customer.email"
            class="mb-3 text-sm text-muted"
          >
            {{ [customer.phone, customer.email].filter(Boolean).join(' · ') }}
          </p>
          <p class="mb-3">
            Client relations officer ·
            {{ memberName(members, customer.officer_id) }}
          </p>
          <form
            v-if="can('relations.manage')"
            class="erp-form mb-4 sm:grid-cols-[1fr_auto]"
            @submit.prevent="save('officer.assign', { staffId: officer })"
          >
            <label
              >Client relations officer<MemberSelect
                v-model="officer"
                :members="members"
            /></label>
            <button class="erp-button self-end" :disabled="busy">
              Assign officer
            </button>
          </form>
          <h3 class="font-semibold">Related properties</h3>
          <ul class="mb-3">
            <li v-for="row in properties" :key="row.id">
              {{ row.project_name }} · {{ row.reference }} ·
              {{ formatLabel(row.status) }}
            </li>
          </ul>
          <p v-if="!properties.length" class="text-muted">
            No visible property associations.
          </p>
          <div v-if="balances.length" class="mt-4">
            <h3 class="font-semibold">Purchase balances</h3>
            <ul>
              <li v-for="balance in balances" :key="balance.id">
                {{ balance.snapshot.unit }} · Outstanding
                {{ money(balance.outstanding) }}
              </li>
            </ul>
          </div>
        </UiCard>
        <RelationsTickets
          :key="customer.id"
          :customer-id="customer.id"
          :tickets="tickets"
          :categories="categories"
          :properties="properties"
          :departments="departments"
          :members="members"
          :rules="rules"
          :documents="documents"
          :refresh="loadCustomer"
        />
        <UiCard>
          <h2 class="erp-heading">Communication history</h2>
          <form
            v-if="can('relations.edit')"
            class="erp-form mb-5 sm:grid-cols-2"
            @submit.prevent="recordCommunication"
          >
            <label
              >Channel<select
                v-model="communication.channel"
                @change="changeChannel"
              >
                <option
                  v-for="channel in [
                    'call',
                    'email',
                    'whatsapp',
                    'meeting',
                    'visit',
                    'note',
                  ]"
                  :key="channel"
                  :value="channel"
                  :disabled="channel === 'note' && !can('relations.internal')"
                >
                  {{
                    channel === 'note' ? 'Internal note' : formatLabel(channel)
                  }}
                </option>
              </select></label
            >
            <label
              >Visibility<select
                v-model="communication.visibility"
                :disabled="communication.channel === 'note'"
                @change="communication.documentId = ''"
              >
                <option value="customer">Customer communication</option>
                <option v-if="can('relations.internal')" value="internal">
                  Internal only
                </option>
              </select></label
            >
            <label
              >Communication category<select v-model="communication.categoryId">
                <option value="">None</option>
                <option
                  v-for="row in categories.filter((entry) => entry.active)"
                  :key="row.id"
                  :value="row.id"
                >
                  {{ row.name }}
                </option>
              </select></label
            >
            <label
              >Occurred at<input
                v-model="communication.occurredAt"
                type="datetime-local"
                required
            /></label>
            <label
              v-if="communication.visibility === 'internal' && documents.length"
              >Attach issued document<select v-model="communication.documentId">
                <option value="">None</option>
                <option v-for="row in documents" :key="row.id" :value="row.id">
                  {{ row.reference }}
                </option>
              </select></label
            >
            <label class="sm:col-span-2"
              >Communication record<textarea
                v-model="communication.body"
                required
                maxlength="8000"
              />
            </label>
            <button class="erp-primary" :disabled="busy">
              Record communication
            </button>
          </form>
          <ul class="divide-y divide-line">
            <li v-for="row in communications" :key="row.id" class="py-3">
              <p class="text-sm text-muted">
                {{ formatLabel(row.channel) }} ·
                {{
                  row.visibility === 'internal'
                    ? 'Internal only'
                    : 'Customer communication'
                }}
                · {{ new Date(row.occurred_at).toLocaleString() }} ·
                {{
                  row.recorded_by
                    ? memberName(members, row.recorded_by)
                    : 'Customer portal'
                }}
              </p>
              <p class="whitespace-pre-wrap">{{ row.body }}</p>
              <button
                v-if="
                  row.document_id &&
                  documents.some((document) => document.id === row.document_id)
                "
                type="button"
                class="erp-button mt-2"
                @click="run(() => adminPdf(row.document_id!))"
              >
                Download attachment
              </button>
            </li>
          </ul>
        </UiCard>
        <UiCard>
          <h2 class="erp-heading">Customer satisfaction</h2>
          <form
            v-if="can('relations.edit') && questionnaires.length"
            class="erp-form mb-5 sm:grid-cols-2"
            @submit.prevent="recordSurvey"
          >
            <label
              >Questionnaire<select v-model="response.questionnaireId" required>
                <option value="">Select questionnaire</option>
                <option
                  v-for="row in questionnaires"
                  :key="row.id"
                  :value="row.id"
                >
                  {{ row.name }}
                </option>
              </select></label
            >
            <label
              >Associated record type<select
                v-model="response.source"
                @change="response.sourceId = ''"
              >
                <option value="ticket">Resolved ticket</option>
                <option value="communication">Customer communication</option>
                <option value="purchase">Completed purchase</option>
              </select></label
            >
            <label
              >Associated record<select v-model="response.sourceId" required>
                <option value="">Select record</option>
                <option
                  v-for="row in surveySources"
                  :key="row.id"
                  :value="row.id"
                >
                  {{ row.label }}
                </option>
              </select></label
            >
            <label
              >{{ questionnaire?.rating_prompt ?? 'Rating'
              }}<input
                v-model="response.rating"
                type="number"
                min="1"
                max="5"
                required
            /></label>
            <label class="sm:col-span-2"
              >{{ questionnaire?.feedback_prompt ?? 'Feedback'
              }}<textarea v-model="response.feedback" maxlength="8000" />
            </label>
            <button class="erp-primary" :disabled="busy">
              Record survey response
            </button>
          </form>
          <ul class="divide-y divide-line">
            <li v-for="row in surveys" :key="row.id" class="py-3">
              <p>
                {{
                  questionnaires.find(
                    (entry) => entry.id === row.questionnaire_id,
                  )?.name
                }}
                · {{ row.rating }}/5 ·
                {{ new Date(row.submitted_at).toLocaleDateString() }}
              </p>
              <p class="whitespace-pre-wrap">{{ row.feedback }}</p>
            </li>
          </ul>
        </UiCard>
      </template>
    </template>
  </div>
</template>
