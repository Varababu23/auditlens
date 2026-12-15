import api from './client'

type Num = number | string | null

export interface GstReturn {
  id: string; client_id: string; client_name: string; gstin: string; return_type: string; financial_year: string; period: string
  due_date: string; filed_date: string | null; filing_status: 'draft' | 'in_review' | 'filed'; status: string; amount: Num
  acknowledgement_number: string | null; preparation_mode: 'nil' | 'online' | 'import' | null; assigned_to: string | null
}
export interface SheetRow { id: string; values: Num[] }
export interface GstReturnDetail extends GstReturn { sheets: Record<string, SheetRow[]> }
export interface GstRegistration { id: string; client_id: string; gstin: string; status: string }
export interface PortalLogin { id: string; client_id: string; portal_type: string; username: string; has_password: boolean; status: string }

export interface GstReconItem {
  item_id: string; invoice_no: string | null; invoice_date: string | null; gstin: string | null; party_name: string | null
  books_amount: Num; portal_amount: Num; difference: Num; match_status: string; remarks: string | null
}
export interface TdsReconItem {
  item_id: string; voucher_no: string | null; voucher_date: string | null; pan: string | null; party_name: string | null
  amount_paid: Num; tds_books: Num; tds_challan: Num; tds_ais: Num; match_status: string; remarks: string | null
}
export interface ReconRun<T> {
  id: string; client_id: string; client_name: string; recon_type: string; financial_year: string
  period_from: string | null; period_to: string | null; status: string; file_a: string | null; file_b: string | null; items: T[]
}

export interface TdsReturn {
  id: string; client_id: string; client_name: string; legal_name: string; tan: string; return_type: string; quarter: string; quarter_code: string
  financial_year: string; raw_status: string; status: string; filed_date: string | null; ack_no: string | null; assigned_to: string | null
  due_date: string; deductees: number; total_tds: Num
}
export interface TdsReturnDetail extends TdsReturn {
  deductor: { name: string; category: string; pan: string | null; address: string | null }
  challans: { id: string; bsr_code: string; challan_date: string; challan_no: string; minor_head: string | null; tds_amount: Num; interest: Num; late_fee: Num; deposit_amount: Num }[]
  deductee_rows: { id: string; deductee_name: string; pan: string | null; section_code: string; amount_paid: Num; tds_deducted: Num; tds_rate: Num; challan_no: string | null }[]
  sections: { section: string; nature: string; amount: Num; tds: Num; rate: Num }[]
  total_amount: Num; total_deposited: Num
}

export interface Notice {
  id: string; notice_no: string | null; client_id: string; client_name: string; type: string; sub_type: string | null; subject: string | null
  received_date: string; due_date: string | null; priority: string; authority: string; workflow_stage: string | null; status: string; assigned_to: string | null
}

export interface AuditRow {
  id: string; client_id: string; client_name: string; client: string; pan: string | null; cin: string | null; gstin: string | null; audit_code: string; type: string
  financial_year: string; audit_period_from: string; audit_period_to: string; status: string; risk_level: string | null; due_date: string | null; progress: number; health_score: number
  materiality_overall: Num; materiality_performance: Num; materiality_trivial: Num; partner: string | null; manager: string | null; auditor: string | null
  assigned_partner_id: string | null; assigned_manager_id: string | null; assigned_auditor_id: string | null
}
export interface AuditDetail extends AuditRow {
  stages: { id: string; name: string; status: string }[]
  clauses: { id: string; no: string; title: string; area: string | null; risk: string | null; status: string; pct: number; comment: string | null; evidence: number; observations: number }[]
  observations: { id: string; no: string; title: string; description: string; severity: string; area: string | null; status: string; response: string; due: string | null; owner: string | null }[]
  risks: { id: string; area: string; likelihood: number; impact: number; score: number; overall_risk: string; inherent_risk: string | null; control_risk: string | null; detection_risk: string | null; comment: string }[]
  papers: { id: string; ref: string | null; title: string; description: string | null; status: string; preparer: string | null; reviewer: string | null; document_id: string | null; document_name: string | null }[]
  sign_offs: { id: string; level: string; name: string; signed_at: string; comments: string | null }[]
  answers: { id: string; section: string; question: string; type: string; answer: string | null; documentation: string | null; location: string | null; remarks: string | null; answered_by: string | null; responded_at: string | null }[]
  documents: { id: string; name: string; received: boolean; document_id: string | null; due_date: string | null; request: string; contact: string | null }[]
  activity: { action: string; entity_type: string; new_values: any; created_at: string; name: string | null }[]
}

export interface Firm {
  name: string; email: string | null; plan: string | null; plan_status: string | null; renewal_date: string | null; expiry_date: string | null; max_pans: number | null; used_pans: number
  max_users: number; active_users: number; max_storage_gb: number; used_storage_gb: Num; amount_paid: Num; billing_frequency: string | null
}

const c = '/compliance'
const data = <T,>(p: Promise<{ data: T }>) => p.then(r => r.data)

export const complianceApi = {
  gstReturns: () => data(api.get<GstReturn[]>(`${c}/gst-returns`)),
  gstReturn: (id: string) => data(api.get<GstReturnDetail>(`${c}/gst-returns/${id}`)),
  createGstReturn: (b: { gst_registration_id: string; return_type: string; financial_year: string; period: string; mode: 'nil' | 'online' }) => data(api.post<GstReturnDetail>(`${c}/gst-returns`, b)),
  setGstStatus: (id: string, b: { status: string; acknowledgement_number?: string }) => data(api.patch<GstReturnDetail>(`${c}/gst-returns/${id}`, b)),
  saveGstRow: (id: string, sheet: string, rowId: string | null, values: string[]) =>
    data(rowId ? api.patch<GstReturnDetail>(`${c}/gst-returns/${id}/rows/${sheet}/${rowId}`, { values }) : api.post<GstReturnDetail>(`${c}/gst-returns/${id}/rows/${sheet}`, { values })),
  deleteGstRow: (id: string, sheet: string, rowId: string) => data(api.delete<GstReturnDetail>(`${c}/gst-returns/${id}/rows/${sheet}/${rowId}`)),
  gstRegistrations: () => data(api.get<GstRegistration[]>(`${c}/gst-registrations`)),
  portalLogins: () => data(api.get<PortalLogin[]>(`${c}/portal-logins`)),
  tans: () => data(api.get<{ client_id: string; tan: string }[]>(`${c}/tans`)),
  gstRecon: () => data(api.get<ReconRun<GstReconItem>[]>(`${c}/reconciliations?module=gst`)),
  tdsRecon: () => data(api.get<ReconRun<TdsReconItem>[]>(`${c}/reconciliations?module=tds`)),
  saveReconItem: (id: string, b: { invoice_no?: string; books_amount?: string | null; portal_amount?: string | null }) => data(api.patch(`${c}/reconciliation-items/${id}`, b)),
  autoMatch: (runId: string) => data(api.post<{ matched: number }>(`${c}/reconciliations/${runId}/auto-match`)),
  tdsReturns: () => data(api.get<TdsReturn[]>(`${c}/tds-returns`)),
  tdsReturn: (id: string) => data(api.get<TdsReturnDetail>(`${c}/tds-returns/${id}`)),
  createTdsReturn: (b: { client_id: string; return_type: string; financial_year: string; quarter: string }) => data(api.post<TdsReturnDetail>(`${c}/tds-returns`, b)),
  setTdsStatus: (id: string, b: { status: string; acknowledgement_number?: string }) => data(api.patch<TdsReturnDetail>(`${c}/tds-returns/${id}`, b)),
  addTdsLine: (id: string, kind: 'challans' | 'deductees', b: Record<string, string | null>) => data(api.post<TdsReturnDetail>(`${c}/tds-returns/${id}/${kind}`, b)),
  deleteTdsLine: (id: string, kind: 'challans' | 'deductees', lineId: string) => data(api.delete<TdsReturnDetail>(`${c}/tds-returns/${id}/${kind}/${lineId}`)),
  notices: () => data(api.get<Notice[]>(`${c}/notices`)),
  audits: () => data(api.get<AuditRow[]>(`${c}/audits`)),
  audit: (id: string) => data(api.get<AuditDetail>(`${c}/audits/${id}`)),
  createAudit: (b: { client_id: string; audit_type: string; financial_year: string; due_date?: string; auditor_id?: string }) => data(api.post<AuditDetail>(`${c}/audits`, b)),
  updateAudit: (id: string, b: Record<string, string | null>) => data(api.patch<AuditDetail>(`${c}/audits/${id}`, b)),
  setStage: (id: string, stageId: string, status: string) => data(api.patch<AuditDetail>(`${c}/audits/${id}/stages/${stageId}`, { status })),
  addRisk: (id: string, b: { area: string; likelihood: number; impact: number; comment?: string }) => data(api.post<AuditDetail>(`${c}/audits/${id}/risks`, b)),
  addClause: (id: string, b: { no: string; title: string; risk?: string }) => data(api.post<AuditDetail>(`${c}/audits/${id}/clauses`, b)),
  updatePaper: (id: string, paperId: string, b: { status?: string; document_id?: string }) => data(api.patch<AuditDetail>(`${c}/audits/${id}/papers/${paperId}`, b)),
  askDocument: (id: string, b: { name: string; due?: string }) => data(api.post<AuditDetail>(`${c}/audits/${id}/documents`, b)),
  receiveDocument: (id: string, itemId: string, documentId: string) => data(api.patch<AuditDetail>(`${c}/audits/${id}/documents/${itemId}`, { document_id: documentId })),
  addObservation: (id: string, b: { title: string; description?: string; severity?: string; area?: string; clause_id?: string; due?: string }) => data(api.post<AuditDetail>(`${c}/audits/${id}/observations`, b)),
  updateObservation: (id: string, obsId: string, b: { response?: string; status?: string }) => data(api.patch<AuditDetail>(`${c}/audits/${id}/observations/${obsId}`, b)),
  updateClause: (id: string, clauseId: string, b: { status?: string; comment?: string }) => data(api.patch<AuditDetail>(`${c}/audits/${id}/clauses/${clauseId}`, b)),
  addPaper: (id: string, b: { title: string; description?: string }) => data(api.post<AuditDetail>(`${c}/audits/${id}/papers`, b)),
  saveAnswer: (id: string, b: { section: string; question: string; type?: string; answer: string; documentation?: string; location?: string; remarks?: string }) => data(api.put<AuditDetail>(`${c}/audits/${id}/answers`, b)),
  signOff: (id: string, comments?: string) => data(api.post<AuditDetail>(`${c}/audits/${id}/sign-off`, { comments })),
  completeAudit: (id: string) => data(api.post<AuditDetail>(`${c}/audits/${id}/complete`)),
  clientFilings: (clientId: string) => data(api.get<{ gst: GstReturn[]; tds: TdsReturn[]; audits: AuditRow[]; notices: Notice[] }>(`${c}/clients/${clientId}/filings`)),
  health: () => data(api.get<{ client_scores: { client_id: string; client_name: string; score: number }[] }>(`${c}/health`)),
  firm: () => data(api.get<Firm>(`${c}/firm`)),
  invoices: () => data(api.get<{ id: string; invoice_no: string; amount: Num; status: string; due_date: string; paid_at: string | null }[]>(`${c}/firm/invoices`)),
}
