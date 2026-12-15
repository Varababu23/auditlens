import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { Modal } from '@/shared/components/Modal'
import { Input } from '@/shared/components/Input'
import { Button } from '@/shared/components/Button'
import { G } from '@/shared/components/GrayKpi'
import { clientsApi } from '@/shared/api/clients'
import { usersApi } from '@/shared/api/users'
import { useOnce } from '@/shared/hooks/useOnce'
import { errorText } from '@/shared/api/documents'
import type { Client, UserRole } from '@/shared/types'

/** Names, main contact, the responsible people and active/inactive. PAN, GSTIN and modules are set at onboarding, because filings depend on them. */
export function EditClientDialog({ client, onClose }: { client: Client; onClose: () => void }) {
  const qc = useQueryClient()
  const once = useOnce()
  const { data: users = [] } = useQuery({ queryKey: ['users'], queryFn: () => usersApi.list().then(r => r.data) })
  const [f, setF] = useState({
    legal_name: client.legal_name, trade_name: client.trade_name ?? '', contact_name: client.contact_name ?? '',
    contact_email: client.contact_email ?? '', contact_phone: client.contact_phone ?? '',
    assigned_admin_id: client.assigned_admin_id ?? '', assigned_article_id: client.assigned_article_id ?? '', is_active: client.is_active,
  })
  const text = (k: 'legal_name' | 'trade_name' | 'contact_name' | 'contact_email' | 'contact_phone') =>
    ({ value: f[k], onChange: (e: React.ChangeEvent<HTMLInputElement>) => setF(o => ({ ...o, [k]: e.target.value })) })
  const people = (...roles: UserRole[]) => users.filter(u => u.is_active && roles.includes(u.role))

  const save = useMutation({
    mutationFn: () => clientsApi.update(client.id, {
      legal_name: f.legal_name.trim(), trade_name: f.trade_name.trim() || null, contact_name: f.contact_name.trim(), contact_email: f.contact_email.trim(), contact_phone: f.contact_phone.trim(),
      assigned_admin_id: f.assigned_admin_id || null, assigned_article_id: f.assigned_article_id || null, is_active: f.is_active,
    }),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['client', client.id] })
      qc.invalidateQueries({ queryKey: ['clients'] })
      qc.invalidateQueries({ queryKey: ['workcenter'] })
      toast.success('Client saved')
      onClose()
    },
    onError: e => toast.error(errorText(e)),
  })

  return (
    <Modal open onOpenChange={o => { if (!o && !save.isPending) onClose() }} title="Edit client" size="md">
      <form className="space-y-3" onSubmit={e => { e.preventDefault(); once(() => save.mutateAsync()) }}>
        <Input label="Legal name" required {...text('legal_name')} />
        <Input label="Trade name (optional)" {...text('trade_name')} />
        <Input label="Main contact" required {...text('contact_name')} />
        <Input label="Contact email" type="email" required {...text('contact_email')} />
        <Input label="Contact phone" type="tel" required minLength={3} maxLength={20} {...text('contact_phone')} />
        {([['assigned_admin_id', 'Responsible CA', people('admin', 'super_admin')], ['assigned_article_id', 'Article', people('article')]] as const).map(([k, label, list]) => (
          <label key={k} className="block text-sm font-medium text-neutral-700">{label}
            <select value={f[k]} onChange={e => setF(o => ({ ...o, [k]: e.target.value }))}
              className="mt-1.5 w-full rounded border px-3 py-2 text-sm font-normal outline-none bg-white" style={{ border: `1px solid ${G.border}` }}>
              <option value="">Nobody</option>
              {list.map(u => <option key={u.id} value={u.id}>{u.full_name} ({u.code})</option>)}
            </select>
          </label>
        ))}
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={f.is_active} onChange={e => setF(o => ({ ...o, is_active: e.target.checked }))} />Active client
        </label>
        <div className="flex justify-end gap-2">
          <Button variant="secondary" type="button" onClick={onClose} disabled={save.isPending}>Cancel</Button>
          <Button type="submit" loading={save.isPending}>Save</Button>
        </div>
      </form>
    </Modal>
  )
}
