import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { Modal } from '@/shared/components/Modal'
import { Input } from '@/shared/components/Input'
import { Button } from '@/shared/components/Button'
import { G } from '@/shared/components/GrayKpi'
import { usersApi } from '@/shared/api/users'
import { useOnce } from '@/shared/hooks/useOnce'
import { PhotoPicker } from '@/shared/components/PhotoPicker'
import { errorText } from '@/shared/api/documents'
import type { User, UserRole } from '@/shared/types'

/** `own`: a person changes their own name and phone. Otherwise the super admin also changes role, CA and active/inactive. */
export function EditUserDialog({ user, own = false, onClose }: { user: User; own?: boolean; onClose: () => void }) {
  const qc = useQueryClient()
  const once = useOnce()
  const { data: users = [] } = useQuery({ queryKey: ['users'], queryFn: () => usersApi.list().then(r => r.data), enabled: !own })
  const [f, setF] = useState({ full_name: user.full_name, phone: user.phone ?? '', role: user.role, reports_to: user.reports_to ?? '', is_active: user.is_active })
  const select = 'mt-1.5 w-full rounded border px-3 py-2 text-sm font-normal outline-none bg-white'
  const border = { border: `1px solid ${G.border}` }

  const save = useMutation({
    mutationFn: () => {
      const all = { full_name: f.full_name.trim(), phone: f.phone.trim(), ...(!own && { role: f.role, is_active: f.is_active }), ...(!own && f.role === 'article' && { reports_to: f.reports_to || null }) }
      // only what really changed is sent
      const before: Record<string, unknown> = { ...user, phone: user.phone ?? '', reports_to: user.reports_to ?? null }
      return usersApi.update(user.id, Object.fromEntries(Object.entries(all).filter(([k, v]) => v !== before[k])))
    },
    onSuccess: () => {
      for (const key of ['users', 'me', 'contacts', 'clients', 'workcenter']) qc.invalidateQueries({ queryKey: [key] })
      toast.success(own ? 'Profile saved' : 'User saved')
      onClose()
    },
    onError: e => toast.error(errorText(e)),
  })

  return (
    <Modal open onOpenChange={o => { if (!o && !save.isPending) onClose() }} title={own ? 'My profile' : 'Edit user'} size="sm">
      <form className="space-y-3" onSubmit={e => { e.preventDefault(); once(() => save.mutateAsync()) }}>
        <p className="text-xs" style={{ color: G.secondary }}>{user.code} · {user.email}</p>
        {own && (user.role === 'client'
          ? user.client_id && <PhotoPicker kind="client" id={user.client_id} name={user.full_name} canChange />
          : <PhotoPicker kind="user" id={user.id} name={user.full_name} canChange />)}
        <Input label="Full name" required value={f.full_name} onChange={e => setF(o => ({ ...o, full_name: e.target.value }))} />
        <Input label="Phone" type="tel" maxLength={20} value={f.phone} onChange={e => setF(o => ({ ...o, phone: e.target.value }))} />
        {!own && (
          <>
            <label className="block text-sm font-medium text-neutral-700">Role
              <select value={f.role} onChange={e => setF(o => ({ ...o, role: e.target.value as UserRole }))} className={select} style={border}>
                <option value="super_admin">Super Admin</option><option value="admin">Admin (CA)</option><option value="article">Article</option>
              </select>
            </label>
            {f.role === 'article' && (
              <label className="block text-sm font-medium text-neutral-700">Works under
                <select value={f.reports_to} onChange={e => setF(o => ({ ...o, reports_to: e.target.value }))} className={select} style={border}>
                  <option value="">Nobody</option>
                  {users.filter(u => u.is_active && u.id !== user.id && (u.role === 'admin' || u.role === 'super_admin')).map(u => <option key={u.id} value={u.id}>{u.full_name} ({u.code})</option>)}
                </select>
              </label>
            )}
            <label className="flex items-center gap-2 text-sm">
              <input type="checkbox" checked={f.is_active} onChange={e => setF(o => ({ ...o, is_active: e.target.checked }))} />Active (can sign in)
            </label>
          </>
        )}
        <div className="flex justify-end gap-2">
          <Button variant="secondary" type="button" onClick={onClose} disabled={save.isPending}>Cancel</Button>
          <Button type="submit" loading={save.isPending}>Save</Button>
        </div>
      </form>
    </Modal>
  )
}
