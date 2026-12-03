<script setup lang="ts">
import type { Allocation, Handover } from '#shared/contracts/administration'
import type { Balance, Purchase } from '#shared/contracts/finance'
import { formatLabel, useOperation, usePermissions } from '~/features/core/data'
import { money } from '~/features/inventory/data'
import { adminCommand, adminList } from './data'

const props = defineProps<{
  customerId: string
  purchases: Purchase[]
  balances: Balance[]
}>()
const emit = defineEmits<{ changed: [] }>()
const { can } = usePermissions()
const { run, busy, feedback } = useOperation()
const allocations = ref<Allocation[]>([])
const purchaseId = ref('')
const selected = ref('')
const reason = ref('')
const handover = ref<Handover>()
const status = ref<Handover['status']>('planned')
const scheduledOn = ref('')
const notes = ref('')
const item = computed(() =>
  allocations.value.find((row) => row.id === selected.value),
)
const currentBalance = computed(() =>
  props.balances.find((row) => row.id === purchaseId.value),
)
const statusOptions = computed<Handover['status'][]>(() =>
  !handover.value
    ? ['planned']
    : handover.value.status === 'planned'
      ? ['planned', 'ready', 'cancelled']
      : handover.value.status === 'ready'
        ? ['ready', 'recorded', 'cancelled']
        : [],
)
async function load() {
  allocations.value = await adminList('allocations', {
    parent: props.customerId,
  })
}
onMounted(() => run(load))
async function inspectRow(id: string) {
  selected.value = id
  const current = (await adminList('handovers', { parent: id }))[0]
  handover.value = current
  status.value = current?.status ?? 'planned'
  scheduledOn.value = current?.scheduled_on ?? ''
  notes.value = current?.notes ?? ''
}
function inspect(id: string) {
  return run(() => inspectRow(id))
}
function request() {
  return run(async () => {
    const { id } = await adminCommand('allocation.request', {
      id: purchaseId.value,
    })
    await load()
    if (id) await inspectRow(id)
    emit('changed')
  }, 'Allocation requested.')
}
function resolve(next: 'allocated' | 'rejected') {
  const id = selected.value
  return run(async () => {
    await adminCommand('allocation.resolve', {
      id,
      status: next,
      reason: reason.value || null,
    })
    reason.value = ''
    await load()
    emit('changed')
  }, 'Allocation updated.')
}
function saveHandover() {
  return run(async () => {
    await adminCommand('handover.save', {
      id: selected.value,
      status: status.value,
      scheduledOn: scheduledOn.value || null,
      notes: notes.value || null,
    })
    await inspectRow(selected.value)
    emit('changed')
  }, 'Handover record saved.')
}
</script>

<template>
  <UiCard>
    <h2 class="erp-heading">Property allocations and handover</h2>
    <p v-if="feedback" class="mb-3" role="status">{{ feedback }}</p>
    <form
      v-if="
        can('admin.allocate') &&
        purchases.some((row) => row.status === 'active')
      "
      class="erp-form mb-5 sm:grid-cols-[1fr_auto]"
      @submit.prevent="request"
    >
      <label
        >Active purchase<select v-model="purchaseId" required>
          <option value="">Select purchase</option>
          <option
            v-for="purchase in purchases.filter(
              (row) => row.status === 'active',
            )"
            :key="purchase.id"
            :value="purchase.id"
          >
            {{ purchase.snapshot.project }} · {{ purchase.snapshot.unit }}
          </option>
        </select></label
      >
      <button class="erp-primary self-end" :disabled="busy">
        Request allocation
      </button>
      <p v-if="currentBalance" class="text-sm text-muted sm:col-span-2">
        Verified {{ money(currentBalance.verified) }} · Outstanding
        {{ money(currentBalance.outstanding) }} ·
        {{ currentBalance.completion }}% paid
      </p>
    </form>
    <p v-if="!allocations.length" class="text-sm text-muted">
      No visible allocation records.
    </p>
    <ul v-else class="divide-y divide-line">
      <li
        v-for="allocation in allocations"
        :key="allocation.id"
        class="flex flex-wrap items-center justify-between gap-2 py-3"
      >
        <button
          type="button"
          class="text-left font-medium underline"
          @click="inspect(allocation.id)"
        >
          {{
            purchases.find((row) => row.id === allocation.purchase_id)?.snapshot
              .unit ?? 'Property allocation'
          }}
        </button>
        <UiBadge
          :tone="allocation.status === 'allocated' ? 'success' : 'neutral'"
          >{{ formatLabel(allocation.status) }}</UiBadge
        >
      </li>
    </ul>
    <div v-if="item" class="mt-4 space-y-4 rounded-lg border border-line p-4">
      <h3 class="font-semibold">Allocation details</h3>
      <p class="text-sm text-muted">
        Rule · {{ item.rule_snapshot.minimum_paid_percent }}% verified payment{{
          item.rule_snapshot.require_kyc ? ' · Verified KYC required' : ''
        }}<template v-if="item.workflow_id">
          · Review {{ formatLabel(item.review_status ?? 'pending') }}</template
        >
      </p>
      <div
        v-if="item.status === 'pending' && can('admin.allocate')"
        class="space-y-4"
      >
        <button
          v-if="
            item.can_post &&
            (!item.workflow_id || item.review_status === 'approved')
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="resolve('allocated')"
        >
          Allocate property
        </button>
        <form
          v-if="
            !item.workflow_id ||
            ['rejected', 'returned'].includes(item.review_status ?? '') ||
            (item.review_status === 'approved' && !item.can_post)
          "
          class="erp-form sm:grid-cols-[1fr_auto]"
          @submit.prevent="resolve('rejected')"
        >
          <label
            >Rejection reason<input v-model="reason" required maxlength="1000"
          /></label>
          <button class="erp-button self-end" :disabled="busy">
            Reject allocation
          </button>
        </form>
      </div>
      <template v-if="item.status === 'allocated'">
        <p v-if="handover">
          Administrative handover · {{ formatLabel(handover.status)
          }}<template v-if="handover.scheduled_on">
            · {{ handover.scheduled_on }}</template
          >
        </p>
        <p v-if="handover?.notes" class="text-sm text-muted">
          {{ handover.notes }}
        </p>
        <form
          v-if="can('admin.handover') && statusOptions.length"
          class="erp-form sm:grid-cols-2"
          @submit.prevent="saveHandover"
        >
          <label
            >Handover status<select v-model="status">
              <option
                v-for="entry in statusOptions"
                :key="entry"
                :value="entry"
              >
                {{ formatLabel(entry) }}
              </option>
            </select></label
          >
          <label
            >Scheduled date<input v-model="scheduledOn" type="date"
          /></label>
          <label class="sm:col-span-2"
            >Administrative notes<textarea
              v-model="notes"
              maxlength="2000"
              rows="2"
            />
          </label>
          <button class="erp-button" :disabled="busy">
            Save handover record
          </button>
        </form>
      </template>
    </div>
  </UiCard>
</template>
