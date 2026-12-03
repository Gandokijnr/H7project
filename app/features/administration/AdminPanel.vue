<script setup lang="ts">
import type {
  AdminDashboard,
  AdminResources,
  Portfolio,
} from '#shared/contracts/administration'
import type { Balance, Purchase } from '#shared/contracts/finance'
import type { Member } from '#shared/contracts/core'
import { financeAccess } from '#shared/validation/finance'
import { staffRequest } from '~/features/auth/session'
import {
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { financeList } from '~/features/finance/data'
import AdminKyc from './AdminKyc.vue'
import AdminDocuments from './AdminDocuments.vue'
import AdminAllocations from './AdminAllocations.vue'
import AdminSettings from './AdminSettings.vue'
import PortfolioFinance from './PortfolioFinance.vue'
import { adminCommand, adminList } from './data'

defineProps<{ section: string }>()
const route = useRoute()
const { can } = usePermissions()
const { run, busy, feedback } = useOperation()
const tab = ref<'portfolio' | 'dashboard' | 'settings'>('portfolio')
const customers = ref<AdminResources['customers'][]>([])
const portfolio = ref<Portfolio>()
const members = ref<Member[]>([])
const purchases = ref<Purchase[]>([])
const balances = ref<Balance[]>([])
const history = ref<AdminResources['history'][]>([])
const dashboard = ref<AdminDashboard>()
const address = ref('')
const addressEdit = ref(false)
const search = ref('')
const filtered = computed(() =>
  customers.value.filter((customer) =>
    customer.full_name
      .toLowerCase()
      .includes(search.value.trim().toLowerCase()),
  ),
)
const totals = {
  legal_reviews: 'Pending legal reviews',
  pending_approvals: 'Pending document approvals',
  overdue_approvals: 'Overdue document approvals',
  documents: 'Pending document requests',
  kyc: 'Pending KYC verification',
  issued: 'Approved documents',
  allocations: 'Pending property allocations',
  completed: 'Completed allocations',
  attention: 'Portfolios requiring attention',
} as const

async function loadPortfolio(id: string) {
  const [profile, events] = await Promise.all([
    staffRequest<Portfolio>('/api/v1/administration/portfolio?parent=' + id),
    adminList('history', { parent: id }),
  ])
  portfolio.value = profile
  history.value = events
  address.value = profile.customer.address ?? ''
  if (can(...financeAccess)) {
    ;[purchases.value, balances.value] = await Promise.all([
      financeList('purchases', { customer: id }),
      financeList('balances', { customer: id }),
    ])
  } else {
    purchases.value = []
    balances.value = []
  }
}
onMounted(() =>
  run(async () => {
    ;[customers.value, members.value] = await Promise.all([
      adminList('customers'),
      list('directory'),
    ])
    if (
      typeof route.query.customer === 'string' &&
      customers.value.some((customer) => customer.id === route.query.customer)
    )
      await loadPortfolio(route.query.customer)
  }),
)
function inspect(id: string) {
  return run(async () => {
    addressEdit.value = false
    await loadPortfolio(id)
  })
}
function refresh() {
  const id = portfolio.value?.customer.id
  if (id) return run(() => loadPortfolio(id))
}
function openDashboard() {
  tab.value = 'dashboard'
  return run(async () => {
    dashboard.value = await staffRequest<AdminDashboard>(
      '/api/v1/administration/dashboard',
    )
  })
}
function saveAddress() {
  const id = portfolio.value?.customer.id
  if (!id) return
  return run(async () => {
    await adminCommand('customer.address', {
      id,
      address: address.value || null,
    })
    addressEdit.value = false
    await loadPortfolio(id)
  }, 'Customer address saved.')
}
</script>

<template>
  <div class="space-y-5">
    <nav aria-label="Administration workspace" class="flex flex-wrap gap-2">
      <button
        type="button"
        :class="tab === 'portfolio' ? 'erp-primary' : 'erp-button'"
        @click="tab = 'portfolio'"
      >
        Client portfolios
      </button>
      <button
        type="button"
        :class="tab === 'dashboard' ? 'erp-primary' : 'erp-button'"
        @click="openDashboard"
      >
        Dashboard
      </button>
      <button
        v-if="can('admin.manage')"
        type="button"
        :class="tab === 'settings' ? 'erp-primary' : 'erp-button'"
        @click="tab = 'settings'"
      >
        Administration settings
      </button>
    </nav>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <template v-if="tab === 'dashboard'">
      <dl v-if="dashboard" class="grid grid-cols-2 gap-3 lg:grid-cols-3">
        <div
          v-for="(label, key) in totals"
          :key="key"
          class="rounded-xl border border-line bg-surface p-5"
        >
          <dt class="text-sm text-muted">{{ label }}</dt>
          <dd class="text-3xl font-semibold">{{ dashboard[key] }}</dd>
        </div>
      </dl>
      <p v-else-if="busy" role="status">Loading dashboard…</p>
    </template>
    <AdminSettings v-else-if="tab === 'settings'" />
    <template v-else-if="portfolio">
      <UiCard>
        <div class="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 class="text-2xl font-semibold">
              {{ portfolio.customer.full_name }}
            </h2>
            <p class="text-muted">
              {{
                portfolio.customer.email ||
                portfolio.customer.phone ||
                'Contact information unavailable'
              }}
            </p>
          </div>
          <button
            type="button"
            class="erp-button"
            @click="portfolio = undefined"
          >
            Back to portfolios
          </button>
        </div>
        <dl class="mt-4 grid gap-3 sm:grid-cols-3">
          <div>
            <dt class="text-sm text-muted">Phone</dt>
            <dd>{{ portfolio.customer.phone || 'Unspecified' }}</dd>
          </div>
          <div>
            <dt class="text-sm text-muted">Email</dt>
            <dd>{{ portfolio.customer.email || 'Unspecified' }}</dd>
          </div>
          <div>
            <dt class="text-sm text-muted">Address</dt>
            <dd class="whitespace-pre-wrap">
              {{ portfolio.customer.address || 'Unspecified' }}
            </dd>
          </div>
        </dl>
        <button
          v-if="can('admin.manage') && !addressEdit"
          type="button"
          class="erp-button mt-4"
          @click="addressEdit = true"
        >
          Edit address
        </button>
        <form
          v-if="addressEdit"
          class="erp-form mt-4 sm:grid-cols-[1fr_auto]"
          @submit.prevent="saveAddress"
        >
          <label
            >Customer address<textarea
              v-model="address"
              maxlength="1000"
              rows="2"
            />
          </label>
          <div class="flex gap-2 self-end">
            <button class="erp-primary" :disabled="busy">Save address</button
            ><button
              type="button"
              class="erp-button"
              @click="addressEdit = false"
            >
              Cancel
            </button>
          </div>
        </form>
        <div v-if="portfolio.lead" class="mt-5 border-t border-line pt-4">
          <h3 class="font-semibold">Original lead</h3>
          <p class="text-sm text-muted">
            {{ formatLabel(portfolio.lead.source) }} ·
            {{ formatLabel(portfolio.lead.stage) }} ·
            {{ memberName(members, portfolio.lead.representative_id) }}
          </p>
          <NuxtLink
            :to="{
              path: '/workspace/sales',
              query: { lead: portfolio.lead.id },
            }"
            class="mt-2 inline-block text-sm underline"
            >Open Sales lead</NuxtLink
          >
        </div>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Associated properties</h2>
        <p v-if="!portfolio.properties.length" class="text-sm text-muted">
          No visible properties.
        </p>
        <ul v-else class="divide-y divide-line">
          <li
            v-for="property in portfolio.properties"
            :key="property.id"
            class="flex justify-between gap-2 py-3"
          >
            <span>{{ property.project }} · {{ property.reference }}</span
            ><UiBadge tone="neutral">{{
              formatLabel(property.status)
            }}</UiBadge>
          </li>
        </ul>
      </UiCard>
      <PortfolioFinance
        v-if="can(...financeAccess)"
        :key="'finance-' + portfolio.customer.id"
        :purchases="purchases"
        :balances="balances"
      />
      <AdminKyc
        v-if="can('admin.kyc', 'admin.kyc_review')"
        :key="'kyc-' + portfolio.customer.id"
        :customer-id="portfolio.customer.id"
        :members="members"
        @changed="refresh"
      />
      <AdminDocuments
        v-if="can('admin.view', 'admin.documents', 'admin.issue')"
        :key="'documents-' + portfolio.customer.id"
        :portfolio="portfolio"
        :purchases="purchases"
        :members="members"
        @changed="refresh"
      />
      <AdminAllocations
        v-if="can('admin.view', 'admin.allocate', 'admin.handover')"
        :key="'allocations-' + portfolio.customer.id"
        :customer-id="portfolio.customer.id"
        :purchases="purchases"
        :balances="balances"
        @changed="refresh"
      />
      <UiCard>
        <h2 class="erp-heading">Portfolio activity</h2>
        <p v-if="!history.length" class="text-sm text-muted">
          No visible portfolio activity.
        </p>
        <ol v-else class="divide-y divide-line">
          <li
            v-for="event in history"
            :key="event.id"
            class="flex flex-wrap justify-between gap-2 py-2"
          >
            <span
              >{{ formatLabel(event.action.replaceAll('.', ' ')) }} ·
              {{ memberName(members, event.actor_id) }}</span
            ><time class="text-sm text-muted" :datetime="event.created_at">{{
              new Date(event.created_at).toLocaleString()
            }}</time>
          </li>
        </ol>
      </UiCard>
    </template>
    <UiCard v-else>
      <h2 class="erp-heading">Client portfolios</h2>
      <label class="erp-form mb-4 max-w-md"
        >Search clients<input v-model="search" placeholder="Customer name"
      /></label>
      <p v-if="!filtered.length" class="text-sm text-muted">
        {{
          busy ? 'Loading clients…' : 'No visible customers match this search.'
        }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li v-for="customer in filtered" :key="customer.id" class="py-3">
          <button
            type="button"
            class="text-left font-semibold underline underline-offset-4"
            @click="inspect(customer.id)"
          >
            {{ customer.full_name }}
          </button>
        </li>
      </ul>
    </UiCard>
  </div>
</template>
