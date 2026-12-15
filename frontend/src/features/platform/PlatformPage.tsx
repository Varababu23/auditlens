import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { Building2, KeyRound, Plus, Power, ReceiptText, ScrollText, Users } from 'lucide-react'
import { PageHeader } from '@/shared/components/PageHeader'
import { Button } from '@/shared/components/Button'
import { Modal } from '@/shared/components/Modal'
import { Input } from '@/shared/components/Input'
import { platformApi, type Firm, type FirmChange, type FirmUser, type NewFirm, type Subscription } from '@/shared/api/platform'
import type { OneTimeLink } from '@/shared/api/auth'
import { OneTimeLinkBox } from '@/features/auth/TwoStep'

type Tab = 'firms' | 'billing' | 'logs'
// plans come from the database (Platform › plans); nothing about plans is fixed here (A2)
const usePlans = () => useQuery({ queryKey: ['platform', 'plans'], queryFn: platformApi.plans })
const errText = (e: unknown) => {
  const d = (e as { response?: { data?: { detail?: unknown } } })?.response?.data?.detail
  return typeof d === 'string' ? d : Array.isArray(d) ? d.map((x: { msg?: string }) => x.msg).join('; ') : 'Something went wrong'
}
const day = (s: string | null) => (s ? new Date(s).toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric' }) : '—')
const when = (s: string | null) => (s ? new Date(s).toLocaleString('en-IN', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' }) : '—')
const size = (b: number) => (b > 1e9 ? `${(b / 1e9).toFixed(1)} GB` : `${(b / 1e6).toFixed(1)} MB`)
const roleName: Record<string, string> = { super_admin: 'Super Admin', admin: 'Admin CA', article: 'Article', client: 'Client' }

function Pill({ ok, yes, no }: { ok: boolean; yes: string; no: string }) {
  return <span className={`rounded-full px-2 py-0.5 text-[11px] font-semibold ${ok ? 'bg-emerald-50 text-emerald-700' : 'bg-red-50 text-red-600'}`}>{ok ? yes : no}</span>
}

export function PlatformPage() {
  const [tab, setTab] = useState<Tab>('firms')
  const tabs: { id: Tab; label: string; icon: typeof Building2 }[] = [
    { id: 'firms', label: 'Firms', icon: Building2 }, { id: 'billing', label: 'Billing', icon: ReceiptText }, { id: 'logs', label: 'Logs', icon: ScrollText },
  ]
  return (
    <div className="p-6 max-w-7xl mx-auto">
      <PageHeader title="Platform" description="Every CA firm on AuditLens: add firms and their Super Admin, switch them on or off, reset passwords, billing and logs." />
      <div className="mb-5 flex gap-1 border-b border-neutral-200">
        {tabs.map(t => (
          <button key={t.id} onClick={() => setTab(t.id)}
            className={`flex items-center gap-1.5 px-4 py-2 text-sm font-medium border-b-2 -mb-px ${tab === t.id ? 'border-primary-600 text-primary-700' : 'border-transparent text-neutral-500 hover:text-neutral-800'}`}>
            <t.icon className="h-4 w-4" />{t.label}
          </button>
        ))}
      </div>
      {tab === 'firms' && <FirmsTab />}
      {tab === 'billing' && <BillingTab />}
      {tab === 'logs' && <LogsTab />}
    </div>
  )
}

function FirmsTab() {
  const qc = useQueryClient()
  const { data: firms = [], isLoading } = useQuery({ queryKey: ['platform', 'firms'], queryFn: platformApi.firms })
  const [adding, setAdding] = useState(false)
  const [open, setOpen] = useState<Firm | null>(null)
  const [editing, setEditing] = useState<Firm | null>(null)
  const toggle = useMutation({
    mutationFn: (f: Firm) => platformApi.updateFirm(f.id, { is_active: !f.is_active }),
    onSuccess: f => { toast.success(f.is_active ? `${f.name} is switched on` : `${f.name} is switched off. Its people are signed out.`); qc.invalidateQueries({ queryKey: ['platform'] }) },
    onError: e => toast.error(errText(e)),
  })
  return (
    <>
      <div className="mb-4 flex items-center justify-between">
        <p className="text-sm text-neutral-500">{firms.length} firms · {firms.filter(f => f.is_active).length} switched on</p>
        <Button size="sm" onClick={() => setAdding(true)}><Plus className="h-4 w-4 mr-1" />Add firm</Button>
      </div>
      <div className="overflow-x-auto rounded-xl border border-neutral-200 bg-white">
        <table className="w-full text-sm">
          <thead className="bg-neutral-50 text-left text-xs text-neutral-500">
            <tr>{['Firm', 'Plan', 'People', 'PANs', 'Files', 'Year', 'Subscription', 'Last login', 'State', ''].map(h => <th key={h} className="px-3 py-2 font-semibold">{h}</th>)}</tr>
          </thead>
          <tbody>
            {isLoading && <tr><td colSpan={10} className="px-3 py-6 text-center text-neutral-400">Loading…</td></tr>}
            {firms.map(f => (
              <tr key={f.id} className="border-t border-neutral-100">
                <td className="px-3 py-2"><p className="font-semibold text-neutral-900">{f.name}</p><p className="text-xs text-neutral-400">{f.code} · {f.email}</p></td>
                <td className="px-3 py-2 capitalize">{f.plan}</td>
                <td className="px-3 py-2">{f.active_users} / {f.max_users}</td>
                <td className="px-3 py-2" title="Active client PANs / PAN limit">{f.pans_used} / {f.pan_capacity ?? '—'}</td>
                <td className="px-3 py-2">{f.documents} <span className="text-xs text-neutral-400">({size(Number(f.stored_bytes))})</span></td>
                <td className="px-3 py-2">{f.current_year ?? '—'}</td>
                <td className="px-3 py-2"><span className="capitalize">{f.subscription_status ?? 'none'}</span><p className="text-xs text-neutral-400">to {day(f.subscription_expiry)}</p></td>
                <td className="px-3 py-2 text-xs">{when(f.last_login)}</td>
                <td className="px-3 py-2">{f.status === 'archived' ? <Pill ok={false} yes="" no="Archived" /> : f.status === 'suspended' ? <Pill ok={false} yes="" no="Suspended" /> : <Pill ok={f.is_active} yes="On" no="Off" />}</td>
                <td className="px-3 py-2 whitespace-nowrap text-right">
                  <Button size="sm" variant="secondary" onClick={() => setEditing(f)}>Edit</Button>{' '}
                  <Button size="sm" variant="secondary" onClick={() => setOpen(f)}><Users className="h-3.5 w-3.5 mr-1" />People</Button>{' '}
                  <Button size="sm" variant={f.is_active ? 'danger-outline' : 'success'} loading={toggle.isPending && toggle.variables?.id === f.id}
                    onClick={() => { if (!f.is_active || window.confirm(`Switch off ${f.name}? Nobody of this firm can sign in until you switch it on again. No data is deleted.`)) toggle.mutate(f) }}>
                    <Power className="h-3.5 w-3.5 mr-1" />{f.is_active ? 'Switch off' : 'Switch on'}
                  </Button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <AddFirmDialog open={adding} onOpenChange={setAdding} />
      {open && <PeopleDialog firm={open} onClose={() => setOpen(null)} />}
      {editing && <EditFirmDialog firm={editing} onClose={() => setEditing(null)} />}
    </>
  )
}

const EMPTY: NewFirm = { code: '', name: '', email: '', mobile: '', gstin: '', pan: '', plan: '',
  admin_name: '', admin_email: '', admin_mobile: '' }

function AddFirmDialog({ open, onOpenChange }: { open: boolean; onOpenChange: (o: boolean) => void }) {
  const qc = useQueryClient()
  const [f, setF] = useState<NewFirm>(EMPTY)
  const [made, setMade] = useState<{ link: OneTimeLink; name: string } | null>(null)
  const { data: plans = [] } = usePlans()
  const active = plans.filter(p => p.is_active)
  const chosen = active.find(p => p.code === f.plan)
  const num = (v: string) => (v === '' ? undefined : Number(v))
  const set = <K extends keyof NewFirm>(k: K, v: NewFirm[K]) => setF(p => ({ ...p, [k]: v }))
  const save = useMutation({
    mutationFn: () => platformApi.createFirm({ ...f, code: f.code.trim().toUpperCase(), gstin: f.gstin?.trim() || undefined, pan: f.pan?.trim() || undefined,
      admin_mobile: f.admin_mobile?.trim() || undefined }),
    onSuccess: firm => {
      toast.success(`${firm.name} is added. Send the activation link to ${f.admin_name}.`)
      qc.invalidateQueries({ queryKey: ['platform'] })
      if (firm.activation_link) setMade({ link: firm.activation_link, name: f.admin_name })
      setF(EMPTY)
    },
    onError: e => toast.error(errText(e)),
  })
  const ready = f.code && f.name && f.email && f.mobile && f.admin_name && f.admin_email && chosen
  if (made) return (
    <Modal open={open} onOpenChange={o => { if (!o) setMade(null); onOpenChange(o) }} title="Firm added" size="md">
      <OneTimeLinkBox link={made.link} name={made.name} onClose={() => { setMade(null); onOpenChange(false) }} />
    </Modal>
  )
  return (
    <Modal open={open} onOpenChange={onOpenChange} title="Add a firm" size="lg"
      description="The firm gets its current and previous financial year, a one-year subscription and its first Super Admin. The Super Admin adds everybody else."
      footer={<><Button variant="secondary" onClick={() => onOpenChange(false)}>Cancel</Button><Button disabled={!ready} loading={save.isPending} onClick={() => save.mutate()}>Add firm</Button></>}>
      <div className="grid grid-cols-2 gap-3">
        <Input label="Firm code *" hint="Capital letters and digits, e.g. LOTUS" value={f.code} onChange={e => set('code', e.target.value.toUpperCase())} />
        <Input label="Firm name *" value={f.name} onChange={e => set('name', e.target.value)} />
        <Input label="Firm e-mail *" type="email" value={f.email} onChange={e => set('email', e.target.value)} />
        <Input label="Firm mobile *" value={f.mobile} onChange={e => set('mobile', e.target.value)} />
        <Input label="GSTIN" value={f.gstin} onChange={e => set('gstin', e.target.value.toUpperCase())} />
        <Input label="PAN" value={f.pan} onChange={e => set('pan', e.target.value.toUpperCase())} />
        <label className="flex flex-col gap-1.5 text-sm font-medium text-neutral-700">Plan
          <select className="h-11 rounded-lg border border-neutral-300 px-3 text-sm" value={f.plan} onChange={e => set('plan', e.target.value)}>
            <option value="">{active.length ? 'Choose a plan' : 'No plan yet'}</option>
            {active.map(p => <option key={p.code} value={p.code}>{p.name} ({p.billing_cycle})</option>)}
          </select>
        </label>
        <Input label="Amount paid (₹)" type="number" min={0} placeholder={chosen ? `Plan: ${chosen.price}` : ''} value={f.amount ?? ''} onChange={e => set('amount', num(e.target.value))} />
        <Input label="Most people" type="number" min={1} placeholder={chosen ? `Plan: ${chosen.max_users}` : ''} value={f.max_users ?? ''} onChange={e => set('max_users', num(e.target.value))} />
        <Input label="PAN limit (clients)" type="number" min={0} placeholder={chosen ? `Plan: ${chosen.max_clients}` : ''} value={f.max_clients ?? ''} onChange={e => set('max_clients', num(e.target.value))} />
        <Input label="Storage (GB)" type="number" min={1} placeholder={chosen?.storage_gb ? `Plan: ${chosen.storage_gb}` : ''} value={f.storage_limit_gb ?? ''} onChange={e => set('storage_limit_gb', num(e.target.value))} />
        <p className="col-span-2 -mt-1 text-xs text-neutral-500">Leave a limit empty to use the plan's value.</p>
        <div />
        <p className="col-span-2 mt-2 text-xs font-bold uppercase tracking-wide text-neutral-500">First Super Admin of the firm</p>
        <Input label="Full name *" value={f.admin_name} onChange={e => set('admin_name', e.target.value)} />
        <Input label="E-mail (sign-in) *" type="email" value={f.admin_email} onChange={e => set('admin_email', e.target.value)} />
        <Input label="Mobile" value={f.admin_mobile} onChange={e => set('admin_mobile', e.target.value)} />
        <p className="col-span-2 text-xs text-neutral-500">No password is typed here: after saving you get a one-time activation link for this person.
          They choose their own password and set up two-step login at the first sign-in.</p>
      </div>
    </Modal>
  )
}

const FIRM_TYPES = ['proprietorship', 'partnership', 'llp', 'company', 'other']
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
const TEXT_FIELDS: [keyof FirmChange, string, string?][] = [
  ['name', 'Firm name *'], ['display_name', 'Display name'], ['email', 'Firm e-mail *'], ['mobile', 'Firm mobile *'],
  ['registration_no', 'Registration no.'], ['icai_frn', 'ICAI firm registration no. (FRN)'], ['tan', 'TAN', 'AAAA99999A'], ['website', 'Website'],
  ['address_line1', 'Address line 1'], ['address_line2', 'Address line 2'], ['city', 'City'], ['district', 'District'], ['state', 'State'], ['country', 'Country'],
  ['pin_code', 'PIN code', '6 digits'], ['timezone', 'Time zone', 'Asia/Kolkata'],
  ['billing_contact_name', 'Billing contact'], ['billing_email', 'Billing e-mail'], ['billing_mobile', 'Billing mobile'], ['billing_address', 'Billing address'],
]

/** All the firm's details and its state (M025). Only changed fields are sent; an emptied field is saved as empty. */
function EditFirmDialog({ firm, onClose }: { firm: Firm; onClose: () => void }) {
  const qc = useQueryClient()
  const [d, setD] = useState<FirmChange>(() => {
    const start: FirmChange = { firm_type: firm.firm_type ?? '', fy_start_month: firm.fy_start_month ?? undefined, status: firm.status }
    TEXT_FIELDS.forEach(([k]) => { (start as Record<string, unknown>)[k] = (firm as unknown as Record<string, unknown>)[k] ?? '' })
    return start
  })
  const set = (k: keyof FirmChange, v: unknown) => setD(p => ({ ...p, [k]: v }))
  const changed = () => {
    const out: Record<string, unknown> = {}
    Object.entries(d).forEach(([k, v]) => {
      const before = (firm as unknown as Record<string, unknown>)[k] ?? ''
      if ((v ?? '') !== before) out[k] = typeof v === 'string' ? v.trim() : v
    })
    if (out.status && out.status !== 'active' && !window.confirm(`Set ${firm.name} to "${out.status}"? Nobody of this firm can sign in and everyone is signed out. No data is deleted.`)) return null
    return out as FirmChange
  }
  const save = useMutation({
    mutationFn: (c: FirmChange) => platformApi.updateFirm(firm.id, c),
    onSuccess: () => { toast.success(`${firm.name} saved`); qc.invalidateQueries({ queryKey: ['platform'] }); onClose() },
    onError: e => toast.error(errText(e)),
  })
  const sel = 'h-11 rounded-lg border border-neutral-300 px-3 text-sm'
  return (
    <Modal open onOpenChange={o => !o && onClose()} title={`Edit ${firm.name}`} size="xl"
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button>
        <Button loading={save.isPending} onClick={() => { const c = changed(); if (c && Object.keys(c).length) save.mutate(c); else if (c) onClose() }}>Save</Button></>}>
      <div className="grid max-h-[65vh] grid-cols-2 gap-3 overflow-auto pr-1">
        <label className="flex flex-col gap-1.5 text-sm font-medium text-neutral-700">Firm status
          <select className={sel} value={d.status} onChange={e => set('status', e.target.value)}>
            <option value="active">Active</option><option value="suspended">Suspended (sign-in blocked)</option><option value="archived">Archived (sign-in blocked)</option>
          </select></label>
        <label className="flex flex-col gap-1.5 text-sm font-medium text-neutral-700">Firm type
          <select className={sel} value={d.firm_type ?? ''} onChange={e => set('firm_type', e.target.value)}>
            <option value="">—</option>{FIRM_TYPES.map(t => <option key={t} value={t}>{t === 'llp' ? 'LLP' : t[0].toUpperCase() + t.slice(1)}</option>)}
          </select></label>
        {TEXT_FIELDS.map(([k, label, hint]) => (
          <Input key={k} label={label} placeholder={hint} value={String(d[k] ?? '')}
            onChange={e => set(k, k === 'tan' ? e.target.value.toUpperCase() : e.target.value)} />
        ))}
        <label className="flex flex-col gap-1.5 text-sm font-medium text-neutral-700">Financial year starts in
          <select className={sel} value={d.fy_start_month ?? ''} onChange={e => set('fy_start_month', e.target.value ? Number(e.target.value) : null)}>
            <option value="">—</option>{MONTHS.map((m, i) => <option key={m} value={i + 1}>{m}</option>)}
          </select></label>
      </div>
    </Modal>
  )
}

function PeopleDialog({ firm, onClose }: { firm: Firm; onClose: () => void }) {
  const qc = useQueryClient()
  const { data: people = [], isLoading } = useQuery({ queryKey: ['platform', 'users', firm.id], queryFn: () => platformApi.users(firm.id) })
  const [shown, setShown] = useState<{ link: OneTimeLink; name: string } | null>(null)
  const refresh = () => qc.invalidateQueries({ queryKey: ['platform'] })
  const link = useMutation({
    mutationFn: (u: FirmUser) => platformApi.passwordLink(u.id).then(l => ({ link: l, name: u.full_name })),
    onSuccess: setShown, onError: e => toast.error(errText(e)),
  })
  const twoStep = useMutation({
    mutationFn: (u: FirmUser) => platformApi.resetTwoStep(u.id).then(() => u),
    onSuccess: u => { toast.success(`Two-step login of ${u.full_name} removed. They set it up again at the next sign-in.`); refresh() },
    onError: e => toast.error(errText(e)),
  })
  const flip = useMutation({
    mutationFn: (u: FirmUser) => platformApi.switchUser(u.id, !u.is_active),
    onSuccess: refresh, onError: e => toast.error(errText(e)),
  })
  return (
    <Modal open onOpenChange={o => !o && onClose()} title={`People of ${firm.name}`} size="xl">
      <div className="max-h-[60vh] overflow-auto">
        <table className="w-full text-sm">
          <thead className="text-left text-xs text-neutral-500"><tr>{['Name', 'Role', 'E-mail', 'Last login', 'State', ''].map(h => <th key={h} className="px-2 py-1.5">{h}</th>)}</tr></thead>
          <tbody>
            {isLoading && <tr><td colSpan={6} className="py-4 text-center text-neutral-400">Loading…</td></tr>}
            {people.map(u => (
              <tr key={u.id} className="border-t border-neutral-100">
                <td className="px-2 py-1.5 font-medium">{u.full_name}<span className="ml-1 text-xs text-neutral-400">{u.code}</span></td>
                <td className="px-2 py-1.5">{roleName[u.role] ?? u.role}</td>
                <td className="px-2 py-1.5 text-xs">{u.email}</td>
                <td className="px-2 py-1.5 text-xs">{when(u.last_login)}</td>
                <td className="px-2 py-1.5">{u.locked ? <Pill ok={false} yes="" no="Locked" /> : <Pill ok={u.is_active} yes="Active" no="Off" />}</td>
                <td className="px-2 py-1.5 whitespace-nowrap text-right">
                  <Button size="sm" variant="secondary" onClick={() => link.mutate(u)}><KeyRound className="h-3.5 w-3.5 mr-1" />Password link</Button>{' '}
                  <Button size="sm" variant="secondary" onClick={() => { if (confirm(`Remove the two-step login of ${u.full_name} (lost phone)?`)) twoStep.mutate(u) }}>Reset two-step</Button>{' '}
                  <Button size="sm" variant={u.is_active ? 'danger-outline' : 'success'} onClick={() => flip.mutate(u)}>{u.is_active ? 'Switch off' : 'Switch on'}</Button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {shown && <div className="mt-4"><OneTimeLinkBox link={shown.link} name={shown.name} onClose={() => setShown(null)} /></div>}
    </Modal>
  )
}

function BillingTab() {
  const { data, isLoading } = useQuery({ queryKey: ['platform', 'billing'], queryFn: platformApi.billing })
  const [edit, setEdit] = useState<Subscription | null>(null)
  const subs = data?.subscriptions ?? []
  const total = subs.reduce((s, x) => s + Number(x.amount_paid ?? 0), 0)
  return (
    <>
      <p className="mb-3 text-sm text-neutral-500">{subs.length} subscriptions · ₹{total.toLocaleString('en-IN')} paid in all</p>
      <div className="overflow-x-auto rounded-xl border border-neutral-200 bg-white">
        <table className="w-full text-sm">
          <thead className="bg-neutral-50 text-left text-xs text-neutral-500">
            <tr>{['Firm', 'Code', 'Plan', 'People', 'Clients', 'Storage', 'From', 'To', 'Paid', 'State', ''].map(h => <th key={h} className="px-3 py-2 font-semibold">{h}</th>)}</tr>
          </thead>
          <tbody>
            {isLoading && <tr><td colSpan={11} className="px-3 py-6 text-center text-neutral-400">Loading…</td></tr>}
            {subs.map(s => (
              <tr key={s.id} className="border-t border-neutral-100">
                <td className="px-3 py-2 font-medium">{s.firm}</td><td className="px-3 py-2 text-xs">{s.code}</td><td className="px-3 py-2">{s.plan}</td>
                <td className="px-3 py-2">{s.max_users}</td><td className="px-3 py-2">{s.max_clients}</td><td className="px-3 py-2">{s.storage_limit_gb} GB</td>
                <td className="px-3 py-2 text-xs">{day(s.start_date)}</td><td className="px-3 py-2 text-xs">{day(s.expiry_date)}</td>
                <td className="px-3 py-2">₹{Number(s.amount_paid ?? 0).toLocaleString('en-IN')}</td>
                <td className="px-3 py-2"><Pill ok={s.status === 'active'} yes="Active" no={s.status[0].toUpperCase() + s.status.slice(1)} /></td>
                <td className="px-3 py-2 text-right"><Button size="sm" variant="secondary" onClick={() => setEdit(s)}>Change</Button></td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <h3 className="mt-6 mb-2 text-sm font-semibold text-neutral-700">Invoices</h3>
      {(data?.invoices ?? []).length === 0 ? <p className="text-sm text-neutral-400">No invoices yet.</p> : (
        <div className="overflow-x-auto rounded-xl border border-neutral-200 bg-white">
          <table className="w-full text-sm">
            <thead className="bg-neutral-50 text-left text-xs text-neutral-500"><tr>{['Firm', 'Invoice', 'Amount', 'Due', 'Paid on', 'State'].map(h => <th key={h} className="px-3 py-2">{h}</th>)}</tr></thead>
            <tbody>{data!.invoices.map(i => (
              <tr key={i.id} className="border-t border-neutral-100"><td className="px-3 py-2">{i.firm}</td><td className="px-3 py-2">{i.invoice_no}</td>
                <td className="px-3 py-2">₹{Number(i.amount).toLocaleString('en-IN')}</td><td className="px-3 py-2">{day(i.due_date)}</td><td className="px-3 py-2">{day(i.paid_at)}</td>
                <td className="px-3 py-2 capitalize">{i.status}</td></tr>))}</tbody>
          </table>
        </div>
      )}
      {edit && <SubscriptionDialog sub={edit} onClose={() => setEdit(null)} />}
    </>
  )
}

function SubscriptionDialog({ sub, onClose }: { sub: Subscription; onClose: () => void }) {
  const qc = useQueryClient()
  const [d, setD] = useState({ plan: sub.plan_type, status: sub.status, expiry_date: sub.expiry_date, max_users: sub.max_users, max_clients: sub.max_clients,
    amount_paid: Number(sub.amount_paid ?? 0) })
  const save = useMutation({
    mutationFn: () => platformApi.updateSubscription(sub.id, d),
    onSuccess: r => { if (r.warning) toast.warning(r.warning); else toast.success('Subscription saved'); qc.invalidateQueries({ queryKey: ['platform'] }); onClose() },
    onError: e => toast.error(errText(e)),
  })
  const sel = 'h-11 rounded-lg border border-neutral-300 px-3 text-sm'
  const { data: plans = [] } = usePlans()
  const choices = [...new Set([sub.plan_type, ...plans.filter(p => p.is_active).map(p => p.code)])]  // the current plan stays selectable
  return (
    <Modal open onOpenChange={o => !o && onClose()} title={`Subscription of ${sub.firm}`}
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button loading={save.isPending} onClick={() => save.mutate()}>Save</Button></>}>
      <div className="grid grid-cols-2 gap-3">
        <label className="flex flex-col gap-1.5 text-sm font-medium text-neutral-700">Plan
          <select className={sel} value={d.plan} onChange={e => setD({ ...d, plan: e.target.value })}>{choices.map(p => <option key={p} value={p}>{plans.find(x => x.code === p)?.name ?? p}</option>)}</select></label>
        <label className="flex flex-col gap-1.5 text-sm font-medium text-neutral-700">State
          <select className={sel} value={d.status} onChange={e => setD({ ...d, status: e.target.value })}>{['trial', 'active', 'grace', 'expired', 'suspended', 'cancelled'].map(p => <option key={p}>{p}</option>)}</select></label>
        <Input label="Valid to" type="date" value={d.expiry_date} onChange={e => setD({ ...d, expiry_date: e.target.value })} />
        <Input label="Amount paid (₹)" type="number" min={0} value={d.amount_paid} onChange={e => setD({ ...d, amount_paid: Number(e.target.value) })} />
        <Input label="Most people" type="number" min={1} value={d.max_users} onChange={e => setD({ ...d, max_users: Number(e.target.value) })} />
        <Input label="Most clients" type="number" min={1} value={d.max_clients} onChange={e => setD({ ...d, max_clients: Number(e.target.value) })} />
      </div>
    </Modal>
  )
}

function LogsTab() {
  const { data: firms = [] } = useQuery({ queryKey: ['platform', 'firms'], queryFn: platformApi.firms })
  const [firm, setFirm] = useState('')
  const [view, setView] = useState<'activity' | 'logins'>('activity')
  const { data, isLoading } = useQuery({ queryKey: ['platform', 'logs', firm], queryFn: () => platformApi.logs(firm) })
  return (
    <>
      <div className="mb-3 flex flex-wrap items-center gap-2">
        <select className="h-9 rounded-lg border border-neutral-300 px-2 text-sm" value={firm} onChange={e => setFirm(e.target.value)}>
          <option value="">All firms</option>{firms.map(f => <option key={f.id} value={f.id}>{f.name}</option>)}
        </select>
        {(['activity', 'logins'] as const).map(v => (
          <Button key={v} size="sm" variant={view === v ? 'primary' : 'secondary'} onClick={() => setView(v)}>{v === 'activity' ? 'What people did' : 'Sign-ins'}</Button>
        ))}
        <span className="text-xs text-neutral-400">Newest 200</span>
      </div>
      <div className="overflow-x-auto rounded-xl border border-neutral-200 bg-white">
        <table className="w-full text-sm">
          {view === 'activity' ? (
            <>
              <thead className="bg-neutral-50 text-left text-xs text-neutral-500"><tr>{['When', 'Firm', 'Who', 'What', 'Action', 'Details'].map(h => <th key={h} className="px-3 py-2">{h}</th>)}</tr></thead>
              <tbody>{isLoading ? <tr><td colSpan={6} className="px-3 py-6 text-center text-neutral-400">Loading…</td></tr> : (data?.activity ?? []).map(a => (
                <tr key={a.id} className="border-t border-neutral-100 align-top">
                  <td className="px-3 py-1.5 text-xs whitespace-nowrap">{when(a.created_at)}</td><td className="px-3 py-1.5">{a.firm}</td><td className="px-3 py-1.5">{a.who ?? '—'}</td>
                  <td className="px-3 py-1.5">{a.entity_type}</td><td className="px-3 py-1.5">{a.action.replace('_', ' ')}</td>
                  <td className="px-3 py-1.5 text-xs text-neutral-500 max-w-md truncate" title={JSON.stringify(a.details)}>{a.details ? JSON.stringify(a.details) : ''}</td>
                </tr>))}</tbody>
            </>
          ) : (
            <>
              <thead className="bg-neutral-50 text-left text-xs text-neutral-500"><tr>{['Signed in', 'Firm', 'Who', 'IP', 'Device', 'Signed out'].map(h => <th key={h} className="px-3 py-2">{h}</th>)}</tr></thead>
              <tbody>{isLoading ? <tr><td colSpan={6} className="px-3 py-6 text-center text-neutral-400">Loading…</td></tr> : (data?.logins ?? []).map(l => (
                <tr key={l.id} className="border-t border-neutral-100">
                  <td className="px-3 py-1.5 text-xs whitespace-nowrap">{when(l.login_at)}</td><td className="px-3 py-1.5">{l.firm}</td><td className="px-3 py-1.5">{l.who}</td>
                  <td className="px-3 py-1.5 text-xs">{l.ip ?? '—'}</td><td className="px-3 py-1.5 text-xs text-neutral-500 max-w-xs truncate" title={l.device ?? ''}>{l.device ?? '—'}</td>
                  <td className="px-3 py-1.5 text-xs">{when(l.revoked_at)}</td>
                </tr>))}</tbody>
            </>
          )}
        </table>
      </div>
    </>
  )
}
