<script setup lang="ts">
import type { Member } from '#shared/contracts/core'
import type {
  Activity,
  Availability,
  Project,
  ProjectStatus,
} from '#shared/contracts/inventory'
import { projectStatuses } from '#shared/validation/inventory'
import {
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import MemberSelect from '~/features/core/MemberSelect.vue'
import ActivityHistory from './ActivityHistory.vue'
import InventoryFiles from './InventoryFiles.vue'
import UnitPanel from './UnitPanel.vue'
import ConstructionPanel from '~/features/construction/ConstructionPanel.vue'
import { staffRequest } from '~/features/auth/session'
import { inventoryAll, inventoryCommand } from './data'

interface Editor {
  id: string | null
  name: string
  reference: string
  location: string
  category: string
  description: string
  parentId: string
  managerId: string
  status: Exclude<ProjectStatus, 'archived'>
  confirmed: boolean
}
defineProps<{ section: string }>()
const { can } = usePermissions()
const { run, busy, feedback } = useOperation()
const projects = ref<Project[]>([])
const totals = ref<Availability[]>([])
const people = ref<Member[]>([])
const activities = ref<Activity[]>([])
const projectId = ref('')
const showConstruction = ref(false)
const constructionProgress = ref<Record<string, number | null>>({})
const statusFilter = ref('')
const textFilter = ref('')
const edit = ref<Editor>()
const projectNameInput = ref<HTMLInputElement | null>(null)
const confirmArchive = ref(false)
const project = computed(() =>
  projects.value.find((item) => item.id === projectId.value),
)
const children = computed(() =>
  projects.value.filter((item) => item.parent_id === projectId.value),
)
const readsStock = computed(() => can('inventory.view', 'inventory.manage'))
const actors = computed(() =>
  Object.fromEntries(
    people.value.map((person) => [person.id, person.display_name]),
  ),
)
const visible = computed(() => {
  const term = textFilter.value.trim().toLowerCase()
  return projects.value.filter(
    (item) =>
      (!statusFilter.value || item.status === statusFilter.value) &&
      [item.name, item.location, item.reference].some((value) =>
        value?.toLowerCase().includes(term),
      ),
  )
})
const totalsByProject = computed(() =>
  Object.fromEntries(totals.value.map((count) => [count.project_id, count])),
)
const labels = {
  available: 'Available',
  reserved: 'Reserved',
  sold: 'Sold',
} as const

async function loadCounts() {
  if (readsStock.value) totals.value = await inventoryAll('availability')
}
async function loadConstruction() {
  if (!can('construction.view')) return
  const entries: [string, number | null][] = []
  for (let page = 1; ; page++) {
    const rows = await staffRequest<
      { project_id: string; progress: number | null }[]
    >('/api/v1/construction/portfolio?pageSize=100&page=' + page)
    entries.push(
      ...rows.map((row): [string, number | null] => [
        row.project_id,
        row.progress,
      ]),
    )
    if (rows.length < 100) break
  }
  constructionProgress.value = Object.fromEntries(entries)
}
async function load() {
  const [portfolio, members] = await Promise.all([
    inventoryAll('projects'),
    list('directory'),
    loadCounts(),
    loadConstruction(),
  ])
  projects.value = portfolio
  people.value = members
}
async function loadHistory() {
  if (projectId.value)
    activities.value = await inventoryAll('activity', {
      project: projectId.value,
    })
}
onMounted(() => run(load))

function open(id: string) {
  if (busy.value) return
  projectId.value = id
  showConstruction.value = false
  edit.value = undefined
  confirmArchive.value = false
  activities.value = []
  return run(loadHistory)
}
function close() {
  if (busy.value) return
  projectId.value = ''
  edit.value = undefined
  confirmArchive.value = false
}
function canEditProject(item: Project) {
  return item.status !== 'archived' && can('projects.edit', 'projects.manage')
}
async function startEdit(item?: Project) {
  if (
    busy.value ||
    item?.status === 'archived' ||
    (item && !canEditProject(item))
  )
    return
  confirmArchive.value = false
  edit.value = {
    id: item?.id ?? null,
    name: item?.name ?? '',
    reference: item?.reference ?? '',
    location: item?.location ?? '',
    description: item?.description ?? '',
    category: item?.category ?? '',
    parentId: item?.parent_id ?? '',
    managerId: item?.manager_id ?? '',
    status: item?.status ?? 'active',
    confirmed: item?.confirmed ?? false,
  }
  await nextTick()
  projectNameInput.value?.focus()
}
function save() {
  const item = edit.value
  if (!item) return
  return run(async () => {
    const { id } = await inventoryCommand('project.save', {
      ...item,
      parentId: item.parentId || null,
      managerId: item.managerId || null,
    })
    edit.value = undefined
    projectId.value = id
    await load()
    await loadHistory()
  }, 'Project saved.')
}
function archive() {
  return run(async () => {
    await inventoryCommand('project.archive', { id: projectId.value })
    confirmArchive.value = false
    edit.value = undefined
    await load()
    await loadHistory()
  }, 'Project archived.')
}
function inventoryChanged() {
  return run(async () => {
    await Promise.all([loadCounts(), loadHistory()])
  })
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <div v-if="!project" class="space-y-5">
      <p v-if="can('construction.view')" class="text-sm text-muted">
        {{ Object.keys(constructionProgress).length }} active construction
        projects
      </p>
      <div class="flex flex-wrap items-end justify-between gap-4">
        <div class="erp-form grid-cols-2">
          <label
            >Search projects<input
              v-model="textFilter"
              placeholder="Name, location, or reference"
          /></label>
          <label
            >Project status<select v-model="statusFilter">
              <option value="">All statuses</option>
              <option
                v-for="status in projectStatuses"
                :key="status"
                :value="status"
              >
                {{ formatLabel(status) }}
              </option>
            </select></label
          >
        </div>
        <button
          v-if="can('projects.create') && !edit"
          class="erp-primary"
          type="button"
          @click="startEdit()"
        >
          Create project
        </button>
      </div>
      <UiCard v-if="!visible.length"
        ><p>
          {{ busy ? 'Loading projects…' : 'No projects match these filters.' }}
        </p></UiCard
      >
      <div v-else class="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
        <article
          v-for="item in visible"
          :key="item.id"
          class="rounded-xl border border-line bg-surface p-5"
        >
          <div class="flex flex-wrap justify-between gap-2">
            <span class="text-sm font-medium text-muted">{{
              item.reference
            }}</span>
            <UiBadge :tone="item.status === 'active' ? 'success' : 'neutral'">{{
              formatLabel(item.status)
            }}</UiBadge>
          </div>
          <h2 class="mt-3 text-lg font-semibold">
            <button
              type="button"
              class="text-left underline-offset-4 hover:underline"
              @click="open(item.id)"
            >
              {{ item.name }}
            </button>
          </h2>
          <p v-if="item.location" class="mt-1 text-sm text-muted">
            {{ item.location }}
          </p>
          <p v-if="constructionProgress[item.id] != null" class="mt-1 text-sm">
            Construction progress {{ constructionProgress[item.id] }}%
          </p>
          <p v-if="!item.confirmed" class="mt-2 text-sm text-muted">
            Pending company confirmation
          </p>
          <dl
            v-if="readsStock && totalsByProject[item.id]"
            class="mt-4 grid grid-cols-3 gap-2 border-t border-line pt-3"
          >
            <div v-for="(label, key) in labels" :key="key">
              <dt class="text-xs text-muted">{{ label }}</dt>
              <dd class="text-lg font-semibold">
                {{ totalsByProject[item.id]?.[key] }}
              </dd>
            </div>
          </dl>
          <button
            v-if="canEditProject(item)"
            class="erp-button mt-4"
            type="button"
            :aria-label="'Edit project ' + item.name"
            :disabled="busy"
            @click="startEdit(item)"
          >
            Edit
          </button>
        </article>
      </div>
    </div>
    <UiCard v-else>
      <button
        type="button"
        class="mb-4 text-sm underline underline-offset-4"
        @click="close"
      >
        Back to portfolio
      </button>
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <p class="text-sm text-muted">{{ project.reference }}</p>
          <h2 class="text-2xl font-semibold">{{ project.name }}</h2>
          <p v-if="project.location" class="mt-1 text-muted">
            {{ project.location }}
          </p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <UiBadge
            :tone="project.status === 'active' ? 'success' : 'neutral'"
            >{{ formatLabel(project.status) }}</UiBadge
          >
          <UiBadge v-if="!project.confirmed" tone="warning"
            >Pending company confirmation</UiBadge
          >
          <button
            v-if="can('construction.view')"
            type="button"
            class="erp-button"
            :aria-pressed="showConstruction"
            @click="showConstruction = !showConstruction"
          >
            {{ showConstruction ? 'Return to inventory' : 'Construction' }}
          </button>
          <button
            v-if="canEditProject(project)"
            class="erp-button"
            type="button"
            :disabled="busy"
            @click="startEdit(project)"
          >
            Edit project
          </button>
          <button
            v-if="
              project.status !== 'archived' &&
              can('projects.archive', 'projects.manage')
            "
            class="erp-button"
            type="button"
            @click="confirmArchive = true"
          >
            Archive project
          </button>
        </div>
      </div>
      <div v-if="confirmArchive" class="mt-4 rounded-lg border border-line p-4">
        <p>
          Archiving locks project and inventory changes. Resolve open
          reservations and allocations before continuing.
        </p>
        <div class="mt-3 flex gap-2">
          <button
            type="button"
            class="erp-primary"
            :disabled="busy"
            @click="archive"
          >
            Confirm archive</button
          ><button
            type="button"
            class="erp-button"
            @click="confirmArchive = false"
          >
            Cancel
          </button>
        </div>
      </div>
      <p v-if="project.description" class="mt-5 whitespace-pre-wrap">
        {{ project.description }}
      </p>
      <dl class="mt-5 grid gap-4 sm:grid-cols-3">
        <div>
          <dt class="text-sm text-muted">Category</dt>
          <dd>{{ project.category || 'Unspecified' }}</dd>
        </div>
        <div>
          <dt class="text-sm text-muted">Project manager</dt>
          <dd>{{ memberName(people, project.manager_id) }}</dd>
        </div>
        <div v-if="project.parent_id">
          <dt class="text-sm text-muted">Parent project</dt>
          <dd>
            <button
              v-if="projects.some((item) => item.id === project?.parent_id)"
              type="button"
              class="underline underline-offset-4"
              @click="open(project.parent_id)"
            >
              {{
                projects.find((item) => item.id === project?.parent_id)?.name
              }}
            </button>
            <span v-else>Unavailable</span>
          </dd>
        </div>
      </dl>
      <div v-if="children.length" class="mt-4">
        <h3 class="text-sm font-semibold">Child developments</h3>
        <ul class="mt-2 flex flex-wrap gap-3">
          <li v-for="child in children" :key="child.id">
            <button type="button" class="erp-button" @click="open(child.id)">
              {{ child.name }}
            </button>
          </li>
        </ul>
      </div>
      <p
        v-if="project.status !== 'active'"
        class="mt-5 rounded-lg bg-canvas p-3 text-sm"
      >
        New reservations and lifecycle advances are paused while this project is
        {{ formatLabel(project.status).toLowerCase() }}.
      </p>
      <dl
        v-if="readsStock && totalsByProject[project.id]"
        class="mt-5 grid grid-cols-3 gap-3"
      >
        <div
          v-for="(label, key) in labels"
          :key="key"
          class="rounded-lg bg-canvas p-3"
        >
          <dt class="text-sm text-muted">{{ label }}</dt>
          <dd class="text-2xl font-semibold">
            {{ totalsByProject[project.id]?.[key] ?? 0 }}
          </dd>
        </div>
      </dl>
    </UiCard>

    <UiCard v-if="edit">
      <h2 class="erp-heading">
        {{ edit.id ? 'Edit project' : 'New project' }}
      </h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="save">
        <label
          >Project name<input
            ref="projectNameInput"
            v-model="edit.name"
            required
            maxlength="160"
        /></label>
        <label
          >Unique reference<input
            v-model="edit.reference"
            required
            maxlength="40"
        /></label>
        <label>Location<input v-model="edit.location" maxlength="180" /></label>
        <label
          >Project category<input v-model="edit.category" maxlength="120"
        /></label>
        <label
          >Parent project<select v-model="edit.parentId">
            <option value="">None</option>
            <option
              v-for="item in projects.filter((entry) => entry.id !== edit?.id)"
              :key="item.id"
              :value="item.id"
            >
              {{ item.name }}
            </option>
          </select></label
        >
        <label
          >Project manager<MemberSelect
            v-model="edit.managerId"
            :members="people"
            optional
        /></label>
        <label
          >Project status<select v-model="edit.status">
            <option value="active">Active</option>
            <option value="inactive">Inactive</option>
            <option value="completed">Completed</option>
          </select></label
        >
        <label class="erp-check"
          ><input v-model="edit.confirmed" type="checkbox" />Company
          confirmed</label
        >
        <label class="sm:col-span-2"
          >Description<textarea
            v-model="edit.description"
            maxlength="4000"
            rows="3"
          />
        </label>
        <div class="flex gap-2 sm:col-span-2">
          <button class="erp-primary" :disabled="busy">Save project</button
          ><button type="button" class="erp-button" @click="edit = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>

    <ConstructionPanel
      v-if="project && showConstruction && can('construction.view')"
      :key="project.id"
      :project="project"
      :members="people"
    />
    <template v-else-if="project">
      <UnitPanel
        v-if="readsStock && totalsByProject[project.id]"
        :key="project.id"
        :project="project"
        :actors="actors"
        @changed="inventoryChanged"
      />
      <InventoryFiles
        :key="project.id"
        :project="project.id"
        :editable="project.status !== 'archived' && can('projects.manage')"
        @changed="inventoryChanged"
      />
      <ActivityHistory :entries="activities" :actors="actors" />
    </template>
  </div>
</template>
