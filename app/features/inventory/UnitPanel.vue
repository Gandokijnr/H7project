<script setup lang="ts">
import type {
  Activity,
  Project,
  PropertyType,
  Reservation,
  Unit,
} from '#shared/contracts/inventory'
import { unitStatuses } from '#shared/validation/inventory'
import { formatLabel, useOperation, usePermissions } from '~/features/core/data'
import ActivityHistory from './ActivityHistory.vue'
import InventoryFiles from './InventoryFiles.vue'
import FinanceSummary from '~/features/finance/FinanceSummary.vue'
import { inventoryAll, inventoryCommand, inventoryList, money } from './data'

interface Editor {
  id: string | null
  reference: string
  propertyTypeId: string
  unitNumber: string
  building: string
  floor: string
  areaSqm: string
  bedrooms: string | number
  askingPrice: string
  notes: string
}
const props = defineProps<{
  project: Project
  actors: Record<string, string>
}>()
const emit = defineEmits<{ changed: [] }>()
const { can } = usePermissions()
const { run, busy, feedback } = useOperation()
const units = ref<Unit[]>([])
const types = ref<PropertyType[]>([])
const activity = ref<Activity[]>([])
const reservation = ref<Reservation>()
const unit = ref<Unit>()
const editor = ref<Editor>()
const filters = reactive({ status: '', type: '', reference: '' })
const page = ref(1)
const limit = 25
const expiresAt = ref('')
const actions = {
  available: [{ status: 'unavailable', label: 'Make unavailable' }],
  reserved: [{ status: 'sold', label: 'Mark sold' }],
  sold: [{ status: 'allocated', label: 'Allocate' }],
  allocated: [{ status: 'handed_over', label: 'Record handover' }],
  handed_over: [],
  unavailable: [{ status: 'available', label: 'Make available' }],
} as const

const typeName = (id: string) =>
  types.value.find((type) => type.id === id)?.name ?? 'Property type'
const active = computed(() => props.project.status === 'active')
const editable = computed(() => props.project.status !== 'archived')
const manages = computed(() => can('inventory.manage'))

async function loadUnits() {
  const applied = Object.fromEntries(
    Object.entries(filters).filter(([, value]) => !!value.trim()),
  )
  units.value = await inventoryList('units', {
    ...applied,
    project: props.project.id,
    page: String(page.value),
    pageSize: String(limit),
  })
}
async function loadUnit(id: string) {
  const [rows, history, reservations] = await Promise.all([
    inventoryList('units', { project: props.project.id, unit: id }),
    inventoryAll('activity', { project: props.project.id, unit: id }),
    inventoryList('reservations', { project: props.project.id, unit: id }),
  ])
  unit.value = rows[0]
  activity.value = history
  reservation.value = reservations.find((entry) => entry.status === 'active')
}
onMounted(() =>
  run(async () => {
    const [propertyTypes] = await Promise.all([
      inventoryAll('types'),
      loadUnits(),
    ])
    types.value = propertyTypes
  }),
)

function search() {
  page.value = 1
  return run(loadUnits)
}
function movePage(change: number) {
  return run(async () => {
    page.value += change
    await loadUnits()
  })
}
function inspect(id: string) {
  editor.value = undefined
  expiresAt.value = ''
  return run(() => loadUnit(id))
}
function startEdit(current?: Unit) {
  editor.value = {
    id: current?.id ?? null,
    reference: current?.reference ?? '',
    propertyTypeId: current?.property_type_id ?? '',
    unitNumber: current?.unit_number ?? '',
    building: current?.building ?? '',
    floor: current?.floor ?? '',
    areaSqm: current?.area_sqm ?? '',
    bedrooms: current?.bedrooms ?? '',
    askingPrice: current?.asking_price ?? '',
    notes: current?.notes ?? '',
  }
}
function save() {
  const entry = editor.value
  if (!entry) return
  return run(async () => {
    const { id } = await inventoryCommand('unit.save', {
      ...entry,
      projectId: props.project.id,
      areaSqm: entry.areaSqm || null,
      bedrooms: entry.bedrooms === '' ? null : Number(entry.bedrooms),
    })
    editor.value = undefined
    await Promise.all([loadUnits(), loadUnit(id)])
    emit('changed')
  }, 'Unit saved.')
}
function lifecycle(
  action: 'unit.reserve' | 'unit.cancel' | 'unit.status',
  status?: string,
) {
  const id = unit.value?.id
  if (!id) return
  return run(async () => {
    await inventoryCommand(action, {
      id,
      status,
      expiresAt:
        action === 'unit.reserve' && expiresAt.value
          ? new Date(expiresAt.value).toISOString()
          : null,
    })
    expiresAt.value = ''
    await Promise.all([loadUnits(), loadUnit(id)])
    emit('changed')
  }, 'Availability updated.')
}
function refreshUnit() {
  const id = unit.value?.id
  if (id) return run(() => loadUnit(id))
}
function expire() {
  return run(async () => {
    await inventoryCommand<{ expired: number }>('reservation.expire', {
      projectId: props.project.id,
    })
    await loadUnits()
    if (unit.value) await loadUnit(unit.value.id)
    emit('changed')
  }, 'Due reservations processed.')
}
</script>

<template>
  <section class="space-y-5" aria-label="Property inventory">
    <UiCard>
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="text-lg font-semibold">Property inventory</h2>
        <div class="flex flex-wrap gap-2">
          <button
            v-if="active && can('inventory.create', 'inventory.manage')"
            type="button"
            class="erp-primary"
            :disabled="busy"
            @click="startEdit()"
          >
            Create unit
          </button>
          <button
            v-if="editable && manages"
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="expire"
          >
            Expire due reservations
          </button>
        </div>
      </div>
      <p v-if="feedback" class="mb-4" role="status">{{ feedback }}</p>
      <form
        class="erp-form mb-4 sm:grid-cols-2 xl:grid-cols-4"
        @submit.prevent="search"
      >
        <label
          >Unit reference<input
            v-model="filters.reference"
            maxlength="40"
            placeholder="Search by reference"
        /></label>
        <label
          >Availability<select v-model="filters.status">
            <option value="">All statuses</option>
            <option
              v-for="status in unitStatuses"
              :key="status"
              :value="status"
            >
              {{ formatLabel(status) }}
            </option>
          </select></label
        >
        <label
          >Property type<select v-model="filters.type">
            <option value="">All types</option>
            <option v-for="type in types" :key="type.id" :value="type.id">
              {{ type.name }}
            </option>
          </select></label
        >
        <button class="erp-button self-end" :disabled="busy">
          Apply filters
        </button>
      </form>
      <p v-if="!units.length" class="text-sm text-muted">
        {{ busy ? 'Loading inventory…' : 'No units match these filters.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="row in units"
          :key="row.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <button
              type="button"
              class="text-left font-semibold underline-offset-4 hover:underline"
              @click="inspect(row.id)"
            >
              {{ row.reference }}
            </button>
            <p class="text-sm text-muted">
              Unit {{ row.unit_number }} ·
              {{ typeName(row.property_type_id) }} ·
              {{ money(row.asking_price) }}
            </p>
          </div>
          <UiBadge
            :tone="
              row.status === 'available'
                ? 'success'
                : row.status === 'reserved'
                  ? 'warning'
                  : 'neutral'
            "
            >{{ formatLabel(row.status) }}</UiBadge
          >
        </li>
      </ul>
      <div
        v-if="page > 1 || units.length === limit"
        class="mt-4 flex items-center gap-3"
      >
        <button
          type="button"
          class="erp-button"
          :disabled="busy || page === 1"
          @click="movePage(-1)"
        >
          Previous
        </button>
        <span class="text-sm">Page {{ page }}</span>
        <button
          type="button"
          class="erp-button"
          :disabled="busy || units.length < limit"
          @click="movePage(1)"
        >
          Next
        </button>
      </div>
    </UiCard>
    <UiCard v-if="editor">
      <h2 class="erp-heading">{{ editor.id ? 'Edit unit' : 'New unit' }}</h2>
      <form
        class="erp-form sm:grid-cols-2 xl:grid-cols-3"
        @submit.prevent="save"
      >
        <label
          >Unique reference<input
            v-model="editor.reference"
            required
            maxlength="40"
        /></label>
        <label
          >Unit number<input
            v-model="editor.unitNumber"
            required
            maxlength="80"
        /></label>
        <label
          >Property type<select v-model="editor.propertyTypeId" required>
            <option value="">Select type</option>
            <option
              v-for="type in types.filter(
                (item) => item.active || item.id === editor?.propertyTypeId,
              )"
              :key="type.id"
              :value="type.id"
            >
              {{ type.name }}
            </option>
          </select></label
        >
        <label
          >Building or block<input v-model="editor.building" maxlength="100"
        /></label>
        <label>Floor<input v-model="editor.floor" maxlength="40" /></label>
        <label
          >Area (m²)<input
            v-model="editor.areaSqm"
            inputmode="decimal"
            maxlength="13"
        /></label>
        <label
          >Bedrooms<input
            v-model="editor.bedrooms"
            type="number"
            min="0"
            max="100"
        /></label>
        <label
          >Asking price (NGN)<input
            v-model="editor.askingPrice"
            inputmode="decimal"
            maxlength="17"
            required
        /></label>
        <label class="sm:col-span-2 xl:col-span-3"
          >Internal notes<textarea
            v-model="editor.notes"
            rows="3"
            maxlength="4000"
          />
        </label>
        <div class="flex gap-2 sm:col-span-2 xl:col-span-3">
          <button class="erp-primary" :disabled="busy">Save unit</button>
          <button type="button" class="erp-button" @click="editor = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
    <template v-if="unit">
      <UiCard>
        <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
          <h2 class="text-lg font-semibold">Unit {{ unit.reference }}</h2>
          <div class="flex gap-2">
            <button
              v-if="editable && can('inventory.edit', 'inventory.manage')"
              type="button"
              class="erp-button"
              @click="startEdit(unit)"
            >
              Edit unit
            </button>
            <button type="button" class="erp-button" @click="unit = undefined">
              Close details
            </button>
          </div>
        </div>
        <dl class="grid grid-cols-2 gap-4 sm:grid-cols-4">
          <div>
            <dt class="text-sm text-muted">Asking price</dt>
            <dd class="font-medium">{{ money(unit.asking_price) }}</dd>
          </div>
          <div>
            <dt class="text-sm text-muted">Availability</dt>
            <dd class="font-medium">{{ formatLabel(unit.status) }}</dd>
          </div>
          <div>
            <dt class="text-sm text-muted">Unit number</dt>
            <dd>{{ unit.unit_number }}</dd>
          </div>
          <div>
            <dt class="text-sm text-muted">Property type</dt>
            <dd>{{ typeName(unit.property_type_id) }}</dd>
          </div>
          <div v-if="unit.building">
            <dt class="text-sm text-muted">Building</dt>
            <dd>{{ unit.building }}</dd>
          </div>
          <div v-if="unit.floor">
            <dt class="text-sm text-muted">Floor</dt>
            <dd>{{ unit.floor }}</dd>
          </div>
          <div v-if="unit.area_sqm">
            <dt class="text-sm text-muted">Area</dt>
            <dd>{{ unit.area_sqm }} m²</dd>
          </div>
          <div v-if="unit.bedrooms !== null">
            <dt class="text-sm text-muted">Bedrooms</dt>
            <dd>{{ unit.bedrooms }}</dd>
          </div>
        </dl>
        <p v-if="unit.notes" class="mt-4 whitespace-pre-wrap">
          {{ unit.notes }}
        </p>
        <p v-if="reservation" class="mt-4 text-sm text-muted">
          {{
            reservation.expires_at
              ? 'Reservation expires ' +
                new Date(reservation.expires_at).toLocaleString()
              : 'Reservation has no expiry date.'
          }}
        </p>
        <div
          v-if="editable && manages"
          class="mt-5 flex flex-wrap items-end gap-3"
        >
          <form
            v-if="active && unit.status === 'available'"
            class="erp-form sm:grid-cols-[1fr_auto]"
            @submit.prevent="lifecycle('unit.reserve')"
          >
            <label
              >Reservation expiry (optional)<input
                v-model="expiresAt"
                type="datetime-local"
            /></label>
            <button class="erp-primary self-end" :disabled="busy">
              Reserve unit
            </button>
          </form>
          <button
            v-if="unit.status === 'reserved'"
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="lifecycle('unit.cancel')"
          >
            Cancel reservation
          </button>
          <template v-if="active">
            <button
              v-for="action in actions[unit.status]"
              :key="action.status"
              type="button"
              class="erp-button"
              :disabled="busy"
              @click="lifecycle('unit.status', action.status)"
            >
              {{ action.label }}
            </button>
          </template>
        </div>
      </UiCard>
      <FinanceSummary :key="'finance-' + unit.id" :unit="unit.id" />
      <InventoryFiles
        :key="unit.id"
        :project="project.id"
        :unit="unit.id"
        :editable="editable && manages"
        @changed="refreshUnit"
      />
      <ActivityHistory :entries="activity" :actors="actors" />
    </template>
  </section>
</template>
