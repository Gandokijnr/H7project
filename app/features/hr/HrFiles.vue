<script setup lang="ts">
import { staffAuth } from '~/features/auth/session'
import { useOperation } from '~/features/core/data'
import { fileMimeTypes, inventoryFileLimit } from '#shared/validation/inventory'
import { hrCommand, type HrFile } from './data'
const props = defineProps<{
  employeeId: string
  caseId?: string
  files: HrFile[]
  readOnly?: boolean
  refresh: () => Promise<void>
}>()
const { busy, feedback, run } = useOperation()
const picker = ref<HTMLInputElement>()
const pending = ref<{
  id: string
  path: string
  file: File
  uploaded: boolean
}>()
function upload() {
  return run(async () => {
    const file = picker.value?.files?.[0]
    if (
      !file ||
      !fileMimeTypes.some((mime) => mime === file.type) ||
      !file.size ||
      file.size > inventoryFileLimit
    )
      throw new Error('Choose a PDF, JPEG, PNG or WebP file up to 10 MiB.')
    if (pending.value?.file !== file) {
      const prepared = await hrCommand<{ id: string; path: string }>(
        'file.prepare',
        {
          employeeId: props.employeeId,
          caseId: props.caseId ?? null,
          name: file.name.slice(0, 180),
          mimeType: file.type,
        },
      )
      pending.value = { ...prepared, file, uploaded: false }
    }
    const transfer = pending.value
    if (!transfer.uploaded) {
      const { error } = await (
        await staffAuth()
      ).storage
        .from('erp-private')
        .upload(transfer.path, file, { contentType: file.type, upsert: false })
      if (error && String(error.statusCode) !== '409')
        throw new Error(
          'The upload could not be completed. Retry the same file.',
        )
      transfer.uploaded = true
    }
    await hrCommand('file.finalize', { id: transfer.id })
    pending.value = undefined
    if (picker.value) picker.value.value = ''
    await props.refresh()
  }, 'Supporting document uploaded.')
}
function download(file: HrFile) {
  return run(async () => {
    const { data, error } = await (
      await staffAuth()
    ).storage
      .from('erp-private')
      .createSignedUrl('hr/' + file.id, 60, { download: file.name })
    if (error || !data) throw new Error('This document is unavailable.')
    const link = document.createElement('a')
    link.href = data.signedUrl
    link.click()
  })
}
</script>
<template>
  <div>
    <p v-if="feedback" role="status">{{ feedback }}</p>
    <form
      v-if="!readOnly"
      class="erp-form sm:grid-cols-[1fr_auto]"
      @submit.prevent="upload"
    >
      <label
        >Supporting document<input
          ref="picker"
          type="file"
          accept=".pdf,.png,.jpg,.jpeg,.webp"
          required
      /></label>
      <button class="erp-button self-end" :disabled="busy">
        Upload document
      </button>
    </form>
    <ul class="mt-3 divide-y divide-line">
      <li v-for="file in files" :key="file.id" class="py-2">
        <button
          class="erp-button"
          type="button"
          :disabled="busy"
          @click="download(file)"
        >
          {{ file.name }}
        </button>
      </li>
    </ul>
  </div>
</template>
