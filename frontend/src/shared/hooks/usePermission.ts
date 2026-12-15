import { useAuthStore } from './useAuthStore'
import type { UserRole } from '@/shared/types'

export const MODULE_SCREENS = [
  { id: 'dashboard', label: 'Dashboard' },
  { id: 'gst', label: 'GST' },
  { id: 'tds', label: 'TDS' },
  { id: 'clients', label: 'Clients' },
  { id: 'workspace', label: 'Work Center' },
  { id: 'audit', label: 'Audit' },
  { id: 'documents', label: 'Documents' },
  { id: 'communication', label: 'Communication' },
  { id: 'users', label: 'User Management' },
  { id: 'subscription', label: 'Settings' },
] as const

/** What a role may open when nothing else is set for the person. */
export function roleScreens(role: UserRole): string[] {
  // Platform owner (Superior Admin): firms, billing and logs only; never the data inside a firm
  if (role === 'platform_owner') return ['platform']
  // Super Admin: firm management only
  if (role === 'super_admin') return ['dashboard', 'workspace', 'clients', 'users', 'notices', 'communication', 'documents', 'calendar', 'reports', 'subscription']
  if (role === 'admin') return ['dashboard', 'workspace', 'clients', 'tasks', 'gst', 'tds', 'audit', 'users', 'communication', 'documents', 'calendar', 'reports', 'notices']
  if (role === 'client') return ['clients', 'communication', 'documents']
  return ['dashboard', 'workspace', 'tasks', 'gst', 'tds', 'audit', 'communication', 'documents', 'calendar', 'notices', 'clients']
}

export function usePermission() {
  const user = useAuthStore((s) => s.user)

  const hasRole = (...roles: UserRole[]) => {
    if (!user) return false
    return roles.includes(user.role)
  }

  const isSuperAdmin = () => hasRole('super_admin')
  const isAdmin = () => hasRole('admin', 'super_admin')
  const isArticle = () => hasRole('article')
  const isClient = () => hasRole('client')
  const isPlatformOwner = () => hasRole('platform_owner')

  const canAccess = (screen: string): boolean => {
    if (!user) return false
    const override = user.permissions?.find((p) => p.screen === screen)
    if (override) return override.can_view

    return roleScreens(user.role).includes(screen)
  }

  /** Add, change or delete on a screen. Only a tick taken away in User Management > Permissions limits it; the server checks the same. */
  const canDo = (screen: string, action: 'create' | 'edit' | 'delete'): boolean => {
    if (!user) return false
    if (user.role === 'super_admin') return true
    const override = user.permissions?.find((p) => p.screen === screen)
    return override ? Boolean(override[`can_${action}`]) : true
  }

  return { user, hasRole, isSuperAdmin, isAdmin, isArticle, isClient, isPlatformOwner, canAccess, canDo }
}
