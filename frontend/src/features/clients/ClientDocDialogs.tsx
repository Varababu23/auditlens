import { useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { Modal } from '@/shared/components/Modal'
import { Input } from '@/shared/components/Input'
import { Button } from '@/shared/components/Button'
import { G } from '@/shared/components/GrayKpi'
import { usersApi } from '@/shared/api/users'
import { errorText, requestsApi } from '@/shared/api/documents'
import type { Client } from '@/shared/types'

/** Ask the client for papers. They appear under "File requests" on the client's own Documents page. */
export function RequestDocumentsDialog({ client, onClose }: { client: Client; onClose: () => void }) {
  const qc = useQueryClient()
  const [names, setNames] = useState('')
  const [title, setTitle] = useState('')
  const [due, setDue] = useState('')
  const [busy, setBusy] = useState(false)
  const items = [...new Set(names.split('\n').map(n => n.trim()).filter(Boolean))].map(name => ({ name }))

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    if (!items.length || !title.trim() || busy) return
    setBusy(true)
    try {
      await requestsApi.create({ client_id: String(client.id), title: title.trim(), due_date: due || undefined, items })
      qc.invalidateQueries({ queryKey: ['document-requests'] })
      toast.success(`${items.length} document(s) requested.`)
      onClose()
    } catch (err) {
      toast.error(errorText(err))
      setBusy(false)
    }
  }

  return (
    <Modal open onOpenChange={o => { if (!o) onClose() }} title="Request documents" size="md">
      <form onSubmit={submit} className="space-y-4">
        <div>
          <label htmlFor="req-names" className="text-sm font-medium text-neutral-700">Documents needed (one per line)</label>
          <textarea id="req-names" rows={4} value={names} onChange={e => setNames(e.target.value)} placeholder={'Bank statement April 2026\nSales register'}
            className="mt-1.5 w-full rounded border px-3 py-2 text-sm outline-none" style={{ border: `1px solid ${G.border}` }} />
        </div>
        <Input label="For which work" placeholder="e.g. GSTR-1 June 2026" value={title} onChange={e => setTitle(e.target.value)} />
        <Input label="Needed by (optional)" type="date" value={due} onChange={e => setDue(e.target.value)} />
        <div className="flex justify-end gap-2">
          <Button variant="secondary" type="button" onClick={onClose}>Cancel</Button>
          <Button type="submit" disabled={!items.length || !title.trim()} loading={busy}>Send request</Button>
        </div>
      </form>
    </Modal>
  )
}

/** Super admin only: who at the client can sign in, and adding one. */
export function ClientLoginDialog({ client, onClose }: { client: Client; onClose: () => void }) {
  const qc = useQueryClient()
  const { data: users = [] } = useQuery({ queryKey: ['users'], queryFn: () => usersApi.list().then(r => r.data) })
  const clientUsers = users.filter(u => u.role === 'client')
  const linked = clientUsers.filter(u => u.client_id === client.id)
  const unlinked = clientUsers.filter(u => !u.client_id)
  const [form, setForm] = useState({ full_name: '', email: '', password: '' })
  const [busy, setBusy] = useState(false)
  const set = (k: keyof typeof form) => (e: React.ChangeEvent<HTMLInputElement>) => setForm(f => ({ ...f, [k]: e.target.value }))

  async function run(work: () => Promise<unknown>, done: string) {
    setBusy(true)
    try {
      await work()
      setForm({ full_name: '', email: '', password: '' })
      qc.invalidateQueries({ queryKey: ['users'] })
      qc.invalidateQueries({ queryKey: ['contacts'] })
      toast.success(done)
    } catch (err) {
      toast.error(errorText(err))
    }
    setBusy(false)
  }

  return (
    <Modal open onOpenChange={o => { if (!o) onClose() }} title="Client login" size="md">
      <p className="text-sm mb-2" style={{ color: G.secondary }}>
        {linked.length ? 'These people can sign in for this client:' : 'Nobody can sign in for this client yet.'}
      </p>
      <ul className="mb-4 space-y-1">
        {linked.map(u => <li key={u.id} className="text-sm font-semibold">{u.code} · {u.full_name} · {u.email}</li>)}
      </ul>
      {unlinked.length > 0 && (
        <div className="mb-4">
          <p className="text-sm mb-1" style={{ color: G.secondary }}>Client logins not linked to any client:</p>
          {unlinked.map(u => (
            <div key={u.id} className="flex items-center justify-between gap-2 py-1">
              <span className="text-sm">{u.code} · {u.full_name} · {u.email}</span>
              <Button size="sm" variant="secondary" disabled={busy}
                onClick={() => run(() => usersApi.update(u.id, { client_id: client.id }), `${u.full_name} linked to this client.`)}>Link</Button>
            </div>
          ))}
        </div>
      )}
      <form className="space-y-3" autoComplete="off" onSubmit={e => {
        e.preventDefault()
        if (form.password.length < 8) { toast.error('The password needs at least 8 characters.'); return }
        run(() => usersApi.create({ ...form, role: 'client', client_id: client.id }), 'Client login created.')
      }}>
        <p className="text-sm font-semibold">New client login</p>
        <Input label="Full name" required value={form.full_name} onChange={set('full_name')} />
        <Input label="Email" type="email" required autoComplete="off" value={form.email} onChange={set('email')} />
        <Input label="Password" type="password" required autoComplete="new-password" placeholder="Min 8 characters" value={form.password} onChange={set('password')} />
        <div className="flex justify-end gap-2">
          <Button variant="secondary" type="button" onClick={onClose}>Close</Button>
          <Button type="submit" loading={busy}>Create login</Button>
        </div>
      </form>
    </Modal>
  )
}
