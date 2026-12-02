<script setup lang="ts">
import type {
  Department,
  Member,
  Permission,
  Reference,
  Role,
  RoleAssignment,
  RolePermission,
} from '#shared/contracts/core'
import { scopes } from '#shared/validation/core'
import {
  command,
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from './data'
import DepartmentSelect from './DepartmentSelect.vue'
import MemberSelect from './MemberSelect.vue'

defineProps<{ section: string }>()
const { busy, feedback, run } = useOperation()
const { global } = usePermissions()
const roles = ref<Role[]>([])
const permissions = ref<Permission[]>([])
const grants = ref<RolePermission[]>([])
const assignments = ref<RoleAssignment[]>([])
const members = ref<Member[]>([])
const departments = ref<Department[]>([])
const references = ref<Reference[]>([])
const editor = ref<{ id: string | null; name: string; permissions: string[] }>()
const assignment = reactive({
  staffId: '',
  roleId: '',
  scope: 'global',
  scopeId: '',
})
const projects = computed(() => [
  ...new Set(references.value.flatMap((entry) => entry.project_id ?? [])),
])
const groups = computed(() =>
  Object.groupBy(permissions.value, (entry) => entry.code.split('.')[0] ?? ''),
)

async function load() {
  ;[
    roles.value,
    permissions.value,
    grants.value,
    assignments.value,
    members.value,
    departments.value,
    references.value,
  ] = await Promise.all([
    list('roles'),
    list('permissions'),
    list('role-permissions'),
    list('assignments'),
    list('directory'),
    list('departments'),
    list('references'),
  ])
}
onMounted(() => run(load))
function saveRole() {
  const role = editor.value
  if (!role) return
  return run(async () => {
    await command('role.save', role)
    await load()
    editor.value = undefined
  }, 'Role saved.')
}
function assignRole() {
  return run(async () => {
    await command('role.assign', {
      ...assignment,
      scopeId: assignment.scopeId || null,
    })
    await load()
    Object.assign(assignment, {
      staffId: '',
      roleId: '',
      scope: 'global',
      scopeId: '',
    })
  }, 'Role assigned.')
}
function revokeRole(id: string) {
  return run(async () => {
    await command('role.revoke', { id })
    await load()
  }, 'Role assignment removed.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <button
      v-if="global('roles.manage') && !editor"
      class="erp-primary"
      type="button"
      @click="editor = { id: null, name: '', permissions: [] }"
    >
      Create role
    </button>
    <UiCard v-if="editor">
      <h2 class="erp-heading">{{ editor.id ? 'Edit role' : 'New role' }}</h2>
      <form class="erp-form" @submit.prevent="saveRole">
        <label
          >Role name<input v-model="editor.name" required maxlength="120"
        /></label>
        <fieldset
          v-for="(entries, group) in groups"
          :key="group"
          class="rounded-lg border border-line px-4 py-3"
        >
          <legend class="px-2 font-medium">{{ formatLabel(group) }}</legend>
          <div class="grid grid-cols-2 gap-2 sm:grid-cols-4">
            <label
              v-for="permission in entries"
              :key="permission.code"
              class="erp-check"
            >
              <input
                v-model="editor.permissions"
                type="checkbox"
                :value="permission.code"
              />
              {{ formatLabel(permission.code.split('.')[1] ?? '') }}
            </label>
          </div>
        </fieldset>
        <div class="flex gap-2">
          <button class="erp-primary" :disabled="busy">Save role</button>
          <button class="erp-button" type="button" @click="editor = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Roles</h2>
      <ul class="divide-y divide-line">
        <li
          v-for="role in roles"
          :key="role.id"
          class="flex items-center justify-between gap-3 py-3"
        >
          <p class="font-medium">
            {{ role.name }}
            <span class="ml-2 text-sm font-normal text-muted"
              >{{
                grants.filter((grant) => grant.role_id === role.id).length
              }}
              permissions</span
            >
          </p>
          <button
            v-if="global('roles.manage') && !role.system_role"
            class="erp-button"
            type="button"
            @click="
              editor = {
                id: role.id,
                name: role.name,
                permissions: grants
                  .filter((grant) => grant.role_id === role.id)
                  .map((grant) => grant.permission_code),
              }
            "
          >
            Edit
          </button>
        </li>
      </ul>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Role assignments</h2>
      <form
        v-if="global('roles.manage')"
        class="erp-form mb-6 sm:grid-cols-2"
        @submit.prevent="assignRole"
      >
        <label
          >Staff<MemberSelect v-model="assignment.staffId" :members="members"
        /></label>
        <label
          >Role<select v-model="assignment.roleId" required>
            <option value="">Select role</option>
            <option v-for="role in roles" :key="role.id" :value="role.id">
              {{ role.name }}
            </option>
          </select></label
        >
        <label
          >Scope<select
            v-model="assignment.scope"
            @change="assignment.scopeId = ''"
          >
            <option v-for="scope in scopes" :key="scope" :value="scope">
              {{ formatLabel(scope) }}
            </option>
          </select></label
        >
        <label v-if="assignment.scope === 'department'"
          >Department<DepartmentSelect
            v-model="assignment.scopeId"
            :departments="departments"
        /></label>
        <label v-if="assignment.scope === 'project'"
          >Project<select v-model="assignment.scopeId" required>
            <option value="">Select registered project</option>
            <option v-for="project in projects" :key="project" :value="project">
              {{ project }}
            </option>
          </select></label
        >
        <button class="erp-primary sm:col-span-2" :disabled="busy">
          Assign role
        </button>
      </form>
      <p v-if="!assignments.length">
        {{ busy ? 'Loading assignments…' : 'No role assignments are visible.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="item in assignments"
          :key="item.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <p>
            {{ memberName(members, item.staff_id) }} ·
            {{ roles.find((role) => role.id === item.role_id)?.name }} ·
            {{ formatLabel(item.scope) }}
            <span v-if="item.scope_id" class="text-sm text-muted">{{
              departments.find((department) => department.id === item.scope_id)
                ?.name ?? item.scope_id
            }}</span>
          </p>
          <button
            v-if="global('roles.manage')"
            class="erp-button"
            type="button"
            :disabled="busy"
            @click="revokeRole(item.id)"
          >
            Revoke
          </button>
        </li>
      </ul>
    </UiCard>
  </div>
</template>
