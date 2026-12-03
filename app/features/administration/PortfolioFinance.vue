<script setup lang="ts">
import type {
  Balance,
  FinanceResources,
  Invoice,
  Payment,
  Purchase,
  Receipt,
} from '#shared/contracts/finance'
import { staffAuth } from '~/features/auth/session'
import { formatLabel, useOperation } from '~/features/core/data'
import {
  downloadBlob,
  financeDocument,
  financeList,
} from '~/features/finance/data'
import { money } from '~/features/inventory/data'

defineProps<{ purchases: Purchase[]; balances: Balance[] }>()
const { busy, feedback, run } = useOperation()
const selectedPurchase = ref('')
const selectedPayment = ref('')
const invoices = ref<Invoice[]>([])
const payments = ref<Payment[]>([])
const receipts = ref<Receipt[]>([])
const files = ref<FinanceResources['evidence'][]>([])
function inspectPurchase(id: string) {
  return run(async () => {
    ;[invoices.value, payments.value] = await Promise.all([
      financeList('invoices', { parent: id }),
      financeList('payments', { parent: id }),
    ])
    selectedPurchase.value = id
    selectedPayment.value = ''
    receipts.value = []
    files.value = []
  })
}
function inspectPayment(id: string) {
  return run(async () => {
    ;[receipts.value, files.value] = await Promise.all([
      financeList('receipts', { parent: id }),
      financeList('evidence', { parent: id }),
    ])
    selectedPayment.value = id
  })
}
function download(file: FinanceResources['evidence']) {
  return run(async () => {
    const { data, error } = await (
      await staffAuth()
    ).storage
      .from('erp-private')
      .download(`finance/${file.payment_id}/${file.id}`)
    if (error || !data) throw new Error('The file is unavailable.')
    downloadBlob(file.name, data)
  })
}
</script>

<template>
  <UiCard>
    <h2 class="erp-heading">Purchases and payments</h2>
    <p v-if="feedback" class="mb-3" role="status">{{ feedback }}</p>
    <p v-if="!purchases.length" class="text-sm text-muted">
      No visible purchases.
    </p>
    <ul v-else class="divide-y divide-line">
      <li v-for="purchase in purchases" :key="purchase.id" class="py-3">
        <div class="flex flex-wrap justify-between gap-2">
          <button
            type="button"
            class="text-left font-medium underline"
            :disabled="busy"
            @click="inspectPurchase(purchase.id)"
          >
            {{ purchase.snapshot.project }} · {{ purchase.snapshot.unit }}
          </button>
          <NuxtLink
            :to="{
              path: '/workspace/finance',
              query: { purchase: purchase.id },
            }"
            class="text-sm underline"
            >Open Finance record</NuxtLink
          >
        </div>
        <p class="text-sm text-muted">
          {{ formatLabel(purchase.status) }} · {{ purchase.purchased_on }} ·
          {{ money(purchase.agreed_price) }}
        </p>
        <p
          v-for="balance in balances.filter((row) => row.id === purchase.id)"
          :key="balance.id"
          class="text-sm text-muted"
        >
          Verified {{ money(balance.verified) }} · Outstanding
          {{ money(balance.outstanding) }} · Overdue
          {{ money(balance.overdue) }}
        </p>
      </li>
    </ul>
    <div
      v-if="selectedPurchase"
      class="mt-4 space-y-4 rounded-lg border border-line p-4"
    >
      <div>
        <h3 class="font-semibold">Invoices</h3>
        <p v-if="!invoices.length" class="text-sm text-muted">
          No invoices for this purchase.
        </p>
        <ul v-else class="divide-y divide-line">
          <li
            v-for="invoice in invoices"
            :key="invoice.id"
            class="flex flex-wrap justify-between gap-2 py-2"
          >
            <span
              >{{ invoice.number }} ·
              {{ formatLabel(invoice.collection_status) }} ·
              {{ money(invoice.amount) }}</span
            ><button
              type="button"
              class="erp-button"
              @click="run(() => financeDocument('invoice', invoice.id))"
            >
              Invoice PDF
            </button>
          </li>
        </ul>
      </div>
      <div>
        <h3 class="font-semibold">Payment history</h3>
        <p v-if="!payments.length" class="text-sm text-muted">
          No recorded payments.
        </p>
        <ul v-else class="divide-y divide-line">
          <li
            v-for="payment in payments"
            :key="payment.id"
            class="flex flex-wrap justify-between gap-2 py-2"
          >
            <button
              type="button"
              class="font-medium underline"
              @click="inspectPayment(payment.id)"
            >
              {{ payment.reference }}</button><span
              >{{ money(payment.amount) }} · {{ formatLabel(payment.kind) }} ·
              {{ formatLabel(payment.status) }}</span
            >
          </li>
        </ul>
      </div>
      <div v-if="selectedPayment" class="space-y-3">
        <h3 class="font-semibold">Receipts and payment evidence</h3>
        <p v-if="!receipts.length && !files.length" class="text-sm text-muted">
          No receipts or supporting evidence for this payment.
        </p>
        <div class="flex flex-wrap gap-2">
          <button
            v-for="receipt in receipts"
            :key="receipt.id"
            type="button"
            class="erp-button"
            @click="run(() => financeDocument('receipt', receipt.id))"
          >
            {{ receipt.number }} PDF
          </button>
          <button
            v-for="file in files"
            :key="file.id"
            type="button"
            class="erp-button"
            @click="download(file)"
          >
            {{ file.name }}
          </button>
        </div>
      </div>
    </div>
  </UiCard>
</template>
