<script setup lang="ts">
import type {
  AdminDocument,
  AdminTemplate,
  Allocation,
  Portfolio,
  TemplateVersion,
} from '#shared/contracts/administration'
import type { Payment, Purchase } from '#shared/contracts/finance'
import type { Member } from '#shared/contracts/core'
import { staffRequest, useStaffSession } from '~/features/auth/session'
import {
  formatLabel,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { financeDate, financeList } from '~/features/finance/data'
import { money } from '~/features/inventory/data'
import { adminCommand, adminList, adminPdf } from './data'
import type { AdminAction } from '#shared/validation/administration'

const props = defineProps<{
  portfolio: Portfolio
  purchases: Purchase[]
  members: Member[]
}>()
const emit = defineEmits<{ changed: [] }>()
const { busy, feedback, run } = useOperation()
const { can } = usePermissions()
const actor = useStaffSession()
const documents = ref<AdminDocument[]>([])
const templates = ref<AdminTemplate[]>([])
const versions = ref<TemplateVersion[]>([])
const allocations = ref<Allocation[]>([])
const payments = ref<Payment[]>([])
const selected = ref('')
const archiveReason = ref('')
const editing = ref(false)
const draft = reactive({
  versionId: '',
  documentDate: financeDate(),
  purchaseId: '',
  offerId: '',
  allocationId: '',
  paymentId: '',
  supersedesId: '',
})
const doc = computed(() =>
  documents.value.find((row) => row.id === selected.value),
)
const version = computed(() =>
  versions.value.find((row) => row.id === draft.versionId),
)
const kind = computed(
  () =>
    templates.value.find((row) => row.id === version.value?.template_id)?.kind,
)
const latestVersions = computed(() =>
  versions.value.filter(
    (row) =>
      !versions.value.some(
        (other) =>
          other.template_id === row.template_id && other.version > row.version,
      ),
  ),
)
const eligibleAllocations = computed(() =>
  allocations.value.filter(
    (row) => row.status === 'allocated' && row.purchase_id === draft.purchaseId,
  ),
)
async function load() {
  documents.value = await adminList('documents', {
    parent: props.portfolio.customer.id,
  })
}
onMounted(() => run(load))

function start() {
  return run(async () => {
    ;[templates.value, versions.value, allocations.value] = await Promise.all([
      adminList('templates'),
      adminList('versions'),
      adminList('allocations', { parent: props.portfolio.customer.id }),
    ])
    // Refresh Sales approval decisions before presenting a choice.
    const context = await staffRequest<Portfolio>(
      '/api/v1/administration/portfolio?parent=' + props.portfolio.customer.id,
    )
    approvedOffers.value = context.offers
    editing.value = true
  })
}
const approvedOffers = ref<Portfolio['offers']>([])
function changeContext() {
  draft.offerId = ''
  draft.allocationId = ''
  draft.paymentId = ''
  draft.supersedesId = ''
  payments.value = []
}
function changePurchase() {
  draft.allocationId = ''
  draft.paymentId = ''
  return run(async () => {
    payments.value =
      kind.value === 'payment_acknowledgment' && draft.purchaseId
        ? (await financeList('payments', { parent: draft.purchaseId })).filter(
            (row) => row.status === 'verified' && row.kind === 'payment',
          )
        : []
  })
}
function save() {
  return run(async () => {
    const { id } = await adminCommand('document.draft', {
      ...draft,
      customerId: props.portfolio.customer.id,
      purchaseId: draft.purchaseId || null,
      offerId: draft.offerId || null,
      allocationId: draft.allocationId || null,
      paymentId: draft.paymentId || null,
      supersedesId: draft.supersedesId || null,
    })
    selected.value = id ?? ''
    editing.value = false
    await load()
    emit('changed')
  }, 'Document draft created.')
}
function command(action: AdminAction) {
  if (!doc.value) return
  const id = doc.value.id
  return run(async () => {
    await adminCommand(action, { id, reason: archiveReason.value || null })
    archiveReason.value = ''
    await load()
    emit('changed')
  }, 'Document updated.')
}
function inspect(id: string) {
  selected.value = id
  archiveReason.value = ''
}
</script>

<template>
  <div class="space-y-5">
    <UiCard>
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="text-lg font-semibold">Generated documents</h2>
        <button
          v-if="can('admin.documents') && !editing"
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="start"
        >
          New draft
        </button>
      </div>
      <p v-if="feedback" class="mb-3" role="status">{{ feedback }}</p>
      <form
        v-if="editing"
        class="erp-form mb-5 sm:grid-cols-2"
        @submit.prevent="save"
      >
        <label
          >Approved template<select
            v-model="draft.versionId"
            required
            @change="changeContext"
          >
            <option value="">Select template</option>
            <option v-for="row in latestVersions" :key="row.id" :value="row.id">
              {{
                templates.find((entry) => entry.id === row.template_id)?.name
              }}
              · v{{ row.version }}
            </option>
          </select></label
        >
        <label
          >Document date<input
            v-model="draft.documentDate"
            type="date"
            required
        /></label>
        <label v-if="kind === 'legal_agreement'">
          Prior agreement
          <select v-model="draft.supersedesId">
            <option value="">New agreement</option>
            <option
              v-for="prior in documents.filter(
                (row) =>
                  row.kind === 'legal_agreement' &&
                  ['issued', 'archived', 'rejected'].includes(row.status) &&
                  !documents.some((next) => next.supersedes_id === row.id),
              )"
              :key="prior.id"
              :value="prior.id"
            >
              {{ prior.reference }}
            </option>
          </select>
        </label>
        <label v-if="kind === 'offer_letter'"
          >Approved Sales offer<select v-model="draft.offerId" required>
            <option value="">Select offer</option>
            <option
              v-for="offer in approvedOffers"
              :key="offer.id"
              :value="offer.id"
            >
              {{ offer.unit
              }}{{ offer.price ? ' · ' + money(offer.price) : '' }}
            </option>
          </select></label
        >
        <label
          v-if="
            purchases.length ||
            kind === 'allocation_letter' ||
            kind === 'payment_acknowledgment'
          "
        >
          Existing purchase<select
            v-model="draft.purchaseId"
            :required="
              kind === 'allocation_letter' || kind === 'payment_acknowledgment'
            "
            @change="changePurchase"
          >
            <option value="">None</option>
            <option
              v-for="purchase in purchases.filter(
                (row) => row.status === 'active',
              )"
              :key="purchase.id"
              :value="purchase.id"
            >
              {{ purchase.snapshot.project }} · {{ purchase.snapshot.unit }}
            </option>
          </select>
        </label>
        <label v-if="kind === 'allocation_letter'"
          >Completed allocation<select v-model="draft.allocationId" required>
            <option value="">Select allocation</option>
            <option
              v-for="allocation in eligibleAllocations"
              :key="allocation.id"
              :value="allocation.id"
            >
              {{ new Date(allocation.created_at).toLocaleDateString() }} ·
              Allocated
            </option>
          </select></label
        >
        <label v-if="kind === 'payment_acknowledgment'"
          >Verified payment<select v-model="draft.paymentId" required>
            <option value="">Select payment</option>
            <option
              v-for="payment in payments"
              :key="payment.id"
              :value="payment.id"
            >
              {{ payment.reference }} · {{ money(payment.amount) }}
            </option>
          </select></label
        >
        <div class="flex gap-2">
          <button
            class="erp-primary"
            :disabled="busy || !latestVersions.length"
          >
            Generate draft</button
          ><button class="erp-button" type="button" @click="editing = false">
            Cancel
          </button>
        </div>
      </form>
      <p v-if="!documents.length" class="text-sm text-muted">
        {{ busy ? 'Loading documents…' : 'No visible generated documents.' }}
      </p>
      <ul v-else class="divide-y divide-line">
        <li
          v-for="row in documents"
          :key="row.id"
          class="flex flex-wrap items-center justify-between gap-3 py-3"
        >
          <div>
            <button
              class="text-left font-medium underline underline-offset-4"
              type="button"
              @click="inspect(row.id)"
            >
              {{ row.title }} · {{ row.reference }}
            </button>
            <p class="text-sm text-muted">
              {{ new Date(row.created_at).toLocaleDateString() }} ·
              {{ memberName(members, row.author_id) }}
            </p>
          </div>
          <UiBadge :tone="row.status === 'issued' ? 'success' : 'neutral'">{{
            formatLabel(row.status)
          }}</UiBadge>
        </li>
      </ul>
    </UiCard>
    <UiCard v-if="doc">
      <h2 class="erp-heading">{{ doc.title }} · {{ doc.reference }}</h2>
      <p class="mb-3 text-sm text-muted">
        {{ doc.document_date }} · {{ formatLabel(doc.status)
        }}<template v-if="doc.review_status">
          · Approval {{ formatLabel(doc.review_status) }}</template
        ><template v-if="doc.issued_at">
          · Issued {{ new Date(doc.issued_at).toLocaleString() }}</template
        >
      </p>
      <dl v-if="doc.body_sha256" class="mb-3 text-sm text-muted">
        <template v-if="doc.supersedes_id">
          <dt>Prior revision</dt>
          <dd>
            {{
              documents.find((row) => row.id === doc?.supersedes_id)
                ?.reference ?? 'Restricted revision'
            }}
          </dd>
        </template>
        <dt>Document text SHA-256</dt>
        <dd class="break-all">{{ doc.body_sha256 }}</dd>
      </dl>
      <pre
        class="rounded-lg bg-canvas p-4 font-sans text-sm break-words whitespace-pre-wrap"
        >{{ doc.body }}</pre>
      <div class="mt-4 flex flex-wrap gap-2">
        <button
          v-if="
            doc.status === 'draft' &&
            doc.author_id === actor.context?.profile.id &&
            can('admin.documents')
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="command('document.submit')"
        >
          Submit document for approval
        </button>
        <button
          v-if="
            doc.status === 'submitted' &&
            doc.review_status === 'approved' &&
            can('admin.issue')
          "
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="command('document.issue')"
        >
          Issue approved document
        </button>
        <button
          v-if="
            doc.status === 'submitted' &&
            ['rejected', 'returned'].includes(doc.review_status ?? '') &&
            can('admin.issue')
          "
          type="button"
          class="erp-button"
          :disabled="busy"
          @click="command('document.reject')"
        >
          Record rejection
        </button>
        <button
          v-if="['issued', 'archived'].includes(doc.status)"
          type="button"
          class="erp-primary"
          :disabled="busy"
          @click="run(() => adminPdf(selected))"
        >
          Download final PDF
        </button>
        <button type="button" class="erp-button" @click="selected = ''">
          Close preview
        </button>
      </div>
      <form
        v-if="doc.status === 'issued' && can('admin.issue')"
        class="erp-form mt-4 sm:grid-cols-[1fr_auto]"
        @submit.prevent="command('document.archive')"
      >
        <label
          >Archive reason<input
            v-model="archiveReason"
            required
            maxlength="1000" /></label
        ><button class="erp-button self-end" :disabled="busy">
          Archive document
        </button>
      </form>
    </UiCard>
  </div>
</template>
