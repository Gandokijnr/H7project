import type { CoreResources } from '#shared/contracts/core'
import type { CommandName } from '#shared/validation/core'
import { staffRequest, useStaffSession } from '~/features/auth/session'

export async function list<K extends keyof CoreResources>(
  resource: K,
  parent?: string,
) {
  const results: CoreResources[K][] = []
  for (let page = 1; ; page++) {
    const query = new URLSearchParams({ page: String(page), pageSize: '100' })
    if (parent) query.set('parent', parent)
    const rows = await staffRequest<CoreResources[K][]>(
      `/api/v1/core/${resource}?${query}`,
    )
    results.push(...rows)
    if (rows.length < 100) return results
  }
}

export function command(action: CommandName, body: object) {
  return staffRequest<{ id: string | null }>(
    `/api/v1/core/commands/${action}`,
    { method: 'POST', body },
  )
}

export function usePermissions() {
  const session = useStaffSession()
  return {
    can: (...codes: string[]) =>
      codes.some((code) => session.context?.permissions.includes(code)),
    global: (...codes: string[]) =>
      codes.some((code) => session.context?.globalPermissions.includes(code)),
  }
}

export function memberName(
  members: { id: string; display_name: string }[],
  id: string | null,
) {
  return (
    members.find((member) => member.id === id)?.display_name ??
    (id ? 'Inactive or unavailable staff' : 'Unassigned')
  )
}

export function formatLabel(value: string) {
  return value
    .replaceAll('_', ' ')
    .replace(/^./, (character) => character.toUpperCase())
}

export function useOperation() {
  const busy = ref(false)
  const feedback = ref('')
  async function run(work: () => Promise<unknown>, success = '') {
    if (busy.value) return
    busy.value = true
    feedback.value = ''
    try {
      await work()
      feedback.value = success
    } catch (error) {
      const failure = error as { data?: { error?: { message?: string } } }
      feedback.value =
        failure?.data?.error?.message ??
        (error instanceof Error && !('statusCode' in error)
          ? error.message
          : 'The request could not be completed.')
    } finally {
      busy.value = false
    }
  }
  return { busy, feedback, run }
}
