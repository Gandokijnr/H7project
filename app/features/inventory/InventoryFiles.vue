<script setup lang="ts">
import type { FileMime, ProjectFile } from '#shared/contracts/inventory'
import { fileMimeTypes, inventoryFileLimit } from '#shared/validation/inventory'
import { staffAuth } from '~/features/auth/session'
import { useOperation } from '~/features/core/data'
import { inventoryAll, inventoryCommand } from './data'

const props = defineProps<{
  project: string
  unit?: string
  editable: boolean
}>()
const emit = defineEmits<{ changed: [] }>()
const { run, busy, feedback } = useOperation()
const files = ref<ProjectFile[]>([])
const picker = ref<HTMLInputElement>()
const kind = ref<'document' | 'photo'>('document')
const preview = ref<{ url: string; name: string }>()
const pending = ref<{
  id: string
  path: string
  file: File
  uploaded: boolean
}>()

async function refresh() {
  files.value = await inventoryAll('files', {
    project: props.project,
    ...(props.unit ? { unit: props.unit } : {}),
  })
}
onMounted(() => run(refresh))

function closePreview() {
  if (preview.value) URL.revokeObjectURL(preview.value.url)
  preview.value = undefined
}
onBeforeUnmount(closePreview)

function upload() {
  return run(async () => {
    const file = picker.value?.files?.[0]
    if (
      !file ||
      !fileMimeTypes.includes(file.type as FileMime) ||
      !file.size ||
      file.size > inventoryFileLimit
    )
      throw new Error('Choose a PDF, JPEG, PNG, or WebP file up to 10 MB.')
    if (!pending.value || pending.value.file !== file) {
      const prepared = await inventoryCommand<{ id: string; path: string }>(
        'document.prepare',
        {
          projectId: props.project,
          unitId: props.unit,
          name: file.name.slice(0, 180),
          kind: kind.value,
          mimeType: file.type,
        },
      )
      pending.value = { ...prepared, file, uploaded: false }
    }
    const transfer = pending.value
    if (!transfer.uploaded) {
      const storage = (await staffAuth()).storage.from('erp-private')
      const { error } = await storage.upload(transfer.path, file, {
        contentType: file.type,
        upsert: false,
      })
      if (error && String(error.statusCode) !== '409')
        throw new Error('The file could not be uploaded. Try again.')
      transfer.uploaded = true
    }
    await inventoryCommand('document.finalize', { id: transfer.id })
    pending.value = undefined
    if (picker.value) picker.value.value = ''
    await refresh()
    emit('changed')
  }, 'File uploaded.')
}

function open(file: ProjectFile, photo = false) {
  return run(async () => {
    const storage = (await staffAuth()).storage.from('erp-private')
    const { data, error } = await storage.download(
      `inventory/${file.project_id}/${file.id}`,
    )
    if (error || !data) throw new Error('The file is unavailable.')
    const url = URL.createObjectURL(data)
    if (photo) {
      closePreview()
      preview.value = { url, name: file.name }
    } else {
      const link = document.createElement('a')
      link.href = url
      link.download = file.name
      link.click()
      window.setTimeout(() => URL.revokeObjectURL(url), 1000)
    }
  })
}
</script>

<template>
  <UiCard>
    <h2 class="erp-heading">
      {{ unit ? 'Unit documents' : 'Project photographs and documents' }}
    </h2>
    <p v-if="feedback" class="mb-3" role="status">{{ feedback }}</p>
    <form
      v-if="editable"
      class="erp-form mb-5 sm:grid-cols-2"
      @submit.prevent="upload"
    >
      <label v-if="!unit"
        >File category<select v-model="kind" :disabled="busy">
          <option value="document">Supporting document</option>
          <option value="photo">Photograph</option>
        </select></label
      >
      <label
        >Choose file<input
          ref="picker"
          type="file"
          required
          :disabled="busy"
          :accept="
            kind === 'photo'
              ? 'image/jpeg,image/png,image/webp'
              : fileMimeTypes.join(',')
          "
      /></label>
      <button class="erp-primary sm:col-span-2" :disabled="busy">
        Upload file
      </button>
    </form>
    <p v-if="!files.length" class="text-sm text-muted">
      {{ busy ? 'Loading files…' : 'No supporting files.' }}
    </p>
    <ul v-else class="divide-y divide-line">
      <li
        v-for="file in files"
        :key="file.id"
        class="flex flex-wrap items-center justify-between gap-3 py-2"
      >
        <span class="break-all">{{ file.name }}</span>
        <div class="flex gap-2">
          <button
            v-if="file.kind === 'photo'"
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="open(file, true)"
          >
            View photo
          </button>
          <button
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="open(file)"
          >
            Download
          </button>
        </div>
      </li>
    </ul>
    <figure v-if="preview" class="mt-4 rounded-lg border border-line p-3">
      <button type="button" class="erp-button mb-3" @click="closePreview">
        Close photo
      </button>
      <img
        :src="preview.url"
        :alt="preview.name"
        class="max-h-96 max-w-full rounded-lg object-contain"
      />
    </figure>
  </UiCard>
</template>
