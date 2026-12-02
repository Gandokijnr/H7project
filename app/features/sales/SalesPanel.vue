<script setup lang="ts">
import type { Member } from '#shared/contracts/core'
import type { Project, PropertyType, Unit } from '#shared/contracts/inventory'
import type {
  Customer,
  CustomerProperty,
  Lead,
  Source,
} from '#shared/contracts/sales'
import { sources, stages } from '#shared/validation/sales'
import { staffRequest } from '~/features/auth/session'
import {
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { inventoryAll } from '~/features/inventory/data'
import LeadDetail from './LeadDetail.vue'
import SalesDashboard from './SalesDashboard.vue'
import FinanceSummary from '~/features/finance/FinanceSummary.vue'
import SalesSettingsPanel from './SalesSettingsPanel.vue'
import { localInput, salesCommand, salesList } from './data'

defineProps<{ section: string }>()
const { can } = usePermissions()
const { run, busy, feedback } = useOperation()
const tab = ref<'pipeline' | 'dashboard' | 'customers' | 'settings'>('pipeline')
const mode = ref<'table' | 'board'>('table')
const selected = ref('')
const leads = ref<Lead[]>([])
const members = ref<Member[]>([])
const projects = ref<Project[]>([])
const propertyTypes = ref<PropertyType[]>([])
const units = ref<Unit[]>([])
const customers = ref<Customer[]>([])
const links = ref<CustomerProperty[]>([])
const linkProject = ref('')
const linkUnit = ref('')
const selectedCustomer = ref<Customer>()
const sourceFilter = ref('')
const stageFilter = ref('')
const search = ref('')
const csv = ref('')
const showImport = ref(false)
const selectedLead = computed(() =>
  leads.value.find((lead) => lead.id === selected.value),
)
const filtered = computed(() =>
  leads.value.filter(
    (lead) =>
      (!sourceFilter.value || lead.source === sourceFilter.value) &&
      (!stageFilter.value || lead.stage === stageFilter.value) &&
      lead.full_name.toLowerCase().includes(search.value.trim().toLowerCase()),
  ),
)
const projectName = (id: string | null) =>
  projects.value.find((project) => project.id === id)?.name ??
  (id ? 'Project' : 'No project')
interface LeadForm {
  id?: string
  fullName: string
  phone: string
  email: string
  source: Source
  projectId: string
  propertyTypeId: string
  unitId: string
  budget: string
  estimatedValue: string
  followUpAt: string
  notes: string
}
const form = ref<LeadForm>()
const route = useRoute()
async function loadLeads() {
  leads.value = await salesList('leads')
}
async function load() {
  ;[leads.value, members.value] = await Promise.all([
    salesList('leads'),
    list('directory'),
  ])
  if (
    can(
      'projects.view',
      'projects.manage',
      'inventory.view',
      'inventory.manage',
    )
  )
    projects.value = await inventoryAll('projects')
  if (
    can(
      'inventory.view',
      'inventory.manage',
      'property_types.view',
      'property_types.manage',
    )
  )
    propertyTypes.value = await inventoryAll('types')
  const wanted = route.query.lead
  if (
    typeof wanted === 'string' &&
    leads.value.some((lead) => lead.id === wanted)
  )
    open(wanted)
}
onMounted(() => run(load))
function open(id: string) {
  selected.value = id
  form.value = undefined
  tab.value = 'pipeline'
}
function close() {
  selected.value = ''
  form.value = undefined
}
function openTab(value: typeof tab.value) {
  tab.value = value
  form.value = undefined
  if (value === 'customers')
    return run(async () => {
      customers.value = await salesList('customers')
    })
}
async function loadUnits(project: string) {
  units.value =
    project && can('inventory.view', 'inventory.manage')
      ? await inventoryAll('units', { project })
      : []
}
function changeProject() {
  if (!form.value) return
  form.value.unitId = ''
  return run(() => loadUnits(form.value?.projectId ?? ''))
}
function edit(lead?: Lead) {
  form.value = {
    id: lead?.id,
    fullName: lead?.full_name ?? '',
    phone: lead?.phone ?? '',
    email: lead?.email ?? '',
    source: lead?.source ?? 'website',
    projectId: lead?.project_id ?? '',
    propertyTypeId: lead?.property_type_id ?? '',
    unitId: lead?.unit_id ?? '',
    budget: lead?.budget ?? '',
    estimatedValue: lead?.estimated_value ?? '',
    followUpAt: localInput(lead?.follow_up_at ?? null),
    notes: lead?.notes ?? '',
  }
  return run(() => loadUnits(form.value?.projectId ?? ''))
}
function save() {
  const value = form.value
  if (!value) return
  return run(async () => {
    const { id } = await salesCommand(value.id ? 'lead.edit' : 'lead.create', {
      ...value,
      phone: value.phone || null,
      email: value.email || null,
      projectId: value.projectId || null,
      propertyTypeId: value.propertyTypeId || null,
      unitId: value.unitId || null,
      budget: value.budget || null,
      estimatedValue: value.estimatedValue || null,
      followUpAt: value.followUpAt
        ? new Date(value.followUpAt).toISOString()
        : null,
    })
    form.value = undefined
    await loadLeads()
    if (id) open(id)
  }, 'Lead saved.')
}
function importCsv() {
  return run(async () => {
    await staffRequest('/api/v1/sales/import', {
      method: 'POST',
      body: { csv: csv.value },
    })
    csv.value = ''
    showImport.value = false
    await loadLeads()
  }, 'CSV leads imported.')
}
function pickCsv(event: Event) {
  const file = (event.target as HTMLInputElement).files?.[0]
  if (file)
    return run(async () => {
      if (file.size > 250000) throw new Error('Choose a CSV file up to 250 KB.')
      csv.value = await file.text()
    })
}
function refreshLeads() {
  return run(loadLeads)
}
function inspectCustomer(customer: Customer) {
  return run(async () => {
    links.value = await salesList('properties', { parent: customer.id })
    selectedCustomer.value = customer
    linkProject.value = ''
    linkUnit.value = ''
    units.value = []
  })
}
function linkProperty() {
  const customer = selectedCustomer.value
  if (!customer) return
  return run(async () => {
    await salesCommand('customer.link', {
      id: customer.id,
      unitId: linkUnit.value,
    })
    linkUnit.value = ''
    links.value = await salesList('properties', { parent: customer.id })
  }, 'Property linked.')
}
function changeLinkProject() {
  linkUnit.value = ''
  return run(() => loadUnits(linkProject.value))
}
</script>

<template>
  <div class="space-y-5">
    <nav aria-label="Sales workspace" class="flex flex-wrap gap-2">
      <button
        type="button"
        :class="tab === 'pipeline' ? 'erp-primary' : 'erp-button'"
        @click="openTab('pipeline')"
      >
        Pipeline
      </button>
      <button
        type="button"
        :class="tab === 'dashboard' ? 'erp-primary' : 'erp-button'"
        @click="openTab('dashboard')"
      >
        Dashboard
      </button>
      <button
        type="button"
        :class="tab === 'customers' ? 'erp-primary' : 'erp-button'"
        @click="openTab('customers')"
      >
        Customers
      </button>
      <button
        v-if="can('sales.manage')"
        type="button"
        :class="tab === 'settings' ? 'erp-primary' : 'erp-button'"
        @click="openTab('settings')"
      >
        Sales settings
      </button>
    </nav>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <SalesDashboard
      v-if="tab === 'dashboard'"
      :members="members"
      :leads="leads"
      @open="open"
    />
    <SalesSettingsPanel v-else-if="tab === 'settings'" />
    <template v-else-if="tab === 'customers'">
      <UiCard>
        <h2 class="erp-heading">Customer database</h2>
        <p v-if="!customers.length" class="text-muted">
          {{ busy ? 'Loading customers…' : 'No customer records are visible.' }}
        </p>
        <ul v-else class="divide-y divide-line">
          <li
            v-for="customer in customers"
            :key="customer.id"
            class="flex flex-wrap justify-between gap-2 py-3"
          >
            <button
              class="underline underline-offset-4"
              type="button"
              @click="inspectCustomer(customer)"
            >
              {{ customer.full_name }}
            </button>
            <span class="text-sm text-muted">{{
              customer.phone || customer.email
            }}</span>
          </li>
        </ul>
      </UiCard>
      <UiCard v-if="selectedCustomer">
        <h2 class="erp-heading">{{ selectedCustomer.full_name }}</h2>
        <p>{{ selectedCustomer.phone }} {{ selectedCustomer.email }}</p>
        <button
          type="button"
          class="mt-3 underline"
          @click="open(selectedCustomer.lead_id)"
        >
          Open original lead
        </button>
        <h3 class="mt-5 font-semibold">Linked properties</h3>
        <p class="text-sm text-muted">
          Links record customer interest or association. Sales and verified
          payments are tracked separately.
        </p>
        <ul class="my-3 divide-y divide-line">
          <li
            v-for="property in links"
            :key="property.unit_id"
            class="py-2 break-all"
          >
            {{ property.property_units?.reference ?? property.unit_id }}
          </li>
        </ul>
        <form
          v-if="can('sales.manage') && projects.length"
          class="erp-form sm:grid-cols-2"
          @submit.prevent="linkProperty"
        >
          <label
            >Property project<select
              v-model="linkProject"
              required
              @change="changeLinkProject"
            >
              <option value="">Select project</option>
              <option
                v-for="project in projects"
                :key="project.id"
                :value="project.id"
              >
                {{ project.name }}
              </option>
            </select></label
          >
          <label
            >Property unit<select v-model="linkUnit" required>
              <option value="">Select unit</option>
              <option v-for="unit in units" :key="unit.id" :value="unit.id">
                {{ unit.reference }}
              </option>
            </select></label
          >
          <button class="erp-primary" :disabled="busy">Link property</button>
        </form>
      </UiCard>
      <FinanceSummary
        v-if="selectedCustomer"
        :key="selectedCustomer.id"
        :customer="selectedCustomer.id"
      />
    </template>
    <template v-else>
      <div
        v-if="!selectedLead && can('sales.create')"
        class="flex flex-wrap gap-2"
      >
        <button class="erp-primary" type="button" @click="edit()">
          Register lead
        </button>
        <button
          class="erp-button"
          type="button"
          @click="showImport = !showImport"
        >
          Import CSV
        </button>
      </div>
      <UiCard v-if="showImport && !selectedLead">
        <h2 class="erp-heading">Import leads from CSV</h2>
        <p class="mb-3 text-sm text-muted">
          Use headers full_name, phone, email, and source. Include a phone or
          email on each row. Up to 250 rows.
        </p>
        <form class="erp-form" @submit.prevent="importCsv">
          <label
            >CSV file<input
              type="file"
              accept=".csv,text/csv"
              @change="pickCsv"
          /></label>
          <label
            >CSV contents<textarea
              v-model="csv"
              rows="6"
              maxlength="250000"
              required
            />
          </label>
          <button class="erp-primary" :disabled="busy">
            Validate and import
          </button>
        </form>
      </UiCard>
      <UiCard v-if="form">
        <h2 class="erp-heading">{{ form.id ? 'Edit lead' : 'New lead' }}</h2>
        <form class="erp-form sm:grid-cols-2" @submit.prevent="save">
          <label
            >Full name<input v-model="form.fullName" required maxlength="160"
          /></label>
          <label
            >Phone<input v-model="form.phone" type="tel" maxlength="40"
          /></label>
          <label
            >Email<input v-model="form.email" type="email" maxlength="254"
          /></label>
          <label
            >Lead source<select v-model="form.source">
              <option v-for="source in sources" :key="source" :value="source">
                {{ formatLabel(source) }}
              </option>
            </select></label
          >
          <label
            >Interested project<select
              v-model="form.projectId"
              @change="changeProject"
            >
              <option value="">None</option>
              <option
                v-for="project in projects"
                :key="project.id"
                :value="project.id"
              >
                {{ project.name }}
              </option>
            </select></label
          >
          <label
            >Property type<select v-model="form.propertyTypeId">
              <option value="">None</option>
              <option
                v-for="type in propertyTypes"
                :key="type.id"
                :value="type.id"
              >
                {{ type.name }}
              </option>
            </select></label
          >
          <label
            >Interested unit<select v-model="form.unitId">
              <option value="">None</option>
              <option
                v-for="unit in units.filter(
                  (unit) =>
                    !form?.propertyTypeId ||
                    unit.property_type_id === form.propertyTypeId,
                )"
                :key="unit.id"
                :value="unit.id"
              >
                {{ unit.reference }}
              </option>
            </select></label
          >
          <label
            >Estimated budget (NGN)<input
              v-model="form.budget"
              inputmode="decimal"
              maxlength="17"
          /></label>
          <label
            >Estimated transaction value (NGN)<input
              v-model="form.estimatedValue"
              inputmode="decimal"
              maxlength="17"
          /></label>
          <label
            >Next follow-up<input
              v-model="form.followUpAt"
              type="datetime-local"
          /></label>
          <label class="sm:col-span-2"
            >Prospect notes<textarea
              v-model="form.notes"
              rows="3"
              maxlength="4000"
            />
          </label>
          <div class="flex gap-2">
            <button class="erp-primary" :disabled="busy">Save lead</button
            ><button type="button" class="erp-button" @click="form = undefined">
              Cancel
            </button>
          </div>
        </form>
      </UiCard>
      <LeadDetail
        v-if="selectedLead"
        :key="selectedLead.id"
        :lead="selectedLead"
        :members="members"
        :leads="leads"
        :project-name="projectName(selectedLead.project_id)"
        :property-type="
          propertyTypes.find(
            (type) => type.id === selectedLead?.property_type_id,
          )?.name
        "
        @edit="edit(selectedLead)"
        @changed="refreshLeads"
        @close="close"
      />
      <template v-else>
        <UiCard>
          <div class="erp-form items-end sm:grid-cols-4">
            <label
              >Search leads<input v-model="search" placeholder="Name"
            /></label>
            <label
              >Source<select v-model="sourceFilter">
                <option value="">All sources</option>
                <option v-for="source in sources" :key="source" :value="source">
                  {{ formatLabel(source) }}
                </option>
              </select></label
            >
            <label
              >Stage<select v-model="stageFilter">
                <option value="">All stages</option>
                <option v-for="stage in stages" :key="stage" :value="stage">
                  {{ formatLabel(stage) }}
                </option>
              </select></label
            >
            <div class="flex gap-2">
              <button
                class="erp-button"
                type="button"
                :aria-pressed="mode === 'table'"
                @click="mode = 'table'"
              >
                Table</button
              ><button
                class="erp-button"
                type="button"
                :aria-pressed="mode === 'board'"
                @click="mode = 'board'"
              >
                Kanban
              </button>
            </div>
          </div>
        </UiCard>
        <div v-if="mode === 'board'" class="flex gap-4 overflow-x-auto pb-3">
          <section
            v-for="stage in stages.filter(
              (stage) => !stageFilter || stage === stageFilter,
            )"
            :key="stage"
            class="min-w-52 flex-1 rounded-xl border border-line bg-surface p-3"
          >
            <h2 class="mb-3 text-sm font-semibold">{{ formatLabel(stage) }}</h2>
            <p
              v-if="!filtered.some((lead) => lead.stage === stage)"
              class="text-sm text-muted"
            >
              No leads
            </p>
            <ul v-else class="space-y-2">
              <li
                v-for="lead in filtered.filter((lead) => lead.stage === stage)"
                :key="lead.id"
              >
                <button
                  type="button"
                  class="w-full rounded-lg border border-line bg-canvas p-3 text-left text-sm"
                  @click="open(lead.id)"
                >
                  {{ lead.full_name
                  }}<span class="block text-muted">{{
                    projectName(lead.project_id)
                  }}</span>
                </button>
              </li>
            </ul>
          </section>
        </div>
        <UiCard v-else>
          <p v-if="!filtered.length">
            {{ busy ? 'Loading leads…' : 'No leads match these filters.' }}
          </p>
          <div v-else class="overflow-x-auto">
            <table class="w-full text-left text-sm">
              <thead>
                <tr class="border-b border-line">
                  <th class="p-2">Lead</th>
                  <th>Project</th>
                  <th>Representative</th>
                  <th>Stage</th>
                  <th>Follow-up</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-line">
                <tr v-for="lead in filtered" :key="lead.id">
                  <td class="p-2">
                    <button
                      type="button"
                      class="font-semibold underline-offset-4 hover:underline"
                      @click="open(lead.id)"
                    >
                      {{ lead.full_name }}
                    </button>
                  </td>
                  <td>{{ projectName(lead.project_id) }}</td>
                  <td>{{ memberName(members, lead.representative_id) }}</td>
                  <td>{{ formatLabel(lead.stage) }}</td>
                  <td>
                    {{
                      lead.follow_up_at
                        ? new Date(lead.follow_up_at).toLocaleDateString()
                        : '—'
                    }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </UiCard>
      </template>
    </template>
  </div>
</template>
