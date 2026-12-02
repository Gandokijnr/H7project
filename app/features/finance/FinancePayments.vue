<script setup lang="ts">
import type {
  FinanceResources,
  Payment,
  Purchase,
  Receipt,
} from '#shared/contracts/finance'
import type { FileMime } from '#shared/contracts/inventory'
import { paymentKinds } from '#shared/validation/finance'
import { fileMimeTypes, inventoryFileLimit } from '#shared/validation/inventory'
import { staffAuth, useStaffSession } from '~/features/auth/session'
import {
  formatLabel,
  memberName,
  list,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import type { Member } from '#shared/contracts/core'
import { money } from '~/features/inventory/data'
import {
  downloadBlob,
  financeCommand,
  financeDate,
  financeDocument,
  financeList,
} from './data'

const props = defineProps<{ purchase: Purchase }>()
const emit = defineEmits<{ changed: [] }>()
const { run, busy, feedback } = useOperation()
const { can } = usePermissions()
const actor = useStaffSession()
const members = ref<Member[]>([])
const methods = ref<FinanceResources['methods'][]>([])
const payments = ref<Payment[]>([])
const receipts = ref<Receipt[]>([])
const evidence = ref<FinanceResources['evidence'][]>([])
const selected = ref('')
const evidenceInput = ref<HTMLInputElement>()
const pendingUpload = ref<{
  id: string
  path: string
  file: File
  uploaded: boolean
}>()
const reissueReason = ref('')
const editor = ref(false)
const entry = reactive({
  kind: 'payment' as Payment['kind'],
  amount: '',
  paidOn: financeDate(),
  methodId: '',
  reference: '',
  originalId: '',
  reason: '',
})
const payment = computed(() =>
  payments.value.find((row) => row.id === selected.value),
)
const recording = computed(
  () =>
    !!payment.value &&
    payment.value.recorded_by === actor.context?.profile.id &&
    can('finance.record'),
)
const canSettle = computed(
  () =>
    !!payment.value &&
    payment.value.status === 'pending' &&
    payment.value.recorded_by !== actor.context?.profile.id &&
    can('finance.verify') &&
    ['approved', 'rejected'].includes(payment.value.review_status ?? ''),
)
const originals = computed(() =>
  payments.value.filter(
    (row) => row.kind === 'payment' && row.status === 'verified',
  ),
)
const canReissue = computed(
  () =>
    !!payment.value &&
    payment.value.kind === 'payment' &&
    payment.value.status === 'verified' &&
    can('finance.manage') &&
    !payments.value.some(
      (row) =>
        row.original_id === payment.value?.id && row.status === 'verified',
    ),
)

async function load() {
  payments.value = await financeList('payments', { parent: props.purchase.id })
  if (selected.value) await loadDocuments(selected.value)
}
async function loadDocuments(id: string) {
  ;[receipts.value, evidence.value] = await Promise.all([
    financeList('receipts', { parent: id }),
    financeList('evidence', { parent: id }),
  ])
}
onMounted(() =>
  run(async () => {
    ;[methods.value, members.value] = await Promise.all([
      financeList('methods'),
      list('directory'),
    ])
    await load()
  }),
)
function inspect(id: string) {
  return run(async () => {
    pendingUpload.value = undefined
    if (evidenceInput.value) evidenceInput.value.value = ''
    selected.value = id
    reissueReason.value = ''
    await loadDocuments(id)
  })
}
function save() {
  return run(async () => {
    const { id } = await financeCommand('payment.record', {
      ...entry,
      purchaseId: props.purchase.id,
      originalId: entry.kind === 'payment' ? null : entry.originalId,
      reason: entry.reason || null,
    })
    selected.value = id ?? ''
    pendingUpload.value = undefined
    editor.value = false
    Object.assign(entry, {
      kind: 'payment',
      amount: '',
      paidOn: financeDate(),
      methodId: '',
      reference: '',
      originalId: '',
      reason: '',
    })
    await load()
    emit('changed')
  }, 'Payment record saved.')
}
function upload() {
  const row = payment.value
  if (!row) return
  return run(async () => {
    const file = evidenceInput.value?.files?.[0]
    if (
      !file ||
      !file.size ||
      file.size > inventoryFileLimit ||
      !fileMimeTypes.includes(file.type as FileMime)
    )
      throw new Error('Choose a PDF, JPEG, PNG, or WebP file up to 10 MiB.')
    if (!pendingUpload.value || pendingUpload.value.file !== file) {
      const prepared = await financeCommand<{ id: string; path: string }>(
        'evidence.prepare',
        { id: row.id, name: file.name.slice(0, 180), mimeType: file.type },
      )
      pendingUpload.value = { ...prepared, file, uploaded: false }
    }
    const transfer = pendingUpload.value
    if (!transfer.uploaded) {
      const { error } = await (
        await staffAuth()
      ).storage
        .from('erp-private')
        .upload(transfer.path, file, { contentType: file.type, upsert: false })
      if (error && String(error.statusCode) !== '409')
        throw new Error('Evidence could not be uploaded. Try again.')
      transfer.uploaded = true
    }
    await financeCommand('evidence.finalize', { id: transfer.id })
    pendingUpload.value = undefined
    if (evidenceInput.value) evidenceInput.value.value = ''
    await loadDocuments(row.id)
    emit('changed')
  }, 'Evidence uploaded.')
}
function downloadEvidence(file: FinanceResources['evidence']) {
  return run(async () => {
    const { data, error } = await (
      await staffAuth()
    ).storage
      .from('erp-private')
      .download(`finance/${file.payment_id}/${file.id}`)
    if (error || !data) throw new Error('Evidence is unavailable.')
    downloadBlob(file.name, data)
  })
}
function submit() {
  if (!payment.value) return
  const id = payment.value.id
  return run(async () => {
    await financeCommand('payment.submit', { id })
    await load()
    emit('changed')
  }, 'Submitted for verification.')
}
function settle() {
  const row = payment.value
  if (!row || !canSettle.value) return
  return run(async () => {
    await financeCommand('payment.settle', {
      id: row.id,
      status:
        row.review_status === 'approved' && row.can_post
          ? 'verified'
          : 'rejected',
    })
    await load()
    emit('changed')
  }, 'Verification decision recorded.')
}
function reissue() {
  if (!payment.value) return
  const id = payment.value.id
  return run(async () => {
    await financeCommand('receipt.reissue', { id, reason: reissueReason.value })
    reissueReason.value = ''
    await loadDocuments(id)
    emit('changed')
  }, 'Receipt reissued.')
}
</script>

<template>
  <section class="space-y-5" aria-label="Payments">
    <UiCard>
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="text-lg font-semibold">Payments and adjustments</h2>
        <button
          v-if="can('finance.record') && !editor"
          type="button"
          class="erp-primary"
          @click="editor = true"
        >
          Record payment
        </button>
      </div>
      <p v-if="feedback" class="mb-4" role="status">{{ feedback }}</p>
      <form
        v-if="editor"
        class="erp-form mb-5 sm:grid-cols-2 lg:grid-cols-3"
        @submit.prevent="save"
      >
        <label
          >Transaction type<select v-model="entry.kind">
            <option v-for="kind in paymentKinds" :key="kind" :value="kind">
              {{ formatLabel(kind) }}
            </option>
          </select></label
        >
        <label
          >Amount (NGN)<input
            v-model="entry.amount"
            required
            inputmode="decimal"
            maxlength="17"
        /></label>
        <label
          >Payment date<input v-model="entry.paidOn" required type="date"
        /></label>
        <label
          >Payment method<select v-model="entry.methodId" required>
            <option value="">Select method</option>
            <option
              v-for="method in methods.filter((row) => row.active)"
              :key="method.id"
              :value="method.id"
            >
              {{ method.name }}
            </option>
          </select></label
        >
        <label
          >Transaction reference<input
            v-model="entry.reference"
            required
            maxlength="120"
        /></label>
        <label v-if="entry.kind !== 'payment'"
          >Original verified payment<select v-model="entry.originalId" required>
            <option value="">Select original payment</option>
            <option v-for="row in originals" :key="row.id" :value="row.id">
              {{ row.reference }} · {{ money(row.amount) }}
            </option>
          </select></label
        >
        <label v-if="entry.kind !== 'payment'" class="sm:col-span-2"
          >Adjustment reason<textarea
            v-model="entry.reason"
            rows="2"
            required
            maxlength="1000"
          />
        </label>
        <div class="flex gap-2 sm:col-span-2">
          <button class="erp-primary" :disabled="busy">
            Save payment record</button
          ><button type="button" class="erp-button" @click="editor = false">
            Cancel
          </button>
        </div>
      </form>
      <p v-if="!payments.length" class="text-sm text-muted">
        {{
          busy ? 'Loading payments…' : 'No payments or adjustments recorded.'
        }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="row in payments"
          :key="row.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <button
              type="button"
              class="font-medium underline underline-offset-4"
              @click="inspect(row.id)"
            >
              {{ row.reference }}
            </button>
            <p class="text-sm text-muted">
              {{ formatLabel(row.kind) }} · {{ money(row.amount) }} ·
              {{ row.paid_on }}
            </p>
          </div>
          <UiBadge
            :tone="
              row.status === 'verified'
                ? 'success'
                : row.status === 'pending'
                  ? 'warning'
                  : 'neutral'
            "
            >{{
              row.status === 'pending'
                ? 'Pending verification'
                : formatLabel(row.status)
            }}</UiBadge
          >
        </li>
      </ul>
    </UiCard>
    <UiCard v-if="payment">
      <h2 class="erp-heading">{{ payment.reference }}</h2>
      <dl class="grid gap-3 sm:grid-cols-3">
        <div>
          <dt class="text-sm text-muted">Recorded by</dt>
          <dd>{{ memberName(members, payment.recorded_by) }}</dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Method</dt>
          <dd>
            {{ methods.find((row) => row.id === payment?.method_id)?.name }}
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Approval outcome</dt>
          <dd>
            {{
              payment.review_status
                ? formatLabel(payment.review_status)
                : 'Unsubmitted'
            }}
          </dd>
        </div>
        <div v-if="payment.verified_by">
          <dt class="text-sm text-muted">Decision recorded by</dt>
          <dd>{{ memberName(members, payment.verified_by) }}</dd>
        </div>
        <div v-if="payment.reason">
          <dt class="text-sm text-muted">Reason</dt>
          <dd>{{ payment.reason }}</dd>
        </div>
      </dl>
      <h3 class="mt-5 font-semibold">Payment evidence</h3>
      <ul v-if="evidence.length" class="mb-3 divide-y divide-line">
        <li v-for="file in evidence" :key="file.id" class="py-2">
          <button
            type="button"
            class="text-left underline underline-offset-4"
            @click="downloadEvidence(file)"
          >
            {{ file.name }}
          </button>
        </li>
      </ul>
      <p v-else class="text-sm text-muted">No evidence uploaded.</p>
      <form
        v-if="recording && payment.status === 'pending' && !payment.workflow_id"
        class="erp-form mt-4 sm:grid-cols-[1fr_auto]"
        @submit.prevent="upload"
      >
        <label
          >Supporting evidence<input
            ref="evidenceInput"
            type="file"
            :accept="fileMimeTypes.join(',')"
            required
            :disabled="busy"
        /></label>
        <button class="erp-button self-end" :disabled="busy">
          Upload evidence
        </button>
      </form>
      <div class="mt-4 flex flex-wrap gap-2">
        <button
          v-if="
            recording && payment.status === 'pending' && !payment.workflow_id
          "
          type="button"
          class="erp-primary"
          :disabled="busy || !evidence.length"
          @click="submit"
        >
          Submit verification
        </button>
        <button
          v-if="canSettle"
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="settle"
        >
          {{
            payment.review_status === 'approved'
              ? payment.can_post
                ? 'Finalize verified payment'
                : 'Reject stale adjustment'
              : 'Finalize rejection'
          }}
        </button>
        <NuxtLink
          v-if="
            payment.workflow_id && can('workflows.approve', 'workflows.reject')
          "
          to="/workspace/approvals"
          class="erp-button"
          >Approval inbox</NuxtLink
        >
      </div>
      <template v-if="receipts.length">
        <h3 class="mt-6 font-semibold">Receipts</h3>
        <ul class="divide-y divide-line">
          <li
            v-for="receipt in receipts"
            :key="receipt.id"
            class="flex flex-wrap items-center justify-between gap-3 py-2"
          >
            <div>
              <p>{{ receipt.number }} · Version {{ receipt.version }}</p>
              <p class="text-sm text-muted">
                Issuer · {{ receipt.issuer_name }}
              </p>
            </div>
            <button
              type="button"
              class="erp-button"
              :disabled="busy"
              @click="run(() => financeDocument('receipt', receipt.id))"
            >
              Download receipt PDF
            </button>
          </li>
        </ul>
      </template>
      <form
        v-if="canReissue"
        class="erp-form mt-4 sm:grid-cols-[1fr_auto]"
        @submit.prevent="reissue"
      >
        <label
          >Receipt reissue reason<input
            v-model="reissueReason"
            required
            maxlength="1000"
        /></label>
        <button class="erp-button self-end" :disabled="busy">
          Reissue receipt
        </button>
      </form>
    </UiCard>
  </section>
</template>
