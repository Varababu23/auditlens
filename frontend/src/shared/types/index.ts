export type UserRole = 'super_admin' | 'admin' | 'article' | 'client' | 'platform_owner'

export interface User {
  id: string
  /** Role-based id given by the database: sup_001, adm_001, art_001, cli_001. */
  code: string
  firm_id: string
  email: string
  full_name: string
  role: UserRole
  phone?: string
  is_active: boolean
  last_active?: string
  created_at: string
  permissions?: PermissionOverride[]
  /** Linked client record when role is `client`. */
  client_id?: string
  /** For an article: the CA they work under. */
  reports_to?: string
  reports_to_name?: string
}

export interface PermissionOverride {
  screen: string
  can_view: boolean
  can_create: boolean
  can_edit: boolean
  can_delete: boolean
}

export interface Client {
  id: string
  firm_id: string
  legal_name: string
  trade_name?: string
  gstin?: string
  pan?: string
  contact_name?: string
  contact_email?: string
  contact_phone?: string
  address?: string
  state?: string
  assigned_admin_id?: string
  assigned_article_id?: string
  assigned_admin?: User
  assigned_article?: User
  gst_enabled: boolean
  tds_enabled: boolean
  audit_enabled: boolean
  is_active: boolean
  created_at: string
  updated_at: string
}

export type TaskStatus = 'todo' | 'in_progress' | 'in_review' | 'done'
export type TaskType = 'gst' | 'tds' | 'audit' | 'other'

export interface DocumentRequest {
  id: string
  name: string
  description?: string
  is_required: boolean
  is_uploaded: boolean
  uploaded_at?: string
}

export interface Task {
  id: string
  firm_id: string
  client_id: string
  assigned_by_id: string
  assigned_to_id?: string
  title: string
  description?: string
  task_type: TaskType
  status: TaskStatus
  priority: number
  deadline?: string
  created_at: string
  updated_at: string
  document_requests: DocumentRequest[]
}

export type FilingType =
  | 'gstr1' | 'gstr2b' | 'gstr3b' | 'gstr9' | 'gstr9c'
  | 'tds_24q' | 'tds_26q'
  | 'audit_statutory' | 'audit_tax'

export type FilingStatus = 'draft' | 'in_review' | 'submitted' | 'filed'

export interface Filing {
  id: string
  firm_id: string
  client_id: string
  filled_by_id?: string
  reviewed_by_id?: string
  filing_type: FilingType
  status: FilingStatus
  period: string
  reference_id?: string
  notes?: string
  due_date?: string
  submitted_at?: string
  filed_at?: string
  created_at: string
}

export type AlertSeverity = 'info' | 'warning' | 'danger'

export interface Alert {
  id: string
  severity: AlertSeverity
  title: string
  message: string
  entity_type?: string
  entity_id?: string
  is_read: boolean
  created_at: string
}

export interface Thread {
  id: string
  firm_id: string
  title?: string
  is_group: boolean
  created_at: string
}

export interface Message {
  id: string
  thread_id: string
  sender_id: string
  content?: string
  file_name?: string
  is_read: boolean
  created_at: string
}

export interface DashboardStats {
  total_clients: number
  active_tasks: number
  pending_filings: number
  overdue_count: number
}

export interface DashboardData {
  stats: DashboardStats
  recent_alerts: Alert[]
  upcoming_deadlines: Array<{
    id: string
    title: string
    deadline?: string
    client_id: string
    task_type: TaskType
  }>
}
