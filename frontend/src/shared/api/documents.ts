import axios from 'axios'
import { format, parseISO } from 'date-fns'
import api from './client'

/** A financial year of the firm. Documents can be added to open years. */
export interface FinancialYear { year: string; status: 'open' | 'closed'; is_current: boolean }

/** A file kept by the firm. Ids are plain numbers as text ("5"). Where it is stored is never sent to the browser. */
export interface DocumentRow {
  id: string
  owner_scope: 'client' | 'staff' | 'firm'
  client_id?: string
  /** For a staff photo or staff file: the person it belongs to. */
  owner_user_id?: string
  client_name?: string
  module: string
  category: string
  name: string
  /** The name it was uploaded with. */
  original_file_name: string
  /** The name it is stored and downloaded with, e.g. GST_2026_FY27_2.pdf */
  file_name: string
  file_size_bytes: number
  document_type?: string
  financial_year?: string
  is_verified: boolean
  related?: string
  uploaded_by: string
  uploaded_by_name?: string
  uploaded_by_role?: string
  uploaded_at: string
  shared_at?: string
  shared_seen?: boolean
  duplicate_of?: { id: string; name: string }
}

export interface UploadTarget {
  owner_scope?: 'client' | 'staff' | 'firm'
  client_id?: string
  module?: string
  category?: string
  document_type?: string
  financial_year?: string
}

interface UploadTicket {
  document_id: string
  upload: { url: string; fields: Record<string, string> }
}

export const ACCEPTED_FILES = '.pdf,.png,.jpg,.jpeg,.xlsx,.xls,.csv,.docx'

async function sendAndFinish(ticket: UploadTicket, file: File): Promise<DocumentRow> {
  const form = new FormData()
  Object.entries(ticket.upload.fields).forEach(([k, v]) => form.append(k, v))
  form.append('file', file)
  // Straight to storage with the plain client: our login token must not be sent there.
  await axios.post(ticket.upload.url, form)
  return (await api.post<DocumentRow>(`/documents/${ticket.document_id}/complete`)).data
}

export const documentsApi = {
  /** The firm's own years, newest first. */
  years: () => api.get<FinancialYear[]>('/documents/financial-years').then(r => r.data),

  list: (params: { client_id?: string; module?: string } = {}) => api.get<DocumentRow[]>('/documents', { params }).then(r => r.data),

  upload: async (file: File, target: UploadTarget) => {
    const { data } = await api.post<UploadTicket>('/documents/uploads', { ...target, file_name: file.name, file_size_bytes: file.size })
    return sendAndFinish(data, file)
  },

  /** Adds a new version; the old file is kept. */
  replace: async (documentId: string, file: File) => {
    const { data } = await api.post<UploadTicket>(`/documents/${documentId}/versions`, { file_name: file.name, file_size_bytes: file.size })
    return sendAndFinish(data, file)
  },

  /** Taken off the lists; the stored file is kept (soft delete). */
  remove: (id: string) => api.delete(`/documents/${id}`),

  /** A short-lived private link, e.g. for showing a photo. */
  link: (id: string) => api.get<{ url: string }>(`/documents/${id}/download-url`).then(r => r.data.url),

  setVerified: (id: string, verified: boolean) => api.put<DocumentRow>(`/documents/${id}/verified`, { verified }).then(r => r.data),

  download: async (id: string) => {
    const { data } = await api.get<{ url: string }>(`/documents/${id}/download-url`)
    const frame = document.createElement('iframe') // keeps the page open even if the link fails
    frame.style.display = 'none'
    frame.src = data.url
    document.body.appendChild(frame)
    setTimeout(() => frame.remove(), 60_000)
  },
}

export interface RequestItem {
  id: string
  request_id: string
  client_id: string
  name: string
  description?: string
  related: string
  due_date?: string
  requested_by?: string
  requested_by_role?: string
  status: 'pending' | 'overdue' | 'received'
  document_id?: string
  file_name?: string
  uploaded_by?: string
}

export const requestsApi = {
  list: (clientId: string) => api.get<RequestItem[]>('/document-requests', { params: { client_id: clientId } }).then(r => r.data),
  create: (data: { client_id: string; title: string; due_date?: string; items: { name: string }[] }) =>
    api.post<RequestItem[]>('/document-requests', data).then(r => r.data),
  attach: (itemId: string, documentId: string) =>
    api.put<RequestItem>(`/document-requests/items/${itemId}/document`, { document_id: documentId }).then(r => r.data),
}

/** A message the user can understand for any failed call. */
export function errorText(err: unknown): string {
  if (axios.isAxiosError(err)) {
    const detail = err.response?.data?.detail
    if (typeof detail === 'string') return detail
    if (Array.isArray(detail) && detail[0]?.msg) return detail[0].msg
    if (err.config?.url?.startsWith('http')) return 'The file could not be sent to storage. Please try again.'
    if (!err.response) return 'Could not reach the server. Please check your connection.'
  }
  return err instanceof Error && !axios.isAxiosError(err) ? err.message : 'Something went wrong. Please try again.'
}

/** Saves a file the page already holds to the user's computer. */
export function saveFile(file: File) {
  const a = document.createElement('a')
  a.href = URL.createObjectURL(file)
  a.download = file.name
  a.click()
  setTimeout(() => URL.revokeObjectURL(a.href), 60_000)
}

/** The calendar day in the user's own time zone. */
export const dayOf = (iso: string) => format(parseISO(iso), 'yyyy-MM-dd')

export function fileSize(bytes: number): string {
  return bytes < 1024 * 1024 ? `${Math.max(1, Math.round(bytes / 1024))} KB` : `${(bytes / 1024 / 1024).toFixed(1)} MB`
}

const MODULE_LABEL: Record<string, string> = { gst: 'GST', tds: 'TDS', audit: 'Audit', notices: 'Notices', tasks: 'Requested', communication: 'Chat', onboarding: 'Registration' }
export const DOC_CATEGORIES = ['GST', 'TDS', 'Audit', 'Legal', 'Financials', 'Notices']

export function categoryLabel(d: DocumentRow): string {
  return DOC_CATEGORIES.includes(d.document_type ?? '') ? d.document_type! : MODULE_LABEL[d.module] ?? 'General'
}
