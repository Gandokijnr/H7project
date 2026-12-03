<script setup lang="ts">
import type { ApiSuccess } from '#shared/contracts/api'

type BootstrapStatus = {
  enabled: boolean
  available: boolean
  email?: string
}

const setup = ref<BootstrapStatus | null>(null)
const displayName = ref('')
const setupCode = ref('')
const password = ref('')
const confirmation = ref('')
const busy = ref(false)
const loading = ref(true)
const complete = ref(false)
const message = ref('')

function getErrorMessage(error: unknown) {
  if (typeof error === 'object' && error !== null && 'data' in error) {
    const response = error.data
    if (
      typeof response === 'object' &&
      response !== null &&
      'error' in response
    ) {
      const failure = response.error
      if (
        typeof failure === 'object' &&
        failure !== null &&
        'message' in failure &&
        typeof failure.message === 'string'
      ) {
        return failure.message
      }
    }
  }
  return error instanceof Error
    ? error.message
    : 'Administrator registration failed.'
}

onMounted(async () => {
  try {
    const response = await $fetch<ApiSuccess<BootstrapStatus>>(
      '/api/v1/auth/bootstrap',
    )
    setup.value = response.data
  } catch {
    message.value = 'Administrator setup is currently unavailable.'
  } finally {
    loading.value = false
  }
})

async function submit() {
  if (password.value !== confirmation.value) {
    message.value = 'The passwords must match.'
    return
  }
  if (!setup.value?.email) return

  busy.value = true
  message.value = ''
  try {
    await $fetch<ApiSuccess<{ registered: boolean }>>(
      '/api/v1/auth/bootstrap',
      {
        method: 'POST',
        body: {
          email: setup.value.email,
          displayName: displayName.value,
          password: password.value,
          setupCode: setupCode.value,
        },
      },
    )
    complete.value = true
    if (setup.value) setup.value.available = false
    message.value =
      'The first administrator account is ready. Sign in to invite staff.'
  } catch (error) {
    message.value = getErrorMessage(error)
  } finally {
    busy.value = false
    setupCode.value = ''
    password.value = ''
    confirmation.value = ''
  }
}
</script>

<template>
  <div class="mx-auto max-w-md">
    <p class="mb-2 text-sm font-semibold uppercase tracking-wide text-muted">
      Hall 7 ERP
    </p>
    <h1 class="mb-3 text-3xl font-semibold">Set up the first administrator</h1>
    <p class="mb-6 text-muted">
      Register the initial administrator account. Once complete, this setup page
      cannot be used to create another administrator.
    </p>

    <UiCard>
      <p v-if="loading" role="status">Checking setup availability...</p>
      <template v-else-if="!setup">
        <p role="alert">
          {{ message || 'Administrator setup is currently unavailable.' }}
        </p>
      </template>
      <template v-else-if="!setup?.enabled">
        <p role="status">
          First-administrator setup is not configured for this deployment.
        </p>
      </template>
      <template v-else-if="!setup.available || complete">
        <p role="status">
          {{
            message ||
            'First-administrator setup is complete. Sign in to continue.'
          }}
        </p>
        <NuxtLink
          class="mt-4 inline-block underline underline-offset-4"
          to="/auth/login"
        >
          Go to staff sign in
        </NuxtLink>
      </template>
      <form v-else class="erp-form" @submit.prevent="submit">
        <label>
          Work email
          <input
            :value="setup.email"
            readonly
            type="email"
            autocomplete="email"
          />
        </label>
        <label>
          Full name
          <input
            v-model="displayName"
            required
            maxlength="120"
            autocomplete="name"
          />
        </label>
        <label>
          One-time setup code
          <input
            v-model="setupCode"
            required
            type="password"
            autocomplete="off"
          />
        </label>
        <label>
          Password
          <input
            v-model="password"
            required
            minlength="12"
            maxlength="128"
            type="password"
            autocomplete="new-password"
          />
        </label>
        <label>
          Confirm password
          <input
            v-model="confirmation"
            required
            minlength="12"
            maxlength="128"
            type="password"
            autocomplete="new-password"
          />
        </label>
        <button class="erp-primary" :disabled="busy">
          {{ busy ? 'Registering…' : 'Register first administrator' }}
        </button>
        <p v-if="message" role="status">{{ message }}</p>
      </form>
    </UiCard>
  </div>
</template>
