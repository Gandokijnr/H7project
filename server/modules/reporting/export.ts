import type { ManagementReport } from '../../../shared/contracts/reporting'
import type { reportFormat } from '../../../shared/validation/reporting'
import type { z } from 'zod'
import { ApiError } from '../../core/api'
import { renderFinancePdf } from '../finance/pdf'
import { csvReport, excelReport, type ReportTable } from './tabular'

const mime = {
  pdf: 'application/pdf',
  csv: 'text/csv;charset=utf-8',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
} as const
export async function exportReport(
  report: ManagementReport,
  format: z.infer<typeof reportFormat>,
  section?: string,
) {
  const title = section ? section + ' report' : 'Executive management report'
  const metadata = [
    ['Reporting period', report.from + ' to ' + report.to],
    ['Comparison period', report.previousFrom + ' to ' + report.previousTo],
    ['Last updated (UTC)', report.evaluatedAt],
    ['Coverage', 'Operational records visible to the requesting user'],
    [
      'Current snapshots',
      'Stock and work queues are measured at the update time',
    ],
  ] as const
  const textRow = (...values: string[]) => values.map((value) => ({ value }))
  const num = (value: string | number | null) => ({
    value: value == null ? '' : String(value),
    numeric: true,
  })
  const rows: ReportTable = [
    textRow(title),
    ...metadata.map((pair) => textRow(...pair)),
    [],
    textRow('Section', 'Measure', 'Unit', 'Current', 'Comparison'),
    ...report.metrics.map((metric) => [
      ...textRow(metric.section, metric.label, metric.unit),
      num(metric.current),
      num(metric.previous),
    ]),
    [],
    textRow('Department', 'Open tasks', 'Overdue tasks'),
    ...report.departments.map((row) => [
      { value: row.name },
      num(row.open),
      num(row.overdue),
    ]),
    ...(report.work.length
      ? [
          [],
          textRow('Open task', 'Due date'),
          ...report.work.map((task) => textRow(task.title, task.dueOn ?? '')),
        ]
      : []),
    [],
    textRow(
      'KPI',
      'Description',
      'Calculation',
      'Direction',
      'Target',
      'Actual',
      'Status',
    ),
    ...report.kpis.map((kpi) => [
      ...textRow(
        kpi.name,
        kpi.description,
        report.metrics.find((metric) => metric.code === kpi.metric)?.label ??
          kpi.metric,
        kpi.direction,
      ),
      num(kpi.target),
      num(kpi.actual),
      { value: kpi.status },
    ]),
  ]
  const filename =
    'hall7-' +
    (section?.toLowerCase().replaceAll(' ', '-') ?? 'executive') +
    '-' +
    report.from +
    '-to-' +
    report.to +
    '.' +
    format
  if (format !== 'pdf') {
    const data = format === 'csv' ? csvReport(rows) : excelReport(rows)
    return {
      filename,
      mime: mime[format],
      content: Buffer.from(data).toString('base64'),
    }
  }
  const assets = useStorage('assets:finance-fonts')
  const fonts = await Promise.all(
    ['latin', 'latin-ext'].map(async (subset) => {
      const bytes = await assets.getItemRaw<Uint8Array>(
        'noto-sans-' + subset + '-400-normal.woff',
      )
      if (!bytes) throw new ApiError('UNAVAILABLE')
      return bytes
    }),
  )
  const blocks = [
    ...report.metrics.map(
      (m) =>
        m.section +
        ' · ' +
        m.label +
        ': ' +
        (m.current ?? 'No observation') +
        ' ' +
        m.unit +
        (m.previous === null ? '' : ' (comparison ' + m.previous + ')'),
    ),
    ...report.departments.map(
      (d) => d.name + ': ' + d.open + ' open tasks, ' + d.overdue + ' overdue',
    ),
    ...report.work.map(
      (task) =>
        'Open task: ' +
        task.title +
        (task.dueOn ? ' (due ' + task.dueOn + ')' : ''),
    ),
    ...report.kpis.map(
      (k) =>
        k.name +
        ': ' +
        (k.actual ?? 'No observation') +
        ', target ' +
        k.direction.replaceAll('_', ' ') +
        ' ' +
        k.target +
        ' (' +
        k.status.replaceAll('_', ' ') +
        ')\n' +
        k.description,
    ),
  ]
  const bytes = await renderFinancePdf(
    {
      title,
      number: report.from + ' / ' + report.to,
      metadata,
      items: [],
      total: '',
      body: blocks.join('\n\n'),
    },
    fonts,
  )
  return {
    filename,
    mime: mime.pdf,
    content: Buffer.from(bytes).toString('base64'),
  }
}
