import api from './client'
import type { DashboardData } from '@/shared/types'

export const dashboardApi = {
  get: () => api.get<DashboardData>('/dashboard'),
}
