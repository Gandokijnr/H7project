<script setup lang="ts">
import type { Department, Member, Version } from '#shared/contracts/core'
import type {
  RelationsCategory,
  RelationsRule,
} from '#shared/contracts/relations'
import type { RelationsAction } from '#shared/validation/relations'
import { priorities } from '#shared/validation/core'
import {
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import DepartmentSelect from '~/features/core/DepartmentSelect.vue'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { relationsCommand } from './data'

const props = defineProps<{
  categories: RelationsCategory[]
  rules: RelationsRule[]
  departments: Department[]
  members: Member[]
  refresh: () => Promise<void>
}>()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const versions = ref<Version[]>([])
const category = ref('')
const questionnaire = reactive({
  name: '',
  ratingPrompt: '',
  feedbackPrompt: '',
})
const rule = reactive({
  deadline: 'resolution',
  priority: '',
  categoryId: '',
  departmentId: '',
  staffId: '',
  versionId: '',
})
onMounted(() => {
  if (can('workflows.view', 'workflows.create', 'workflows.manage'))
    return run(async () => {
      versions.value = await list('versions')
    })
})
function save(action: RelationsAction, body: object, reset?: () => void) {
  return run(async () => {
    await relationsCommand(action, body)
    reset?.()
    await props.refresh()
  }, 'Configuration saved.')
}
function saveRule() {
  return save('rule.create', {
    ...rule,
    priority: rule.priority || null,
    categoryId: rule.categoryId || null,
    departmentId: rule.departmentId || null,
    versionId: rule.versionId || null,
  })
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard>
      <h2 class="erp-heading">Ticket and communication categories</h2>
      <ul class="mb-4 flex flex-wrap gap-3">
        <li v-for="item in categories" :key="item.id">{{ item.name }}</li>
      </ul>
      <form
        class="erp-form sm:grid-cols-[1fr_auto]"
        @submit.prevent="
          save('category.create', { name: category }, () => {
            category = ''
          })
        "
      >
        <label
          >New category<input v-model="category" required maxlength="120"
        /></label>
        <button class="erp-primary self-end" :disabled="busy">
          Add category
        </button>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Deadline escalation rules</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="saveRule">
        <label
          >Missed deadline<select v-model="rule.deadline">
            <option value="response">Response</option>
            <option value="resolution">Resolution</option>
          </select></label
        >
        <label
          >Priority<select v-model="rule.priority">
            <option value="">Any priority</option>
            <option v-for="value in priorities" :key="value" :value="value">
              {{ formatLabel(value) }}
            </option>
          </select></label
        >
        <label
          >Category<select v-model="rule.categoryId">
            <option value="">Any category</option>
            <option v-for="item in categories" :key="item.id" :value="item.id">
              {{ item.name }}
            </option>
          </select></label
        >
        <label
          >Responsible department<DepartmentSelect
            v-model="rule.departmentId"
            :departments="departments"
            optional
        /></label>
        <label
          >Supervisor<MemberSelect v-model="rule.staffId" :members="members"
        /></label>
        <label v-if="versions.length"
          >Manual escalation workflow<select v-model="rule.versionId">
            <option value="">Notification only</option>
            <option
              v-for="(version, index) in versions"
              :key="version.id"
              :value="version.id"
            >
              Published version {{ version.version }} · {{ index + 1 }}
            </option>
          </select></label
        >
        <button class="erp-primary" :disabled="busy">
          Add escalation rule
        </button>
      </form>
      <ul class="mt-4 divide-y divide-line">
        <li
          v-for="item in rules"
          :key="item.id"
          class="flex flex-wrap items-center justify-between gap-3 py-2"
        >
          <span
            >{{ formatLabel(item.deadline) }} ·
            {{ item.priority ? formatLabel(item.priority) : 'Any priority' }} ·
            {{ memberName(members, item.supervisor_id) }}</span
          >
          <button
            v-if="item.active"
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="save('rule.disable', { id: item.id })"
          >
            Disable rule
          </button>
          <span v-else>Disabled</span>
        </li>
      </ul>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Satisfaction questionnaires</h2>
      <form
        class="erp-form"
        @submit.prevent="
          save('questionnaire.create', questionnaire, () => {
            questionnaire.name = ''
            questionnaire.ratingPrompt = ''
            questionnaire.feedbackPrompt = ''
          })
        "
      >
        <label
          >Questionnaire name<input
            v-model="questionnaire.name"
            maxlength="120"
            required
        /></label>
        <label
          >Rating question<input
            v-model="questionnaire.ratingPrompt"
            maxlength="500"
            required
        /></label>
        <label
          >Feedback question<input
            v-model="questionnaire.feedbackPrompt"
            maxlength="500"
            required
        /></label>
        <button class="erp-primary" :disabled="busy">
          Publish questionnaire
        </button>
      </form>
    </UiCard>
  </div>
</template>
