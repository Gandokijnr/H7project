<script setup lang="ts">
import type { KycFile, KycType } from '#shared/contracts/administration'
import type { FileMime } from '#shared/contracts/inventory'
import type { Member } from '#shared/contracts/core'
import { inventoryFileLimit, fileMimeTypes } from '#shared/validation/inventory'
import { staffAuth, useStaffSession } from '~/features/auth/session'
import {
  formatLabel,
  memberName,
  useOperation,
  usePermissions,
} from '~/features/core/data'
import { downloadBlob } from '~/features/finance/data'
import { adminList, adminCommand } from './data'

const props = defineProps<{ customerId: string; members: Member[] }>()
const emit = defineEmits<{ changed: [] }>()
const { busy, feedback, run } = useOperation()
const { can } = usePermissions()
const actor = useStaffSession()
const requirements = ref<KycType[]>([])
const files = ref<KycFile[]>([])
const selected = ref('')
const picker = ref<HTMLInputElement>()
const typeId = ref('')
const reason = ref('')
const pending = ref<{
  file: File
  typeId: string
  id: string
  path: string
  uploaded: boolean
}>()
const item = computed(() =>
  files.value.find((file) => file.id === selected.value),
)
async function load() {
  ;[requirements.value, files.value] = await Promise.all([
    adminList('kyc-types'),
    adminList('kyc', { parent: props.customerId }),
  ])
}
onMounted(() => run(load))
function upload() {
  return run(async () => {
    const file = picker.value?.files?.[0]
    if (
      !file ||
      !file.size ||
      file.size > inventoryFileLimit ||
      !fileMimeTypes.includes(file.type as FileMime)
    )
      throw new Error('Choose a PDF, JPEG, PNG, or WebP file up to 10 MiB.')
    if (
      !pending.value ||
      pending.value.file !== file ||
      pending.value.typeId !== typeId.value
    ) {
      const prepared = await adminCommand<{ id: string; path: string }>(
        'kyc.prepare',
        {
          customerId: props.customerId,
          typeId: typeId.value,
          name: file.name.slice(0, 180),
          mimeType: file.type,
        },
      )
      pending.value = {
        ...prepared,
        file,
        typeId: typeId.value,
        uploaded: false,
      }
    }
    const transfer = pending.value
    if (!transfer.uploaded) {
      const { error } = await (
        await staffAuth()
      ).storage
        .from('erp-private')
        .upload(transfer.path, file, { contentType: file.type, upsert: false })
      if (error && String(error.statusCode) !== '409')
        throw new Error('The file could not be uploaded. Try again.')
      transfer.uploaded = true
    }
    await adminCommand('kyc.finalize', { id: transfer.id })
    pending.value = undefined
    if (picker.value) picker.value.value = ''
    await load()
    emit('changed')
  }, 'KYC document uploaded.')
}
function download(file: KycFile) {
  return run(async () => {
    const { data, error } = await (
      await staffAuth()
    ).storage
      .from('erp-private')
      .download('administration/kyc/' + file.id)
    if (error || !data) throw new Error('The file is unavailable.')
    downloadBlob(file.name, data)
  })
}
function review(status: 'verified' | 'rejected') {
  const file = item.value
  if (!file) return
  return run(async () => {
    await adminCommand('kyc.review', {
      id: file.id,
      status,
      reason: reason.value || null,
    })
    reason.value = ''
    await load()
    emit('changed')
  }, 'KYC decision recorded.')
}
</script>

<template>
  <UiCard>
    <h2 class="erp-heading">KYC documents</h2>
    <p v-if="feedback" class="mb-3" role="status">{{ feedback }}</p>
    <ul v-if="requirements.length" class="mb-4 divide-y divide-line">
      <li
        v-for="type in requirements.filter((row) => row.active)"
        :key="type.id"
        class="flex justify-between gap-3 py-2"
      >
        <span
          >{{ type.name
          }}<span v-if="type.required" class="text-sm text-muted">
            · Required</span
          ></span
        >
        <UiBadge tone="neutral">{{
          formatLabel(
            files.find(
              (file) => file.type_id === type.id && file.current_version,
            )?.status ?? 'Missing',
          )
        }}</UiBadge>
      </li>
    </ul>
    <form
      v-if="requirements.some((row) => row.active)"
      class="erp-form mb-4 sm:grid-cols-2"
      @submit.prevent="upload"
    >
      <label
        >Document type<select v-model="typeId" :disabled="busy" required>
          <option value="">Choose type</option>
          <option
            v-for="type in requirements.filter((row) => row.active)"
            :key="type.id"
            :value="type.id"
          >
            {{ type.name }}
          </option>
        </select></label
      >
      <label
        >Private file<input
          ref="picker"
          type="file"
          :accept="fileMimeTypes.join(',')"
          :disabled="busy"
          required
      /></label>
      <button class="erp-primary" :disabled="busy">
        Upload or replace document
      </button>
    </form>
    <p v-else class="text-sm text-muted">
      No active KYC requirements configured.
    </p>
    <ul v-if="files.length" class="divide-y divide-line">
      <li
        v-for="file in files"
        :key="file.id"
        class="flex flex-wrap items-center justify-between gap-2 py-3"
      >
        <div>
          <button
            type="button"
            class="text-left font-medium underline underline-offset-4"
            @click="selected = file.id"
          >
            {{ file.name }}
          </button>
          <p class="text-sm text-muted">
            {{ new Date(file.uploaded_at).toLocaleString() }} ·
            {{ file.current_version ? 'Current' : 'Previous version' }} ·
            {{ formatLabel(file.status) }}
          </p>
          <p v-if="file.reviewed_by" class="text-sm text-muted">
            Reviewed by {{ memberName(members, file.reviewed_by) }}
          </p>
          <p v-if="file.rejection_reason" class="text-sm text-muted">
            {{ file.rejection_reason }}
          </p>
        </div>
        <button
          type="button"
          class="erp-button"
          :disabled="busy"
          @click="download(file)"
        >
          Download
        </button>
      </li>
    </ul>
    <form
      v-if="
        item?.current_version &&
        item.status === 'pending' &&
        item.uploaded_by !== actor.context?.profile.id &&
        can('admin.kyc_review')
      "
      class="erp-form mt-4 sm:grid-cols-2"
      @submit.prevent="review('rejected')"
    >
      <label
        >Rejection reason<input v-model="reason" maxlength="1000" required
      /></label>
      <div class="flex gap-2 self-end">
        <button
          class="erp-primary"
          type="button"
          :disabled="busy"
          @click="review('verified')"
        >
          Verify document</button
        ><button class="erp-button" :disabled="busy">Reject document</button>
      </div>
    </form>
  </UiCard>
</template>
