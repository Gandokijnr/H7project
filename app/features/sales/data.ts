import type { SalesResources } from '#shared/contracts/sales'
import type { SalesAction } from '#shared/validation/sales'
import { staffRequest } from '~/features/auth/session'

export async function salesList<K extends keyof SalesResources>(
  resource: K,
  filters: Record<string, string> = {},
) {
  const results: SalesResources[K][] = []
  for (let page = 1; ; page++) {
    const query = new URLSearchParams({
      ...filters,
      page: String(page),
      pageSize: '100',
    })
    const items = await staffRequest<SalesResources[K][]>(
      `/api/v1/sales/${resource}?${query}`,
    )
    results.push(...items)
    if (items.length < 100) return results
  }
}
export function salesCommand(action: SalesAction, body: object) {
  return staffRequest<{ id: string | null }>(
    '/api/v1/sales/commands/' + action,
    { method: 'POST', body },
  )
}
export function localInput(time: string | null) {
  if (!time) return ''
  const date = new Date(time)
  return new Date(date.getTime() - date.getTimezoneOffset() * 60000)
    .toISOString()
    .slice(0, 16)
}
