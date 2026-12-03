<script setup lang="ts">
import type { ApiSuccess } from '#shared/contracts/api'
import type { Unit } from '#shared/contracts/inventory'
import { fileMimeTypes } from '#shared/validation/inventory'
import {
  constructionFileLimit,
  constructionFileTypes,
} from '#shared/validation/construction'
import { Upload } from 'tus-js-client'
import { staffAuth, staffRequest } from '~/features/auth/session'
import { formatLabel, useOperation, usePermissions } from '~/features/core/data'
import type { ConstructionFile } from './data'

const props = defineProps<{
  projectId: string
  units: Unit[]
  files: ConstructionFile[]
  refresh: () => Promise<void>
}>()
const { can } = usePermissions()
const { busy, feedback, run } = useOperation()
const picker = ref<HTMLInputElement>()
const camera = ref<HTMLInputElement>()
const category = ref<(typeof constructionFileTypes)[number]>('architecture')
const unitId = ref('')
const previous = ref('')
const progress = ref<number>()
const availableVersions = computed(() =>
  props.files.filter(
    (row) =>
      row.storage_scope === 'construction' &&
      !props.files.some((next) => next.previous_id === row.id),
  ),
)
const bucket = 'erp-construction'

function endpoint(origin: string) {
  const target = new URL(origin)
  if (/^[a-z0-9]+\.supabase\.co$/.test(target.hostname))
    target.hostname = target.hostname.replace(
      '.supabase.co',
      '.storage.supabase.co',
    )
  return new URL('/storage/v1/upload/resumable', target).href
}

async function verifyFile(file: File) {
  const bytes = new Uint8Array(await file.slice(0, 12).arrayBuffer())
  const text = new TextDecoder().decode(bytes)
  const valid =
    file.type === 'application/pdf'
      ? text.startsWith('%PDF-')
      : file.type === 'image/png'
        ? bytes[0] === 137 && text.slice(1, 4) === 'PNG'
        : file.type === 'image/jpeg'
          ? bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
          : file.type === 'image/webp' &&
            text.startsWith('RIFF') &&
            text.slice(8, 12) === 'WEBP'
  if (!valid)
    throw new Error('The file content does not match its declared type.')
}

function upload() {
  return run(async () => {
    const file = camera.value?.files?.[0] ?? picker.value?.files?.[0]
    if (
      !file ||
      !fileMimeTypes.some((type) => type === file.type) ||
      !file.size ||
      file.size > constructionFileLimit
    )
      throw new Error('Choose a PDF, JPEG, PNG or WebP file up to 50 MB.')
    await verifyFile(file)
    const client = await staffAuth()
    const {
      data: { session },
    } = await client.auth.getSession()
    if (!session) throw new Error('Sign in before uploading.')
    const { data: config } = await $fetch<
      ApiSuccess<{ url: string; key: string }>
    >('/api/v1/auth/config')
    const key =
      'hall7-construction-upload:' +
      JSON.stringify([
        session.user.id,
        props.projectId,
        unitId.value,
        previous.value,
        category.value,
        file.name,
        file.size,
        file.lastModified,
      ])
    let transfer: { id: string; path: string; uploaded?: boolean } | undefined
    const cached = sessionStorage.getItem(key)
    if (cached) transfer = JSON.parse(cached)
    if (!transfer) {
      transfer = await staffRequest<{ id: string; path: string }>(
        '/api/v1/construction/commands/file.prepare',
        {
          method: 'POST',
          body: {
            projectId: props.projectId,
            unitId: unitId.value || null,
            previousId: previous.value || null,
            name: file.name.slice(0, 180),
            classification: category.value,
            mimeType: file.type,
            size: file.size,
          },
        },
      )
      sessionStorage.setItem(key, JSON.stringify(transfer))
    }
    if (!transfer.uploaded) {
      const destination = transfer.path
      progress.value = 0
      await new Promise<void>((resolve, reject) => {
        const request = new Upload(file, {
          endpoint: endpoint(config.url),
          chunkSize: 6 * 1024 * 1024,
          retryDelays: [0, 1000, 3000, 5000],
          headers: {
            authorization: 'Bearer ' + session.access_token,
            apikey: config.key,
          },
          metadata: {
            bucketName: bucket,
            objectName: destination,
            contentType: file.type,
          },
          fingerprint: () => Promise.resolve(key),
          removeFingerprintOnSuccess: true,
          onProgress: (sent, total) => {
            progress.value = Math.round((sent / total) * 100)
          },
          onSuccess: () => resolve(),
          onError: () =>
            reject(
              new Error('Upload interrupted. Retry the same file to resume.'),
            ),
        })
        void request
          .findPreviousUploads()
          .then((uploads) => {
            if (uploads[0]) request.resumeFromPreviousUpload(uploads[0])
            request.start()
          })
          .catch(reject)
      })
      transfer.uploaded = true
      sessionStorage.setItem(key, JSON.stringify(transfer))
    }
    await staffRequest('/api/v1/construction/commands/file.finalize', {
      method: 'POST',
      body: { projectId: props.projectId, id: transfer.id },
    })
    sessionStorage.removeItem(key)
    progress.value = undefined
    previous.value = ''
    if (picker.value) picker.value.value = ''
    if (camera.value) camera.value.value = ''
    await props.refresh()
  }, 'Construction file uploaded.')
}

function download(file: ConstructionFile) {
  return run(async () => {
    const storage = (await staffAuth()).storage
    const path = props.projectId + '/' + file.id
    const { data, error } =
      file.storage_scope === 'construction'
        ? await storage
            .from(bucket)
            .createSignedUrl(path, 60, { download: file.name })
        : await storage
            .from('erp-private')
            .createSignedUrl('inventory/' + path, 60, { download: file.name })
    if (error || !data) throw new Error('The file is unavailable.')
    const link = document.createElement('a')
    link.href = data.signedUrl
    link.click()
  })
}
function revise(row: ConstructionFile) {
  previous.value = row.id
  unitId.value = row.unit_id ?? ''
  if (
    row.classification &&
    constructionFileTypes.some((item) => item === row.classification)
  )
    category.value =
      row.classification as (typeof constructionFileTypes)[number]
  picker.value?.focus()
}
</script>

<template>
  <UiCard>
    <h2 class="erp-heading">Construction document repository</h2>
    <p v-if="feedback" role="status" class="mb-3">{{ feedback }}</p>
    <form
      v-if="can('construction.record')"
      class="erp-form mb-4 sm:grid-cols-2"
      @submit.prevent="upload"
    >
      <label
        >Classification<select v-model="category">
          <option
            v-for="value in constructionFileTypes"
            :key="value"
            :value="value"
          >
            {{ formatLabel(value) }}
          </option>
        </select></label
      >
      <label
        >Property unit<select v-model="unitId" :disabled="Boolean(previous)">
          <option value="">Project document</option>
          <option v-for="row in units" :key="row.id" :value="row.id">
            {{ row.reference }}
          </option>
        </select></label
      >
      <label
        >File<input
          ref="picker"
          type="file"
          accept=".pdf,.png,.jpg,.jpeg,.webp"
          @change="camera && (camera.value = '')"
      /></label>
      <label v-if="category === 'site_photo'" class="lg:hidden"
        >Take a site photo<input
          ref="camera"
          type="file"
          accept="image/jpeg,image/png,image/webp"
          capture="environment"
          @change="picker && (picker.value = '')"
      /></label>
      <p v-if="previous" class="text-sm">
        Replacing {{ files.find((row) => row.id === previous)?.name }}
        <button type="button" class="erp-button" @click="previous = ''">
          Cancel revision
        </button>
      </p>
      <button class="erp-primary self-end" :disabled="busy">
        {{ previous ? 'Upload revision' : 'Upload file' }}
      </button>
      <progress
        v-if="progress !== undefined"
        :value="progress"
        max="100"
        aria-label="Upload progress"
      >
        {{ progress }}%
      </progress>
    </form>
    <ul class="divide-y divide-line">
      <li
        v-for="row in files"
        :key="row.id"
        class="flex flex-wrap items-center justify-between gap-2 py-3"
      >
        <div>
          <p>{{ row.name }}</p>
          <p class="text-sm text-muted">
            {{
              row.classification
                ? formatLabel(row.classification)
                : 'Inventory file'
            }}
            · Version {{ row.file_version }}
          </p>
        </div>
        <div class="flex gap-2">
          <button
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="download(row)"
          >
            Download
          </button>
          <button
            v-if="
              can('construction.record') &&
              availableVersions.some((entry) => entry.id === row.id)
            "
            type="button"
            class="erp-button"
            :disabled="busy"
            @click="revise(row)"
          >
            Upload revision
          </button>
        </div>
      </li>
    </ul>
  </UiCard>
</template>
