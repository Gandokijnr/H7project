import type { InventoryResources } from '#shared/contracts/inventory'
import type { InventoryAction } from '#shared/validation/inventory'
import { staffRequest } from '~/features/auth/session'

export async function inventoryList<K extends keyof InventoryResources>(
  resource: K,
  filters: Record<string, string> = {},
): Promise<InventoryResources[K][]> {
  const query = new URLSearchParams({ pageSize: '100', ...filters })
  return staffRequest(`/api/v1/inventory/${resource}?${query}`)
}

export async function inventoryAll<K extends keyof InventoryResources>(
  resource: K,
  filters: Record<string, string> = {},
) {
  const items: InventoryResources[K][] = []
  for (let page = 1; ; page++) {
    const rows = await inventoryList(resource, {
      ...filters,
      page: String(page),
    })
    items.push(...rows)
    if (rows.length < 100) return items
  }
}

export function inventoryCommand<T = { id: string }>(
  action: InventoryAction,
  body: object,
) {
  return staffRequest<T>(`/api/v1/inventory/commands/${action}`, {
    method: 'POST',
    body,
  })
}

export function money(value: string) {
  const [whole = '0', fractional = ''] = value.split('.')
  return (
    '₦' +
    whole.replace(/\B(?=(\d{3})+(?!\d))/g, ',') +
    '.' +
    fractional.padEnd(2, '0')
  )
}
