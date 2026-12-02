import type { FinanceResources } from '#shared/contracts/finance'
import type { FinanceAction } from '#shared/validation/finance'
import { staffRequest } from '~/features/auth/session'

export async function financeList<K extends keyof FinanceResources>(
  resource: K,
  filters: Record<string, string> = {},
) {
  const results: FinanceResources[K][] = []
  for (let page = 1; ; page++) {
    const query = new URLSearchParams({
      ...filters,
      page: String(page),
      pageSize: '100',
    })
    const rows = await staffRequest<FinanceResources[K][]>(
      `/api/v1/finance/${resource}?${query}`,
    )
    results.push(...rows)
    if (rows.length < 100) return results
  }
}
export function financeCommand<T = { id: string | null }>(
  action: FinanceAction,
  body: object,
) {
  return staffRequest<T>('/api/v1/finance/commands/' + action, {
    method: 'POST',
    body,
  })
}
export function downloadBlob(filename: string, blob: Blob) {
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = filename
  link.click()
  window.setTimeout(() => URL.revokeObjectURL(url), 1000)
}
export async function financeDocument(kind: 'invoice' | 'receipt', id: string) {
  const { filename, content } = await staffRequest<{
    filename: string
    content: string
  }>(`/api/v1/finance/documents/${kind}/${id}`)
  downloadBlob(
    filename,
    new Blob([Uint8Array.from(atob(content), (char) => char.charCodeAt(0))], {
      type: 'application/pdf',
    }),
  )
}
export function financeDate() {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Lagos',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date())
}
