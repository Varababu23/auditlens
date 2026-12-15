import { useEffect, useState } from 'react'
import { Navigate, Outlet, useLocation } from 'react-router-dom'
import { Sidebar } from './Sidebar'
import { TopBar } from './TopBar'
import { MobileBottomNav, MobileDrawer } from './MobileNav'
import { useQuery } from '@tanstack/react-query'
import { alertsApi } from '@/shared/api/alerts'
import { authApi } from '@/shared/api/auth'
import { useAuthStore } from '@/shared/hooks/useAuthStore'

export function AppShell() {
  const [sidebarCollapsed, setSidebarCollapsed] = useState(false)
  const user = useAuthStore(s => s.user)
  const location = useLocation()
  const { data: alerts = [] } = useQuery({
    queryKey: ['alerts', 'unread'],
    queryFn: () => alertsApi.list(true).then((r) => r.data),
    refetchInterval: 60_000,
    enabled: Boolean(user) && user?.role !== 'platform_owner',  // the platform owner has no firm alerts
  })

  // A changed name, role or permission is seen without signing in again
  const { data: me } = useQuery({ queryKey: ['me'], queryFn: () => authApi.me().then((r) => r.data), refetchInterval: 60_000 })
  useEffect(() => {
    if (me && me.id === useAuthStore.getState().user?.id) useAuthStore.setState({ user: me })
  }, [me])

  const clientHome = user?.role === 'client' && user.client_id ? `/clients/${user.client_id}` : null
  if (clientHome) {
    const path = location.pathname
    const allowed =
      path === clientHome
      || path.startsWith(`${clientHome}/`)
      || path === '/communication'
      || path.startsWith('/communication/')
      || path === '/documents'
      || path.startsWith('/documents/')
    if (!allowed) return <Navigate to={clientHome} replace />
  }

  return (
    <div
      className="flex flex-col h-dvh overflow-hidden p-3 gap-3"
      style={{ backgroundColor: 'var(--color-bg)' }}
    >
      <TopBar alerts={alerts} />

      <div className="flex flex-1 min-h-0 gap-3">
        <Sidebar
          collapsed={sidebarCollapsed}
          onToggle={() => setSidebarCollapsed(o => !o)}
        />
        <MobileDrawer />

        <div className="flex flex-1 flex-col min-w-0 overflow-hidden gap-3">
          <main
            id="main-content"
            className="flex-1 overflow-y-auto rounded-3xl pb-20 lg:pb-4"
            tabIndex={-1}
            style={{
              border: '1px solid var(--color-border)',
              background: 'var(--color-bg)',
            }}
          >
            <Outlet />
          </main>
          <MobileBottomNav />
        </div>
      </div>
    </div>
  )
}
