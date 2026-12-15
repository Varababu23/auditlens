import api from './client'
import type { Client } from '@/shared/types'

/** The firm's PAN limit as the server counts it (switched-off clients free their place; extra PANs included). */
export interface PanLimit { used: number; capacity: number; free: number; status: string | null; last_day: string | null; can_add: boolean; reason: string | null }

export const clientsApi = {
  panLimit: () => api.get<PanLimit>('/clients/pan-limit').then(r => r.data),
  list: () => api.get<Client[]>('/clients'),
  get: (id: string) => api.get<Client>(`/clients/${id}`),
  create: (data: Partial<Client> & { details?: Record<string, unknown> }) => api.post<Client>('/clients', data),
  update: (id: string, data: { [K in keyof Client]?: Client[K] | null }) => api.patch<Client>(`/clients/${id}`, data),
  getActivity: (id: string) => api.get<any[]>(`/clients/${id}/activity`),
}
