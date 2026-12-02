import type { installmentKinds, paymentKinds } from '../validation/finance'

export interface FinanceSnapshot {
  customer: string
  email: string | null
  phone: string | null
  project: string
  unit: string
}
export interface Purchase {
  id: string
  customer_id: string
  project_id: string
  unit_id: string
  representative_id: string
  created_by: string
  agreed_price: string
  discount: string
  purchased_on: string
  payment_terms: string
  snapshot: FinanceSnapshot
  status: 'draft' | 'active' | 'cancelled'
  workflow_id: string | null
  review_status: string | null
}
export interface Balance {
  id: string
  customer_id: string
  project_id: string
  unit_id: string
  snapshot: FinanceSnapshot
  agreed_price: string
  approved_discount: string
  contracted: string
  verified: string
  gross: string
  refunded: string
  reversed: string
  outstanding: string
  credit: string
  overdue: string
  completion: string
}
export interface Installment {
  id: string
  label: string
  position: number
  kind: (typeof installmentKinds)[number]
  due_on: string
  expected: string
  collected?: string
  outstanding?: string
  overdue?: boolean
}
export interface InvoiceLine {
  description: string
  amount: string
}
export interface Invoice {
  id: string
  number: string
  purchase_id: string
  installment_id: string
  issued_on: string
  due_on: string
  status: 'issued' | 'void'
  collection_status: string
  amount: string
  outstanding: string
  lines: InvoiceLine[]
  snapshot: FinanceSnapshot
}
export interface Payment {
  id: string
  reference: string
  purchase_id: string
  original_id: string | null
  method_id: string
  amount: string
  paid_on: string
  kind: (typeof paymentKinds)[number]
  status: 'pending' | 'verified' | 'rejected'
  workflow_id: string | null
  can_post: boolean
  recorded_by: string
  verified_by: string | null
  reason: string | null
  review_status: string | null
}
export interface Receipt {
  id: string
  number: string
  payment_id: string
  version: number
  issuer_name: string
  created_at: string
  snapshot: FinanceSnapshot & {
    amount: string
    payment_date: string
    payment_reference: string
  }
}
export interface FinanceDashboard {
  contracted: string
  collected: string
  outstanding: string
  overdue: string
  pending: number
  projects: { project_id: string; label: string; amount: string }[]
  customers: { customer_id: string; label: string; amount: string }[]
  months: { month: string; amount: string }[]
}
export interface FinanceResources {
  purchases: Purchase
  balances: Balance
  installments: Installment
  'installment-balances': Installment
  invoices: Invoice
  payments: Payment
  receipts: Receipt
  evidence: { id: string; name: string; payment_id: string }
  customers: { id: string; full_name: string }
  units: { id: string; summary: string }
  settings: {
    contract_version_id: string | null
    payment_version_id: string | null
  }
  methods: { id: string; name: string; active: boolean }
  history: {
    id: string
    actor_id: string | null
    action: string
    created_at: string
  }
}
