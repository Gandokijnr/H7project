<script setup lang="ts">
import { portalAuth, portalRequest } from '~/features/portal/session'
import { useOperation } from '~/features/core/data'
const email = ref('')
const password = ref('')
const { busy, feedback, run } = useOperation()
function enter() {
  return run(async () => {
    const { auth } = await portalAuth()
    const { error } = await auth.signInWithPassword({
      email: email.value,
      password: password.value,
    })
    if (error) throw new Error('Unable to sign in with those credentials.')
    try {
      await portalRequest('/session')
    } catch {
      await auth.signOut({ scope: 'local' })
      throw new Error('This account has no active customer portal access.')
    }
    await navigateTo('/portal')
  })
}
function recover() {
  return run(async () => {
    if (!email.value.trim()) throw new Error('Enter your email address first.')
    const { error } = await (
      await portalAuth()
    ).auth.resetPasswordForEmail(email.value, {
      redirectTo: new URL('/portal/password', window.location.origin).href,
    })
    if (error)
      throw new Error('Password reset is unavailable. Try again later.')
  }, 'If the email is registered, a password reset link will arrive shortly.')
}
</script>

<template>
  <div class="mx-auto max-w-md">
    <h1 class="mb-6 text-3xl font-semibold">Customer sign-in</h1>
    <UiCard>
      <form class="erp-form" @submit.prevent="enter">
        <label
          >Email
          <input v-model="email" type="email" autocomplete="email" required
        /></label>
        <label
          >Password
          <input
            v-model="password"
            type="password"
            autocomplete="current-password"
            required
        /></label>
        <button type="submit" class="erp-primary" :disabled="busy">
          Sign in
        </button>
        <button
          type="button"
          class="erp-button"
          :disabled="busy"
          @click="recover"
        >
          Reset password
        </button>
      </form>
      <p v-if="feedback" class="mt-4" role="status">{{ feedback }}</p>
    </UiCard>
  </div>
</template>
