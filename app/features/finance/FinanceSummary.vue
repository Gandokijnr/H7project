<script setup lang="ts">
import type { Balance } from '#shared/contracts/finance'
import { financeAccess } from '#shared/validation/finance'
import { useOperation, usePermissions } from '~/features/core/data'
import { money } from '~/features/inventory/data'
import { financeList } from './data'

const props = defineProps<{ customer?: string; unit?: string }>()
const { can } = usePermissions()
const { feedback, run } = useOperation()
const entries = ref<Balance[]>([])
onMounted(() => {
  if (can(...financeAccess))
    void run(async () => {
      const filters: Record<string, string> = {}
      if (props.customer) filters.customer = props.customer
      if (props.unit) filters.unit = props.unit
      if (Object.keys(filters).length)
        entries.value = await financeList('balances', filters)
    })
})
</script>

<template>
  <UiCard v-if="entries.length || feedback">
    <h2 class="erp-heading">Finance summary</h2>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <ul v-else class="divide-y divide-line">
      <li v-for="entry in entries" :key="entry.id" class="py-3">
        <NuxtLink
          :to="{ path: '/workspace/finance', query: { purchase: entry.id } }"
          class="font-semibold underline underline-offset-4"
          >{{ entry.snapshot.project }} · {{ entry.snapshot.unit }}</NuxtLink
        >
        <p class="text-sm text-muted">
          Contracted {{ money(entry.contracted) }} · Verified
          {{ money(entry.verified) }} · Outstanding
          {{ money(entry.outstanding) }}
        </p>
      </li>
    </ul>
  </UiCard>
</template>
