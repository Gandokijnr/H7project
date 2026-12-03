<script setup lang="ts">
import { staffRequest } from '~/features/auth/session'
import { formatLabel, useOperation } from '~/features/core/data'
interface Rule {
  kind: string
  channel: string
  enabled: boolean
  template: string
  subject: string
  delay_minutes: number
  representative_id: string | null
}
interface Status {
  lastRun: string | null
  rules: Rule[]
  providers: Record<string, boolean>
  counts: Record<string, number> | null
  jobs: {
    id: string
    channel: string
    kind: string
    state: string
    attempts: number
    created_at: string
    error_code: string | null
    delivery_status: string | null
    history: string[] | null
  }[]
}
const { busy, feedback, run } = useOperation()
const status = ref<Status>()
const selected = ref('')
const draft = ref<Rule>()
const consent = reactive({
  subjectId: '',
  subjectType: 'customer',
  channel: 'email',
  allowed: false,
  evidence: '',
})
const names: Record<string, string> = {
  resend: 'Resend',
  whatsapp: 'WhatsApp Business',
  googleCalendar: 'Google Calendar',
  worker: 'Scheduled worker',
  metaLeads: 'Meta Lead Ads',
}
async function load() {
  status.value = await staffRequest<Status>('/api/v1/integrations/admin')
}
onMounted(() => run(load))
function selectRule() {
  const rule = status.value?.rules.find(
    (r) => r.channel + ':' + r.kind === selected.value,
  )
  draft.value = rule && { ...rule }
}
function saveRule() {
  if (!draft.value) return
  const rule = draft.value
  return command(
    {
      action: 'rule',
      kind: rule.kind,
      channel: rule.channel,
      enabled: rule.enabled,
      template: rule.template,
      subject: rule.subject,
      delay: rule.delay_minutes,
      representative: rule.representative_id || null,
    },
    'Rule saved.',
  )
}
function command(body: object, message: string) {
  return run(async () => {
    await staffRequest('/api/v1/integrations/admin', { method: 'POST', body })
    await load()
  }, message)
}
</script>

<template>
  <div class="space-y-6">
    <button class="erp-button" :disabled="busy" @click="run(load)">
      Refresh
    </button>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <template v-if="status">
      <section class="rounded-xl border border-line bg-surface p-5 space-y-3">
        <h2 class="erp-heading">Provider configuration</h2>
        <ul class="grid gap-3 sm:grid-cols-2">
          <li v-for="(configured, key) in status.providers" :key="key">
            <strong>{{ names[key] }}</strong> ·
            {{ configured ? 'Credentials configured' : 'Setup required' }}
          </li>
        </ul>
        <p>Provider responses appear in job history after processing.</p>
        <p>
          Last worker run
          {{
            status.lastRun
              ? new Date(status.lastRun).toLocaleString('en-NG', {
                  timeZone: 'Africa/Lagos',
                })
              : 'Awaiting first run'
          }}
        </p>
      </section>
      <section class="rounded-xl border border-line bg-surface p-5 space-y-3">
        <h2 class="erp-heading">Automation rules</h2>
        <label
          >Event and channel
          <select
            v-model="selected"
            class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
            @change="selectRule"
          >
            <option value="">Choose a rule</option>
            <option
              v-for="rule in status.rules"
              :key="rule.channel + ':' + rule.kind"
              :value="rule.channel + ':' + rule.kind"
            >
              {{ formatLabel(rule.kind) }} · {{ formatLabel(rule.channel)
              }}{{ rule.enabled ? ' · Enabled' : '' }}
            </option>
          </select>
        </label>
        <form
          v-if="draft"
          class="grid gap-3 sm:grid-cols-2"
          @submit.prevent="saveRule"
        >
          <label
            ><input v-model="draft.enabled" type="checkbox" /> Enabled</label
          >
          <label
            >Processing delay (minutes)<input
              v-model.number="draft.delay_minutes"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
              type="number"
              min="0"
              max="10080"
              required
          /></label>
          <label v-if="draft.channel === 'email'"
            >Email subject<input
              v-model="draft.subject"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
              maxlength="160"
          /></label>
          <label
            v-if="draft.channel === 'email' || draft.channel === 'whatsapp'"
            >{{
              draft.channel === 'email'
                ? 'Message text'
                : 'Approved WhatsApp template name'
            }}
            <textarea
              v-model="draft.template"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
              maxlength="2000"
            ></textarea>
          </label>
          <label v-if="draft.channel === 'lead'"
            >Default representative staff ID<input
              v-model="draft.representative_id"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
          /></label>
          <div>
            <button class="erp-button" :disabled="busy">Save rule</button>
          </div>
        </form>
      </section>
      <section class="rounded-xl border border-line bg-surface p-5 space-y-3">
        <h2 class="erp-heading">Communication consent</h2>
        <form
          class="grid gap-3 sm:grid-cols-2"
          @submit.prevent="
            command({ action: 'consent', ...consent }, 'Consent saved.')
          "
        >
          <label
            >Record type
            <select
              v-model="consent.subjectType"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
            >
              <option value="customer">Customer</option>
              <option value="lead">Lead</option>
            </select>
          </label>
          <label
            >Record ID<input
              v-model="consent.subjectId"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
              required
          /></label>
          <label
            >Channel<select
              v-model="consent.channel"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
            >
              <option value="email">Email</option>
              <option value="whatsapp">WhatsApp</option>
            </select></label
          >
          <label
            >Consent evidence reference<input
              v-model="consent.evidence"
              class="block w-full rounded-lg border border-line bg-surface px-3 py-2"
              maxlength="300"
              required
          /></label>
          <label
            ><input v-model="consent.allowed" type="checkbox" /> Customer
            granted consent</label
          >
          <div>
            <button class="erp-button" :disabled="busy">Save consent</button>
          </div>
        </form>
      </section>
      <section class="rounded-xl border border-line bg-surface p-5 space-y-3">
        <h2 class="erp-heading">Integration jobs</h2>
        <p>
          Pending {{ status.counts?.pending ?? 0 }} · Running
          {{ status.counts?.running ?? 0 }} · Failed
          {{ status.counts?.failed ?? 0 }} · Sent {{ status.counts?.sent ?? 0 }}
        </p>
        <p v-if="!status.jobs.length">No jobs recorded.</p>
        <ul v-else class="divide-y divide-gray-200">
          <li
            v-for="job in status.jobs"
            :key="job.id"
            class="flex flex-wrap justify-between gap-3 py-3"
          >
            <div>
              <strong
                >{{ formatLabel(job.kind) }} ·
                {{ formatLabel(job.channel) }}</strong
              >
              <p>
                {{ formatLabel(job.state) }} · {{ job.attempts }} attempts ·
                {{
                  new Date(job.created_at).toLocaleString('en-NG', {
                    timeZone: 'Africa/Lagos',
                  })
                }}
              </p>
              <p v-if="job.error_code || job.delivery_status">
                {{ job.error_code ?? job.delivery_status }}
              </p>
              <p v-if="job.history?.length" class="text-sm">
                {{ job.history.map(formatLabel).join(' → ') }}
              </p>
            </div>
            <button
              v-if="
                job.state === 'failed' && job.error_code !== 'outcome_unknown'
              "
              class="erp-button"
              :disabled="busy"
              @click="command({ action: 'retry', id: job.id }, 'Job queued.')"
            >
              Retry
            </button>
          </li>
        </ul>
      </section>
    </template>
  </div>
</template>
