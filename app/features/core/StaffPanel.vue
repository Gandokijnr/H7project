<script setup lang="ts">
import type { Department, Staff } from '#shared/contracts/core'
import { staffRequest } from '~/features/auth/session'
import { command, list, memberName, useOperation, usePermissions } from './data'
import DepartmentSelect from './DepartmentSelect.vue'
import MemberSelect from './MemberSelect.vue'

defineProps<{ section: string }>()
const { global } = usePermissions()
const { busy, feedback, run } = useOperation()
const staff = ref<Staff[]>([])
const departments = ref<Department[]>([])
const invite = reactive({ email: '', displayName: '', departmentId: '' })
const edit = ref<{
  id: string
  displayName: string
  departmentId: string
  managerId: string
  active: boolean
}>()
const departmentName = (id: string | null) =>
  departments.value.find((department) => department.id === id)?.name ??
  'Unassigned'

async function load() {
  ;[staff.value, departments.value] = await Promise.all([
    list('staff'),
    list('departments'),
  ])
}
onMounted(() => run(load))

function select(staffMember: Staff) {
  edit.value = {
    id: staffMember.id,
    displayName: staffMember.display_name,
    departmentId: staffMember.department_id ?? '',
    managerId: staffMember.manager_id ?? '',
    active: staffMember.active,
  }
}
function sendInvite() {
  return run(async () => {
    await staffRequest('/api/v1/auth/invitations', {
      method: 'POST',
      body: { ...invite, departmentId: invite.departmentId || null },
    })
    Object.assign(invite, { email: '', displayName: '', departmentId: '' })
  }, 'Invitation sent.')
}
function saveStaff() {
  const member = edit.value
  if (!member) return
  return run(async () => {
    await command('staff.edit', {
      ...member,
      departmentId: member.departmentId || null,
      managerId: member.managerId || null,
    })
    await load()
    edit.value = undefined
  }, 'Staff profile updated.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard v-if="global('staff.manage')">
      <h2 class="erp-heading">Invite staff</h2>
      <form class="erp-form sm:grid-cols-3" @submit.prevent="sendInvite">
        <label
          >Full name<input
            v-model="invite.displayName"
            required
            maxlength="120"
        /></label>
        <label
          >Work email<input
            v-model="invite.email"
            type="email"
            required
            maxlength="254"
        /></label>
        <label
          >Department<DepartmentSelect
            v-model="invite.departmentId"
            :departments="departments"
            optional
        /></label>
        <button class="erp-primary sm:col-span-3" :disabled="busy">
          Send invitation
        </button>
      </form>
    </UiCard>
    <UiCard v-if="edit">
      <h2 class="erp-heading">Edit staff profile</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="saveStaff">
        <label
          >Full name<input v-model="edit.displayName" required maxlength="120"
        /></label>
        <label
          >Department<DepartmentSelect
            v-model="edit.departmentId"
            :departments="departments"
            optional
        /></label>
        <label
          >Reports to<MemberSelect
            v-model="edit.managerId"
            :members="staff.filter((person) => person.id !== edit?.id)"
            optional
        /></label>
        <label class="erp-check"
          ><input v-model="edit.active" type="checkbox" />Active account</label
        >
        <div class="flex flex-wrap gap-2 sm:col-span-2">
          <button class="erp-primary" :disabled="busy">
            Save staff profile
          </button>
          <button type="button" class="erp-button" @click="edit = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Staff directory</h2>
      <p v-if="!staff.length">
        {{ busy ? 'Loading staff…' : 'No staff profiles are visible.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="person in staff"
          :key="person.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <p class="font-medium">{{ person.display_name }}</p>
            <p class="text-sm text-muted">
              {{ departmentName(person.department_id) }} · Reports to
              {{ memberName(staff, person.manager_id) }}
            </p>
          </div>
          <div class="flex items-center gap-3">
            <UiBadge :tone="person.active ? 'success' : 'neutral'">{{
              person.active ? 'Active' : 'Inactive'
            }}</UiBadge>
            <button
              v-if="global('staff.manage')"
              type="button"
              class="erp-button"
              @click="select(person)"
            >
              Edit
            </button>
          </div>
        </li>
      </ul>
    </UiCard>
  </div>
</template>
