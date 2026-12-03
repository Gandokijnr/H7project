<script setup lang="ts">
import { portalAuth, portalRequest } from '~/features/portal/session'
import { useOperation } from '~/features/core/data'
const { busy, feedback, run } = useOperation()
const ready = ref(false)
const password = ref('')
const confirmed = ref('')
let token = ''
let type: 'invite' | 'recovery' = 'invite'
let verified = false
onMounted(() => {
  const params = new URLSearchParams(window.location.hash.slice(1))
  window.history.replaceState(
    window.history.state,
    '',
    window.location.pathname,
  )
  const requestType = params.get('type')
  token = params.get('token_hash') ?? ''
  if ((requestType === 'invite' || requestType === 'recovery') && token) {
    type = requestType
    ready.value = true
  }
})
function save() {
  return run(async () => {
    if (password.value !== confirmed.value)
      throw new Error('The passwords must match.')
    const { auth } = await portalAuth()
    if (!verified) {
      const { error } = await auth.verifyOtp({ token_hash: token, type })
      if (error) throw new Error('This link is invalid or expired.')
      verified = true
      token = ''
    }
    try {
      await portalRequest('/session')
    } catch {
      throw new Error(
        'This customer account is unavailable. Contact Hall 7 if your invitation was recent.',
      )
    }
    const { error } = await auth.updateUser({ password: password.value })
    if (error)
      throw new Error(
        'The password could not be saved. Choose a different password.',
      )
    await navigateTo('/portal')
  })
}
</script>

<template>
  <div class="mx-auto max-w-md">
    <h1 class="mb-6 text-3xl font-semibold">Set your customer password</h1>
    <UiCard>
      <form v-if="ready" class="erp-form" @submit.prevent="save">
        <label
          >New password
          <input
            v-model="password"
            type="password"
            autocomplete="new-password"
            minlength="12"
            required
        /></label>
        <label
          >Confirm password
          <input
            v-model="confirmed"
            type="password"
            autocomplete="new-password"
            minlength="12"
            required
        /></label>
        <button class="erp-primary" :disabled="busy">Save password</button>
      </form>
      <p v-else>Open the link in your invitation or password recovery email.</p>
      <p v-if="feedback" class="mt-4" role="status">{{ feedback }}</p>
    </UiCard>
  </div>
</template>
