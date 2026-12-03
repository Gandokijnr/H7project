import type { AdminResources } from '#shared/contracts/administration'
import type { AdminAction } from '#shared/validation/administration'
import { staffRequest } from '~/features/auth/session'
import { downloadBlob } from '~/features/finance/data'

export async function adminList<K extends keyof AdminResources>(
  resource: K,
  filters: Record<string, string> = {},
) {
  const entries: AdminResources[K][] = []
  for (let page = 1; ; page++) {
    const query = new URLSearchParams({
      ...filters,
      page: String(page),
      pageSize: '100',
    })
    const rows = await staffRequest<AdminResources[K][]>(
      `/api/v1/administration/${resource}?${query}`,
    )
    entries.push(...rows)
    if (rows.length < 100) return entries
  }
}
export function adminCommand<T = { id: string | null }>(
  action: AdminAction,
  body: object,
) {
  return staffRequest<T>('/api/v1/administration/commands/' + action, {
    method: 'POST',
    body,
  })
}
export async function adminPdf(id: string) {
  const { filename, content } = await staffRequest<{
    filename: string
    content: string
  }>('/api/v1/administration/documents/' + id)
  downloadBlob(
    filename,
    new Blob([Uint8Array.from(atob(content), (char) => char.charCodeAt(0))], {
      type: 'application/pdf',
    }),
  )
}
