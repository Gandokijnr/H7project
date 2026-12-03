<script setup lang="ts">
import type { StaffOverview } from '#shared/contracts/reporting'
import { staffRequest } from '~/features/auth/session'
import { formatLabel, useOperation } from '~/features/core/data'

const { busy, feedback, run } = useOperation()
const overview = ref<StaffOverview>()
onMounted(() =>
  run(async () => {
    overview.value = await staffRequest<StaffOverview>('/api/v1/reporting/me')
  }),
)
const panels = computed(() => {
  if (!overview.value) return []
  const { tasks, approvals, notifications, leads, tickets, kpis } =
    overview.value
  return [
    {
      title: 'Assigned tasks',
      link: 'tasks',
      rows: tasks.map((r) => ({
        label: r.title,
        detail: r.due_on ? 'Due ' + r.due_on : '',
        key: r.id,
      })),
    },
    {
      title: 'Pending approvals',
      link: 'approvals',
      rows: approvals.map((r) => ({
        label: r.title,
        detail: r.approval_due_at ? 'Due ' + watan(r.approval_due_at) : '',
        key: r.id,
      })),
    },
    {
      title: 'Unread notifications',
      link: 'notifications',
      rows: notifications.map((r) => ({
        label: formatLabel(r.kind),
        detail: watan(r.created_at),
        key: r.id,
      })),
    },
    {
      title: 'Assigned sales leads',
      link: 'sales',
      rows: leads.map((r) => ({
        label: r.full_name,
        detail: r.follow_up_at ? 'Follow-up ' + watan(r.follow_up_at) : '',
        key: r.id,
      })),
    },
    {
      title: 'Assigned client tickets',
      link: 'client-relations',
      rows: tickets.map((r) => ({
        label: r.reference,
        detail: 'Due ' + watan(r.resolution_due_at),
        key: r.id,
      })),
    },
    {
      title: 'Approved personal KPIs',
      link: 'hr',
      rows: kpis.map((r, i) => ({
        label: 'Period ending ' + r.ends_on,
        detail:
          (r.actual_value ?? '—') +
          ' / ' +
          (r.target_value ?? '—') +
          ' ' +
          (r.measure_unit ?? ''),
        key: String(i),
      })),
    },
  ].filter(
    (panel) =>
      panel.rows.length ||
      ['tasks', 'approvals', 'notifications'].includes(panel.link),
  )
})
function watan(date: string) {
  return new Date(date).toLocaleString('en-NG', { timeZone: 'Africa/Lagos' })
}
</script>

<template>
  <p v-if="feedback" role="status">{{ feedback }}</p>
  <p v-else-if="busy" role="status">Loading your work…</p>
  <div v-else class="grid gap-5 lg:grid-cols-2">
    <section
      v-for="panel in panels"
      :key="panel.title"
      class="rounded-xl border border-gray-200 bg-white p-4"
    >
      <div class="mb-3 flex justify-between gap-3">
        <h2 class="text-lg font-semibold">{{ panel.title }}</h2>
        <NuxtLink
          :to="'/workspace/' + panel.link"
          class="text-sm text-emerald-800 underline"
          >View all</NuxtLink
        >
      </div>
      <p v-if="!panel.rows.length" class="text-sm text-gray-600">
        Nothing to show.
      </p>
      <ul v-else class="divide-y divide-gray-100">
        <li
          v-for="row in panel.rows"
          :key="row.key"
          class="flex flex-wrap justify-between gap-2 py-2 text-sm"
        >
          <span>{{ row.label }}</span><span class="text-gray-600">{{
            row.detail
          }}</span>
        </li>
      </ul>
    </section>
  </div>
</template>
