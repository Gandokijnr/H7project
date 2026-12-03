<script setup lang="ts">
import type {
  AuditEvent,
  Department,
  Member,
  Notice,
  Reference,
} from '#shared/contracts/core'
import { useStaffSession } from '~/features/auth/session'
import {
  command,
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from './data'
import DepartmentSelect from './DepartmentSelect.vue'

const props = defineProps<{ section: string }>()
const { busy, feedback, run } = useOperation()
const { global } = usePermissions()
const session = useStaffSession()
const displayName = ref(session.context?.profile.display_name ?? '')
const organizationName = ref('')
const departments = ref<Department[]>([])
const references = ref<Reference[]>([])
const notices = ref<Notice[]>([])
const audit = ref<AuditEvent[]>([])
const members = ref<Member[]>([])
const reference = reactive({
  recordType: '',
  recordId: '',
  departmentId: '',
  projectId: '',
})
const noticeLabels = {
  approval_requested: 'Approval requested',
  workflow_updated: 'Workflow decision recorded',
  lead_assigned: 'Sales lead assigned',
  inspection_reminder: 'Sales inspection reminder',
  finance_due: 'Scheduled payment due',
  finance_receipt: 'Payment receipt ready',
  relations_escalation: 'Client Relations ticket escalated',
  hr_review_reminder: 'HR review or certification reminder',
  task_assigned: 'Task assigned',
}
function noticeDestination(kind: keyof typeof noticeLabels, hasTask: boolean) {
  if (kind === 'hr_review_reminder')
    return { path: '/workspace/hr', label: 'Open Human Resources' }
  if (kind === 'relations_escalation')
    return {
      path: '/workspace/client-relations',
      label: 'Open Client Relations',
    }
  if (kind === 'finance_due' || kind === 'finance_receipt')
    return { path: '/workspace/finance', label: 'Open Finance' }
  if (kind === 'lead_assigned')
    return { path: '/workspace/sales', label: 'Open sales workspace' }
  if (hasTask) return { path: '/workspace/tasks', label: 'Open tasks' }
  if (kind === 'approval_requested')
    return { path: '/workspace/approvals', label: 'Open approval inbox' }
  return { path: '/workspace/workflows', label: 'Open workflows' }
}

async function load() {
  if (props.section === 'notifications')
    notices.value = await list('notifications')
  if (props.section === 'settings') {
    const settings = await list('settings')
    organizationName.value = settings[0]?.organization_name ?? ''
    if (global('settings.manage'))
      [references.value, departments.value] = await Promise.all([
        list('references'),
        list('departments'),
      ])
  }
  if (props.section === 'audit')
    [audit.value, members.value] = await Promise.all([
      list('audit'),
      list('directory'),
    ])
}
onMounted(() => run(load))

function saveProfile() {
  return run(async () => {
    await command('profile.edit', { displayName: displayName.value })
    await session.restore()
  }, 'Profile saved.')
}
function saveSettings() {
  return run(async () => {
    await command('settings.edit', { organizationName: organizationName.value })
    await load()
  }, 'Settings saved.')
}
function registerReference() {
  return run(async () => {
    await command('reference.create', {
      ...reference,
      departmentId: reference.departmentId || null,
      projectId: reference.projectId || null,
    })
    Object.assign(reference, {
      recordType: '',
      recordId: '',
      departmentId: '',
      projectId: '',
    })
    await load()
  }, 'Record reference registered.')
}
function markRead(id: string) {
  return run(async () => {
    await command('notification.read', { id })
    await load()
  }, 'Notification marked as read.')
}
function signOutAll() {
  return run(async () => {
    await session.logout('global')
    await navigateTo('/auth/login')
  })
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <template v-if="section === 'profile'">
      <UiCard>
        <form class="erp-form max-w-xl" @submit.prevent="saveProfile">
          <label
            >Display name<input v-model="displayName" required maxlength="120"
          /></label>
          <button class="erp-primary" :disabled="busy">Save profile</button>
        </form>
      </UiCard>
      <UiCard>
        <h2 class="erp-heading">Sessions</h2>
        <button
          class="erp-button"
          type="button"
          :disabled="busy"
          @click="signOutAll"
        >
          Sign out of all devices
        </button>
      </UiCard>
    </template>
    <template v-else-if="section === 'settings'">
      <UiCard>
        <form class="erp-form max-w-xl" @submit.prevent="saveSettings">
          <label
            >Organization name<input
              v-model="organizationName"
              :readonly="!global('settings.manage')"
              required
              maxlength="120"
          /></label>
          <button
            v-if="global('settings.manage')"
            class="erp-primary"
            :disabled="busy"
          >
            Save settings
          </button>
        </form>
      </UiCard>
      <UiCard v-if="global('settings.manage')">
        <h2 class="erp-heading">Record references</h2>
        <form
          class="erp-form sm:grid-cols-2"
          @submit.prevent="registerReference"
        >
          <label
            >Record type<input
              v-model="reference.recordType"
              required
              pattern="[a-z][a-z0-9_]{0,63}"
              maxlength="64"
          /></label>
          <label
            >Record UUID<input
              v-model="reference.recordId"
              required
              maxlength="36"
          /></label>
          <label
            >Department<DepartmentSelect
              v-model="reference.departmentId"
              :departments="departments"
              optional
          /></label>
          <label
            >Project UUID<input v-model="reference.projectId" maxlength="36"
          /></label>
          <button class="erp-primary sm:col-span-2" :disabled="busy">
            Register reference
          </button>
        </form>
        <ul v-if="references.length" class="mt-5 divide-y divide-line">
          <li
            v-for="entry in references"
            :key="entry.id"
            class="py-2 break-all"
          >
            {{ entry.record_type }} · {{ entry.record_id
            }}<span v-if="entry.project_id" class="block text-sm text-muted"
              >Project · {{ entry.project_id }}</span
            >
          </li>
        </ul>
      </UiCard>
    </template>
    <UiCard v-else-if="section === 'notifications'">
      <p v-if="!notices.length">
        {{ busy ? 'Loading notifications…' : 'You have no notifications.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="notice in notices"
          :key="notice.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <p :class="{ 'font-semibold': !notice.read_at }">
              {{ noticeLabels[notice.kind] }}
            </p>
            <time
              class="block text-sm text-muted"
              :datetime="notice.created_at"
              >{{ new Date(notice.created_at).toLocaleString() }}</time
            >
            <NuxtLink
              :to="noticeDestination(notice.kind, !!notice.task_id).path"
              class="text-sm underline underline-offset-4"
            >
              {{ noticeDestination(notice.kind, !!notice.task_id).label }}
            </NuxtLink>
          </div>
          <button
            v-if="!notice.read_at"
            class="erp-button"
            type="button"
            :disabled="busy"
            @click="markRead(notice.id)"
          >
            Mark as read
          </button>
          <UiBadge v-else tone="neutral">Read</UiBadge>
        </li>
      </ul>
    </UiCard>
    <UiCard v-else>
      <p v-if="!audit.length">
        {{ busy ? 'Loading audit history…' : 'No audit entries are visible.' }}
      </p>
      <ol v-else class="divide-y divide-line">
        <li v-for="event in audit" :key="event.id" class="py-3">
          <details>
            <summary class="cursor-pointer font-medium">
              {{ formatLabel(event.action.replace('.', ' · ')) }}
            </summary>
            <p class="mt-1 text-sm text-muted">
              {{ memberName(members, event.actor_id) }} ·
              <time :datetime="event.created_at">{{
                new Date(event.created_at).toLocaleString()
              }}</time>
            </p>
            <p class="text-sm break-all">
              {{ event.record_type
              }}{{ event.record_id ? ' · ' + event.record_id : '' }}
            </p>
            <p v-if="event.workflow_id" class="text-sm break-all">
              Workflow · {{ event.workflow_id }}
            </p>
            <dl
              v-if="event.previous_values || event.updated_values"
              class="mt-3 grid gap-2 sm:grid-cols-2"
            >
              <div v-if="event.previous_values">
                <dt class="font-medium">Previous</dt>
                <dd>
                  <pre class="overflow-auto rounded bg-canvas p-2 text-xs">{{
                    JSON.stringify(event.previous_values, null, 2)
                  }}</pre>
                </dd>
              </div>
              <div v-if="event.updated_values">
                <dt class="font-medium">Updated</dt>
                <dd>
                  <pre class="overflow-auto rounded bg-canvas p-2 text-xs">{{
                    JSON.stringify(event.updated_values, null, 2)
                  }}</pre>
                </dd>
              </div>
            </dl>
          </details>
        </li>
      </ol>
    </UiCard>
  </div>
</template>
