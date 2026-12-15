import api from './client'
import type { OneTimeLink } from './auth'

export type Firm = {
  id: string; code: string; name: string; email: string; mobile: string; gstin: string | null; pan: string | null; plan: string
  max_users: number; storage_limit_gb: number; is_active: boolean; created_at: string; users: number; active_users: number; clients: number
  documents: number; stored_bytes: number; current_year: string | null; last_login: string | null
  subscription_status: string | null; subscription_expiry: string | null
  status: 'active' | 'suspended' | 'archived' | string; pans_used: number; pan_capacity: number | null
} & FirmDetails

/** The firm's registration details (M025); all optional. */
export interface FirmDetails {
  display_name?: string | null; firm_type?: string | null; registration_no?: string | null; icai_frn?: string | null; tan?: string | null; website?: string | null
  address_line1?: string | null; address_line2?: string | null; city?: string | null; district?: string | null; state?: string | null; country?: string | null
  pin_code?: string | null; timezone?: string | null; fy_start_month?: number | null
  billing_contact_name?: string | null; billing_email?: string | null; billing_mobile?: string | null; billing_address?: string | null
}
export type FirmChange = FirmDetails & { name?: string; email?: string; mobile?: string; is_active?: boolean; status?: string; max_users?: number; storage_limit_gb?: number }
export interface FirmUser {
  id: string; code: string | null; full_name: string; email: string; phone: string | null; role: string; is_active: boolean
  last_login: string | null; failed_logins: number; locked: boolean
}
export interface Subscription {
  id: string; firm_id: string; firm: string; code: string; plan: string; plan_type: string; max_users: number; max_clients: number
  storage_limit_gb: number; billing_frequency: string; start_date: string; expiry_date: string; status: string; amount_paid: string | number | null; currency: string | null
}
export interface Invoice { id: string; firm_id: string; firm: string; invoice_no: string; amount: string | number; status: string; due_date: string; paid_at: string | null }
export interface ActivityRow { id: string; created_at: string; firm: string; who: string | null; entity_type: string; entity_id: string; action: string; details: Record<string, unknown> | null }
export interface LoginRow { id: string; login_at: string; firm: string; who: string; ip: string | null; device: string | null; revoked_at: string | null; expires_at: string }

export interface Plan { id: string; code: string; name: string; billing_cycle: string; max_clients: number; max_users: number; storage_gb: number | null; price: string | number; is_active: boolean; firms: number }

/** Limits left empty come from the plan (A2). */
export interface NewFirm {
  code: string; name: string; email: string; mobile: string; gstin?: string; pan?: string; plan: string; max_users?: number; max_clients?: number
  storage_limit_gb?: number; amount?: number; admin_name: string; admin_email: string; admin_mobile?: string
}

export const platformApi = {
  firms: () => api.get<Firm[]>('/platform/firms').then(r => r.data),
  plans: () => api.get<Plan[]>('/platform/plans').then(r => r.data),
  createFirm: (d: NewFirm) => api.post<Firm & { activation_link?: OneTimeLink }>('/platform/firms', d).then(r => r.data),
  updateFirm: (id: string, d: FirmChange) =>
    api.patch<Firm>(`/platform/firms/${id}`, d).then(r => r.data),
  users: (firmId: string) => api.get<FirmUser[]>(`/platform/firms/${firmId}/users`).then(r => r.data),
  passwordLink: (userId: string) => api.post<OneTimeLink>(`/platform/users/${userId}/password-link`).then(r => r.data),
  resetTwoStep: (userId: string) => api.post(`/platform/users/${userId}/reset-mfa`),
  switchUser: (userId: string, is_active: boolean) => api.put(`/platform/users/${userId}/active`, { is_active }),
  billing: () => api.get<{ subscriptions: Subscription[]; invoices: Invoice[] }>('/platform/billing').then(r => r.data),
  updateSubscription: (id: string, d: { plan?: string; status?: string; expiry_date?: string; max_users?: number; max_clients?: number; amount_paid?: number }) =>
    api.patch<Subscription & { warning?: string }>(`/platform/subscriptions/${id}`, d).then(r => r.data),
  logs: (firmId?: string, limit = 200) =>
    api.get<{ activity: ActivityRow[]; logins: LoginRow[] }>('/platform/logs', { params: { firm_id: firmId || undefined, limit } }).then(r => r.data),
}
