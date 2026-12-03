import { staffRequest } from '~/features/auth/session'
import type { RelationsAction } from '#shared/validation/relations'

export async function relationsList<T>(resource: string, parent?: string) {
  const entries: T[] = []
  for (let page = 1; ; page++) {
    const query = new URLSearchParams({ page: String(page), pageSize: '100' })
    if (parent) query.set('parent', parent)
    const rows = await staffRequest<T[]>(
      `/api/v1/relations/${resource}?${query}`,
    )
    entries.push(...rows)
    if (rows.length < 100) return entries
  }
}
export function relationsCommand(action: RelationsAction, body: object) {
  return staffRequest<{ id: string }>(`/api/v1/relations/commands/${action}`, {
    method: 'POST',
    body,
  })
}
export function optionalTimestamp(value: string) {
  return value ? new Date(value).toISOString() : null
}
