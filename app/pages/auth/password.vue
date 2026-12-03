<script setup lang="ts">
import { staffAuth, useStaffSession } from '~/features/auth/session'

const password = ref('')
const confirmation = ref('')
const message = ref('')
const ready = ref(false)
const busy = ref(false)
const session = useStaffSession()
let token = ''
let type: 'invite' | 'recovery' | 'signup' = 'invite'
let verified = false

onMounted(() => {
  const params = new URLSearchParams(window.location.hash.slice(1))
  window.history.replaceState(
    window.history.state,
    '',
    window.location.pathname,
  )
  const purpose = params.get('type')
  token = params.get('token_hash') ?? ''
  if (
    (purpose === 'invite' || purpose === 'recovery' || purpose === 'signup') &&
    token
  ) {
    type = purpose
    ready.value = true
    if (type === 'signup') {
      message.value = 'Confirm your email to finish registration.'
    }
  } else {
    message.value =
      'Open a valid invitation or reset email to set your password.'
  }
})

async function submit() {
  if (password.value !== confirmation.value) {
    message.value = 'The passwords must match.'
    return
  }
  busy.value = true
  message.value = ''
  try {
    const { auth } = await staffAuth()
    if (!verified) {
      const { error } = await auth.verifyOtp({ token_hash: token, type })
      if (error) {
        message.value = 'This link is invalid or has expired.'
        return
      }
      token = ''
      verified = true
    }
    if (type !== 'signup') {
      const { error } = await auth.updateUser({ password: password.value })
      if (error) {
        message.value =
          'The password could not be saved. Choose a different password and try again.'
        return
      }
    }
    await session.finishSignIn()
    await navigateTo('/workspace/tasks')
  } catch (error) {
    message.value =
      error instanceof Error
        ? error.message
        : 'The password could not be saved.'
  } finally {
    busy.value = false
    password.value = ''
    confirmation.value = ''
  }
}
</script>

<template>
  <div class="max-w-md">
    <h1 class="mb-6 text-3xl font-semibold">
      {{ type === 'signup' ? 'Confirm your email' : 'Set your password' }}
    </h1>
    <UiCard>
      <form
        v-if="ready && type !== 'signup'"
        class="erp-form"
        @submit.prevent="submit"
      >
        <label
          >New password<input
            v-model="password"
            required
            minlength="12"
            type="password"
            autocomplete="new-password"
        /></label>
        <label
          >Confirm password<input
            v-model="confirmation"
            required
            minlength="12"
            type="password"
            autocomplete="new-password"
        /></label>
        <button class="erp-primary" :disabled="busy">Save password</button>
      </form>
      <button
        v-else-if="ready"
        class="erp-primary"
        :disabled="busy"
        @click="submit"
      >
        {{ busy ? 'Confirming…' : 'Confirm email and continue' }}
      </button>
      <p v-if="message" class="mt-4" role="status">{{ message }}</p>
    </UiCard>
  </div>
</template>
