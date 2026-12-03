export interface PortalDashboard {
  name: string
  purchases: {
    id: string
    project: string
    unit: string
    type: string
    area: number | null
    location: string | null
    contracted: string
    verified: string
    outstanding: string
    allocation: string | null
    handover: string | null
    handoverDate: string | null
    handoverDocument: string | null
    installments: {
      due: string
      label: string
      expected: string
      outstanding: string
    }[]
    payments: {
      date: string
      kind: string
      amount: string
      reference: string
    }[]
  }[]
  documents: {
    id: string
    title: string
    kind: string
    type: 'document' | 'invoice' | 'receipt'
    date: string
    signing: boolean
    signed_at: string | null
  }[]
  tickets: {
    id: string
    reference: string
    kind: 'request' | 'complaint'
    status: string
    description: string
    createdAt: string
  }[]
  messages: {
    id: string
    body: string
    occurred_at: string
    portal_reply_to: string | null
    canReply: boolean
  }[]
  categories: { id: string; name: string }[]
  questionnaires: { id: string; name: string; prompt: string }[]
  updates: { id: string; title: string; date: string; summary: string }[]
  uploads: {
    id: string
    purchase: string | null
    ticket: string | null
    submitted: string
    reviewed: string | null
  }[]
}
export interface PortalDirectory {
  customers: {
    id: string
    full_name: string
    email: string | null
    active: boolean | null
    invited: boolean
  }[]
  documents: {
    id: string
    title: string
    reference: string
    kind: string
    released: boolean
  }[]
}
export interface PortalSubmission {
  id: string
  purchase_id: string | null
  ticket_id: string | null
  full_name: string
  submitted_at: string
  reviewed_at: string | null
}
