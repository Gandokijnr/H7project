<script setup lang="ts">
import { staffAuth, useStaffSession } from '~/features/auth/session'

const email = ref('')
const password = ref('')
const reset = ref(false)
const busy = ref(false)
const message = ref('')
const session = useStaffSession()

function toggleReset() {
  reset.value = !reset.value
  message.value = ''
}

async function submit() {
  busy.value = true
  message.value = ''
  try {
    if (reset.value) {
      await (
        await staffAuth()
      ).auth.resetPasswordForEmail(email.value, {
        redirectTo: new URL('/auth/password', window.location.origin).href,
      })
      message.value =
        'If an account exists, a password reset email will arrive shortly.'
    } else {
      await session.login(email.value, password.value)
      await navigateTo('/workspace/tasks')
    }
  } catch (error) {
    message.value =
      error instanceof Error
        ? error.message
        : 'Staff authentication is unavailable.'
  } finally {
    password.value = ''
    busy.value = false
  }
}
</script>

<template>
  <div class="max-w-md">
    <h1 class="mb-6 text-3xl font-semibold">
      {{ reset ? 'Reset password' : 'Staff sign in' }}
    </h1>
    <UiCard>
      <form class="erp-form" @submit.prevent="submit">
        <label
          >Work email<input
            v-model="email"
            required
            type="email"
            autocomplete="username"
        /></label>
        <label v-if="!reset"
          >Password<input
            v-model="password"
            required
            type="password"
            autocomplete="current-password"
        /></label>
        <button class="erp-primary" :disabled="busy">
          {{ reset ? 'Send reset email' : 'Sign in' }}
        </button>
        <p v-if="message" role="status">{{ message }}</p>
      </form>
      <button
        class="mt-4 underline underline-offset-4"
        type="button"
        @click="toggleReset"
      >
        {{ reset ? 'Back to sign in' : 'Forgot password?' }}
      </button>
      <NuxtLink
        v-if="!reset"
        class="mt-4 block underline underline-offset-4"
        to="/hall7_ipass"
      >
        Register the first administrator
      </NuxtLink>
    </UiCard>
  </div>
</template>
