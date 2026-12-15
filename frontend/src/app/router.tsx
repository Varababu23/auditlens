import { lazy, Suspense } from 'react'
import { createBrowserRouter, Navigate } from 'react-router-dom'
import { AppShell } from '@/layouts/AppShell'
import { AuthLayout } from '@/layouts/AuthLayout'
import { ProtectedRoute } from './guards/ProtectedRoute'
import { Can } from '@/shared/components/Can'
import { SkeletonCard } from '@/shared/components/Skeleton'

import { LoginPage } from '@/features/auth/LoginPage'
import { ActivatePage } from '@/features/auth/ActivatePage'

const DashboardPage        = lazy(() => import('@/features/dashboard/DashboardPage').then(m => ({ default: m.DashboardPage })))
const WorkCenterPage       = lazy(() => import('@/features/workcenter/WorkCenterPage').then(m => ({ default: m.WorkCenterPage })))
const ClientOnboardPage    = lazy(() => import('@/features/clients/ClientOnboardPage').then(m => ({ default: m.ClientOnboardPage })))
const ClientsPage          = lazy(() => import('@/features/clients/ClientsPage').then(m => ({ default: m.ClientsPage })))
const ClientDetailPage     = lazy(() => import('@/features/clients/ClientDetailPage').then(m => ({ default: m.ClientDetailPage })))
const UsersPage            = lazy(() => import('@/features/users/UsersPage').then(m => ({ default: m.UsersPage })))
const GSTPage              = lazy(() => import('@/features/gst/GSTPage').then(m => ({ default: m.GSTPage })))
const TDSPage              = lazy(() => import('@/features/tds/TDSPage').then(m => ({ default: m.TDSPage })))
const AuditPage            = lazy(() => import('@/features/audit/AuditPage').then(m => ({ default: m.AuditPage })))
const CommunicationPage    = lazy(() => import('@/features/communication/CommunicationPage').then(m => ({ default: m.CommunicationPage })))
const DocumentsPage        = lazy(() => import('@/features/documents/DocumentsPage').then(m => ({ default: m.DocumentsPage })))
const PlatformPage         = lazy(() => import('@/features/platform/PlatformPage').then(m => ({ default: m.PlatformPage })))
const SettingsPage         = lazy(() => import('@/features/settings/SettingsPage').then(m => ({ default: m.SettingsPage })))
const NotFoundPage         = lazy(() => import('@/features/error/NotFoundPage').then(m => ({ default: m.NotFoundPage })))
const ForbiddenPage        = lazy(() => import('@/features/error/ForbiddenPage').then(m => ({ default: m.ForbiddenPage })))

function PageLoader() {
  return (
    <div className="p-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
      {[1, 2, 3].map(i => <SkeletonCard key={i} />)}
    </div>
  )
}
function Lazy({ children }: { children: React.ReactNode }) {
  return <Suspense fallback={<PageLoader />}>{children}</Suspense>
}

export const router = createBrowserRouter([
  {
    path: '/',
    element: <AuthLayout />,
    children: [
      { path: 'login', element: <LoginPage /> },
      { path: 'activate', element: <ActivatePage /> },
    ],
  },
  {
    path: '/',
    element: <ProtectedRoute />,
    children: [
      {
        element: <AppShell />,
        children: [
          { index: true, element: <Can roles={['platform_owner']} fallback={<Lazy><DashboardPage /></Lazy>}><Navigate to="/platform" replace /></Can> },
          { path: 'workspace', element: <Navigate to="/workcenter" replace /> },
          {
            path: 'workcenter',
            element: <ProtectedRoute screen="workspace" />,
            children: [{ index: true, element: <Lazy><WorkCenterPage /></Lazy> }],
          },
          {
            path: 'clients',
            element: <ProtectedRoute screen="clients" />,
            children: [
              { index: true, element: <Lazy><ClientsPage /></Lazy> },
              { path: 'new', element: <Can roles={['super_admin', 'admin']} fallback={<Navigate to="/403" replace />}><Lazy><ClientOnboardPage /></Lazy></Can> },
              { path: ':id', element: <Lazy><ClientDetailPage /></Lazy> },
            ],
          },
          {
            path: 'users',
            element: <ProtectedRoute screen="users" />,
            children: [{ index: true, element: <Lazy><UsersPage /></Lazy> }],
          },
          { path: 'tasks', element: <Navigate to="/workcenter" replace /> },
          {
            path: 'gst',
            element: <ProtectedRoute screen="gst" />,
            children: [{ index: true, element: <Lazy><GSTPage /></Lazy> }],
          },
          {
            path: 'tds',
            element: <ProtectedRoute screen="tds" />,
            children: [{ index: true, element: <Lazy><TDSPage /></Lazy> }],
          },
          {
            path: 'audit',
            element: <ProtectedRoute screen="audit" />,
            children: [{ index: true, element: <Lazy><AuditPage /></Lazy> }],
          },
          {
            path: 'communication',
            element: <ProtectedRoute screen="communication" />,
            children: [{ index: true, element: <Lazy><CommunicationPage /></Lazy> }],
          },
          {
            path: 'documents',
            element: <ProtectedRoute screen="documents" />,
            children: [{ index: true, element: <Lazy><DocumentsPage /></Lazy> }],
          },
          { path: 'calendar', element: <Navigate to="/" replace /> },
          { path: 'reports', element: <Navigate to="/" replace /> },
          { path: 'notices', element: <Navigate to="/workcenter" replace /> },
          { path: 'settings', element: <Lazy><SettingsPage /></Lazy> },
          {
            path: 'platform',
            element: <ProtectedRoute screen="platform" />,
            children: [{ index: true, element: <Lazy><PlatformPage /></Lazy> }],
          },
          { path: '403', element: <Lazy><ForbiddenPage /></Lazy> },
          { path: '*', element: <Lazy><NotFoundPage /></Lazy> },
        ],
      },
    ],
  },
])
