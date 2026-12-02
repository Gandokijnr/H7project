<script setup lang="ts">
import type { FinanceResources } from '#shared/contracts/finance'
import type { Definition, Version } from '#shared/contracts/core'
import { list, useOperation, usePermissions } from '~/features/core/data'
import { financeCommand, financeList } from './data'

const { busy, feedback, run } = useOperation()
const { can } = usePermissions()
const methods = ref<FinanceResources['methods'][]>([])
const versions = ref<Version[]>([])
const definitions = ref<Definition[]>([])
const workflows = reactive({ contractVersionId: '', paymentVersionId: '' })
const method = ref<{ id?: string; name: string; active: boolean }>()
async function load() {
  const [settings, choices] = await Promise.all([
    financeList('settings'),
    financeList('methods'),
  ])
  methods.value = choices
  workflows.contractVersionId = settings[0]?.contract_version_id ?? ''
  workflows.paymentVersionId = settings[0]?.payment_version_id ?? ''
  if (can('workflows.view', 'workflows.manage', 'workflows.create')) {
    ;[versions.value, definitions.value] = await Promise.all([
      list('versions'),
      list('definitions'),
    ])
  }
}
onMounted(() => run(load))
function saveWorkflows() {
  return run(async () => {
    await financeCommand('settings.save', {
      contractVersionId: workflows.contractVersionId || null,
      paymentVersionId: workflows.paymentVersionId || null,
    })
    await load()
  }, 'Finance approval settings saved.')
}
function saveMethod() {
  if (!method.value) return
  const row = method.value
  return run(async () => {
    await financeCommand('method.save', row)
    method.value = undefined
    await load()
  }, 'Payment method saved.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard>
      <h2 class="erp-heading">Approval workflows</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="saveWorkflows">
        <label
          >Contract and discount approval<select
            v-model="workflows.contractVersionId"
          >
            <option value="">Select a published workflow</option>
            <option
              v-for="version in versions"
              :key="version.id"
              :value="version.id"
            >
              {{
                definitions.find((d) => d.id === version.definition_id)?.name
              }}
              · v{{ version.version }}
            </option>
          </select></label
        >
        <label
          >Payment and adjustment verification<select
            v-model="workflows.paymentVersionId"
          >
            <option value="">Select a published workflow</option>
            <option
              v-for="version in versions"
              :key="version.id"
              :value="version.id"
            >
              {{
                definitions.find((d) => d.id === version.definition_id)?.name
              }}
              · v{{ version.version }}
            </option>
          </select></label
        >
        <button class="erp-primary" :disabled="busy">
          Save approval settings
        </button>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Approved payment methods</h2>
      <ul class="mb-4 divide-y divide-line">
        <li
          v-for="row in methods"
          :key="row.id"
          class="flex justify-between gap-3 py-2"
        >
          <p>{{ row.name }} · {{ row.active ? 'Active' : 'Inactive' }}</p>
          <button type="button" class="erp-button" @click="method = { ...row }">
            Edit
          </button>
        </li>
      </ul>
      <button
        v-if="!method"
        type="button"
        class="erp-button"
        @click="method = { name: '', active: true }"
      >
        Add payment method
      </button>
      <form
        v-if="method"
        class="erp-form sm:grid-cols-2"
        @submit.prevent="saveMethod"
      >
        <label
          >Name<input v-model="method.name" required maxlength="100"
        /></label>
        <label class="erp-check"
          ><input v-model="method.active" type="checkbox" />Enabled for new
          payments</label
        >
        <div class="flex gap-2">
          <button class="erp-primary" :disabled="busy">Save method</button
          ><button type="button" class="erp-button" @click="method = undefined">
            Cancel
          </button>
        </div>
      </form>
    </UiCard>
  </div>
</template>
