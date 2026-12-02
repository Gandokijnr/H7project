<script setup lang="ts">
import type { PropertyType } from '#shared/contracts/inventory'
import { useOperation, usePermissions } from '~/features/core/data'
import { inventoryAll, inventoryCommand } from './data'

defineProps<{ section: string }>()
const { global } = usePermissions()
const { run, busy, feedback } = useOperation()
const types = ref<PropertyType[]>([])
const editor = ref<{ id: string | null; name: string; active: boolean }>()
async function load() {
  types.value = await inventoryAll('types')
}
onMounted(() => run(load))
function save() {
  if (!editor.value) return
  const item = editor.value
  return run(async () => {
    await inventoryCommand('type.save', item)
    editor.value = undefined
    await load()
  }, 'Property type saved.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <button
      v-if="global('property_types.manage') && !editor"
      type="button"
      class="erp-primary"
      @click="editor = { id: null, name: '', active: true }"
    >
      Create property type
    </button>
    <UiCard v-if="editor">
      <h2 class="erp-heading">
        {{ editor.id ? 'Edit property type' : 'New property type' }}
      </h2>
      <form class="erp-form max-w-lg" @submit.prevent="save">
        <label
          >Type name<input v-model="editor.name" required maxlength="100"
        /></label>
        <label class="erp-check"
          ><input v-model="editor.active" type="checkbox" />Available for new
          units</label
        >
        <div class="flex gap-2">
          <button class="erp-primary" :disabled="busy">
            Save property type
          </button>
          <button type="button" class="erp-button" @click="editor = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
    <UiCard>
      <p v-if="!types.length">
        {{ busy ? 'Loading property types…' : 'No property types.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="type in types"
          :key="type.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <span class="font-medium">{{ type.name }}</span>
          <div class="flex items-center gap-3">
            <UiBadge :tone="type.active ? 'success' : 'neutral'">{{
              type.active ? 'Active' : 'Inactive'
            }}</UiBadge>
            <button
              v-if="global('property_types.manage')"
              type="button"
              class="erp-button"
              @click="editor = { ...type }"
            >
              Edit
            </button>
          </div>
        </li>
      </ul>
    </UiCard>
  </div>
</template>
