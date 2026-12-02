<script setup lang="ts">
import type { FinanceResources, Purchase } from '#shared/contracts/finance'
import { installmentKinds } from '#shared/validation/finance'
import { formatLabel, useOperation, usePermissions } from '~/features/core/data'
import { money } from '~/features/inventory/data'
import FinanceDashboard from './FinanceDashboard.vue'
import FinancePurchaseDetail from './FinancePurchaseDetail.vue'
import FinanceSettings from './FinanceSettings.vue'
import { financeCommand, financeDate, financeList } from './data'

defineProps<{ section: string }>()
const route = useRoute()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const purchases = ref<Purchase[]>([])
const customers = ref<FinanceResources['customers'][]>([])
const units = ref<FinanceResources['units'][]>([])
const selected = ref('')
const tab = ref<'purchases' | 'dashboard' | 'settings'>('purchases')
const purchase = computed(() =>
  purchases.value.find((item) => item.id === selected.value),
)
const editing = ref(false)
const search = ref('')
const filtered = computed(() =>
  purchases.value.filter((item) =>
    [item.snapshot.customer, item.snapshot.project, item.snapshot.unit].some(
      (text) => text.toLowerCase().includes(search.value.trim().toLowerCase()),
    ),
  ),
)
function newSlot(kind: (typeof installmentKinds)[number] = 'full') {
  return { label: '', kind, dueOn: '', amount: '' }
}
const input = reactive({
  customerId: '',
  unitId: '',
  agreedPrice: '',
  discount: '',
  terms: '',
  purchasedOn: financeDate(),
  schedule: [newSlot()],
})
async function load() {
  purchases.value = await financeList('purchases')
}
onMounted(() =>
  run(async () => {
    await load()
    const fromLink = route.query.purchase
    if (
      typeof fromLink === 'string' &&
      purchases.value.some((item) => item.id === fromLink)
    )
      selected.value = fromLink
  }),
)
function start() {
  return run(async () => {
    ;[customers.value, units.value] = await Promise.all([
      financeList('customers'),
      financeList('units'),
    ])
    editing.value = true
  })
}
function save() {
  return run(async () => {
    const { id } = await financeCommand('purchase.create', {
      ...input,
      discount: input.discount || null,
    })
    editing.value = false
    Object.assign(input, {
      customerId: '',
      unitId: '',
      agreedPrice: '',
      discount: '',
      terms: '',
      purchasedOn: financeDate(),
      schedule: [newSlot()],
    })
    await load()
    selected.value = id ?? ''
  }, 'Draft purchase saved.')
}
function refresh() {
  return run(load)
}
</script>

<template>
  <div class="space-y-5">
    <nav aria-label="Finance workspace" class="flex flex-wrap gap-2">
      <button
        type="button"
        :class="tab === 'purchases' ? 'erp-primary' : 'erp-button'"
        @click="tab = 'purchases'"
      >
        Purchases
      </button>
      <button
        type="button"
        :class="tab === 'dashboard' ? 'erp-primary' : 'erp-button'"
        @click="tab = 'dashboard'"
      >
        Dashboard
      </button>
      <button
        v-if="can('finance.manage')"
        type="button"
        :class="tab === 'settings' ? 'erp-primary' : 'erp-button'"
        @click="tab = 'settings'"
      >
        Finance settings
      </button>
    </nav>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <FinanceDashboard v-if="tab === 'dashboard'" :purchases="purchases" />
    <FinanceSettings v-else-if="tab === 'settings'" />
    <FinancePurchaseDetail
      v-else-if="purchase"
      :key="purchase.id"
      :purchase="purchase"
      @changed="refresh"
      @close="selected = ''"
    />
    <template v-else>
      <UiCard>
        <div class="flex flex-wrap items-end justify-between gap-3">
          <label class="erp-form"
            >Search purchases<input
              v-model="search"
              placeholder="Customer, project, or unit"
          /></label>
          <button
            v-if="can('finance.manage') && !editing"
            type="button"
            class="erp-primary"
            :disabled="busy"
            @click="start"
          >
            New purchase
          </button>
        </div>
      </UiCard>
      <UiCard v-if="editing">
        <h2 class="erp-heading">Draft property purchase</h2>
        <form
          class="erp-form sm:grid-cols-2 xl:grid-cols-3"
          @submit.prevent="save"
        >
          <label
            >Customer<select v-model="input.customerId" required>
              <option value="">Select existing customer</option>
              <option
                v-for="customer in customers"
                :key="customer.id"
                :value="customer.id"
              >
                {{ customer.full_name }}
              </option>
            </select></label
          >
          <label
            >Property unit<select v-model="input.unitId" required>
              <option value="">Select existing unit</option>
              <option v-for="unit in units" :key="unit.id" :value="unit.id">
                {{ unit.summary }}
              </option>
            </select></label
          >
          <label
            >Purchase date<input
              v-model="input.purchasedOn"
              type="date"
              required
          /></label>
          <label
            >Agreed purchase price (NGN)<input
              v-model="input.agreedPrice"
              inputmode="decimal"
              required
              maxlength="17"
          /></label>
          <label
            >Proposed discount (NGN)<input
              v-model="input.discount"
              inputmode="decimal"
              maxlength="17"
          /></label>
          <label class="sm:col-span-2 xl:col-span-3"
            >Payment terms<textarea
              v-model="input.terms"
              required
              maxlength="2000"
              rows="2"
            />
          </label>
          <div class="sm:col-span-2 xl:col-span-3">
            <h3 class="font-semibold">Payment schedule</h3>
            <p class="text-sm text-muted">
              Schedule amounts must add up to the agreed price after discount.
            </p>
          </div>
          <fieldset
            v-for="(slot, index) in input.schedule"
            :key="index"
            class="grid gap-3 rounded-lg border border-line p-3 sm:col-span-2 sm:grid-cols-2 xl:col-span-3 xl:grid-cols-4"
          >
            <legend class="px-1 text-sm">Obligation {{ index + 1 }}</legend>
            <label
              >Label<input v-model="slot.label" required maxlength="160"
            /></label>
            <label
              >Type<select v-model="slot.kind">
                <option
                  v-for="kind in installmentKinds"
                  :key="kind"
                  :value="kind"
                >
                  {{ formatLabel(kind) }}
                </option>
              </select></label
            >
            <label
              >Due date<input
                v-model="slot.dueOn"
                type="date"
                required
                :min="input.purchasedOn"
            /></label>
            <label
              >Expected amount (NGN)<input
                v-model="slot.amount"
                inputmode="decimal"
                required
                maxlength="17"
            /></label>
            <button
              v-if="input.schedule.length > 1"
              type="button"
              class="erp-button"
              @click="input.schedule.splice(index, 1)"
            >
              Remove obligation
            </button>
          </fieldset>
          <div class="flex flex-wrap gap-2 sm:col-span-2 xl:col-span-3">
            <button
              type="button"
              class="erp-button"
              :disabled="input.schedule.length >= 60"
              @click="input.schedule.push(newSlot('installment'))"
            >
              Add installment
            </button>
            <button class="erp-primary" :disabled="busy">
              Save draft purchase
            </button>
            <button type="button" class="erp-button" @click="editing = false">
              Cancel
            </button>
          </div>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Property purchases</h2>
        <p v-if="!filtered.length" class="text-sm text-muted">
          {{
            busy ? 'Loading purchases…' : 'No purchases match these filters.'
          }}
        </p>
        <ul v-else class="divide-y divide-line">
          <li
            v-for="row in filtered"
            :key="row.id"
            class="flex flex-wrap items-center justify-between gap-3 py-3"
          >
            <div>
              <button
                type="button"
                class="font-semibold underline underline-offset-4"
                @click="selected = row.id"
              >
                {{ row.snapshot.customer }} · {{ row.snapshot.unit }}
              </button>
              <p class="text-sm text-muted">
                {{ row.snapshot.project }} · {{ row.purchased_on }}
              </p>
            </div>
            <div class="flex items-center gap-3">
              <span>{{ money(row.agreed_price) }}</span><UiBadge
                :tone="row.status === 'active' ? 'success' : 'neutral'"
                >{{ formatLabel(row.status) }}</UiBadge
              >
            </div>
          </li>
        </ul>
      </UiCard>
    </template>
  </div>
</template>
