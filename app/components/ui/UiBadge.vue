<script setup lang="ts">
defineProps<{ tone: 'neutral' | 'success' | 'warning' }>()
</script>

<template>
  <span
    :class="{
      'bg-canvas text-muted': tone === 'neutral',
      'bg-emerald-50 text-emerald-900': tone === 'success',
      'bg-amber-50 text-amber-950': tone === 'warning',
    }"
    class="inline-flex rounded-full px-3 py-1 text-sm font-medium"
  >
    <slot />
  </span>
</template>
