<script setup lang="ts">
import type {
  Comment,
  Member,
  Reference,
  Task,
  Workflow,
} from '#shared/contracts/core'
import { priorities } from '#shared/validation/core'
import { useStaffSession } from '~/features/auth/session'
import {
  command,
  formatLabel,
  list,
  memberName,
  useOperation,
  usePermissions,
} from './data'
import MemberSelect from './MemberSelect.vue'

defineProps<{ section: string }>()
const route = useRoute()
const session = useStaffSession()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const tasks = ref<Task[]>([])
const members = ref<Member[]>([])
const workflows = ref<Workflow[]>([])
const references = ref<Reference[]>([])
const selected = ref('')
const showAll = ref(false)
const comments = ref<Comment[]>([])
const comment = ref('')
const editing = ref(false)
const input = reactive({
  title: '',
  assigneeId: '',
  priority: 'normal' as Task['priority'],
  dueOn: '',
  referenceId: '',
  workflowId: '',
})
const task = computed(() =>
  tasks.value.find((entry) => entry.id === selected.value),
)
const visibleTasks = computed(() =>
  tasks.value.filter(
    (entry) =>
      showAll.value || entry.assignee_id === session.context?.profile.id,
  ),
)
const nextStates = computed(() => {
  if (task.value?.status === 'open') return ['in_progress', 'completed']
  if (task.value?.status === 'in_progress') return ['open', 'completed']
  return []
})

async function load() {
  ;[tasks.value, members.value] = await Promise.all([
    list('tasks'),
    list('directory'),
  ])
  if (can('tasks.create'))
    [workflows.value, references.value] = await Promise.all([
      list('workflows'),
      list('references'),
    ])
}
onMounted(() =>
  run(async () => {
    await load()
    const requested = route.query.task
    if (
      typeof requested === 'string' &&
      tasks.value.some((task) => task.id === requested)
    ) {
      showAll.value = true
      await selectTask(requested)
    }
  }),
)

async function selectTask(id: string) {
  comments.value = await list('comments', id)
  selected.value = id
  comment.value = ''
}
function inspect(id: string) {
  return run(() => selectTask(id))
}
function resetEditor() {
  editing.value = false
  Object.assign(input, {
    title: '',
    assigneeId: '',
    priority: 'normal',
    dueOn: '',
    referenceId: '',
    workflowId: '',
  })
}
function edit() {
  if (!task.value) return
  const current = task.value
  editing.value = true
  Object.assign(input, {
    title: current.title,
    assigneeId: current.assignee_id,
    priority: current.priority,
    dueOn: current.due_on ?? '',
  })
}
function save() {
  return run(
    async () => {
      const details = {
        title: input.title,
        assigneeId: input.assigneeId,
        priority: input.priority,
        dueOn: input.dueOn || null,
      }
      if (editing.value)
        await command('task.edit', { id: selected.value, ...details })
      else
        await command('task.create', {
          ...details,
          workflowId: input.workflowId || null,
          referenceId: input.referenceId || null,
        })
      resetEditor()
      showAll.value = true
      await load()
    },
    editing.value ? 'Task saved.' : 'Task assigned.',
  )
}
function updateStatus(status?: string) {
  return run(async () => {
    await command(status ? 'task.status' : 'task.archive', {
      id: selected.value,
      status,
    })
    await load()
  }, 'Task status updated.')
}
function addComment() {
  return run(async () => {
    await command('task.comment', { id: selected.value, body: comment.value })
    comment.value = ''
    comments.value = await list('comments', selected.value)
  }, 'Comment added.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard v-if="editing || can('tasks.create')">
      <h2 class="erp-heading">{{ editing ? 'Edit task' : 'Assign a task' }}</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="save">
        <label
          >Task title<input v-model="input.title" required maxlength="160"
        /></label>
        <label
          >Assignee<MemberSelect v-model="input.assigneeId" :members="members"
        /></label>
        <label
          >Priority<select v-model="input.priority">
            <option
              v-for="priority in priorities"
              :key="priority"
              :value="priority"
            >
              {{ formatLabel(priority) }}
            </option>
          </select></label
        >
        <label>Due date<input v-model="input.dueOn" type="date" /></label>
        <label v-if="!editing && workflows.length"
          >Related workflow<select
            v-model="input.workflowId"
            @change="input.referenceId = ''"
          >
            <option value="">None</option>
            <option
              v-for="workflow in workflows"
              :key="workflow.id"
              :value="workflow.id"
            >
              {{ workflow.title }}
            </option>
          </select></label
        >
        <label v-if="!editing && !input.workflowId && references.length"
          >Related record<select v-model="input.referenceId">
            <option value="">None</option>
            <option
              v-for="reference in references"
              :key="reference.id"
              :value="reference.id"
            >
              {{ reference.record_type }} · {{ reference.record_id }}
            </option>
          </select></label
        >
        <div class="flex gap-2 sm:col-span-2">
          <button class="erp-primary" :disabled="busy">
            {{ editing ? 'Save task' : 'Assign task' }}
          </button>
          <button
            v-if="editing"
            type="button"
            class="erp-button"
            @click="resetEditor"
          >
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
    <UiCard>
      <div class="mb-3 flex flex-wrap items-center justify-between gap-3">
        <h2 class="text-lg font-semibold">
          {{ showAll ? 'Visible tasks' : 'My tasks' }}
        </h2>
        <label class="erp-check"
          ><input v-model="showAll" type="checkbox" />Show all visible
          tasks</label
        >
      </div>
      <p v-if="!visibleTasks.length">
        {{ busy ? 'Loading tasks…' : 'There are no tasks to display.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="entry in visibleTasks"
          :key="entry.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <button
              class="text-left font-medium underline underline-offset-4"
              type="button"
              @click="inspect(entry.id)"
            >
              {{ entry.title }}
            </button>
            <p class="text-sm text-muted">
              {{ memberName(members, entry.assignee_id) }} ·
              {{ formatLabel(entry.priority)
              }}{{ entry.due_on ? ' · Due ' + entry.due_on : '' }}
            </p>
          </div>
          <UiBadge
            :tone="entry.status === 'completed' ? 'success' : 'neutral'"
            >{{ formatLabel(entry.status) }}</UiBadge
          >
        </li>
      </ul>
    </UiCard>
    <UiCard v-if="task">
      <h2 class="erp-heading">{{ task.title }}</h2>
      <div class="mb-5 flex flex-wrap gap-2">
        <button
          v-if="task.status !== 'archived' && can('tasks.manage')"
          type="button"
          class="erp-button"
          @click="edit"
        >
          Edit task
        </button>
        <template v-if="can('tasks.edit')">
          <button
            v-for="status in nextStates"
            :key="status"
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="updateStatus(status)"
          >
            {{
              status === 'completed'
                ? 'Mark complete'
                : 'Set ' + formatLabel(status).toLowerCase()
            }}
          </button>
        </template>
        <button
          v-if="task.status === 'completed' && can('tasks.archive')"
          type="button"
          class="erp-button"
          :disabled="busy"
          @click="updateStatus()"
        >
          Archive task
        </button>
      </div>
      <h3 class="mb-3 font-semibold">Comments</h3>
      <p v-if="!comments.length" class="mb-3 text-sm text-muted">
        No comments yet.
      </p>
      <ul v-else class="mb-5 divide-y divide-line">
        <li v-for="entry in comments" :key="entry.id" class="py-2">
          <p class="text-sm text-muted">
            {{ memberName(members, entry.author_id) }} ·
            <time :datetime="entry.created_at">{{
              new Date(entry.created_at).toLocaleString()
            }}</time>
          </p>
          <p class="break-words whitespace-pre-wrap">{{ entry.body }}</p>
        </li>
      </ul>
      <form
        v-if="task.status !== 'archived' && can('tasks.edit')"
        class="erp-form"
        @submit.prevent="addComment"
      >
        <label
          >Add a comment<textarea
            v-model="comment"
            required
            maxlength="4000"
            rows="3"
          ></textarea>
        </label>
        <button class="erp-primary" :disabled="busy">Post comment</button>
      </form>
    </UiCard>
  </div>
</template>
