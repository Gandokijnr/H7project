<script setup lang="ts">
import type { FinanceDashboard, Purchase } from '#shared/contracts/finance'
import { staffRequest } from '~/features/auth/session'
import { useOperation } from '~/features/core/data'
import { money } from '~/features/inventory/data'

const props = defineProps<{ purchases: Purchase[] }>()
const { busy, feedback, run } = useOperation()
const filters = reactive({ project: '', from: '', to: '' })
const projects = computed(() =>
  Object.fromEntries(
    props.purchases.map((purchase) => [
      purchase.project_id,
      purchase.snapshot.project,
    ]),
  ),
)
const report = ref<FinanceDashboard>()
const totals = {
  contracted: 'Contracted property value',
  collected: 'Net verified collections',
  outstanding: 'Outstanding balances',
  overdue: 'Overdue payments',
} as const
function load() {
  return run(async () => {
    const query = new URLSearchParams(
      Object.fromEntries(Object.entries(filters).filter(([, value]) => value)),
    )
    report.value = await staffRequest<FinanceDashboard>(
      '/api/v1/finance/dashboard?' + query,
    )
  })
}
onMounted(load)
</script>

<template>
  <div class="space-y-5">
    <UiCard>
      <h2 class="erp-heading">Finance dashboard</h2>
      <form class="erp-form sm:grid-cols-4" @submit.prevent="load">
        <label
          >Project<select v-model="filters.project">
            <option value="">All projects</option>
            <option v-for="(label, id) in projects" :key="id" :value="id">
              {{ label }}
            </option>
          </select></label
        >
        <label>From<input v-model="filters.from" type="date" /></label
        ><label>Through<input v-model="filters.to" type="date" /></label>
        <button class="erp-primary self-end" :disabled="busy">
          Apply filters
        </button>
      </form>
      <p class="mt-3 text-sm text-muted">
        Contract totals use the purchase date. Collections use the payment date.
        Balances reflect the current verified position.
      </p>
      <p v-if="feedback" class="mt-3" role="status">{{ feedback }}</p>
    </UiCard>
    <template v-if="report">
      <dl class="grid grid-cols-2 gap-3 lg:grid-cols-5">
        <div
          v-for="(label, key) in totals"
          :key="key"
          class="rounded-xl border border-line bg-surface p-4"
        >
          <dt class="text-sm text-muted">{{ label }}</dt>
          <dd class="break-all text-xl font-semibold">
            {{ money(report[key]) }}
          </dd>
        </div>
        <div class="rounded-xl border border-line bg-surface p-4">
          <dt class="text-sm text-muted">Pending verifications</dt>
          <dd class="text-xl font-semibold">{{ report.pending }}</dd>
        </div>
      </dl>
      <div class="grid gap-5 lg:grid-cols-2">
        <UiCard
          ><h2 class="erp-heading">Collections by project</h2>
          <p v-if="!report.projects.length">No verified collections.</p>
          <dl v-else class="divide-y divide-line">
            <div
              v-for="row in report.projects"
              :key="row.project_id"
              class="flex justify-between gap-3 py-2"
            >
              <dt>{{ row.label }}</dt>
              <dd>{{ money(row.amount) }}</dd>
            </div>
          </dl></UiCard
        >
        <UiCard
          ><h2 class="erp-heading">Collections by customer</h2>
          <p v-if="!report.customers.length">No verified collections.</p>
          <dl v-else class="divide-y divide-line">
            <div
              v-for="row in report.customers"
              :key="row.customer_id"
              class="flex justify-between gap-3 py-2"
            >
              <dt>{{ row.label }}</dt>
              <dd>{{ money(row.amount) }}</dd>
            </div>
          </dl></UiCard
        >
        <UiCard
          ><h2 class="erp-heading">Monthly collections</h2>
          <p v-if="!report.months.length">No verified collections.</p>
          <dl v-else class="divide-y divide-line">
            <div
              v-for="row in report.months"
              :key="row.month"
              class="flex justify-between gap-3 py-2"
            >
              <dt>{{ row.month }}</dt>
              <dd>{{ money(row.amount) }}</dd>
            </div>
          </dl></UiCard
        >
      </div>
    </template>
  </div>
</template>
