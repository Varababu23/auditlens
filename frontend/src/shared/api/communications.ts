import api from './client'

/** Chats with the team (internal) and with clients (portal, WhatsApp, e-mail). Ids are plain numbers as text ("5"). */
export type Channel = 'internal' | 'whatsapp' | 'email' | 'portal'
export type ExternalChannel = 'whatsapp' | 'email'
export type Purpose = 'message' | 'document_request' | 'reminder' | 'overdue' | 'query' | 'query_reply' | 'update'
export type Delivery = 'queued' | 'sent' | 'delivered' | 'read' | 'failed' | 'received'

export interface ChatContact {
  id: string
  code: string
  full_name: string
  role: string
  client_id?: string
  client_name?: string
}

export interface ChatThread {
  id: string
  title?: string
  channel: Channel
  kind?: 'internal' | 'external'
  is_group?: boolean
  is_sensitive?: boolean
  status?: 'open' | 'unassigned' | 'closed'
  external_address?: string
  engagement_id?: string
  engagement_name?: string
  assigned_to_id?: string
  assigned_to?: string
  is_member?: boolean
  participants?: string[]
  created_at: string
  other_user_id?: string
  other_user_name?: string
  other_user_role?: string
  client_id?: string
  client_name?: string
  unread_count: number
  failed_count?: number
  last_message?: string
  last_message_at?: string
}

export interface ChatAttachment {
  id: string
  document_id: string
  file_name: string
  file_size_bytes?: number
}

export interface ChatMessage {
  id: string
  thread_id: string
  sender_id?: string
  sender_name?: string
  content: string
  subject?: string
  is_read: boolean
  created_at: string
  channel?: Channel
  direction?: 'internal' | 'in' | 'out'
  purpose?: Purpose
  delivery_status?: Delivery
  delivery_error?: string
  document_request_id?: string
  document_request?: string
  external_address?: string
  attachments: ChatAttachment[]
}

export interface SearchHit {
  id: string
  thread_id: string
  channel: Channel
  direction?: string
  title?: string
  content: string
  created_at: string
}

export interface ChannelSetting {
  channel: ExternalChannel
  provider: 'test' | 'meta' | 'gmail'
  is_enabled: boolean
  sender_address?: string
  auto_reminders: boolean
  reminder_days: number
  updated_at?: string
}

export interface CommOverview {
  counts: { channel: Channel; direction: string; status: string; n: number }[]
  failed: { id: string; thread_id: string; channel: Channel; to_address?: string; error?: string; sent_at: string; content: string; client?: string }[]
  pending_responses: { id: string; title: string; due_date?: string; status: string; client: string; client_id: string; asked_at: string; channel: Channel; overdue: boolean }[]
  access_log: { id: string; opened_at: string; who: string; reason?: string; thread_id: string; conversation?: string; channel: Channel; is_sensitive: boolean }[]
  unassigned: number
  settings: ChannelSetting[]
}

export interface SendResult {
  message_id: string
  conversation_id: string
  delivery_status: Delivery
  delivery_error?: string
  to?: string
}

export const commsApi = {
  contacts: () => api.get<ChatContact[]>('/communications/contacts').then(r => r.data),
  listThreads: () => api.get<ChatThread[]>('/communications/threads').then(r => r.data),
  clientThreads: (view: 'mine' | 'all' | 'unassigned', clientId?: string) =>
    api.get<ChatThread[]>('/communications/client-threads', { params: { view, client_id: clientId } }).then(r => r.data),
  allThreads: () => api.get<ChatThread[]>('/communications/all-threads').then(r => r.data),
  openThread: (userId: string) => api.post<ChatThread>('/communications/threads', { participant_ids: [userId] }).then(r => r.data),
  createGroup: (data: { title: string; participant_ids: string[]; is_sensitive?: boolean; client_id?: string }) =>
    api.post<ChatThread>('/communications/threads', { ...data, is_group: true }).then(r => r.data),
  updateThread: (id: string, data: { title?: string; add_ids?: string[]; is_sensitive?: boolean; assigned_to_id?: string; status?: 'open' | 'closed' }) =>
    api.patch<ChatThread>(`/communications/threads/${id}`, data).then(r => r.data),
  assign: (id: string, clientId: string) =>
    api.post<{ conversation_id: string; client_id: string }>(`/communications/threads/${id}/assign`, { client_id: clientId }).then(r => r.data),
  getMessages: (threadId: string, reason?: string) =>
    api.get<ChatMessage[]>(`/communications/threads/${threadId}/messages`, { params: reason ? { reason } : {} }).then(r => r.data),
  markRead: (threadId: string) => api.post(`/communications/threads/${threadId}/read`),
  sendMessage: (threadId: string, message: { content: string; subject?: string; documentIds?: string[]; purpose?: Purpose }) =>
    api.post<ChatMessage>(`/communications/threads/${threadId}/messages`, {
      content: message.content,
      subject: message.subject,
      purpose: message.purpose,
      attachments: (message.documentIds ?? []).map(document_id => ({ document_id })),
    }).then(r => r.data),
  sendToClient: (data: { client_id: string; channel: ExternalChannel; content: string; subject?: string; purpose?: Purpose }) =>
    api.post<SendResult>('/communications/send', data).then(r => r.data),
  sendRequest: (requestId: string, channel: ExternalChannel) =>
    api.post<SendResult>(`/communications/document-requests/${requestId}/send`, { channel }).then(r => r.data),
  search: (q: string) => api.get<SearchHit[]>('/communications/search', { params: { q } }).then(r => r.data),
  overview: () => api.get<CommOverview>('/communications/overview').then(r => r.data),
  saveSettings: (channel: ExternalChannel, data: Partial<Omit<ChannelSetting, 'channel' | 'updated_at'>>) =>
    api.put<ChannelSetting>(`/communications/settings/${channel}`, data).then(r => r.data),
  testInbound: (data: { channel: ExternalChannel; sender: string; content: string; subject?: string; files?: { file_name: string; data_base64: string }[] }) =>
    api.post<{ message_id?: string; conversation_id?: string; client_id?: string; documents?: string[]; duplicate?: boolean }>('/communications/test-inbound', data).then(r => r.data),
}

export const CHANNEL_LABEL: Record<Channel, string> = { internal: 'Team', whatsapp: 'WhatsApp', email: 'E-mail', portal: 'Portal' }
export const PURPOSE_LABEL: Record<Purpose, string> = {
  message: 'Message', document_request: 'Document request', reminder: 'Reminder', overdue: 'Overdue alert',
  query: 'Query', query_reply: 'Query reply', update: 'Engagement update',
}
