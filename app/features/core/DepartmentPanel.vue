<script setup lang="ts">
import type { Department, Member } from '#shared/contracts/core'
import { command, list, memberName, useOperation, usePermissions } from './data'
import MemberSelect from './MemberSelect.vue'

defineProps<{ section: string }>()
const { busy, feedback, run } = useOperation()
const { global } = usePermissions()
const departments = ref<Department[]>([])
const members = ref<Member[]>([])
const editor = ref<{ id: string | null; name: string; headId: string }>()
const eligibleHeads = computed(() =>
  members.value.filter((member) => member.department_id === editor.value?.id),
)

async function load() {
  ;[departments.value, members.value] = await Promise.all([
    list('departments'),
    list('directory'),
  ])
}
onMounted(() => run(load))
function save() {
  const current = editor.value
  if (!current) return
  return run(async () => {
    await command('department.save', {
      ...current,
      headId: current.headId || null,
    })
    await load()
    editor.value = undefined
  }, 'Department saved.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <button
      v-if="global('departments.manage') && !editor"
      type="button"
      class="erp-primary"
      @click="editor = { id: null, name: '', headId: '' }"
    >
      Create department
    </button>
    <UiCard v-if="editor">
      <h2 class="erp-heading">
        {{ editor.id ? 'Edit department' : 'New department' }}
      </h2>
      <form class="erp-form max-w-xl" @submit.prevent="save">
        <label
          >Name<input v-model="editor.name" required maxlength="120"
        /></label>
        <label v-if="editor.id"
          >Department head<MemberSelect
            v-model="editor.headId"
            :members="eligibleHeads"
            optional
        /></label>
        <div class="flex gap-2">
          <button class="erp-primary" :disabled="busy">Save department</button>
          <button type="button" class="erp-button" @click="editor = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
    <UiCard>
      <p v-if="!departments.length">
        {{ busy ? 'Loading departments…' : 'No departments are visible.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="department in departments"
          :key="department.id"
          class="flex items-center justify-between gap-3 py-3"
        >
          <div>
            <p class="font-medium">{{ department.name }}</p>
            <p class="text-sm text-muted">
              Head · {{ memberName(members, department.head_id) }}
            </p>
          </div>
          <button
            v-if="global('departments.manage')"
            type="button"
            class="erp-button"
            @click="
              editor = {
                id: department.id,
                name: department.name,
                headId: department.head_id ?? '',
              }
            "
          >
            Edit
          </button>
        </li>
      </ul>
    </UiCard>
  </div>
</template>
