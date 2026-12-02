<script setup lang="ts">
import type { Criterion, Probability } from '#shared/contracts/sales'
import type { Definition, Version } from '#shared/contracts/core'
import {
  formatLabel,
  list,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { salesCommand, salesList } from './data'

const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const criteria = ref<Criterion[]>([])
const definitions = ref<Definition[]>([])
const versions = ref<Version[]>([])
const probabilities = ref<Probability[]>([])
const threshold = ref(70)
const versionId = ref('')
const editor = ref<{
  id?: string
  name: string
  points: number
  active: boolean
}>()
async function load() {
  const [rules, settings, forecast] = await Promise.all([
    salesList('criteria'),
    salesList('settings'),
    salesList('probabilities'),
  ])
  criteria.value = rules
  probabilities.value = forecast
  threshold.value = settings[0]?.qualification_threshold ?? 70
  versionId.value = settings[0]?.offer_version_id ?? ''
  if (can('workflows.create', 'workflows.manage', 'workflows.view')) {
    ;[definitions.value, versions.value] = await Promise.all([
      list('definitions'),
      list('versions'),
    ])
  }
}
onMounted(() => run(load))
function saveCriteria() {
  const current = editor.value
  if (!current) return
  return run(async () => {
    await salesCommand('criteria.save', current)
    editor.value = undefined
    await load()
  }, 'Criterion saved.')
}
function saveSettings() {
  return run(async () => {
    await salesCommand('settings.save', {
      threshold: threshold.value,
      versionId: versionId.value || null,
    })
    await load()
  }, 'Settings saved.')
}
function saveForecast(row: Probability) {
  return run(async () => {
    await salesCommand('forecast.save', row)
    await load()
  }, 'Forecast probability saved.')
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard>
      <h2 class="erp-heading">Qualification and offer approval</h2>
      <form class="erp-form sm:grid-cols-2" @submit.prevent="saveSettings">
        <label
          >Qualification threshold<input
            v-model.number="threshold"
            type="number"
            min="1"
            max="10000"
            required
        /></label>
        <label
          >Published offer workflow<select v-model="versionId">
            <option value="">None</option>
            <option
              v-for="version in versions"
              :key="version.id"
              :value="version.id"
            >
              {{
                definitions.find(
                  (definition) => definition.id === version.definition_id,
                )?.name
              }}
              · v{{ version.version }}
            </option>
          </select></label
        >
        <button class="erp-primary" :disabled="busy">Save settings</button>
      </form>
      <ul class="my-4 divide-y divide-line">
        <li
          v-for="criterion in criteria"
          :key="criterion.id"
          class="flex justify-between gap-3 py-2"
        >
          <span
            >{{ criterion.name }} · {{ criterion.points }} points{{
              criterion.active ? '' : ' · Inactive'
            }}</span
          >
          <button
            class="erp-button"
            type="button"
            @click="editor = { ...criterion }"
          >
            Edit
          </button>
        </li>
      </ul>
      <button
        v-if="!editor"
        class="erp-button"
        type="button"
        @click="editor = { name: '', points: 10, active: true }"
      >
        Add criterion
      </button>
      <form
        v-if="editor"
        class="erp-form sm:grid-cols-3"
        @submit.prevent="saveCriteria"
      >
        <label
          >Name<input v-model="editor.name" maxlength="120" required
        /></label>
        <label
          >Points<input
            v-model.number="editor.points"
            type="number"
            min="1"
            max="100"
            required
        /></label>
        <label class="erp-check"
          ><input v-model="editor.active" type="checkbox" />Active</label
        >
        <button class="erp-primary" :disabled="busy">Save criterion</button>
        <button class="erp-button" type="button" @click="editor = undefined">
          Cancel
        </button>
      </form>
    </UiCard>
    <UiCard>
      <h2 class="erp-heading">Forecast probabilities</h2>
      <form
        v-for="row in probabilities"
        :key="row.stage"
        class="erp-form mb-3 grid-cols-[minmax(0,1fr)_auto]"
        @submit.prevent="saveForecast(row)"
      >
        <label
          >{{ formatLabel(row.stage) }} (%)<input
            v-model.number="row.probability"
            type="number"
            min="0"
            max="100"
            required
        /></label>
        <button class="erp-button self-end" :disabled="busy">
          Save probability
        </button>
      </form>
    </UiCard>
  </div>
</template>
