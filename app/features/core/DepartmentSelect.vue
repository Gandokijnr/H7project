<script setup lang="ts">
import type { Department } from '#shared/contracts/core'

defineProps<{ departments: Department[]; optional?: boolean }>()
const model = defineModel<string>({ required: true })
</script>

<template>
  <select v-model="model" :required="!optional">
    <option value="">{{ optional ? 'None' : 'Select department' }}</option>
    <option
      v-for="department in departments"
      :key="department.id"
      :value="department.id"
    >
      {{ department.name }}
    </option>
  </select>
</template>
