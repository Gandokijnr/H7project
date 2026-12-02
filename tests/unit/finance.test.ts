import { readFile } from 'node:fs/promises'
import { expect, it } from 'vitest'
import { PDFDocument } from 'pdf-lib'
import { renderFinancePdf } from '../../server/modules/finance/pdf'
import { financeCommands } from '../../shared/validation/finance'

it('renders a multipage invoice PDF with Latin Extended customer text', async () => {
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
  const bytes = await renderFinancePdf(
    {
      title: 'Invoice',
      number: 'INV-1',
      metadata: [
        ['Customer', 'Ṣadé Ògúndélé'],
        ['Project', 'The Cape'],
        ['Unit', 'CAPE-12'],
      ],
      items: Array.from({ length: 30 }, (_, index) => [
        'Installment service line ' + (index + 1),
        'NGN 100.00',
      ]),
      total: 'NGN 3000.00',
    },
    fonts,
  )
  const pdf = await PDFDocument.load(bytes)
  expect(pdf.getTitle()).toBe('Invoice INV-1')
  expect(pdf.getPageCount()).toBeGreaterThan(1)
})

it('requires the original verified payment and adjustment reason on refund requests', () => {
  const payload = {
    purchaseId: 'f8000000-0000-4000-8000-000000000001',
    kind: 'refund',
    amount: '500.20',
    paidOn: '2026-12-03',
    methodId: 'f8000000-0000-4000-8000-000000000002',
    reference: ' refund-1 ',
  }
  expect(financeCommands['payment.record'].safeParse(payload).success).toBe(
    false,
  )
  const validated = financeCommands['payment.record'].parse({
    ...payload,
    originalId: 'f8000000-0000-4000-8000-000000000003',
    reason: 'Refund approved credit',
  })
  expect(validated.reference).toBe('REFUND-1')
  expect(validated.amount).toBe('500.20')
})
