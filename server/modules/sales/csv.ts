import { salesCommands } from '../../../shared/validation/sales'
import { ApiError } from '../../core/api'

const headers = [
  'full_name',
  'phone',
  'email',
  'source',
  'project_id',
  'property_type_id',
  'unit_id',
  'budget',
  'estimated_value',
  'follow_up_at',
  'notes',
]
const fields = [
  'fullName',
  'phone',
  'email',
  'source',
  'projectId',
  'propertyTypeId',
  'unitId',
  'budget',
  'estimatedValue',
  'followUpAt',
  'notes',
]

export function parseLeadCsv(csv: string) {
  const rows: string[][] = []
  let row: string[] = []
  let field = ''
  let quoted = false
  let closed = false
  const content = csv.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n')
  for (let index = 0; index < content.length; index++) {
    const char = content[index]
    if (quoted) {
      if (char === '"' && content[index + 1] === '"') {
        field += '"'
        index++
      } else if (char === '"') {
        quoted = false
        closed = true
      } else field += char
    } else if (char === ',' || char === '\n') {
      row.push(field.trim())
      field = ''
      closed = false
      if (char === '\n') {
        if (row.some(Boolean)) rows.push(row)
        row = []
      }
    } else if (char === '"' && !field && !closed) quoted = true
    else if (char === '"' || closed) throw new ApiError('INVALID_INPUT')
    else field += char
  }
  if (quoted) throw new ApiError('INVALID_INPUT')
  row.push(field.trim())
  if (row.some(Boolean)) rows.push(row)
  const header = rows.shift()
  if (
    !header ||
    !rows.length ||
    rows.length > 250 ||
    new Set(header).size !== header.length ||
    !header.includes('full_name') ||
    !header.includes('source') ||
    !header.some((value) => value === 'phone' || value === 'email') ||
    header.some((value) => !headers.includes(value))
  )
    throw new ApiError('INVALID_INPUT')
  return rows.map((record) => {
    if (record.length !== header.length) throw new ApiError('INVALID_INPUT')
    const input = Object.fromEntries(
      header.map((name, index) => [
        fields[headers.indexOf(name)],
        record[index] || null,
      ]),
    )
    const parsed = salesCommands['lead.create'].safeParse(input)
    if (!parsed.success) throw new ApiError('INVALID_INPUT')
    return parsed.data
  })
}
