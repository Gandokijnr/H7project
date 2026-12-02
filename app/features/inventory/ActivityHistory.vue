<script setup lang="ts">
import type { Activity } from '#shared/contracts/inventory'
import { formatLabel } from '~/features/core/data'
import { money } from './data'

defineProps<{ entries: Activity[]; actors: Record<string, string> }>()
const labels: Record<string, string> = {
  'project.seed': 'Seeded portfolio project',
  'project.create': 'Project created',
  'project.edit': 'Project edited',
  'project.archive': 'Project archived',
  'unit.create': 'Unit created',
  'unit.edit': 'Unit edited',
  'unit.reserve': 'Reservation opened',
  'unit.cancel': 'Reservation cancelled',
  'unit.expire': 'Reservation expired',
  'unit.status': 'Availability changed',
  'document.upload': 'File uploaded',
}
</script>

<template>
  <UiCard>
    <h2 class="erp-heading">Activity history</h2>
    <p v-if="!entries.length" class="text-sm text-muted">
      No activity recorded.
    </p>
    <ol v-else class="divide-y divide-line">
      <li v-for="entry in entries" :key="entry.id" class="py-3">
        <p class="font-medium">{{ labels[entry.action] ?? entry.action }}</p>
        <p v-if="entry.updated_values?.status" class="text-sm text-muted">
          <template
            v-if="
              entry.previous_values?.status &&
              entry.previous_values.status !== entry.updated_values.status
            "
          >
            {{ formatLabel(String(entry.previous_values.status)) }} →
          </template>
          {{ formatLabel(String(entry.updated_values.status)) }}
        </p>
        <p
          v-if="
            entry.updated_values?.asking_price &&
            entry.previous_values?.asking_price !==
              entry.updated_values.asking_price
          "
          class="text-sm text-muted"
        >
          <template v-if="entry.previous_values?.asking_price"
            >{{ money(String(entry.previous_values.asking_price)) }} →
          </template>
          {{ money(String(entry.updated_values.asking_price)) }}
        </p>
        <p class="text-sm text-muted">
          {{
            entry.actor_id
              ? (actors[entry.actor_id] ?? 'Staff account')
              : 'System'
          }}
          ·
          <time :datetime="entry.created_at">{{
            new Date(entry.created_at).toLocaleString()
          }}</time>
        </p>
      </li>
    </ol>
  </UiCard>
</template>
