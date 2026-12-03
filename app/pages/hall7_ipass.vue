<script setup lang="ts">
import type { ApiSuccess } from '#shared/contracts/api'
import { staffAuth } from '~/features/auth/session'

type BootstrapStatus = {
  enabled: boolean
  available: boolean
}

const setup = ref<BootstrapStatus | null>(null)
const email = ref('')
const displayName = ref('')
const password = ref('')
const confirmation = ref('')
const busy = ref(false)
const loading = ref(true)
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
  } catch (error) {
    message.value = getErrorMessage(error)
  } finally {
    loading.value = false
  }
})

async function submit() {
  if (password.value !== confirmation.value) {
    message.value = 'The passwords must match.'
    return
  }
  if (!setup.value?.available) return

  busy.value = true
  message.value = ''
  try {
    const { data, error } = await (
      await staffAuth()
    ).auth.signUp({
      email: email.value.trim().toLowerCase(),
      password: password.value,
      options: {
        data: { display_name: displayName.value.trim() },
        emailRedirectTo: new URL('/auth/password', window.location.origin).href,
      },
    })
    if (error) throw error
    if (data.session) {
      const { error: signOutError } = await (
        await staffAuth()
      ).auth.signOut({ scope: 'local' })
      if (signOutError)
        throw new Error(
          'Email confirmation is disabled and the temporary session could not be cleared. Sign out before continuing.',
        )
      throw new Error(
        'Email confirmation must be enabled before the first administrator can register.',
      )
    }
    message.value =
      'Check your email and confirm your address. You can sign in after confirmation.'
  } catch (error) {
    message.value = getErrorMessage(error)
  } finally {
    busy.value = false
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
    <h1 class="mb-3 text-3xl font-semibold">
      Register the first administrator
    </h1>
    <p class="mb-6 text-muted">
      The first person to confirm their email and complete registration becomes
      the administrator. Later accounts need an invitation from staff.
    </p>

    <UiCard>
      <p v-if="loading" role="status">Checking registration availability...</p>
      <template v-else-if="!setup">
        <p role="alert">
          {{ message || 'Registration is currently unavailable.' }}
        </p>
      </template>
      <template v-else-if="!setup.enabled">
        <p role="status">
          First-administrator registration is not configured for this
          deployment.
        </p>
      </template>
      <template v-else-if="!setup.available">
        <p role="status">
          First-administrator registration is complete. Sign in or ask an
          administrator for an invitation.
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
            v-model="email"
            required
            maxlength="254"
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
