import { useStaffSession } from '~/features/auth/session'

export default defineNuxtRouteMiddleware(async () => {
  if (import.meta.server) return
  if (!(await useStaffSession().restore())) return navigateTo('/auth/login')
})
