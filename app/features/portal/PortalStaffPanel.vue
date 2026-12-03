<script setup lang="ts">
import type {
  PortalDirectory,
  PortalSubmission,
} from '#shared/contracts/portal'
import { staffRequest } from '~/features/auth/session'
import { useOperation, usePermissions } from '~/features/core/data'

const { can, global } = usePermissions()
const { busy, feedback, run } = useOperation()
const rows = ref<PortalSubmission[]>([])
const directory = ref<PortalDirectory>()
const search = ref('')
const selected = ref('')
const signing = reactive({ id: '', url: '', expiry: '' })
const evidence = ref('')
const sla = reactive({ response: 24, resolution: 72 })
const customer = computed(() =>
  directory.value?.customers.find((entry) => entry.id === selected.value),
)
const canReview = computed(() =>
  can('finance.record', 'relations.edit', 'relations.manage'),
)
async function loadDirectory() {
  const query = new URLSearchParams({ directory: '1', query: search.value })
  if (selected.value) query.set('customer', selected.value)
  directory.value = await staffRequest<PortalDirectory>(
    '/api/v1/portal/staff?' + query,
  )
}
async function refresh() {
  rows.value = await staffRequest<PortalSubmission[]>('/api/v1/portal/staff')
  if (global('portal.manage')) await loadDirectory()
}
onMounted(() => run(refresh))
function command(data: object, message: string) {
  return run(async () => {
    const response = await staffRequest<{ digest?: string }>(
      '/api/v1/portal/staff',
      { method: 'POST', body: data },
    )
    if (response.digest) evidence.value = response.digest
    await refresh()
  }, message)
}
function provisionSigning() {
  if (!signing.expiry) return
  return command(
    {
      action: 'signing',
      id: signing.id,
      url: signing.url,
      expiry: new Date(signing.expiry).toISOString(),
    },
    'Signing request saved.',
  )
}
function selectSigning(id: string) {
  signing.id = id
  signing.url = ''
  evidence.value = ''
}
function download(id: string) {
  return run(async () => {
    const { url } = await staffRequest<{ url: string }>(
      '/api/v1/portal/attachment/' + id,
    )
    window.location.assign(url)
  })
}
</script>

<template>
  <div class="space-y-5">
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <UiCard v-if="global('portal.manage')">
      <h2 class="erp-heading">Customer access</h2>
      <form class="erp-form" @submit.prevent="run(loadDirectory)">
        <label
          >Find a customer
          <input v-model="search" type="search" maxlength="160"
        /></label>
        <button class="erp-button" :disabled="busy">Search</button>
      </form>
      <div class="erp-form mt-4">
        <label
          >Customer
          <select v-model="selected" @change="run(loadDirectory)">
            <option value="">Select customer</option>
            <option
              v-for="entry in directory?.customers ?? []"
              :key="entry.id"
              :value="entry.id"
            >
              {{ entry.full_name }} · {{ entry.email ?? 'Email missing' }}
            </option>
          </select></label
        >
        <div v-if="customer" class="flex flex-wrap items-center gap-3">
          <p>
            {{
              customer.invited
                ? customer.active
                  ? 'Portal enabled'
                  : 'Portal disabled'
                : 'Invitation pending setup'
            }}
          </p>
          <button
            v-if="!customer.invited"
            class="erp-primary"
            :disabled="busy || !customer.email"
            @click="
              command(
                { action: 'invite', id: customer.id },
                'Customer invitation sent.',
              )
            "
          >
            Send invitation
          </button>
          <button
            v-else
            class="erp-button"
            :disabled="busy"
            @click="
              command(
                {
                  action: 'access',
                  id: customer.id,
                  enabled: !customer.active,
                },
                'Customer access updated.',
              )
            "
          >
            {{ customer.active ? 'Disable access' : 'Restore access' }}
          </button>
        </div>
      </div>
    </UiCard>
    <UiCard v-if="global('portal.manage') && customer">
      <h2 class="erp-heading">Issued customer documents</h2>
      <p v-if="!directory?.documents.length">No eligible issued documents.</p>
      <ul class="divide-y divide-line">
        <li
          v-for="doc in directory?.documents ?? []"
          :key="doc.id"
          class="flex flex-wrap items-center justify-between gap-2 py-3"
        >
          <span>{{ doc.title }} · {{ doc.reference }}</span>
          <div class="flex flex-wrap gap-2">
            <button
              class="erp-button"
              :disabled="busy"
              @click="
                command(
                  { action: 'release', id: doc.id, enabled: !doc.released },
                  'Document access updated.',
                )
              "
            >
              {{
                doc.released ? 'Withdraw portal access' : 'Release to portal'
              }}
            </button>
            <button
              v-if="doc.kind === 'legal_agreement' && doc.released"
              class="erp-button"
              @click="selectSigning(doc.id)"
            >
              Set signing request
            </button>
          </div>
        </li>
      </ul>
      <form
        v-if="
          signing.id &&
          directory?.documents.some(
            (doc) => doc.id === signing.id && doc.released,
          )
        "
        class="erp-form mt-4"
        @submit.prevent="provisionSigning"
      >
        <label
          >Approved provider link
          <input v-model="signing.url" type="url" required
        /></label>
        <label
          >Expires in your local time
          <input v-model="signing.expiry" type="datetime-local" required
        /></label>
        <button class="erp-primary" :disabled="busy">Save request</button>
        <p v-if="evidence" class="break-all text-sm">
          Document version SHA-256 {{ evidence }}
        </p>
      </form>
    </UiCard>
    <UiCard v-if="global('portal.manage')">
      <h2 class="erp-heading">Support deadlines</h2>
      <form
        class="erp-form sm:grid-cols-2"
        @submit.prevent="
          command({ action: 'sla', ...sla }, 'Support deadlines updated.')
        "
      >
        <label
          >Response hours
          <input
            v-model.number="sla.response"
            type="number"
            min="1"
            max="720"
            required
        /></label>
        <label
          >Resolution hours
          <input
            v-model.number="sla.resolution"
            type="number"
            :min="sla.response"
            max="2160"
            required
        /></label>
        <button class="erp-button" :disabled="busy">Save deadlines</button>
      </form>
    </UiCard>
    <UiCard>
      <div class="flex justify-between gap-2">
        <h2 class="erp-heading">Customer submissions</h2>
        <button class="erp-button" :disabled="busy" @click="run(refresh)">
          Refresh
        </button>
      </div>
      <p v-if="!rows.length">No submissions in your access scope.</p>
      <ul class="divide-y divide-line">
        <li
          v-for="row in rows"
          :key="row.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <strong>{{ row.full_name }}</strong>
            <p class="text-sm">
              {{ row.purchase_id ? 'Payment evidence' : 'Support attachment' }}
              · {{ row.submitted_at.slice(0, 10) }} ·
              {{ row.reviewed_at ? 'Reviewed' : 'New' }}
            </p>
          </div>
          <div class="flex flex-wrap gap-2">
            <button
              class="erp-button"
              :disabled="busy"
              @click="download(row.id)"
            >
              Download
            </button>
            <button
              v-if="canReview && !row.reviewed_at"
              class="erp-button"
              :disabled="busy"
              @click="
                command(
                  { action: 'review', id: row.id },
                  'Submission marked reviewed.',
                )
              "
            >
              Mark reviewed
            </button>
          </div>
        </li>
      </ul>
      <p
        v-if="rows.some((row) => row.purchase_id)"
        class="mt-3 text-sm text-muted"
      >
        Use the Finance workflow to record and verify payments.
      </p>
    </UiCard>
  </div>
</template>
