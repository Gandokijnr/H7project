import { readFile } from 'node:fs/promises'
import { unzipSync, strFromU8 } from 'fflate'
import { PDFDocument } from 'pdf-lib'
import { createApp, toWebHandler } from 'h3'
import { describe, expect, it, vi } from 'vitest'
import type { ManagementReport } from '../../shared/contracts/reporting'
import {
  reportQuery,
  reportingKpiInput,
} from '../../shared/validation/reporting'
import { csvReport, excelReport } from '../../server/modules/reporting/tabular'
import { exportReport } from '../../server/modules/reporting/export'
import reportingHandler from '../../server/api/v1/reporting/index.get'

const access = vi.hoisted(() => ({
  permissions: [] as string[],
  report: vi.fn(),
}))
vi.mock('../../server/core/auth', () => ({
  requireUser: async () => ({ supabase: {} }),
}))
vi.mock('../../server/modules/core/database', () => ({
  getStaffContext: async () => ({ globalPermissions: access.permissions }),
}))
vi.mock('../../server/modules/reporting/database', () => ({
  loadManagementReport: access.report,
}))

const rows = [
  [{ value: '=SUM(1,2)' }, { value: 'A & B < C' }, { value: 'a"b' }],
  [
    { value: '-1.25', numeric: true },
    { value: '12345678901234567.89', numeric: true },
  ],
]

describe('management report filters and exports', () => {
  it('rejects authenticated exports without the separate export grant', async () => {
    access.permissions = ['reporting.view']
    const app = createApp().use(reportingHandler)
    const fetch = toWebHandler(app)
    const url = 'http://localhost/?from=2026-12-01&to=2026-12-03'
    for (const format of ['pdf', 'xlsx', 'csv']) {
      const response = await fetch(new Request(url + '&format=' + format))
      expect(response.status).toBe(403)
    }
    expect(access.report).not.toHaveBeenCalled()
    access.report.mockResolvedValueOnce({ metrics: [] })
    expect((await fetch(new Request(url))).status).toBe(200)
    expect(access.report).toHaveBeenCalledOnce()
  })

  it('validates inclusive comparison periods and decimal targets', () => {
    expect(
      reportQuery.safeParse({
        from: '2026-01-01',
        to: '2026-12-31',
        format: 'xlsx',
        status: 'verified',
      }).success,
    ).toBe(true)
    expect(
      reportQuery.safeParse({ from: '2026-12-01', to: '2026-11-01' }).success,
    ).toBe(false)
    expect(
      reportQuery.safeParse({ from: '2026-01-01', to: '2027-01-02' }).success,
    ).toBe(true)
    expect(
      reportQuery.safeParse({ from: '2026-02-30', to: '2026-03-01' }).success,
    ).toBe(false)
    expect(
      reportingKpiInput.safeParse({
        name: 'Collections',
        description: 'Net verified collections',
        metric: 'collections',
        target: '1000000.1250',
        departmentId: '80000000-0000-4000-8000-000000000001',
        direction: 'at_least',
        from: '2026-12-01',
        to: '2026-12-31',
      }).success,
    ).toBe(true)
  })

  it('prevents CSV formulas and preserves decimal text', () => {
    const csv = csvReport(rows)
    expect(csv).toContain(`"'=SUM(1,2)","A & B < C","a""b"`)
    expect(csv).toContain('"-1.25","12345678901234567.89"')
  })

  it('writes a native Excel workbook with literal text and exact large amounts', () => {
    const archive = unzipSync(excelReport(rows))
    expect(archive['[Content_Types].xml']).toBeDefined()
    const sheet = strFromU8(archive['xl/worksheets/sheet1.xml']!)
    expect(sheet).toContain('=SUM(1,2)')
    expect(sheet).not.toContain('<f>')
    expect(sheet).toContain('A &amp; B &lt; C')
    expect(sheet).toContain('<v>-1.25</v>')
    expect(sheet).toContain('xml:space="preserve">12345678901234567.89</t>')
  })

  it('generates PDF and tabular reports from the same report rows', async () => {
    const report: ManagementReport = {
      from: '2026-12-01',
      to: '2026-12-03',
      previousFrom: '2026-11-28',
      previousTo: '2026-11-30',
      evaluatedAt: '2026-12-03T15:00:00Z',
      metrics: [
        {
          section: 'Finance',
          code: 'collections',
          label: 'Net verified collections',
          unit: 'NGN',
          current: '12345.67',
          previous: '500.00',
        },
      ],
      departments: [],
      work: [],
      kpis: [],
    }
    vi.stubGlobal('useStorage', () => ({
      getItemRaw: (file: string) =>
        readFile(
          new URL(
            '../../node_modules/@fontsource/noto-sans/files/' + file,
            import.meta.url,
          ),
        ),
    }))
    try {
      const pdf = await exportReport(report, 'pdf', 'Finance')
      expect(pdf.filename).toBe('hall7-finance-2026-12-01-to-2026-12-03.pdf')
      expect(
        (
          await PDFDocument.load(Buffer.from(pdf.content, 'base64'))
        ).getPageCount(),
      ).toBeGreaterThan(0)
      const csv = await exportReport(report, 'csv', 'Finance')
      expect(Buffer.from(csv.content, 'base64').toString()).toContain(
        '"Net verified collections","NGN","12345.67","500.00"',
      )
    } finally {
      vi.unstubAllGlobals()
    }
  })
})
