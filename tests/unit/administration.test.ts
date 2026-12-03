import { expect, it } from 'vitest'
import { readFile } from 'node:fs/promises'
import { PDFDocument } from 'pdf-lib'
import { adminCommands } from '../../shared/validation/administration'
import { renderFinancePdf } from '../../server/modules/finance/pdf'

it('rejects unsupported placeholders and verifies allowable template fields', () => {
  const staff = 'fc000000-0000-4000-8000-000000000001'
  const input = {
    name: 'Fixture',
    kind: 'offer_letter',
    prefix: 'mvp',
    yearFormat: 'yyyy',
    padding: 4,
    workflowVersionId: staff,
    signatoryId: staff,
  }
  expect(
    adminCommands['template.publish'].safeParse({
      ...input,
      body: '{{not_supported}}',
    }).success,
  ).toBe(false)
  expect(
    adminCommands['template.publish'].parse({
      ...input,
      body: '{{ customer_name }}\n{{purchase_price}}',
    }).prefix,
  ).toBe('MVP')
})
it('generates stable multipage PDFs for immutable issued document content', async () => {
  const fonts = await Promise.all(
    ['latin', 'latin-ext'].map((subset) =>
      readFile(
        new URL(
          '../../node_modules/@fontsource/noto-sans/files/noto-sans-' +
            subset +
            '-400-normal.woff',
          import.meta.url,
        ),
      ),
    ),
  )
  const input = {
    title: 'Fixture letter',
    number: 'MVP/2026/0001',
    metadata: [],
    items: [],
    total: '',
    body: Array.from(
      { length: 80 },
      (_, index) => 'Ṣadé · Fixture paragraph ' + index,
    ).join('\n'),
    issuedAt: '2026-12-03T10:00:00Z',
  }
  const a = await renderFinancePdf(input, fonts)
  const b = await renderFinancePdf(input, fonts)
  const parsed = await PDFDocument.load(a)
  expect(parsed.getTitle()).toBe('Fixture letter MVP/2026/0001')
  expect(parsed.getPageCount()).toBeGreaterThan(1)
  expect(parsed.getCreationDate()?.toISOString()).toBe(
    input.issuedAt.replace('Z', '.000Z'),
  )
  expect(a).toEqual(b)
})
