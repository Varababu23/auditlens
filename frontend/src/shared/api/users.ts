import api from './client'
import type { User, PermissionOverride } from '@/shared/types'
import type { OneTimeLink } from './auth'

export const usersApi = {
  list: () => api.get<User[]>('/users'),
  get: (id: string) => api.get<User>(`/users/${id}`),
  create: (data: Partial<User> & { password?: string }) => api.post<User & { activation_link?: OneTimeLink }>('/users', data),
  passwordLink: (id: string) => api.post<OneTimeLink>(`/users/${id}/password-link`).then(r => r.data),
  resetTwoStep: (id: string) => api.post(`/users/${id}/reset-mfa`),
  update: (id: string, data: { [K in keyof User]?: User[K] | null }) => api.patch<User>(`/users/${id}`, data),
  delete: (id: string) => api.delete(`/users/${id}`),
  setPermissions: (id: string, permissions: PermissionOverride[]) =>
    api.put<PermissionOverride[]>(`/users/${id}/permissions`, permissions),
}
