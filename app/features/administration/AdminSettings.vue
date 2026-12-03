<script setup lang="ts">
import type {
  AdminTemplate,
  AllocationRule,
  KycType,
  TemplateVersion,
} from '#shared/contracts/administration'
import type { Project } from '#shared/contracts/inventory'
import type { Definition, Member, Version } from '#shared/contracts/core'
import {
  documentKinds,
  templateFields,
} from '#shared/validation/administration'
import {
  formatLabel,
  list,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { inventoryAll } from '~/features/inventory/data'
import MemberSelect from '~/features/core/MemberSelect.vue'
import { adminCommand, adminList } from './data'

const { can } = usePermissions()
const placeholderText = templateFields
  .map((field) => '{{ ' + field + ' }}')
  .join(', ')
const { busy, feedback, run } = useOperation()
const types = ref<KycType[]>([])
const templates = ref<AdminTemplate[]>([])
const versions = ref<TemplateVersion[]>([])
const rules = ref<AllocationRule[]>([])
const projects = ref<Project[]>([])
const workflowVersions = ref<Version[]>([])
const workflows = ref<Definition[]>([])
const members = ref<Member[]>([])
const type = ref<{
  id?: string
  name: string
  required: boolean
  active: boolean
}>()
const template = reactive({
  id: '',
  name: '',
  kind: 'offer_letter' as AdminTemplate['kind'],
  body: '',
  prefix: '',
  yearFormat: 'yyyy',
  padding: 5,
  workflowVersionId: '',
  signatoryId: '',
})
const rule = reactive({
  projectId: '',
  minimumPaidPercent: '',
  requireKyc: false,
  workflowVersionId: '',
})
const workflowName = (row: Version) =>
  (workflows.value.find((item) => item.id === row.definition_id)?.name ??
    'Workflow') +
  ' · v' +
  row.version
async function load() {
  ;[types.value, templates.value, versions.value, rules.value, members.value] =
    await Promise.all([
      adminList('kyc-types'),
      adminList('templates'),
      adminList('versions'),
      adminList('rules'),
      list('directory'),
    ])
  if (
    can(
      'projects.view',
      'projects.manage',
      'inventory.view',
      'inventory.manage',
    )
  )
    projects.value = await inventoryAll('projects')
  if (can('workflows.view', 'workflows.create', 'workflows.manage')) {
    ;[workflowVersions.value, workflows.value] = await Promise.all([
      list('versions'),
      list('definitions'),
    ])
  }
}
onMounted(() => run(load))
function saveType() {
  if (!type.value) return
  const value = type.value
  return run(async () => {
    await adminCommand('type.save', value)
    type.value = undefined
    await load()
  }, 'KYC requirement saved.')
}
function selectTemplate() {
  const row = templates.value.find((item) => item.id === template.id)
  const latest = versions.value
    .filter((item) => item.template_id === template.id)
    .sort((a, b) => b.version - a.version)[0]
  Object.assign(template, {
    name: row?.name ?? '',
    kind: row?.kind ?? 'offer_letter',
    body: latest?.body ?? '',
    prefix: latest?.prefix ?? '',
    yearFormat: latest?.year_format ?? 'yyyy',
    padding: latest?.padding ?? 5,
    workflowVersionId: latest?.workflow_version_id ?? '',
    signatoryId: latest?.signatory_id ?? '',
  })
}
function readTemplate(event: Event) {
  const file = (event.target as HTMLInputElement).files?.[0]
  if (!file) return
  return run(async () => {
    if (file.size > 80000)
      throw new Error('Choose a plain-text template of up to 80 KB.')
    template.body = await file.text()
  })
}
function publish() {
  return run(async () => {
    await adminCommand('template.publish', {
      ...template,
      id: template.id || null,
    })
    template.id = ''
    selectTemplate()
    await load()
  }, 'Approved template version published.')
}
function selectRule() {
  const current = rules.value.find((row) => row.project_id === rule.projectId)
  rule.minimumPaidPercent = current?.minimum_paid_percent ?? ''
  rule.requireKyc = current?.require_kyc ?? false
  rule.workflowVersionId = current?.workflow_version_id ?? ''
}
function saveRule() {
  return run(async () => {
    await adminCommand('rule.save', {
      ...rule,
      workflowVersionId: rule.workflowVersionId || null,
    })
    await load()
  }, 'Allocation rule saved.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard>
      <h2 class="erp-heading">KYC requirements</h2>
      <ul class="mb-4 divide-y divide-line">
        <li
          v-for="row in types"
          :key="row.id"
          class="flex items-center justify-between gap-3 py-3"
        >
          <span
            >{{ row.name }} · {{ row.required ? 'Required' : 'Optional' }} ·
            {{ row.active ? 'Active' : 'Inactive' }}</span
          ><button class="erp-button" type="button" @click="type = { ...row }">
            Edit
          </button>
        </li>
      </ul>
      <button
        v-if="!type"
        class="erp-button"
        type="button"
        @click="type = { name: '', required: true, active: true }"
      >
        Add KYC requirement
      </button>
      <form
        v-if="type"
        class="erp-form sm:grid-cols-3"
        @submit.prevent="saveType"
      >
        <label
          >Requirement name<input v-model="type.name" required maxlength="100"
        /></label>
        <label class="erp-check"
          ><input v-model="type.required" type="checkbox" />Required</label
        >
        <label class="erp-check"
          ><input v-model="type.active" type="checkbox" />Active</label
        >
        <div class="flex gap-2">
          <button class="erp-primary" :disabled="busy">Save requirement</button
          ><button class="erp-button" type="button" @click="type = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Approved document templates</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="publish">
        <label
          >Template<select v-model="template.id" @change="selectTemplate">
            <option value="">New template</option>
            <option v-for="row in templates" :key="row.id" :value="row.id">
              {{ row.name }}
            </option>
          </select></label
        >
        <label v-if="!template.id"
          >Template name<input v-model="template.name" required maxlength="120"
        /></label>
        <label v-if="!template.id"
          >Document category<select v-model="template.kind">
            <option v-for="kind in documentKinds" :key="kind" :value="kind">
              {{ formatLabel(kind) }}
            </option>
          </select></label
        >
        <label
          >Company template (.txt)<input
            type="file"
            accept=".txt,text/plain"
            @change="readTemplate"
        /></label>
        <label class="sm:col-span-2"
          >Approved template text<textarea
            v-model="template.body"
            rows="8"
            maxlength="20000"
            required
          />
        </label>
        <p class="break-words text-sm text-muted sm:col-span-2">
          Placeholders ·
          {{ placeholderText }}
        </p>
        <label
          >Reference prefix<input
            v-model="template.prefix"
            required
            maxlength="16"
        /></label>
        <label
          >Year format<select v-model="template.yearFormat">
            <option value="none">No year</option>
            <option value="yy">Two digits</option>
            <option value="yyyy">Four digits</option>
          </select></label
        >
        <label
          >Sequence padding<input
            v-model.number="template.padding"
            required
            type="number"
            min="1"
            max="12"
        /></label>
        <label
          >Approval workflow<select
            v-model="template.workflowVersionId"
            required
          >
            <option value="">Select published workflow</option>
            <option
              v-for="row in workflowVersions"
              :key="row.id"
              :value="row.id"
            >
              {{ workflowName(row) }}
            </option>
          </select></label
        >
        <label
          >Authorized signatory<MemberSelect
            v-model="template.signatoryId"
            :members="members"
        /></label>
        <button class="erp-primary self-end" :disabled="busy">
          Publish approved template version
        </button>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Company allocation rules</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="saveRule">
        <label
          >Project<select
            v-model="rule.projectId"
            required
            @change="selectRule"
          >
            <option value="">Select a project</option>
            <option
              v-for="project in projects"
              :key="project.id"
              :value="project.id"
            >
              {{ project.name }}
            </option>
          </select></label
        >
        <label
          >Minimum verified payment (%)<input
            v-model="rule.minimumPaidPercent"
            required
            inputmode="decimal"
            maxlength="6"
        /></label>
        <label class="erp-check"
          ><input v-model="rule.requireKyc" type="checkbox" />Require verified
          KYC</label
        >
        <label
          >Allocation workflow<select v-model="rule.workflowVersionId">
            <option value="">Direct authorization</option>
            <option
              v-for="row in workflowVersions"
              :key="row.id"
              :value="row.id"
            >
              {{ workflowName(row) }}
            </option>
          </select></label
        >
        <button class="erp-primary" :disabled="busy">
          Save allocation rule
        </button>
      </form>
    </UiCard>
  </div>
</template>
