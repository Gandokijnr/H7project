<script setup lang="ts">
import type {
  Balance,
  FinanceResources,
  Installment,
  Invoice,
  Purchase,
} from '#shared/contracts/finance'
import type { FinanceAction } from '#shared/validation/finance'
import { useStaffSession } from '~/features/auth/session'
import { formatLabel, useOperation, usePermissions } from '~/features/core/data'
import { money } from '~/features/inventory/data'
import FinancePayments from './FinancePayments.vue'
import {
  financeCommand,
  financeDate,
  financeDocument,
  financeList,
} from './data'

const props = defineProps<{ purchase: Purchase }>()
const emit = defineEmits<{ changed: []; close: [] }>()
const { can } = usePermissions()
const actor = useStaffSession()
const { busy, feedback, run } = useOperation()
const balance = ref<Balance>()
const plan = ref<Installment[]>([])
const invoices = ref<Invoice[]>([])
const history = ref<FinanceResources['history'][]>([])
const selected = ref('')
const preview = computed(() =>
  invoices.value.find((invoice) => invoice.id === selected.value),
)
const invoiceForm = ref(false)
const cancelReason = ref('')
const voidReason = ref('')
const showCancel = ref(false)
const invoice = reactive({
  installmentId: '',
  issuedOn: financeDate(),
  dueOn: '',
  lines: [{ description: '', amount: '' }],
})
const metrics = {
  agreed_price: 'Agreed price',
  approved_discount: 'Approved discount',
  contracted: 'Contracted value',
  verified: 'Net verified payments',
  gross: 'Gross verified payments',
  refunded: 'Verified refunds',
  reversed: 'Verified reversals',
  outstanding: 'Outstanding',
  overdue: 'Overdue',
  credit: 'Credit',
} as const
const uninvoiced = computed(() =>
  plan.value.filter(
    (slot) =>
      !invoices.value.some(
        (row) => row.status === 'issued' && row.installment_id === slot.id,
      ),
  ),
)
const canCancel = computed(
  () =>
    props.purchase.status === 'draft' &&
    (!props.purchase.workflow_id ||
      ['rejected', 'returned'].includes(props.purchase.review_status ?? '')),
)

async function load() {
  const scope = { parent: props.purchase.id }
  const [balances, slots, progress, bills, events] = await Promise.all([
    financeList('balances', { id: props.purchase.id }),
    financeList('installments', scope),
    financeList('installment-balances', scope),
    financeList('invoices', scope),
    financeList('history', scope),
  ])
  balance.value = balances[0]
  plan.value = progress.length ? progress : slots
  invoices.value = bills
  history.value = events
}
onMounted(() => run(load))
function command(
  action: FinanceAction,
  body: object = {},
  id = props.purchase.id,
) {
  return run(async () => {
    await financeCommand(action, { ...body, id })
    showCancel.value = false
    voidReason.value = ''
    await load()
    emit('changed')
  }, 'Finance record updated.')
}
function selectSlot() {
  const slot = plan.value.find((item) => item.id === invoice.installmentId)
  if (slot) {
    invoice.dueOn =
      slot.due_on < invoice.issuedOn ? invoice.issuedOn : slot.due_on
    invoice.lines = [{ description: slot.label, amount: slot.expected }]
  }
}
function issue() {
  return run(async () => {
    const { id } = await financeCommand('invoice.create', {
      ...invoice,
      dueOn: invoice.dueOn || null,
      purchaseId: props.purchase.id,
    })
    selected.value = id ?? ''
    invoiceForm.value = false
    Object.assign(invoice, {
      installmentId: '',
      issuedOn: financeDate(),
      dueOn: '',
      lines: [{ description: '', amount: '' }],
    })
    await load()
  }, 'Invoice issued.')
}
function refresh() {
  return run(load)
}
function downloadInvoice(id: string) {
  return run(() => financeDocument('invoice', id))
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard>
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 class="text-2xl font-semibold">
            {{ purchase.snapshot.customer }}
          </h2>
          <p class="text-muted">
            {{ purchase.snapshot.project }} · {{ purchase.snapshot.unit }}
          </p>
        </div>
        <div class="flex flex-wrap gap-2">
          <UiBadge
            :tone="purchase.status === 'active' ? 'success' : 'neutral'"
            >{{ formatLabel(purchase.status) }}</UiBadge
          >
          <button type="button" class="erp-button" @click="emit('close')">
            Back to purchases
          </button>
        </div>
      </div>
      <p class="mt-4 text-sm text-muted">
        Purchase date · {{ purchase.purchased_on
        }}<template v-if="purchase.review_status">
          · Approval {{ formatLabel(purchase.review_status) }}</template
        >
      </p>
      <p class="mt-2 whitespace-pre-wrap">{{ purchase.payment_terms }}</p>
      <div v-if="purchase.status === 'draft'" class="mt-4">
        <p>
          Agreed price {{ money(purchase.agreed_price) }} · Proposed discount
          {{ money(purchase.discount) }}
        </p>
        <div v-if="can('finance.manage')" class="mt-3 flex flex-wrap gap-2">
          <button
            v-if="
              !purchase.workflow_id &&
              purchase.created_by === actor.context?.profile.id
            "
            type="button"
            class="erp-primary"
            :disabled="busy"
            @click="command('purchase.submit')"
          >
            Submit purchase approval
          </button>
          <button
            v-if="purchase.review_status === 'approved'"
            type="button"
            class="erp-primary"
            :disabled="busy"
            @click="command('purchase.activate')"
          >
            Activate approved purchase
          </button>
          <button
            v-if="canCancel"
            type="button"
            class="erp-button"
            @click="showCancel = !showCancel"
          >
            Cancel draft
          </button>
        </div>
        <form
          v-if="showCancel"
          class="erp-form mt-3 sm:grid-cols-[1fr_auto]"
          @submit.prevent="command('purchase.cancel', { reason: cancelReason })"
        >
          <label
            >Cancellation reason<input
              v-model="cancelReason"
              required
              maxlength="1000"
          /></label>
          <button class="erp-button self-end" :disabled="busy">
            Confirm cancellation
          </button>
        </form>
      </div>
    </UiCard>
    <dl v-if="balance" class="grid grid-cols-2 gap-3 lg:grid-cols-4">
      <div
        v-for="(label, key) in metrics"
        :key="key"
        class="rounded-xl border border-line bg-surface p-4"
      >
        <dt class="text-sm text-muted">{{ label }}</dt>
        <dd class="break-all text-xl font-semibold">
          {{ money(balance[key]) }}
        </dd>
      </div>
      <div class="rounded-xl border border-line bg-surface p-4">
        <dt class="text-sm text-muted">Payment completion</dt>
        <dd class="text-xl font-semibold">{{ balance.completion }}%</dd>
      </div>
    </dl>

    <UiCard>
      <h2 class="erp-heading">Payment schedule</h2>
      <p v-if="!plan.length" class="text-sm text-muted">
        No scheduled obligations.
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="slot in plan"
          :key="slot.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <p class="font-medium">{{ slot.label }}</p>
            <p class="text-sm text-muted">
              {{ formatLabel(slot.kind) }} · Due {{ slot.due_on }}
            </p>
          </div>
          <div class="text-right">
            <p>{{ money(slot.expected) }}</p>
            <p
              v-if="slot.outstanding !== undefined"
              class="text-sm"
              :class="slot.overdue ? 'text-red-700' : 'text-muted'"
            >
              {{ slot.overdue ? 'Overdue' : 'Outstanding' }} ·
              {{ money(slot.outstanding) }}
            </p>
          </div>
        </li>
      </ul>
    </UiCard>

    <UiCard v-if="purchase.status === 'active'">
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="text-lg font-semibold">Invoice history</h2>
        <button
          v-if="can('finance.manage') && !invoiceForm && uninvoiced.length"
          type="button"
          class="erp-primary"
          @click="invoiceForm = true"
        >
          Create invoice
        </button>
      </div>
      <form
        v-if="invoiceForm"
        class="erp-form mb-5 sm:grid-cols-3"
        @submit.prevent="issue"
      >
        <label
          >Scheduled obligation<select
            v-model="invoice.installmentId"
            required
            @change="selectSlot"
          >
            <option value="">Select obligation</option>
            <option v-for="slot in uninvoiced" :key="slot.id" :value="slot.id">
              {{ slot.label }} · {{ money(slot.expected) }}
            </option>
          </select></label
        >
        <label
          >Issue date<input v-model="invoice.issuedOn" type="date" required
        /></label>
        <label
          >Due date<input
            v-model="invoice.dueOn"
            type="date"
            :min="invoice.issuedOn"
        /></label>
        <fieldset
          v-for="(line, index) in invoice.lines"
          :key="index"
          class="grid gap-3 rounded-lg border border-line p-3 sm:col-span-3 sm:grid-cols-[1fr_10rem_auto]"
        >
          <legend class="px-1 text-sm">Line {{ index + 1 }}</legend>
          <label
            >Description<input
              v-model="line.description"
              required
              maxlength="180"
          /></label>
          <label
            >Line amount (NGN)<input
              v-model="line.amount"
              required
              inputmode="decimal"
              maxlength="17"
          /></label>
          <button
            v-if="invoice.lines.length > 1"
            type="button"
            class="erp-button self-end"
            @click="invoice.lines.splice(index, 1)"
          >
            Remove line
          </button>
        </fieldset>
        <div class="flex flex-wrap gap-2 sm:col-span-3">
          <button
            type="button"
            class="erp-button"
            :disabled="invoice.lines.length >= 30"
            @click="invoice.lines.push({ description: '', amount: '' })"
          >
            Add line
          </button>
          <button class="erp-primary" :disabled="busy">Issue invoice</button>
          <button type="button" class="erp-button" @click="invoiceForm = false">
            Cancel
          </button>
        </div>
      </form>
      <p v-if="!invoices.length" class="text-sm text-muted">
        No invoices issued.
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="row in invoices"
          :key="row.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <p class="font-medium">
              {{ row.number }} · {{ money(row.amount) }}
            </p>
            <p class="text-sm text-muted">
              {{ formatLabel(row.collection_status) }} · Due {{ row.due_on }}
            </p>
          </div>
          <button type="button" class="erp-button" @click="selected = row.id">
            Preview invoice
          </button>
        </li>
      </ul>
    </UiCard>

    <UiCard v-if="preview">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <h2 class="text-lg font-semibold">Invoice {{ preview.number }}</h2>
        <div class="flex gap-2">
          <button
            type="button"
            class="erp-primary"
            :disabled="busy"
            @click="downloadInvoice(preview.id)"
          >
            Download invoice PDF</button
          ><button type="button" class="erp-button" @click="selected = ''">
            Close preview
          </button>
        </div>
      </div>
      <p class="mt-3">
        {{ preview.snapshot.customer }} · {{ preview.snapshot.project }} ·
        {{ preview.snapshot.unit }}
      </p>
      <p class="text-sm text-muted">
        Issued {{ preview.issued_on }} · Due {{ preview.due_on }} ·
        {{ formatLabel(preview.collection_status) }}
      </p>
      <ul class="my-4 divide-y divide-line">
        <li
          v-for="(line, index) in preview.lines"
          :key="index"
          class="flex justify-between gap-3 py-2"
        >
          <span>{{ line.description }}</span><span>{{
            money(line.amount)
          }}</span>
        </li>
      </ul>
      <p class="font-semibold">Total {{ money(preview.amount) }}</p>
      <form
        v-if="
          preview.status === 'issued' &&
          can('finance.manage') &&
          Number(balance?.verified ?? 0) === 0
        "
        class="erp-form mt-5 sm:grid-cols-[1fr_auto]"
        @submit.prevent="
          command('invoice.void', { reason: voidReason }, preview.id)
        "
      >
        <label
          >Void reason<input v-model="voidReason" required maxlength="1000"
        /></label>
        <button class="erp-button self-end" :disabled="busy">
          Void invoice
        </button>
      </form>
    </UiCard>

    <FinancePayments
      v-if="purchase.status === 'active'"
      :purchase="purchase"
      @changed="refresh"
    />

    <UiCard>
      <h2 class="erp-heading">Finance history</h2>
      <p v-if="!history.length" class="text-sm text-muted">
        No finance events.
      </p>
      <ol v-else class="divide-y divide-line">
        <li
          v-for="event in history"
          :key="event.id"
          class="flex flex-wrap justify-between gap-2 py-2"
        >
          <span>{{
            formatLabel(event.action.replace('finance.', ''))
          }}</span><time
            class="text-sm text-muted"
            :datetime="event.created_at"
            >{{ new Date(event.created_at).toLocaleString() }}</time
          >
        </li>
      </ol>
    </UiCard>
  </div>
</template>
