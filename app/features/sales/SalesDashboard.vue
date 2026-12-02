<script setup lang="ts">
import type { Dashboard, Inspection, Lead } from '#shared/contracts/sales'
import type { Member } from '#shared/contracts/core'
import { stages } from '#shared/validation/sales'
import { staffRequest } from '~/features/auth/session'
import { formatLabel, memberName, useOperation } from '~/features/core/data'
import { money } from '~/features/inventory/data'
import { salesList } from './data'

const props = defineProps<{ members: Member[]; leads: Lead[] }>()
const emit = defineEmits<{ open: [id: string] }>()
const { run, feedback, busy } = useOperation()
const dashboard = ref<Dashboard>()
const upcoming = ref<Inspection[]>([])
const counts = {
  total: 'Total leads',
  new_leads: 'New leads · 7 days',
  assigned: 'Assigned leads',
  overdue: 'Overdue follow-ups',
  upcoming: 'Upcoming inspections',
  qualified: 'Qualified prospects',
  disqualified: 'Disqualified prospects',
} as const
onMounted(() =>
  run(async () => {
    const [metrics, bookings] = await Promise.all([
      staffRequest<Dashboard>('/api/v1/sales/dashboard'),
      salesList('inspections', { upcoming: '1' }),
    ])
    dashboard.value = metrics
    upcoming.value = bookings
  }),
)
</script>

<template>
  <div class="space-y-5">
    <p v-if="busy || feedback" role="status">
      {{ feedback || 'Loading sales dashboard…' }}
    </p>
    <template v-if="dashboard">
      <dl class="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <div
          v-for="(label, key) in counts"
          :key="key"
          class="rounded-xl border border-line bg-surface p-4"
        >
          <dt class="text-sm text-muted">{{ label }}</dt>
          <dd class="text-2xl font-semibold">{{ dashboard[key] }}</dd>
        </div>
        <div class="rounded-xl border border-line bg-surface p-4">
          <dt class="text-sm text-muted">Weighted forecast (estimated)</dt>
          <dd class="break-all text-xl font-semibold">
            {{ money(dashboard.forecast) }}
          </dd>
        </div>
      </dl>
      <div class="grid gap-5 lg:grid-cols-2">
        <UiCard>
          <h2 class="erp-heading">Sales funnel</h2>
          <div v-for="stage in stages" :key="stage" class="mb-2">
            <div class="flex justify-between text-sm">
              <span>{{ formatLabel(stage) }}</span><span>{{
                dashboard.funnel[stage] ?? 0
              }}</span>
            </div>
            <progress
              class="h-2 w-full accent-accent"
              :aria-label="formatLabel(stage)"
              :value="dashboard.funnel[stage] ?? 0"
              :max="dashboard.total || 1"
            />
          </div>
        </UiCard>
        <UiCard>
          <h2 class="erp-heading">Lead aging by time in stage</h2>
          <dl class="grid grid-cols-3 gap-3">
            <div>
              <dt>0–7 days</dt>
              <dd class="text-xl font-semibold">{{ dashboard.age_0_7 }}</dd>
            </div>
            <div>
              <dt>8–30 days</dt>
              <dd class="text-xl font-semibold">{{ dashboard.age_8_30 }}</dd>
            </div>
            <div>
              <dt>Over 30 days</dt>
              <dd class="text-xl font-semibold">{{ dashboard.age_over_30 }}</dd>
            </div>
          </dl>
          <h3 class="mt-5 font-semibold">Upcoming inspections</h3>
          <p v-if="!upcoming.length" class="text-sm text-muted">
            No upcoming inspections.
          </p>
          <ul v-else class="divide-y divide-line">
            <li
              v-for="inspection in upcoming"
              :key="inspection.id"
              class="py-2 text-sm"
            >
              <button
                type="button"
                class="underline"
                @click="emit('open', inspection.lead_id)"
              >
                {{
                  props.leads.find((lead) => lead.id === inspection.lead_id)
                    ?.full_name ?? 'View lead'
                }}
              </button>
              · {{ new Date(inspection.scheduled_at).toLocaleString() }}
            </li>
          </ul>
        </UiCard>
        <UiCard>
          <h2 class="erp-heading">Lead source performance</h2>
          <p v-if="!dashboard.sources.length" class="text-sm text-muted">
            No lead sources recorded.
          </p>
          <ul v-else class="divide-y divide-line">
            <li
              v-for="source in dashboard.sources"
              :key="source.source"
              class="py-2"
            >
              {{ formatLabel(source.source) }} · {{ source.total }} leads ·
              {{ source.qualified }} qualified
            </li>
          </ul>
        </UiCard>
        <UiCard>
          <h2 class="erp-heading">Sales representative performance</h2>
          <p
            v-if="!dashboard.representatives.length"
            class="text-sm text-muted"
          >
            No assigned leads.
          </p>
          <ul v-else class="divide-y divide-line">
            <li
              v-for="rep in dashboard.representatives"
              :key="rep.representative_id"
              class="py-2"
            >
              {{ memberName(members, rep.representative_id) }} ·
              {{ rep.total }} assigned · {{ rep.qualified }} qualified ·
              {{ rep.overdue }} overdue
            </li>
          </ul>
        </UiCard>
      </div>
    </template>
  </div>
</template>
