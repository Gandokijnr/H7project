<script setup lang="ts">
import type { PortalDashboard } from '#shared/contracts/portal'
import { portalAuth, portalRequest } from '~/features/portal/session'
import { formatLabel, useOperation } from '~/features/core/data'
import { downloadBlob } from '~/features/finance/data'

const dashboard = ref<PortalDashboard>()
const tab = ref('Properties')
const tabs = ['Properties', 'Documents', 'Support', 'Updates']
const { busy, feedback, run } = useOperation()
const ticket = reactive({
  kind: 'request',
  category: '',
  purchase: '',
  description: '',
})
const reply = reactive({ id: '', body: '' })
const survey = reactive({ id: '', questionnaire: '', rating: 5, feedback: '' })
const signing = ref('')
const consent = ref(false)
async function load() {
  dashboard.value = await portalRequest<PortalDashboard>('')
}
onMounted(() =>
  run(async () => {
    try {
      await load()
    } catch (error) {
      const code = error as { status?: number; statusCode?: number }
      if (
        !(await (await portalAuth()).auth.getSession()).data.session ||
        [401, 403].includes(code.status ?? code.statusCode ?? 0)
      ) {
        await navigateTo('/portal/login')
        return
      }
      throw error
    }
  }),
)
function logout() {
  return run(async () => {
    await (await portalAuth()).auth.signOut({ scope: 'local' })
    dashboard.value = undefined
    await navigateTo('/portal/login')
  })
}
function update(body: object, message: string, clear: () => void) {
  return run(async () => {
    await portalRequest('/commands', { method: 'POST', body })
    clear()
    await load()
  }, message)
}
function open(url: string) {
  // Provider and private Storage URLs were selected by the authorized server endpoint.
  window.location.assign(url)
}
function exportFile(kind: string, id: string) {
  return run(async () => {
    const result = await portalRequest<{
      url?: string
      filename?: string
      content?: string
    }>('/document/' + kind + '/' + id)
    if (result.url) open(result.url)
    else if (result.content && result.filename) {
      const bytes = Uint8Array.from(atob(result.content), (char) =>
        char.charCodeAt(0),
      )
      downloadBlob(
        result.filename,
        new Blob([bytes], { type: 'application/pdf' }),
      )
    }
  })
}
function downloadAttachment(id: string) {
  return run(async () =>
    open((await portalRequest<{ url: string }>('/attachment/' + id)).url),
  )
}
function startSigning(id: string) {
  signing.value = id
  consent.value = false
}
function sign() {
  return run(async () => {
    if (!consent.value) return
    const result = await portalRequest<{ url: string }>('/commands', {
      method: 'POST',
      body: { action: 'sign', id: signing.value, consent: true },
    })
    open(result.url)
  })
}
function upload(target: 'purchase' | 'ticket', id: string, event: Event) {
  const input = event.target as HTMLInputElement
  const file = input.files?.[0]
  if (!file) return
  return run(async () => {
    if (file.size > 4 * 1024 * 1024)
      throw new Error('Choose a file no larger than 4 MiB.')
    await portalRequest('/uploads?' + new URLSearchParams({ target, id }), {
      method: 'POST',
      body: file,
      mime: file.type,
    })
    input.value = ''
    await load()
  }, 'File submitted for staff review.')
}
function money(value: string) {
  const [whole, fraction] = value.split('.')
  return (
    '₦' +
    (whole ?? '0').replace(/\B(?=(\d{3})+(?!\d))/g, ',') +
    '.' +
    (fraction ?? '00').padEnd(2, '0')
  )
}
</script>

<template>
  <div class="mx-auto max-w-5xl space-y-5">
    <header class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-3xl font-semibold">Customer portal</h1>
        <p v-if="dashboard" class="mt-1 text-muted">{{ dashboard.name }}</p>
      </div>
      <button
        v-if="dashboard"
        class="erp-button"
        :disabled="busy"
        @click="logout"
      >
        Sign out
      </button>
    </header>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <p v-else-if="busy" role="status">Loading…</p>
    <template v-if="dashboard">
      <nav
        aria-label="Customer portal"
        class="grid grid-cols-2 gap-2 sm:grid-cols-4"
      >
        <button
          v-for="item in tabs"
          :key="item"
          :aria-pressed="tab === item"
          class="rounded-lg border border-line px-3 py-3 font-medium"
          :class="tab === item ? 'bg-ink text-white' : 'bg-white'"
          @click="tab = item"
        >
          {{ item }}
        </button>
      </nav>
      <section v-if="tab === 'Properties'" class="space-y-4">
        <h2 class="text-xl font-semibold">Purchased properties</h2>
        <p v-if="!dashboard.purchases.length">No active purchases.</p>
        <UiCard v-for="purchase in dashboard.purchases" :key="purchase.id">
          <h3 class="text-lg font-semibold">
            {{ purchase.project }} · {{ purchase.unit }}
          </h3>
          <p class="mt-1 text-sm text-muted">
            {{ purchase.type
            }}<span v-if="purchase.area"> · {{ purchase.area }} m²</span
            ><span v-if="purchase.location"> · {{ purchase.location }}</span>
          </p>
          <dl class="my-4 grid gap-3 sm:grid-cols-3">
            <div>
              <dt class="text-sm text-muted">Agreed price after discounts</dt>
              <dd class="font-semibold">{{ money(purchase.contracted) }}</dd>
            </div>
            <div>
              <dt class="text-sm text-muted">Net verified payments</dt>
              <dd class="font-semibold">{{ money(purchase.verified) }}</dd>
            </div>
            <div>
              <dt class="text-sm text-muted">Outstanding balance</dt>
              <dd class="font-semibold">{{ money(purchase.outstanding) }}</dd>
            </div>
          </dl>
          <p class="text-sm">
            Allocation
            {{
              purchase.allocation
                ? formatLabel(purchase.allocation)
                : 'Awaiting allocation'
            }}
            · Handover
            {{
              purchase.handover ? formatLabel(purchase.handover) : 'Unscheduled'
            }}
            <span v-if="purchase.handoverDate"
              >· {{ purchase.handoverDate }}</span
            >
          </p>
          <button
            v-if="purchase.handoverDocument"
            class="erp-button mt-3"
            :disabled="busy"
            @click="exportFile('handover', purchase.handoverDocument)"
          >
            Download handover acknowledgment
          </button>
          <details class="mt-4 border-t border-line pt-3">
            <summary class="cursor-pointer font-medium">
              Installment schedule
            </summary>
            <ul class="mt-2 divide-y divide-line">
              <li
                v-for="(item, index) in purchase.installments"
                :key="index"
                class="py-2 text-sm"
              >
                {{ item.due }} · {{ item.label }} ·
                {{ money(item.expected) }} expected ·
                {{ money(item.outstanding) }} outstanding
              </li>
            </ul>
          </details>
          <details class="mt-3 border-t border-line pt-3">
            <summary class="cursor-pointer font-medium">
              Verified payment history
            </summary>
            <p v-if="!purchase.payments.length" class="mt-2 text-sm text-muted">
              No verified payments.
            </p>
            <ul class="mt-2 divide-y divide-line">
              <li
                v-for="(item, index) in purchase.payments"
                :key="index"
                class="break-words py-2 text-sm"
              >
                {{ item.date }} · {{ formatLabel(item.kind) }} ·
                {{ money(item.amount) }} · {{ item.reference }}
              </li>
            </ul>
          </details>
          <label class="mt-4 block text-sm font-medium"
            >Submit payment evidence
            <input
              type="file"
              class="mt-1 block w-full"
              accept="application/pdf,image/png,image/jpeg"
              :disabled="busy"
              @change="upload('purchase', purchase.id, $event)"
            />
          </label>
          <p class="mt-1 text-sm text-muted">
            PDF, PNG or JPEG up to 4 MiB. Finance reviews uploads separately
            from payment verification.
          </p>
          <ul class="mt-2">
            <li
              v-for="item in dashboard.uploads.filter(
                (entry) => entry.purchase === purchase.id,
              )"
              :key="item.id"
              class="py-1 text-sm"
            >
              <button
                class="underline"
                :disabled="busy"
                @click="downloadAttachment(item.id)"
              >
                Evidence {{ item.submitted.slice(0, 10) }}
              </button>
              · {{ item.reviewed ? 'Reviewed by staff' : 'Awaiting review' }}
            </li>
          </ul>
        </UiCard>
      </section>
      <section v-else-if="tab === 'Documents'" class="space-y-4">
        <h2 class="text-xl font-semibold">Documents</h2>
        <p v-if="!dashboard.documents.length">No documents available.</p>
        <UiCard v-for="doc in dashboard.documents" :key="doc.id">
          <div class="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h3 class="font-semibold">{{ doc.title }}</h3>
              <p class="text-sm text-muted">
                {{ formatLabel(doc.kind) }} · {{ doc.date
                }}<span v-if="doc.signed_at"> · Signed</span>
              </p>
            </div>
            <div class="flex gap-2">
              <button
                class="erp-button"
                :disabled="busy"
                @click="exportFile(doc.type, doc.id)"
              >
                Download PDF
              </button>
              <button
                v-if="doc.signing"
                class="erp-primary"
                :disabled="busy"
                @click="startSigning(doc.id)"
              >
                Review signing request
              </button>
            </div>
          </div>
          <form
            v-if="signing === doc.id"
            class="mt-4 space-y-2 border-t border-line pt-3"
            @submit.prevent="sign"
          >
            <label class="erp-check"
              ><input v-model="consent" type="checkbox" required /> I consent to
              electronic signing of this document version.</label
            >
            <button class="erp-primary" :disabled="!consent || busy">
              Continue to signing provider
            </button>
          </form>
        </UiCard>
      </section>
      <section v-else-if="tab === 'Support'" class="space-y-4">
        <h2 class="text-xl font-semibold">Client support</h2>
        <UiCard>
          <form
            class="erp-form"
            @submit.prevent="
              update(
                {
                  action: 'ticket',
                  ...ticket,
                  purchase: ticket.purchase || undefined,
                },
                'Ticket submitted.',
                () => {
                  ticket.description = ''
                },
              )
            "
          >
            <label
              >Type
              <select v-model="ticket.kind">
                <option value="request">Support request</option>
                <option value="complaint">Complaint</option>
              </select></label
            >
            <label
              >Category
              <select v-model="ticket.category" required>
                <option value="">Choose a category</option>
                <option
                  v-for="category in dashboard.categories"
                  :key="category.id"
                  :value="category.id"
                >
                  {{ category.name }}
                </option>
              </select></label
            >
            <label
              >Related purchase
              <select v-model="ticket.purchase">
                <option value="">General</option>
                <option
                  v-for="purchase in dashboard.purchases"
                  :key="purchase.id"
                  :value="purchase.id"
                >
                  {{ purchase.project }} · {{ purchase.unit }}
                </option>
              </select></label
            >
            <label
              >Details
              <textarea
                v-model="ticket.description"
                maxlength="8000"
                rows="3"
                required
              />
            </label>
            <button class="erp-primary" :disabled="busy">Submit ticket</button>
          </form>
        </UiCard>
        <UiCard v-for="entry in dashboard.tickets" :key="entry.id">
          <h3 class="font-semibold">
            {{ entry.reference }} · {{ formatLabel(entry.status) }}
          </h3>
          <p class="my-2 whitespace-pre-wrap break-words text-sm">
            {{ entry.description }}
          </p>
          <label
            v-if="!['closed', 'resolved'].includes(entry.status)"
            class="block text-sm"
            >Add attachment
            <input
              type="file"
              class="mt-1 block w-full"
              accept="application/pdf,image/png,image/jpeg"
              :disabled="busy"
              @change="upload('ticket', entry.id, $event)"
            />
          </label>
          <ul>
            <li
              v-for="item in dashboard.uploads.filter(
                (file) => file.ticket === entry.id,
              )"
              :key="item.id"
            >
              <button
                class="py-1 text-sm underline"
                :disabled="busy"
                @click="downloadAttachment(item.id)"
              >
                Attachment {{ item.submitted.slice(0, 10) }}
              </button>
            </li>
          </ul>
          <button
            v-if="
              ['closed', 'resolved'].includes(entry.status) &&
              dashboard.questionnaires.length
            "
            class="erp-button"
            @click="survey.id = entry.id"
          >
            Give feedback
          </button>
          <form
            v-if="survey.id === entry.id"
            class="erp-form mt-3"
            @submit.prevent="
              update(
                { action: 'survey', ...survey },
                'Feedback submitted.',
                () => {
                  survey.id = ''
                  survey.feedback = ''
                },
              )
            "
          >
            <label
              >Questionnaire
              <select v-model="survey.questionnaire" required>
                <option value="">Choose a questionnaire</option>
                <option
                  v-for="q in dashboard.questionnaires"
                  :key="q.id"
                  :value="q.id"
                >
                  {{ q.name }}
                </option>
              </select></label
            >
            <label
              >{{
                dashboard.questionnaires.find(
                  (q) => q.id === survey.questionnaire,
                )?.prompt ?? 'Rating'
              }}
              <input
                v-model.number="survey.rating"
                type="number"
                min="1"
                max="5"
                required
            /></label>
            <label
              >Feedback <textarea v-model="survey.feedback" maxlength="8000" />
            </label>
            <button class="erp-primary" :disabled="busy">Send feedback</button>
          </form>
        </UiCard>
        <h2 class="text-xl font-semibold">Messages</h2>
        <p v-if="!dashboard.messages.length">No messages.</p>
        <UiCard v-for="message in dashboard.messages" :key="message.id">
          <p class="text-sm text-muted">
            {{ message.portal_reply_to ? 'Your reply' : 'Hall 7' }} ·
            {{ message.occurred_at.slice(0, 10) }}
          </p>
          <p class="my-2 break-words whitespace-pre-wrap">{{ message.body }}</p>
          <button
            v-if="message.canReply && reply.id !== message.id"
            class="erp-button"
            @click="reply.id = message.id"
          >
            Reply
          </button>
          <form
            v-if="reply.id === message.id"
            class="erp-form"
            @submit.prevent="
              update({ action: 'reply', ...reply }, 'Reply sent.', () => {
                reply.id = ''
                reply.body = ''
              })
            "
          >
            <label
              >Your reply
              <textarea v-model="reply.body" required maxlength="8000" />
            </label>
            <button class="erp-primary" :disabled="busy">Send reply</button>
          </form>
        </UiCard>
      </section>
      <section v-else class="space-y-4">
        <h2 class="text-xl font-semibold">Project updates</h2>
        <p v-if="!dashboard.updates.length">No published updates.</p>
        <UiCard v-for="item in dashboard.updates" :key="item.id">
          <p class="text-sm text-muted">{{ item.date }}</p>
          <h3 class="font-semibold">{{ item.title }}</h3>
          <p class="mt-2 break-words whitespace-pre-wrap">{{ item.summary }}</p>
        </UiCard>
      </section>
    </template>
  </div>
</template>
