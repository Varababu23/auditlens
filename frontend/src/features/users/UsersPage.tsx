import { useEffect, useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import {
  Plus, Users, Trash2, Settings, Phone, Mail, Shield,
  UserCheck, Clock, Search, ChevronDown, CheckCircle2,
  AlertTriangle, UserX, Pencil,
} from 'lucide-react'
import { EditUserDialog } from './EditUserDialog'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { toast } from 'sonner'
import { usersApi } from '@/shared/api/users'
import { Input } from '@/shared/components/Input'
import { Select } from '@/shared/components/Select'
import { Modal } from '@/shared/components/Modal'
import { SkeletonCard } from '@/shared/components/Skeleton'
import { Can } from '@/shared/components/Can'
import { MODULE_SCREENS, roleScreens, usePermission } from '@/shared/hooks/usePermission'
import { plannerApi } from '@/shared/api/planner'
import { day, problem, words } from '@/shared/format'
import type { User, PermissionOverride } from '@/shared/types'
import { useSearchParams } from 'react-router-dom'
import { G } from '@/shared/components/GrayKpi'
import { OneTimeLinkBox } from '@/features/auth/TwoStep'
import type { OneTimeLink } from '@/shared/api/auth'
import { useAuthStore } from '@/shared/hooks/useAuthStore'

const createSchema = z.object({
  full_name:        z.string().min(1, 'Name is required'),
  email:            z.string().email('Invalid email'),
  password:         z.union([z.literal(''), z.string().min(8, 'Minimum 8 characters')]).optional(),  // empty: an activation link (Super Admin only)
  role:             z.enum(['super_admin', 'admin', 'article']),
  reports_to:       z.string().optional(),
  phone:            z.string().optional(),
  emergency_name:   z.string().optional(),
  emergency_phone:  z.string().optional(),
})
type CreateForm = z.infer<typeof createSchema>

const SCREENS = ['dashboard', 'workspace', 'gst', 'tds', 'audit', 'clients', 'documents', 'communication', 'users', 'subscription']

const ROLE_META: Record<string, { label: string; color: string; bg: string; icon: React.ElementType }> = {
  super_admin: { label: 'Super Admin', color: '#B42318', bg: '#FEF2F2', icon: Shield },
  admin:       { label: 'Admin CA',    color: '#3D6B5E', bg: '#EEF4F2', icon: UserCheck },
  article:     { label: 'Article',     color: '#5C5F63', bg: '#F5F2EC', icon: Users },
}

// ── Permission matrix ─────────────────────────────────────
function PermissionMatrix({ userId, onClose }: { userId: string; onClose: () => void }) {
  const qc = useQueryClient()
  const { isSuperAdmin } = usePermission()
  const { data: user } = useQuery({
    queryKey: ['user', userId],
    queryFn: () => usersApi.get(userId).then((r) => r.data),
  })

  const [perms, setPerms] = useState<Record<string, PermissionOverride>>({})
  useEffect(() => { // what is saved for this person; otherwise what their role allows
    if (!user) return
    const byRole = roleScreens(user.role)
    setPerms(Object.fromEntries(SCREENS.map(s => {
      const on = byRole.includes(s)
      return [s, user.permissions?.find(p => p.screen === s) ?? { screen: s, can_view: on, can_create: on, can_edit: on, can_delete: false }]
    })))
  }, [user])

  const saveMutation = useMutation({
    mutationFn: async () => { if (isSuperAdmin()) await usersApi.setPermissions(userId, Object.values(perms)); else await plannerApi.requestPermissions(userId, Object.values(perms)) },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['users'] }); qc.invalidateQueries({ queryKey: ['user', userId] }); qc.invalidateQueries({ queryKey: ['approvals'] })
      toast.success(isSuperAdmin() ? 'Permissions saved' : 'Request sent to the Super Admin. Nothing changes until it is approved.')
      onClose()
    },
    onError: e => toast.error(problem(e)),
  })

  const toggle = (screen: string, field: keyof Omit<PermissionOverride, 'screen'>) => {
    setPerms((p) => ({ ...p, [screen]: { ...p[screen], [field]: !p[screen][field] } }))
  }

  if (!Object.keys(perms).length) return <p className="text-sm py-6 text-center" style={{ color: G.secondary }}>Loading…</p>
  return (
    <div className="space-y-4">
      <div className="overflow-x-auto rounded-xl" style={{ border: `1px solid ${G.border}` }}>
        <table className="w-full text-sm">
          <thead>
            <tr style={{ background: G.canvas, borderBottom: `1px solid ${G.border}` }}>
              <th className="text-left py-2.5 px-4 text-xs font-semibold uppercase tracking-wide" style={{ color: G.icon }}>Screen</th>
              {['View', 'Create', 'Edit', 'Delete'].map((h) => (
                <th key={h} className="text-center py-2.5 px-3 text-xs font-semibold uppercase tracking-wide" style={{ color: G.icon }}>{h}</th>
              ))}
            </tr>
          </thead>
          <tbody>
            {SCREENS.map((screen, i) => (
              <tr key={screen} style={{ borderBottom: i < SCREENS.length - 1 ? `1px solid ${G.border}` : 'none', background: G.white }}>
                <td className="py-2.5 px-4 capitalize text-sm font-medium" style={{ color: G.primary }}>{screen}</td>
                {(['can_view', 'can_create', 'can_edit', 'can_delete'] as const).map((field) => (
                  <td key={field} className="text-center py-2.5 px-3">
                    <input
                      type="checkbox"
                      checked={perms[screen][field]}
                      onChange={() => toggle(screen, field)}
                      aria-label={`${field.replace('can_', '')} ${screen}`}
                      className="h-4 w-4 rounded"
                      style={{ accentColor: G.primary }}
                    />
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="flex justify-end gap-2">
        <button className="rounded-xl px-4 py-2 text-sm font-semibold transition-all"
          style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}
          onClick={onClose}>Cancel</button>
        <button className="rounded-xl px-4 py-2 text-sm font-semibold text-white transition-all"
          style={{ background: G.primary }}
          disabled={saveMutation.isPending || !user}
          onClick={() => saveMutation.mutate()}>
          {saveMutation.isPending ? 'Saving…' : isSuperAdmin() ? 'Save Permissions' : 'Request approval'}
        </button>
      </div>
    </div>
  )
}

// ── User Card ─────────────────────────────────────────────
function UserCard({ user, onEdit, onPermissions, onDelete, onLink, onResetTwoStep }: {
  user: User; onEdit: (user: User) => void; onPermissions: (id: string) => void; onDelete: (id: string, name: string) => void
  onLink: (user: User) => void; onResetTwoStep: (user: User) => void
}) {
  const me = useAuthStore(s => s.user)
  const [showContact, setShowContact] = useState(false)
  const meta = ROLE_META[user.role] ?? ROLE_META.article
  const RoleIcon = meta.icon
  const initials = user.full_name.split(' ').map(n => n[0]).join('').slice(0, 2).toUpperCase()

  return (
    <div className="rounded-2xl overflow-hidden transition-all"
      style={{ background: G.white, border: `1px solid ${G.border}`, boxShadow: '0 1px 3px rgba(43,47,51,0.06)' }}
      onMouseEnter={e => (e.currentTarget as HTMLElement).style.boxShadow = '0 4px 12px rgba(43,47,51,0.10)'}
      onMouseLeave={e => (e.currentTarget as HTMLElement).style.boxShadow = '0 1px 3px rgba(43,47,51,0.06)'}>

      {/* Card header */}
      <div className="p-4">
        <div className="flex items-start gap-3">
          {/* Avatar */}
          <div className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl text-sm font-bold text-white"
            style={{ background: G.primary }}>
            {initials}
          </div>
          <div className="min-w-0 flex-1">
            <p className="text-sm font-bold truncate" style={{ color: G.primary }}>{user.full_name}</p>
            <p className="text-xs truncate mt-0.5" style={{ color: G.secondary }}>{user.email}</p>
            {/* Role badge */}
            <span className="inline-flex items-center gap-1 mt-1.5 rounded-full text-[10px] font-semibold px-2 py-0.5"
              style={{ background: meta.bg, color: meta.color, border: `1px solid ${meta.color}22` }}>
              <RoleIcon className="h-2.5 w-2.5" />
              {meta.label}
            </span>
            <span className="ml-1.5 text-[11px] font-mono font-semibold" style={{ color: G.secondary }}>{user.code}</span>
          </div>
          {/* Status dot */}
          <div className="shrink-0 flex flex-col items-end gap-1">
            <div className="flex items-center gap-1.5">
              <div className="h-2 w-2 rounded-full" style={{ background: user.is_active ? '#2F6B4F' : G.icon }} />
              <span className="text-[10px] font-medium" style={{ color: user.is_active ? '#166534' : G.icon }}>
                {user.is_active ? 'Active' : 'Inactive'}
              </span>
            </div>
          </div>
        </div>

        {/* Phone quick view */}
        {(user as any).phone && (
          <div className="flex items-center gap-2 mt-3 rounded-xl px-3 py-2" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
            <Phone className="h-3.5 w-3.5 shrink-0" style={{ color: G.icon }} />
            <span className="text-xs font-medium" style={{ color: G.secondary }}>{(user as any).phone}</span>
          </div>
        )}

        {user.reports_to_name && (
          <p className="text-xs mt-2.5" style={{ color: G.secondary }}>Works under <span className="font-semibold" style={{ color: G.primary }}>{user.reports_to_name}</span></p>
        )}

        {/* Last active */}
        <div className="flex items-center gap-1.5 mt-2.5">
          <Clock className="h-3 w-3" style={{ color: G.icon }} />
          <span className="text-[10px]" style={{ color: G.icon }}>
            Last active: {user.last_active ? new Date(user.last_active).toLocaleDateString('en-IN') : 'Never'}
          </span>
        </div>
      </div>

      {/* Emergency contact section */}
      {((user as any).emergency_name || (user as any).emergency_phone) && (
        <div className="px-4 pb-3">
          <button
            className="w-full flex items-center justify-between rounded-xl px-3 py-2 text-xs font-semibold transition-all"
            style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}
            onClick={() => setShowContact(o => !o)}
          >
            <span className="flex items-center gap-1.5">
              <AlertTriangle className="h-3 w-3" style={{ color: '#D97706' }} />
              Emergency Contact
            </span>
            <ChevronDown className="h-3 w-3 transition-transform" style={{ transform: showContact ? 'rotate(180deg)' : 'rotate(0deg)' }} />
          </button>
          {showContact && (
            <div className="mt-2 rounded-xl px-3 py-2.5 space-y-1.5"
              style={{ background: '#FFFBEB', border: `1px solid #FDE68A` }}>
              {(user as any).emergency_name && (
                <div className="flex items-center gap-2">
                  <Users className="h-3 w-3" style={{ color: '#D97706' }} />
                  <span className="text-xs font-semibold" style={{ color: '#92400E' }}>{(user as any).emergency_name}</span>
                </div>
              )}
              {(user as any).emergency_phone && (
                <div className="flex items-center gap-2">
                  <Phone className="h-3 w-3" style={{ color: '#D97706' }} />
                  <span className="text-xs" style={{ color: '#92400E' }}>{(user as any).emergency_phone}</span>
                </div>
              )}
            </div>
          )}
        </div>
      )}

      {/* Action strip */}
      <div className="flex items-center gap-0 px-3 pb-3" style={{ borderTop: `1px solid ${G.border}` }}>
        <Can screen="users">
          <button
            className="flex flex-1 items-center justify-center gap-1.5 py-2.5 text-xs font-semibold rounded-xl mt-2 mr-1 transition-all"
            style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}
            onClick={() => onPermissions(user.id)}
            title="Edit permissions"
          >
            <Settings className="h-3.5 w-3.5" /> Permissions
          </button>
        </Can>
        <Can roles={['super_admin']}>
          <button
            className="flex flex-1 items-center justify-center gap-1.5 py-2.5 text-xs font-semibold rounded-xl mt-2 mr-1 transition-all"
            style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}
            onClick={() => onEdit(user)}
            title={`Edit ${user.full_name}`}
          >
            <Pencil className="h-3.5 w-3.5" /> Edit
          </button>
          <button
            className="flex items-center justify-center rounded-xl mt-2 p-2 transition-all"
            style={{ color: '#B42318' }}
            onClick={() => onDelete(user.id, user.full_name)}
            title={`Delete ${user.full_name}`}
          >
            <Trash2 className="h-4 w-4" />
          </button>
        </Can>
      </div>
      {me?.id !== user.id && (
        <Can roles={['super_admin']}>
          <div className="flex gap-1 px-3 pb-3 text-[11px] font-semibold" style={{ color: G.secondary }}>
            <button type="button" className="flex-1 rounded-xl py-1.5" style={{ border: `1px solid ${G.border}` }} onClick={() => onLink(user)}
              title="A one-time link for the person to set a new password">Password link</button>
            <button type="button" className="flex-1 rounded-xl py-1.5" style={{ border: `1px solid ${G.border}` }} onClick={() => onResetTwoStep(user)}
              title="For a lost phone: removes the person's two-step login">Reset two-step</button>
          </div>
        </Can>
      )}
    </div>
  )
}

// ── Main page ─────────────────────────────────────────────
export function UsersPage() {
  const qc = useQueryClient()
  const { isSuperAdmin, canAccess } = usePermission()
  const [params, setParams] = useSearchParams()
  const tab = params.get('tab') === 'approvals' ? 'approvals' : 'users'
  const [createOpen, setCreateOpen] = useState(false)
  const [permUserId, setPermUserId] = useState<string | null>(null)
  const [editUser, setEditUser] = useState<User | null>(null)
  const [search, setSearch] = useState('')
  const [roleFilter, setRoleFilter] = useState<string>('all')
  const [modPerms, setModPerms] = useState<string[]>(['dashboard', 'workspace'])
  const [rejectId, setRejectId] = useState<string | null>(null)
  const [rejectReason, setRejectReason] = useState('')
  const { data: requests = [] } = useQuery({ queryKey: ['approvals'], queryFn: plannerApi.approvals })
  const showApprovals = canAccess('users')
  const decision = useMutation({
    mutationFn: (v: { id: string; approve: boolean; reason?: string }) => plannerApi.decide(v.id, v.approve, v.reason),
    onSuccess: (_, v) => {
      qc.invalidateQueries({ queryKey: ['approvals'] }); qc.invalidateQueries({ queryKey: ['users'] })
      setRejectId(null); setRejectReason(''); toast.success(v.approve ? 'Approved' : 'Rejected')
    },
    onError: e => toast.error(problem(e)),
  })

  const { data: users = [], isLoading } = useQuery({
    queryKey: ['users'],
    queryFn: () => usersApi.list().then((r) => r.data),
  })

  const { register, handleSubmit, formState: { errors, isSubmitting }, reset, watch, setValue } = useForm<CreateForm>({
    resolver: zodResolver(createSchema),
    defaultValues: { role: 'article' },
  })

  const createMutation = useMutation({
    mutationFn: async ({ reports_to, ...form }: CreateForm) => {
      const data = { ...form, phone: form.phone || undefined, ...(form.role === 'article' && reports_to ? { reports_to } : {}) }
      if (isSuperAdmin()) {
        const made = (await usersApi.create({ ...data, password: data.password || undefined, permissions: MODULE_SCREENS.map(m => { const on = modPerms.includes(m.id); return { screen: m.id, can_view: on, can_create: on, can_edit: on, can_delete: false } }) })).data
        if (made.activation_link) setShownLink({ link: made.activation_link, name: made.full_name })
      } else {
        if (!data.password) throw new Error('Enter a first password for the request')
        await plannerApi.requestUser({ ...data, password: data.password, permissions: modPerms })
      }
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['users'] }); qc.invalidateQueries({ queryKey: ['approvals'] })
      toast.success(isSuperAdmin() ? 'User created' : 'Request sent to the Super Admin. The person can log in after it is approved.')
      setCreateOpen(false); reset()
    },
    onError: e => toast.error(problem(e)),
  })

  const [shownLink, setShownLink] = useState<{ link: OneTimeLink; name: string } | null>(null)
  const linkMutation = useMutation({
    mutationFn: (u: User) => usersApi.passwordLink(u.id).then(link => ({ link, name: u.full_name })),
    onSuccess: setShownLink, onError: e => toast.error(problem(e)),
  })
  const resetMutation = useMutation({
    mutationFn: (u: User) => usersApi.resetTwoStep(u.id),
    onSuccess: () => toast.success('Two-step login removed. The person is signed out.'), onError: e => toast.error(problem(e)),
  })

  const deleteMutation = useMutation({
    mutationFn: (id: string) => usersApi.delete(id),
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['users'] }); toast.success('User deleted') },
    onError: e => toast.error(problem(e)),
  })

  const mergedUsers = users.filter(u => u.role !== 'client')

  const filtered = mergedUsers.filter(u => {
    const matchSearch = !search || u.full_name.toLowerCase().includes(search.toLowerCase()) || u.email.toLowerCase().includes(search.toLowerCase()) || u.code.includes(search.trim().toLowerCase())
    const matchRole = roleFilter === 'all' || u.role === roleFilter
    return matchSearch && matchRole
  })

  const roleCounts = (users as User[]).reduce<Record<string, number>>((acc, u) => {
    acc[u.role] = (acc[u.role] ?? 0) + 1
    return acc
  }, {})

  return (
    <div className="p-4 md:p-6 max-w-[1400px] mx-auto" style={{ background: G.canvas }}>

      {/* Header */}
      <div className="flex flex-wrap items-start justify-between gap-3 mb-6">
        <div>
          <h1 className="text-xl font-bold" style={{ color: G.primary }}>User Management</h1>
          <p className="text-sm mt-0.5" style={{ color: G.secondary }}>{mergedUsers.length} users · Super Admin approval for non-SA creation</p>
        </div>
        <div className="flex gap-2">
          {showApprovals && (
            <button className="rounded-xl px-3 py-2 text-xs font-semibold" style={{ background: tab === 'approvals' ? G.primary : G.white, color: tab === 'approvals' ? '#fff' : G.secondary, border: `1px solid ${G.border}` }}
              onClick={() => setParams(tab === 'approvals' ? {} : { tab: 'approvals' })}>
              Approvals ({requests.filter(r => r.status === 'pending').length})
            </button>
          )}
          {canAccess('users') && (
          <button
            className="flex items-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold text-white transition-all"
            style={{ background: G.primary }}
            onClick={() => setCreateOpen(true)}
          >
            <Plus className="h-4 w-4" /> Add User
          </button>
          )}
        </div>
      </div>

      {tab === 'approvals' && showApprovals && (
        <div className="rounded-2xl overflow-hidden mb-6" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="px-4 py-3" style={{ borderBottom: `1px solid ${G.border}` }}>
            <p className="text-sm font-bold" style={{ color: G.primary }}>Approval queue</p>
            <p className="text-[11px]" style={{ color: G.secondary }}>New logins and permission changes are decided by the Super Admin. An approved person can log in at once.</p>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="text-[10px] uppercase" style={{ color: G.secondary, background: G.canvas }}>
                  {['Request Type', 'Requested By', 'Details', 'Requested Role', 'Requested Permissions', 'Request Date', 'Status', 'Action'].map(h => (
                    <th key={h} className="text-left px-3 py-2">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {requests.length === 0 ? (
                  <tr><td colSpan={8} className="px-3 py-8 text-center text-sm" style={{ color: G.secondary }}>No requests</td></tr>
                ) : requests.map(r => (
                  <tr key={r.id} style={{ borderTop: `1px solid ${G.border}` }}>
                    <td className="px-3 py-2 text-xs">{words(r.type)}</td>
                    <td className="px-3 py-2 text-xs">{r.requested_by}</td>
                    <td className="px-3 py-2 text-xs">{r.title}{r.email && <><br />{r.email}</>}</td>
                    <td className="px-3 py-2 text-xs">{r.role ? ROLE_META[r.role]?.label ?? r.role : '—'}</td>
                    <td className="px-3 py-2 text-[11px]">{r.permissions.join(', ') || '—'}</td>
                    <td className="px-3 py-2 text-xs">{day(r.created_at)}</td>
                    <td className="px-3 py-2 text-xs font-bold">{words(r.status)}</td>
                    <td className="px-3 py-2">
                      {r.can_decide ? (
                        <div className="flex gap-1">
                          <button type="button" className="text-[11px] font-bold" style={{ color: '#047857' }} disabled={decision.isPending} onClick={() => decision.mutate({ id: r.id, approve: true })}>Approve</button>
                          <button type="button" className="text-[11px] font-bold" style={{ color: '#B42318' }} onClick={() => setRejectId(r.id)}>Reject</button>
                        </div>
                      ) : r.reject_reason ? <span className="text-[10px]">{r.reject_reason}</span> : '—'}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {rejectId && (
            <div className="p-3 flex gap-2" style={{ borderTop: `1px solid ${G.border}` }}>
              <input className="flex-1 rounded-lg px-2 py-1.5 text-xs border" placeholder="Rejection reason" value={rejectReason} onChange={e => setRejectReason(e.target.value)} />
              <button type="button" className="text-xs font-bold" disabled={!rejectReason.trim()} onClick={() => decision.mutate({ id: rejectId, approve: false, reason: rejectReason })}>Confirm reject</button>
            </div>
          )}
        </div>
      )}

      {/* Stats row */}
      <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 mb-6">
        {[
          { label: 'Total Users',  value: mergedUsers.length, icon: Users,      color: G.primary },
          { label: 'Super Admins', value: roleCounts.super_admin ?? 0, icon: Shield,  color: '#B42318' },
          { label: 'Admins (CA)',  value: roleCounts.admin ?? 0, icon: UserCheck,     color: '#3D6B5E' },
          { label: 'Articles',     value: roleCounts.article ?? 0, icon: Users,       color: G.secondary },
        ].map(stat => {
          const StatIcon = stat.icon
          return (
            <div key={stat.label} className="rounded-2xl p-4 flex items-center gap-3"
              style={{ background: G.white, border: `1px solid ${G.border}` }}>
              <div className="flex h-9 w-9 items-center justify-center rounded-xl" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                <StatIcon className="h-4 w-4" style={{ color: stat.color }} />
              </div>
              <div>
                <p className="text-xl font-bold tabular-nums" style={{ color: G.primary }}>{stat.value}</p>
                <p className="text-[10px]" style={{ color: G.secondary }}>{stat.label}</p>
              </div>
            </div>
          )
        })}
      </div>

      {/* Filters */}
      <div className="flex items-center gap-2 mb-5 rounded-2xl p-3" style={{ background: G.white, border: `1px solid ${G.border}` }}>
        <div className="relative">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-3.5 w-3.5 pointer-events-none" style={{ color: G.icon }} />
          <input
            type="text" placeholder="Search users..." value={search}
            onChange={e => setSearch(e.target.value)}
            className="rounded-xl pl-8 pr-3 py-1.5 text-xs outline-none"
            style={{ width: 200, background: G.canvas, border: `1px solid ${G.border}`, color: G.primary }}
          />
        </div>
        <div className="w-px h-6 shrink-0" style={{ background: G.border }} />
        <div className="flex gap-1.5">
          {['all', 'super_admin', 'admin', 'article'].map(r => (
            <button key={r}
              className="rounded-full px-3 py-1 text-xs font-semibold transition-all"
              style={roleFilter === r
                ? { background: G.primary, color: '#FFFFFF' }
                : { background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }
              }
              onClick={() => setRoleFilter(r)}>
              {r === 'all' ? 'All' : r === 'super_admin' ? 'Super Admin' : r === 'admin' ? 'Admin CA' : 'Article'}
            </button>
          ))}
        </div>
      </div>

      {/* User cards grid */}
      {isLoading ? (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
          {[1, 2, 3].map(i => <SkeletonCard key={i} />)}
        </div>
      ) : filtered.length === 0 ? (
        <div className="flex flex-col items-center gap-3 py-20 rounded-2xl"
          style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <UserX className="h-12 w-12" style={{ color: G.icon }} />
          <p className="text-sm font-semibold" style={{ color: G.primary }}>No users found</p>
          <p className="text-xs" style={{ color: G.secondary }}>Try adjusting your search or filters</p>
          <button className="mt-2 rounded-xl px-4 py-2 text-sm font-semibold text-white" style={{ background: G.primary }} onClick={() => setCreateOpen(true)}>
            <Plus className="h-4 w-4 inline mr-1.5" />Add First User
          </button>
        </div>
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
          {filtered.map(user => (
            <UserCard
              key={user.id}
              user={user}
              onEdit={setEditUser}
              onPermissions={setPermUserId}
              onDelete={(id, name) => { if (confirm(`Delete ${name}?`)) deleteMutation.mutate(id) }}
              onLink={u => linkMutation.mutate(u)}
              onResetTwoStep={u => { if (confirm(`Remove the two-step login of ${u.full_name}? They are signed out and set it up again at the next sign-in if their role needs it.`)) resetMutation.mutate(u) }}
            />
          ))}
        </div>
      )}

      {shownLink && (
        <Modal open onOpenChange={o => !o && setShownLink(null)} title="One-time link" size="md">
          <OneTimeLinkBox link={shownLink.link} name={shownLink.name} onClose={() => setShownLink(null)} />
        </Modal>
      )}

      {/* Create user modal */}
      <Modal open={createOpen} onOpenChange={setCreateOpen} title="Add Team Member" size="md">
        <form onSubmit={handleSubmit(d => createMutation.mutate(d))} noValidate className="space-y-4">
          <Input label="Full Name" required placeholder="Priya Sharma" error={errors.full_name?.message} {...register('full_name')} />
          <Input label="Email" type="email" required placeholder="priya@firm.com" error={errors.email?.message} {...register('email')} />
          <Input label="Password" type="password" required={!isSuperAdmin()} placeholder={isSuperAdmin() ? 'Leave empty to make an activation link' : 'Min 8 characters'}
            hint={isSuperAdmin() ? 'Better: leave it empty. You get a one-time link, and the person chooses their own password.' : undefined}
            error={errors.password?.message} {...register('password')} />
          <div className="grid grid-cols-2 gap-3">
            <Input label="Phone" type="tel" placeholder="+91 98765 43210" {...register('phone')} />
            <Select label="Role" value={watch('role')} onValueChange={v => setValue('role', v as CreateForm['role'])} options={[
              { value: 'article',    label: 'Article / Intern' },
              { value: 'admin',      label: 'Admin (Qualified CA)' },
              ...(isSuperAdmin() ? [{ value: 'super_admin', label: 'Super Admin' }] : []),
            ]} />
          </div>
          {watch('role') === 'article' && (
            <Select label="Works under (CA)" placeholder="Select CA…" value={watch('reports_to') ?? ''} onValueChange={v => setValue('reports_to', v)}
              options={(users as User[]).filter(u => u.role === 'admin').map(u => ({ value: String(u.id), label: u.full_name }))} />
          )}
          {/* Emergency contact */}
          <div className="rounded-xl p-3 space-y-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
            <p className="text-xs font-semibold flex items-center gap-1.5" style={{ color: G.secondary }}>
              <AlertTriangle className="h-3.5 w-3.5" style={{ color: '#D97706' }} />
              Emergency Contact (optional)
            </p>
            <div className="grid grid-cols-2 gap-3">
              <Input label="Contact Name" placeholder="Parent / Spouse" {...register('emergency_name')} />
              <Input label="Contact Phone" type="tel" placeholder="+91 …" {...register('emergency_phone')} />
            </div>
          </div>
          <div className="rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
            <p className="text-xs font-semibold mb-2" style={{ color: G.secondary }}>Module access</p>
            <div className="grid grid-cols-2 gap-1">
              {MODULE_SCREENS.map(m => (
                <label key={m.id} className="flex items-center gap-2 text-xs">
                  <input type="checkbox" checked={modPerms.includes(m.id)}
                    onChange={() => setModPerms(p => p.includes(m.id) ? p.filter(x => x !== m.id) : [...p, m.id])} />
                  {m.label}
                </label>
              ))}
            </div>
            {!isSuperAdmin() && <p className="text-[10px] mt-2" style={{ color: G.secondary }}>This request requires Super Admin approval. Existing permissions stay unchanged until then.</p>}
          </div>
          <div className="flex justify-end gap-2 pt-1">
            <button type="button" className="rounded-xl px-4 py-2 text-sm font-semibold"
              style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}
              onClick={() => setCreateOpen(false)}>Cancel</button>
            <button type="submit" className="rounded-xl px-4 py-2 text-sm font-semibold text-white"
              style={{ background: G.primary }}
              disabled={isSubmitting || createMutation.isPending}>
              {isSubmitting || createMutation.isPending ? 'Submitting…' : isSuperAdmin() ? 'Create User' : 'Submit for approval'}
            </button>
          </div>
        </form>
      </Modal>

      {/* Permission matrix modal */}
      <Modal
        open={permUserId !== null}
        onOpenChange={(o) => { if (!o) setPermUserId(null) }}
        title="Edit Permissions"
        description="Control screen-level access for this user."
        size="lg"
      >
        {permUserId && <PermissionMatrix userId={permUserId} onClose={() => setPermUserId(null)} />}
      </Modal>
      {editUser && <EditUserDialog user={editUser} onClose={() => setEditUser(null)} />}
    </div>
  )
}
