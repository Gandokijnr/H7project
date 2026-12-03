<script setup lang="ts">
import { portalAuth, portalRequest } from '~/features/portal/session'
import { useOperation } from '~/features/core/data'
const { busy, feedback, run } = useOperation()
const ready = ref(false)
const password = ref('')
const confirmed = ref('')
type PasswordLink =
  | { token_hash: string; type: 'invite' | 'recovery' }
  | { code: string }
  | { access_token: string; refresh_token: string }
let link: PasswordLink | undefined
let verified = false
const linkError = ref('')
onMounted(() => {
  const fragment = new URLSearchParams(window.location.hash.slice(1))
  const query = new URLSearchParams(window.location.search)
  window.history.replaceState(
    window.history.state,
    '',
    window.location.pathname,
  )
  if (
    [fragment, query].some(
      (params) => params.has('error') || params.has('error_code'),
    )
  ) {
    linkError.value =
      'This link is invalid or expired. Request a new password reset email.'
    return
  }
  const code = query.get('code')
  if (code) link = { code }
  else {
    for (const params of [fragment, query]) {
      const type = params.get('type')
      const token_hash = params.get('token_hash')
      if ((type === 'invite' || type === 'recovery') && token_hash) {
        link = { type, token_hash }
        break
      }
    }
    const access_token = fragment.get('access_token')
    const refresh_token = fragment.get('refresh_token')
    if (
      !link &&
      access_token &&
      refresh_token &&
      ['invite', 'recovery'].includes(fragment.get('type') ?? '')
    )
      link = { access_token, refresh_token }
  }
  ready.value = Boolean(link)
})
function save() {
  return run(async () => {
    if (password.value !== confirmed.value)
      throw new Error('The passwords must match.')
    const { auth } = await portalAuth()
    if (!verified) {
      if (!link) return
      const result =
        'code' in link
          ? await auth.exchangeCodeForSession(link.code)
          : 'token_hash' in link
            ? await auth.verifyOtp(link)
            : await auth.setSession(link)
      if (result.error || !result.data.session)
        throw new Error(
          'This link could not be verified. Request a fresh reset email and open it in the same browser tab.',
        )
      verified = true
      link = undefined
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
      <p v-else>
        {{
          linkError ||
          'Open the link in your invitation or password recovery email.'
        }}
      </p>
      <NuxtLink
        v-if="!ready"
        to="/portal/login"
        class="mt-4 inline-block underline"
        >Go to customer sign-in</NuxtLink
      >
      <p v-if="feedback" class="mt-4" role="status">{{ feedback }}</p>
    </UiCard>
  </div>
</template>
