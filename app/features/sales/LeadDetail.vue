<script setup lang="ts">
import type { Member } from '#shared/contracts/core'
import type { Unit } from '#shared/contracts/inventory'
import type {
  ActivityKind,
  Criterion,
  Customer,
  Inspection,
  Lead,
  Offer,
  SalesActivity,
} from '#shared/contracts/sales'
import { activityKinds } from '#shared/validation/sales'
import type { SalesAction } from '#shared/validation/sales'
import MemberSelect from '~/features/core/MemberSelect.vue'
import {
  formatLabel,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { inventoryAll, money } from '~/features/inventory/data'
import { localInput, salesCommand, salesList } from './data'

const props = defineProps<{
  propertyType?: string
  lead: Lead
  members: Member[]
  leads: Lead[]
  projectName: string
}>()
const emit = defineEmits<{ changed: []; edit: []; close: [] }>()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const timeline = ref<SalesActivity[]>([])
const inspections = ref<Inspection[]>([])
const offers = ref<Offer[]>([])
const criteria = ref<Criterion[]>([])
const customer = ref<Customer>()
const units = ref<Unit[]>([])
const selectedCriteria = ref<string[]>([...props.lead.criterion_ids])
const rep = ref(props.lead.representative_id ?? '')
const info = reactive({
  kind: 'call' as ActivityKind,
  body: '',
  scheduled: '',
  outcome: '',
  followUp: '',
  attended: true,
  reason: '',
  returnStage: 'contacted',
  sourceId: '',
  unitId: props.lead.unit_id ?? '',
  quotedPrice: '',
  quotedTerms: '',
})
const booking = computed(() =>
  inspections.value.find((i) => i.status === 'booked'),
)
const pendingInspection = ref(false)
const bookingTime = computed(() =>
  booking.value ? Date.parse(booking.value.scheduled_at) : null,
)
watch(bookingTime, (scheduled, _previous, onCleanup) => {
  let timer: ReturnType<typeof setTimeout>
  function update() {
    const remaining = scheduled === null ? 0 : scheduled - Date.now()
    pendingInspection.value = remaining > 0
    if (remaining > 0)
      timer = setTimeout(update, Math.min(remaining, 2_147_483_647))
  }
  update()
  onCleanup(() => clearTimeout(timer))
})
const eligible = computed(() =>
  ['qualified', 'offer_letter', 'payment'].includes(props.lead.stage),
)
const writable = computed(() => can('sales.edit', 'sales.manage'))
const stageOptions = computed(() => {
  const stage = props.lead.stage
  if (stage === 'lead_generated' || stage === 'payment') return []
  if (stage === 'contacted' || stage === 'inspection_booked')
    return ['lead_generated']
  if (stage === 'inspection_conducted') return ['contacted', 'lead_generated']
  return ['inspection_conducted', 'contacted', 'lead_generated']
})
async function load() {
  const parent = { parent: props.lead.id }
  const [history, visits, approvals, rules, clients] = await Promise.all([
    salesList('activities', parent),
    salesList('inspections', parent),
    salesList('offers', parent),
    salesList('criteria'),
    salesList('customers', parent),
  ])
  timeline.value = history
  inspections.value = visits
  offers.value = approvals
  criteria.value = rules
  selectedCriteria.value = selectedCriteria.value.filter((id) =>
    rules.some((criterion) => criterion.id === id && criterion.active),
  )
  customer.value = clients[0]
  if (props.lead.project_id && can('inventory.view', 'inventory.manage')) {
    units.value = await inventoryAll('units', {
      project: props.lead.project_id,
    })
  }
}
onMounted(() => run(load))
function command(action: SalesAction, data: object = {}, id = props.lead.id) {
  return run(async () => {
    await salesCommand(action, { ...data, id })
    emit('changed')
    await load()
  }, 'Saved.')
}
function schedule(action: 'inspection.book' | 'inspection.reschedule') {
  if (!info.scheduled) return
  return command(
    action,
    { scheduledAt: new Date(info.scheduled).toISOString() },
    action === 'inspection.reschedule' ? booking.value?.id : props.lead.id,
  )
}
function log() {
  const body = info.body
  return run(async () => {
    await salesCommand('lead.activity', {
      id: props.lead.id,
      kind: info.kind,
      body,
    })
    info.body = ''
    emit('changed')
    await load()
  }, 'Activity recorded.')
}
function selectBooking() {
  if (booking.value) info.scheduled = localInput(booking.value.scheduled_at)
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard>
      <div class="mb-4 flex flex-wrap items-start justify-between gap-4">
        <div>
          <h2 class="text-2xl font-semibold">{{ lead.full_name }}</h2>
          <p class="text-muted">
            {{ projectName }} · {{ formatLabel(lead.source) }}
          </p>
        </div>
        <div class="flex flex-wrap gap-2">
          <UiBadge tone="neutral">{{ formatLabel(lead.stage) }}</UiBadge>
          <button
            v-if="writable"
            class="erp-button"
            type="button"
            @click="emit('edit')"
          >
            Edit lead
          </button>
          <button class="erp-button" type="button" @click="emit('close')">
            Close lead
          </button>
        </div>
      </div>
      <dl class="grid gap-4 sm:grid-cols-3">
        <div>
          <dt class="text-sm text-muted">Contact</dt>
          <dd>
            {{ lead.phone || 'No phone' }}<br />{{ lead.email || 'No email' }}
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Representative</dt>
          <dd>{{ memberName(members, lead.representative_id) }}</dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Qualification score</dt>
          <dd>{{ lead.score }}</dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Estimated budget</dt>
          <dd>{{ lead.budget ? money(lead.budget) : 'Unspecified' }}</dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Follow-up</dt>
          <dd>
            {{
              lead.follow_up_at
                ? new Date(lead.follow_up_at).toLocaleString()
                : 'Unscheduled'
            }}
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Last contacted</dt>
          <dd>
            {{
              lead.last_contacted_at
                ? new Date(lead.last_contacted_at).toLocaleString()
                : 'Unrecorded'
            }}
          </dd>
        </div>
      </dl>
      <p v-if="propertyType || lead.unit_id" class="mt-4 text-sm text-muted">
        Interest · {{ propertyType || 'Property' }}
        <template v-if="lead.unit_id">
          ·
          {{
            units.find((unit) => unit.id === lead.unit_id)?.reference ??
            'Linked unit'
          }}</template
        >
      </p>
      <p v-if="lead.notes" class="mt-4 whitespace-pre-wrap">{{ lead.notes }}</p>
      <form
        v-if="can('sales.manage')"
        class="erp-form mt-5 sm:grid-cols-[1fr_auto]"
        @submit.prevent="
          command('lead.assign', { representativeId: rep || null })
        "
      >
        <label
          >Assign representative<MemberSelect
            v-model="rep"
            :members="members"
            optional
        /></label>
        <button class="erp-button self-end" :disabled="busy">
          Save assignment
        </button>
      </form>
    </UiCard>

    <UiCard v-if="writable">
      <h2 class="erp-heading">Sales stage</h2>
      <p v-if="lead.stage === 'payment'">
        Payment verification is handled by Finance.
      </p>
      <button
        v-if="lead.stage === 'lead_generated' && lead.last_contacted_at"
        class="erp-primary"
        type="button"
        :disabled="busy"
        @click="command('lead.stage', { stage: 'contacted' })"
      >
        Mark contacted
      </button>
      <p
        v-if="lead.stage === 'lead_generated' && !lead.last_contacted_at"
        class="text-sm text-muted"
      >
        Record a contact activity to advance this lead.
      </p>
      <form
        v-if="lead.stage === 'inspection_conducted'"
        class="erp-form"
        @submit.prevent="
          command('lead.qualify', {
            stage: 'qualified',
            criterionIds: selectedCriteria,
            reason: info.reason || null,
          })
        "
      >
        <fieldset class="space-y-2">
          <legend class="mb-2 font-medium">Qualification criteria</legend>
          <label
            v-for="criterion in criteria.filter((item) => item.active)"
            :key="criterion.id"
            class="erp-check"
            ><input
              v-model="selectedCriteria"
              type="checkbox"
              :value="criterion.id"
            />{{ criterion.name }} · {{ criterion.points }} points</label
          >
        </fieldset>
        <label
          >Qualification decision reason<input
            v-model="info.reason"
            placeholder="Required for disqualification"
            maxlength="4000"
        /></label>
        <div class="flex flex-wrap gap-2">
          <button class="erp-primary" :disabled="busy">Qualify prospect</button>
          <button
            class="erp-button"
            type="button"
            :disabled="busy || !info.reason.trim()"
            @click="
              command('lead.qualify', {
                stage: 'not_qualified',
                criterionIds: selectedCriteria,
                reason: info.reason,
              })
            "
          >
            Disqualify prospect
          </button>
        </div>
      </form>
      <form
        v-if="stageOptions.length && !booking"
        class="erp-form mt-4 sm:grid-cols-2"
        @submit.prevent="
          command('lead.stage', {
            stage: info.returnStage,
            reason: info.reason,
          })
        "
      >
        <label
          >Return to stage<select v-model="info.returnStage" required>
            <option value="">Select earlier stage</option>
            <option v-for="stage in stageOptions" :key="stage" :value="stage">
              {{ formatLabel(stage) }}
            </option>
          </select></label
        >
        <label
          >Return reason<input v-model="info.reason" required maxlength="4000"
        /></label>
        <button
          class="erp-button"
          :disabled="busy || !stageOptions.includes(info.returnStage)"
        >
          Return lead
        </button>
      </form>
    </UiCard>

    <UiCard
      v-if="inspections.length || (writable && lead.stage === 'contacted')"
    >
      <h2 class="erp-heading">Inspections</h2>
      <form
        v-if="writable && (lead.stage === 'contacted' || booking)"
        class="erp-form mb-4 sm:grid-cols-[1fr_auto]"
        @submit.prevent="
          schedule(booking ? 'inspection.reschedule' : 'inspection.book')
        "
      >
        <label
          >{{
            booking
              ? 'New inspection date and time'
              : 'Inspection date and time'
          }}<input
            v-model="info.scheduled"
            type="datetime-local"
            required
            @focus.once="selectBooking"
        /></label>
        <button class="erp-primary self-end" :disabled="busy">
          {{ booking ? 'Reschedule inspection' : 'Book inspection' }}
        </button>
      </form>
      <ul class="divide-y divide-line">
        <li v-for="inspection in inspections" :key="inspection.id" class="py-2">
          <p>
            {{ new Date(inspection.scheduled_at).toLocaleString() }} ·
            {{ formatLabel(inspection.status) }} ·
            {{ memberName(members, inspection.representative_id) }}
          </p>
          <p v-if="inspection.outcome" class="text-sm text-muted">
            {{ inspection.outcome }}
          </p>
          <p v-if="inspection.follow_up_notes" class="text-sm text-muted">
            {{ inspection.follow_up_notes }}
          </p>
        </li>
      </ul>
      <template v-if="booking && writable">
        <p v-if="pendingInspection" class="mt-4 text-sm text-muted">
          You can record the outcome once the scheduled inspection time arrives.
          If the visit time has changed, reschedule the booking above.
        </p>
        <form
          class="erp-form mt-4 sm:grid-cols-2"
          @submit.prevent="
            command(
              'inspection.finish',
              {
                attended: info.attended,
                outcome: info.outcome,
                followUpNotes: info.followUp || null,
              },
              booking.id,
            )
          "
        >
          <label class="erp-check"
            ><input v-model="info.attended" type="checkbox" />Prospect
            attended</label
          >
          <label
            >Inspection outcome<input
              v-model="info.outcome"
              required
              maxlength="4000"
          /></label>
          <label
            >Inspection follow-up notes<textarea
              v-model="info.followUp"
              rows="2"
              maxlength="4000"
            />
          </label>
          <button
            class="erp-primary self-end"
            :disabled="busy || pendingInspection"
          >
            Record inspection outcome
          </button>
        </form>
        <form
          class="erp-form mt-4 sm:grid-cols-[1fr_auto]"
          @submit.prevent="
            command('inspection.cancel', { reason: info.reason }, booking.id)
          "
        >
          <label
            >Cancellation reason<input
              v-model="info.reason"
              required
              maxlength="4000"
          /></label>
          <button class="erp-button self-end" :disabled="busy">
            Cancel inspection
          </button>
        </form>
      </template>
    </UiCard>

    <UiCard v-if="eligible || offers.length">
      <h2 class="erp-heading">Offers and customer conversion</h2>
      <form
        v-if="writable && lead.stage === 'qualified' && units.length"
        class="erp-form mb-4 sm:grid-cols-2"
        @submit.prevent="
          command('lead.offer', {
            unitId: info.unitId,
            quotedPrice: info.quotedPrice,
            quotedTerms: info.quotedTerms,
          })
        "
      >
        <label
          >Offer property unit<select v-model="info.unitId" required>
            <option value="">Select unit</option>
            <option
              v-for="unit in units.filter((item) =>
                ['available', 'reserved'].includes(item.status),
              )"
              :key="unit.id"
              :value="unit.id"
            >
              {{ unit.reference }}
            </option>
          </select></label
        >
        <label
          >Quoted price (NGN)<input
            v-model="info.quotedPrice"
            required
            inputmode="decimal"
            maxlength="17"
        /></label>
        <label class="sm:col-span-2"
          >Quoted payment terms<textarea
            v-model="info.quotedTerms"
            required
            maxlength="2000"
            rows="2"
          />
        </label>
        <button class="erp-primary self-end" :disabled="busy">
          Request offer approval
        </button>
      </form>
      <ul v-if="offers.length" class="mb-4 divide-y divide-line">
        <li v-for="offer in offers" :key="offer.id" class="py-2">
          Offer approval ·
          {{ formatLabel(offer.workflow_instances?.status ?? 'submitted') }} ·
          {{
            units.find((unit) => unit.id === offer.unit_id)?.reference ??
            'Property unit'
          }}
        </li>
      </ul>
      <div class="flex flex-wrap items-center gap-3">
        <NuxtLink
          v-if="
            customer && offers.length && can('admin.documents', 'admin.issue')
          "
          :to="{
            path: '/workspace/administration',
            query: { customer: customer.id },
          }"
          class="erp-button"
          >Open Administration documents</NuxtLink
        >
        <button
          v-if="writable && eligible && !customer"
          class="erp-button"
          type="button"
          :disabled="busy"
          @click="command('lead.convert')"
        >
          Convert to customer
        </button>
        <p v-if="customer">
          Customer record created · {{ customer.full_name }}
        </p>
      </div>
    </UiCard>

    <UiCard>
      <h2 class="erp-heading">Activity timeline</h2>
      <form
        v-if="writable"
        class="erp-form mb-4 sm:grid-cols-2"
        @submit.prevent="log"
      >
        <label
          >Activity type<select v-model="info.kind">
            <option v-for="kind in activityKinds" :key="kind" :value="kind">
              {{ formatLabel(kind) }}
            </option>
          </select></label
        >
        <label
          >Activity note<textarea
            v-model="info.body"
            rows="2"
            required
            maxlength="4000"
          />
        </label>
        <button class="erp-primary" :disabled="busy">Record activity</button>
      </form>
      <p v-if="!timeline.length" class="text-sm text-muted">
        No activity recorded.
      </p>
      <ol v-else class="divide-y divide-line">
        <li v-for="item in timeline" :key="item.id" class="py-3">
          <p class="font-semibold">{{ formatLabel(item.kind) }}</p>
          <p class="whitespace-pre-wrap">{{ item.body }}</p>
          <p
            v-if="item.kind === 'assignment' && item.details"
            class="text-sm text-muted"
          >
            {{ memberName(members, item.details.previous_id ?? null) }} →
            {{ memberName(members, item.details.representative_id ?? null) }}
          </p>
          <p class="text-sm text-muted">
            {{ memberName(members, item.actor_id) }} ·
            {{ new Date(item.created_at).toLocaleString()
            }}<span v-if="item.original_lead_id !== lead.id">
              · Merged lead</span
            >
          </p>
        </li>
      </ol>
    </UiCard>
    <UiCard v-if="can('sales.manage') && leads.length > 1">
      <h2 class="erp-heading">Merge duplicate lead</h2>
      <form
        class="erp-form sm:grid-cols-2"
        @submit.prevent="
          command('lead.merge', {
            sourceId: info.sourceId,
            reason: info.reason,
          })
        "
      >
        <label
          >Lead to merge into this record<select
            v-model="info.sourceId"
            required
          >
            <option value="">Select duplicate</option>
            <option
              v-for="other in leads.filter((item) => item.id !== lead.id)"
              :key="other.id"
              :value="other.id"
            >
              {{ other.full_name }} · {{ other.email || other.phone }}
            </option>
          </select></label
        >
        <label
          >Merge reason<input v-model="info.reason" required maxlength="4000"
        /></label>
        <button class="erp-button" :disabled="busy">Merge leads</button>
      </form>
    </UiCard>
  </div>
</template>
