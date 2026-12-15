import api from './client'
import type { PermissionOverride, UserRole } from '@/shared/types'

export const REMINDER_TYPES = ['Meetings', 'Self Reviews', 'Task Reminders', 'Client Follow-ups', 'Internal Reminders', 'Important Deadlines', 'Custom Alerts'] as const
export type ReminderType = typeof REMINDER_TYPES[number]

export interface CalendarEvent {
  id: string; title: string; description: string; date: string; start_time: string; end_time: string; type: ReminderType
  remind_minutes: number; owner_id: string; owner_name: string; shared_with: string[]; completed: boolean
}
export interface EventInput { title: string; description?: string; date: string; start_time?: string | null; end_time?: string | null; type: ReminderType; remind_minutes: number; shared_with: string[]; completed: boolean }

export type PersonalKind = 'task' | 'reminder' | 'meeting' | 'communication' | 'document' | 'alert'
export interface PersonalItem { id: string; owner_id: string; kind: PersonalKind; title: string; detail: string; at: string }

export interface CustomChecklist {
  id: string; title: string; scope: 'custom' | 'work_item'; task_id: string | null; task_title: string | null; client_name: string | null; created_at: string
  created_by_id: string; created_by_name: string; created_by_role: UserRole; assignees: { id: string; name: string; role: UserRole }[]
  sub_heads: { id: string; title: string; items: { id: string; label: string; done: boolean; done_by: string | null; done_at: string | null }[] }[]
}

export interface Approval {
  id: string; type: string; entity_id: string | null; requested_by_id: string; requested_by: string; decided_by: string | null; title: string; email: string | null; role: UserRole | null
  permissions: string[]; status: 'pending' | 'approved' | 'rejected' | 'cancelled'; reject_reason: string | null; created_at: string; can_decide: boolean
}
export interface UserRequest { full_name: string; email: string; role: UserRole; phone?: string; password: string; emergency_name?: string; emergency_phone?: string; reports_to?: string; permissions: string[] }

const p = '/planner'
const data = <T,>(x: Promise<{ data: T }>) => x.then(r => r.data)

export const plannerApi = {
  events: () => data(api.get<CalendarEvent[]>(`${p}/events`)),
  saveEvent: (id: string | null, b: EventInput) => data(id ? api.put<CalendarEvent>(`${p}/events/${id}`, b) : api.post<CalendarEvent>(`${p}/events`, b)),
  toggleEvent: (id: string) => data(api.post<CalendarEvent>(`${p}/events/${id}/toggle`)),
  deleteEvent: (id: string) => data(api.delete(`${p}/events/${id}`)),
  items: () => data(api.get<PersonalItem[]>(`${p}/items`)),
  addItem: (b: { kind: PersonalKind; title: string; detail?: string; at?: string }) => data(api.post<PersonalItem[]>(`${p}/items`, b)),
  deleteItem: (id: string) => data(api.delete(`${p}/items/${id}`)),
  checklists: () => data(api.get<CustomChecklist[]>(`${p}/checklists`)),
  addChecklist: (b: { title: string; sub_heads: { title: string; items: string[] }[]; assignee_ids: string[] }) => data(api.post<CustomChecklist[]>(`${p}/checklists`, b)),
  toggleChecklistItem: (id: string, itemId: string) => data(api.post<CustomChecklist[]>(`${p}/checklists/${id}/items/${itemId}/toggle`)),
  deleteChecklist: (id: string) => data(api.delete(`${p}/checklists/${id}`)),
  approvals: () => data(api.get<Approval[]>(`${p}/approvals`)),
  requestUser: (b: UserRequest) => data(api.post<Approval>(`${p}/approvals/users`, b)),
  requestPermissions: (user_id: string, permissions: PermissionOverride[]) => data(api.post<Approval>(`${p}/approvals/permissions`, { user_id, permissions })),
  decide: (id: string, approve: boolean, reason?: string) => data(api.post<Approval>(`${p}/approvals/${id}/decide`, { approve, reason })),
}
