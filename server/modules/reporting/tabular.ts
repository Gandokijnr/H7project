import { strToU8, zipSync } from 'fflate'

type Cell = { value: string; numeric?: boolean }
export type ReportTable = Cell[][]

export function csvReport(rows: ReportTable) {
  const csv = rows
    .map((row) =>
      row
        .map(({ value, numeric }) => {
          const safe =
            !numeric && /^(?:[\s\uFEFF]*[=+@-]|[\t\r\n])/u.test(value)
              ? "'" + value
              : value
          return '"' + safe.replaceAll('"', '""') + '"'
        })
        .join(','),
    )
    .join('\r\n')
  return '\uFEFF' + csv + '\r\n'
}

const sheetNamespace =
  'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
const officeNamespace =
  'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
const packageNamespace =
  'http://schemas.openxmlformats.org/package/2006/relationships'

function escapeXml(value: string) {
  return Array.from(value)
    .filter((char) => {
      const code = char.codePointAt(0)!
      return (
        code === 9 ||
        code === 10 ||
        code === 13 ||
        (code >= 32 &&
          (code < 0xd800 || code > 0xdfff) &&
          code !== 0xfffe &&
          code !== 0xffff)
      )
    })
    .join('')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
}

export function excelReport(rows: ReportTable) {
  const content = rows
    .map((row, index) => {
      const cells = row.map(({ value, numeric }) => {
        const significant = value.replace(/[^0-9]/g, '').replace(/^0+|0+$/g, '')
        if (
          numeric &&
          /^-?\d+(\.\d+)?$/.test(value) &&
          significant.length <= 15
        ) {
          return '<c><v>' + value + '</v></c>'
        }
        return (
          '<c t="inlineStr"><is><t xml:space="preserve">' +
          escapeXml(value) +
          '</t></is></c>'
        )
      })
      return '<row r="' + (index + 1) + '">' + cells.join('') + '</row>'
    })
    .join('')
  const xmlParts = {
    '[Content_Types].xml':
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    '_rels/.rels':
      '<Relationships xmlns="' +
      packageNamespace +
      '"><Relationship Id="rId1" Type="' +
      officeNamespace +
      '/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml':
      '<workbook xmlns="' +
      sheetNamespace +
      '" xmlns:r="' +
      officeNamespace +
      '"><sheets><sheet name="Hall 7 Report" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
      '<Relationships xmlns="' +
      packageNamespace +
      '"><Relationship Id="rId1" Type="' +
      officeNamespace +
      '/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    'xl/worksheets/sheet1.xml':
      '<worksheet xmlns="' +
      sheetNamespace +
      '"><sheetData>' +
      content +
      '</sheetData></worksheet>',
  }
  return zipSync(
    Object.fromEntries(
      Object.entries(xmlParts).map(([path, xml]) => [path, strToU8(xml)]),
    ),
  )
}
