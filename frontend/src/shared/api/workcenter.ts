import api from './client'

export type WorkType = 'gst_filing' | 'tds_filing' | 'audit' | 'notice' | 'doc_request' | 'client_followup' | 'internal'
export type WorkPriority = 'critical' | 'high' | 'medium' | 'low'
export type WorkQueue = 'todo' | 'in_progress' | 'in_review' | 'done'
export type ReviewState = 'pending' | 'done' | 'returned'
export interface ReminderPrefs { d2: boolean; d1: boolean; h12: boolean; h2: boolean }

export interface WorkItem {
  id: string; code: string; type: WorkType; title: string; description: string | null; client_id: string | null; client: string
  priority: WorkPriority; score: number; due_date: string; days_remaining: number; queue: WorkQueue; status: string; progress: number; remarks?: string | null
  assigned_to: string; assigned_by: string; assigned_by_email: string | null; assignees: string[]; assignee_ids: string[]; lead_assignee: string | null
  assignment_history: { at: string; to: string; by: string; ended: string | null }[]
  open_queries: number; pending_docs: number; pending_queries_list: string[]; pending_docs_list: string[]; tags: string[]
  self_review?: ReviewState; senior_review?: ReviewState; reviewed_by?: string | null; reminders?: ReminderPrefs
  gstin?: string; return_period?: string; quarter?: string; form_type?: string; fy?: string; audit_type?: string | null; notice_no?: string; authority?: string; severity?: string
}
export interface WorkDetail extends WorkItem {
  documents: { id: string; name: string; required: boolean; received: boolean; document_id: string | null }[]
  queries: { id: string; by: string; question: string; response: string | null; status: 'open' | 'resolved'; raised_at: string }[]
  comments: { id: string; author: string; text: string; created_at: string }[]
  my_reminders: { id: string; remind_at: string; note: string | null; is_sent: boolean }[]
}
export interface PendingAction {
  id: string; type: 'extension_request' | 'in_review' | 'query' | 'doc_request'; work_item_id: string; work_item_title: string; client: string
  requested_by: string | null; assigned_to: string | null; note: string | null; new_date: string | null; created_at: string
}
export interface TeamPerson { id: string; name: string; role: string; is_ca: boolean }
export interface WorkClient { id: string; name: string; gstins: string[]; tan: string | null; gst_enabled: boolean; tds_enabled: boolean; audit_enabled: boolean }
export interface WorkBoard { items: WorkItem[]; actions: PendingAction[]; team: TeamPerson[]; clients: WorkClient[] }

export interface NewWork {
  type: WorkType; title: string; description?: string; client_id?: string; client_name?: string; priority: WorkPriority; due_date: string; assignee_ids: string[]; lead_id: string
  gstin?: string; return_period?: string; form_type?: string; quarter?: string; fy?: string; audit_type?: string; notice_no?: string; authority?: string; severity?: string; reminders?: ReminderPrefs; tags?: string[]
}
export interface WorkPatch { queue?: WorkQueue; self_review?: ReviewState; senior_review?: ReviewState; remarks?: string; progress?: number; reminders?: ReminderPrefs; assignee_ids?: string[]; lead_id?: string }

const w = '/workcenter'
const data = <T,>(p: Promise<{ data: T }>) => p.then(r => r.data)

export const workApi = {
  board: () => data(api.get<WorkBoard>(w)).then(b => ({ ...b, items: b.items.map(i => ({ ...i, due_date: i.due_date ?? '' })) })),
  detail: (id: string) => data(api.get<WorkDetail>(`${w}/items/${id}`)),
  create: (b: NewWork) => data(api.post<WorkItem>(`${w}/items`, b)),
  update: (id: string, b: WorkPatch) => data(api.patch<WorkDetail>(`${w}/items/${id}`, b)),
  comment: (id: string, text: string) => data(api.post<WorkDetail>(`${w}/items/${id}/comments`, { text })),
  query: (id: string, text: string) => data(api.post<WorkDetail>(`${w}/items/${id}/queries`, { text })),
  resolveQuery: (id: string, queryId: string, answer?: string) => data(api.post<WorkDetail>(`${w}/items/${id}/queries/${queryId}/resolve`, { answer })),
  extension: (id: string, new_date: string, note?: string) => data(api.post<WorkDetail>(`${w}/items/${id}/extension`, { new_date, note })),
  reminder: (id: string, remind_at: string, note?: string) => data(api.post<WorkDetail>(`${w}/items/${id}/reminders`, { remind_at, note })),
  resolveAction: (id: string, approve: boolean) => data(api.post(`${w}/actions/${id}/resolve`, { approve })),
}
