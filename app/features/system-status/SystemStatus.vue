<script setup lang="ts">
import type { ApiSuccess } from '#shared/contracts/api'

const { data, status } = await useFetch<ApiSuccess<{ status: 'ready' }>>(
  '/api/v1/health/ready',
  { lazy: true },
)

const isReady = computed(() => data.value?.data.status === 'ready')
const isPending = computed(
  () => status.value === 'pending' || status.value === 'idle',
)
</script>

<template>
  <div class="max-w-2xl">
    <h1 class="mb-8 text-4xl font-semibold tracking-tight sm:text-5xl">
      System status
    </h1>
    <NuxtLink to="/auth/login" class="erp-primary mb-6 inline-flex"
      >Staff sign in</NuxtLink
    >
    <UiCard>
      <div class="flex flex-wrap items-center justify-between gap-4">
        <h2 class="text-lg font-semibold">Database connectivity</h2>
        <UiBadge
          aria-live="polite"
          :tone="isPending ? 'neutral' : isReady ? 'success' : 'warning'"
        >
          {{ isPending ? 'Checking' : isReady ? 'Connected' : 'Unavailable' }}
        </UiBadge>
      </div>
    </UiCard>
  </div>
</template>
