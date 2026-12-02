import { describe, expect, it } from 'vitest'
import { parseLeadCsv } from '../../server/modules/sales/csv'
import { salesCommands } from '../../shared/validation/sales'

describe('sales CSV imports', () => {
  it('parses BOM, quoted commas, escaped quotes, and multiline fields', () => {
    expect(
      parseLeadCsv(
        '\uFEFFfull_name,email,source,notes\r\n"Test, Person",test@example.com,events,"Line 1\r\n""Line 2"""',
      ),
    ).toEqual([
      {
        fullName: 'Test, Person',
        email: 'test@example.com',
        source: 'events',
        notes: 'Line 1\n"Line 2"',
      },
    ])
  })
  it.each([
    'full_name,phone,source\nName,,website',
    'full_name,email,source\nName,test@example.com,unknown',
    'full_name,email,email,source\nName,test@example.com,test@example.com,website',
    'full_name,email,source\n"Name,test@example.com,website',
  ])('rejects invalid imports', (csv) => {
    expect(() => parseLeadCsv(csv)).toThrow('Invalid request input.')
  })
  it('rejects a sales payment transition at the API boundary', () => {
    expect(
      salesCommands['lead.stage'].safeParse({
        id: 'f6000000-0000-4000-8000-000000000001',
        stage: 'payment',
      }).success,
    ).toBe(false)
  })
})
