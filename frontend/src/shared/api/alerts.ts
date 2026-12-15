import api from './client'
import type { Alert } from '@/shared/types'

export const alertsApi = {
  list: (unreadOnly?: boolean) =>
    api.get<Alert[]>('/alerts', { params: unreadOnly ? { unread_only: true } : {} }),
  markRead: (id: string) => api.patch(`/alerts/${id}/read`),
  markAllRead: () => api.post('/alerts/read-all'),
}
