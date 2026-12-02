<script setup lang="ts">
import type { Member } from '#shared/contracts/core'

defineProps<{ members: Member[]; optional?: boolean }>()
const model = defineModel<string>({ required: true })
</script>

<template>
  <select v-model="model" :required="!optional">
    <option value="">{{ optional ? 'None' : 'Select staff' }}</option>
    <option v-for="member in members" :key="member.id" :value="member.id">
      {{ member.display_name }}
    </option>
  </select>
</template>
