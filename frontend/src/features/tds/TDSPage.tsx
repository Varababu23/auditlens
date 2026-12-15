/**
 * TDS Module — everything on this page comes from the database.
 * Form types: 24Q salary, 26Q residents, 27Q non-residents, 27EQ tax collected at source.
 */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import {
  ReceiptText, CheckCircle2, AlertTriangle, Clock, RefreshCw, Check, AlertCircle, Lock,
  Minus, ChevronDown, Download, Building2, Calendar, FileCheck, Users, Plus, Trash2, Send, Save,
} from 'lucide-react'
import { complianceApi, type ReconRun, type TdsReconItem, type TdsReturn, type TdsReturnDetail } from '@/shared/api/compliance'
import { clientsApi } from '@/shared/api/clients'
import { day, problem, rupees, saveCsv, words } from '@/shared/format'
import { usePermission } from '@/shared/hooks/usePermission'
import { toast } from 'sonner'
import { G, PageHeader, OutlineBtn, ContentCard, StatusBadge } from '@/shared/components/GrayKpi'
import { cn } from '@/shared/components/cn'

// ── Tab config ─────────────────────────────────────────────────────────────
type MainTab = 'overview' | 'clients' | 'returns' | 'reconciliation'
const MAIN_TABS: { key: MainTab; label: string }[] = [
  { key: 'overview',       label: 'Overview' },
  { key: 'clients',        label: 'Clients' },
  { key: 'returns',        label: 'Returns' },
  { key: 'reconciliation', label: 'Reconciliation' },
]

const FORM_TYPES = ['24Q', '26Q', '27Q', '27EQ'] as const
type FormType = typeof FORM_TYPES[number]

// Form type labels
const FORM_META: Record<FormType, { full: string; desc: string }> = {
  '24Q':  { full: 'Form 24Q',  desc: 'TDS on Salaries' },
  '26Q':  { full: 'Form 26Q',  desc: 'TDS on Payments to Residents (Non-Salary)' },
  '27Q':  { full: 'Form 27Q',  desc: 'TDS on Payments to Non-Residents' },
  '27EQ': { full: 'Form 27EQ', desc: 'TCS — Tax Collected at Source' },
}

const YEARS = ['2024-25', '2025-26', '2026-27']
const QUARTERS = [['Q1', 'Q1 (Apr – Jun)'], ['Q2', 'Q2 (Jul – Sep)'], ['Q3', 'Q3 (Oct – Dec)'], ['Q4', 'Q4 (Jan – Mar)']]
type ReconFilter = 'all' | 'mismatched' | 'partial' | 'matched'
const group = (s: string): ReconFilter => s === 'matched' ? 'matched' : s === 'partial' ? 'partial' : 'mismatched'

// Shared helpers
// Shared helpers
// ══════════════════════════════════════════════════════════════════════════
function Sel({ label, value, onChange, options }: {
  label: string; value: string
  onChange: (v: string) => void
  options: { value: string; label: string }[]
}) {
  return (
    <div className="flex flex-col gap-1 min-w-0">
      <label className="text-[10px] font-semibold uppercase tracking-wider" style={{ color: G.secondary }}>{label}</label>
      <div className="relative">
        <select
          value={value}
          onChange={e => onChange(e.target.value)}
          className="appearance-none w-full rounded-xl border px-3 py-2 pr-8 text-sm outline-none"
          style={{ background: G.white, borderColor: G.border, color: value ? G.primary : G.icon }}
        >
          <option value="">— Select —</option>
          {options.map(o => <option key={o.value} value={o.value}>{o.label}</option>)}
        </select>
        <ChevronDown className="pointer-events-none absolute right-2.5 top-1/2 -translate-y-1/2 h-3.5 w-3.5"
          style={{ color: G.icon }} />
      </div>
    </div>
  )
}

function FormField({ label, value, mono = false }: { label: string; value: string; mono?: boolean }) {
  return (
    <div className="flex flex-col gap-0.5">
      <span className="text-[10px] font-semibold uppercase tracking-wider" style={{ color: G.icon }}>{label}</span>
      <span className={cn('text-sm font-medium', mono ? 'font-mono' : '')} style={{ color: G.primary }}>{value || '—'}</span>
    </div>
  )
}

function SectionCard({ title, icon: Icon, children }: { title: string; icon: React.ElementType; children: React.ReactNode }) {
  return (
    <div className="rounded-xl border p-4" style={{ background: G.white, borderColor: G.border }}>
      <div className="flex items-center gap-2 mb-4 pb-3" style={{ borderBottom: `1px solid ${G.border}` }}>
        <div className="h-7 w-7 rounded-lg flex items-center justify-center" style={{ background: G.canvas }}>
          <Icon className="h-3.5 w-3.5" style={{ color: G.secondary }} />
        </div>
        <h4 className="text-sm font-semibold" style={{ color: G.primary }}>{title}</h4>
      </div>
      {children}
    </div>
  )
}

function reconStatusStyle(s: string): React.CSSProperties {
  if (s === 'matched')  return { background: '#F0FDF4', color: '#2F6B4F' }
  if (s === 'partial')  return { background: '#FFFBEB', color: '#D97706' }
  return                       { background: '#FEF2F2', color: '#B42318' }
}
function ReconIcon({ status }: { status: string }) {
  if (status === 'matched') return <Check className="h-3 w-3" />
  if (status === 'partial') return <Minus className="h-3 w-3" />
  return <AlertCircle className="h-3 w-3" />
}

// ══════════════════════════════════════════════════════════════════════════
// Tab panels
// ══════════════════════════════════════════════════════════════════════════

// ── Overview ───────────────────────────────────────────────────────────────
function OverviewTab({ returns }: { returns: TdsReturn[] }) {
  const stats = {
    total:   returns.length,
    filed:   returns.filter(r => r.status === 'filed').length,
    pending: returns.filter(r => !['filed', 'overdue'].includes(r.status)).length,
    overdue: returns.filter(r => r.status === 'overdue').length,
  }

  const byForm = FORM_TYPES.map(ft => {
    const rts = returns.filter(r => r.return_type === ft)
    return {
      form: ft,
      meta: FORM_META[ft],
      total:   rts.length,
      filed:   rts.filter(r => r.status === 'filed').length,
      pending: rts.filter(r => !['filed', 'overdue'].includes(r.status)).length,
      overdue: rts.filter(r => r.status === 'overdue').length,
    }
  }).filter(r => r.total > 0)

  return (
    <div className="space-y-5">
      {/* Stats cards */}
      <div className="grid grid-cols-2 sm:grid-cols-4 gap-4">
        {([
          { label: 'Total Returns', value: stats.total,   icon: ReceiptText,   color: G.icon,    bg: G.canvas },
          { label: 'Filed',         value: stats.filed,   icon: CheckCircle2,  color: '#2F6B4F', bg: '#F0FDF4' },
          { label: 'Pending',       value: stats.pending, icon: Clock,         color: '#D97706', bg: '#FFFBEB' },
          { label: 'Overdue',       value: stats.overdue, icon: AlertTriangle, color: stats.overdue > 0 ? '#B42318' : G.icon, bg: stats.overdue > 0 ? '#FEF2F2' : G.canvas },
        ] as const).map(s => (
          <div key={s.label} className="rounded-2xl border p-4" style={{ background: G.white, borderColor: G.border }}>
            <div className="flex items-center justify-between mb-3">
              <span className="text-xs font-semibold" style={{ color: G.secondary }}>{s.label}</span>
              <div className="h-7 w-7 rounded-lg flex items-center justify-center" style={{ background: s.bg }}>
                <s.icon className="h-3.5 w-3.5" style={{ color: s.color }} />
              </div>
            </div>
            <p className="text-3xl font-bold tabular-nums"
              style={{ color: s.color === G.icon ? G.primary : s.color }}>{s.value}</p>
          </div>
        ))}
      </div>

      {/* Form-wise breakdown */}
      <ContentCard>
        <div className="p-5">
          <h3 className="text-sm font-semibold mb-4" style={{ color: G.primary }}>Form-wise Breakdown</h3>
          <div className="overflow-x-auto mb-6">
            <table className="w-full text-sm border-collapse">
              <thead>
                <tr style={{ background: G.canvas }}>
                  {['Form', 'Description', 'Total', 'Filed', 'Pending', 'Overdue', 'Completion'].map(h => (
                    <th key={h} className="text-left px-4 py-2.5 text-xs font-semibold border-b"
                      style={{ color: G.secondary, borderColor: G.border }}>{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {byForm.length === 0 ? (
                  <tr><td colSpan={7} className="px-4 py-8 text-center text-sm" style={{ color: G.icon }}>No returns yet</td></tr>
                ) : byForm.map(r => {
                  const pct = r.total ? Math.round((r.filed / r.total) * 100) : 0
                  return (
                    <tr key={r.form} style={{ borderBottom: `1px solid ${G.border}` }}>
                      <td className="px-4 py-3 font-mono text-xs font-semibold" style={{ color: G.primary }}>
                        {r.meta.full}
                      </td>
                      <td className="px-4 py-3 text-xs" style={{ color: G.secondary }}>{r.meta.desc}</td>
                      <td className="px-4 py-3 font-semibold" style={{ color: G.primary }}>{r.total}</td>
                      <td className="px-4 py-3" style={{ color: '#2F6B4F', fontWeight: 500 }}>{r.filed}</td>
                      <td className="px-4 py-3" style={{ color: '#D97706' }}>{r.pending}</td>
                      <td className="px-4 py-3" style={{ color: r.overdue > 0 ? '#B42318' : G.icon, fontWeight: r.overdue > 0 ? 600 : 400 }}>{r.overdue}</td>
                      <td className="px-4 py-3">
                        <div className="flex items-center gap-2">
                          <div className="flex-1 h-1.5 rounded-full" style={{ background: G.canvas }}>
                            <div className="h-full rounded-full" style={{ width: `${pct}%`, background: pct >= 80 ? '#2F6B4F' : pct >= 50 ? '#D97706' : '#B42318' }} />
                          </div>
                          <span className="text-xs font-semibold w-8 text-right tabular-nums" style={{ color: G.secondary }}>{pct}%</span>
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>

          {/* All returns */}
          <div className="pt-5" style={{ borderTop: `1px solid ${G.border}` }}>
            <h3 className="text-sm font-semibold mb-4" style={{ color: G.primary }}>All Returns</h3>
            <div className="overflow-x-auto">
              <table className="data-table">
                <thead>
                  <tr><th>Client</th><th>Form</th><th>Quarter</th><th>Due Date</th><th>Deductees</th><th>TDS Amount</th><th>Status</th><th>Filed On</th></tr>
                </thead>
                <tbody>
                  {returns.map(r => (
                    <tr key={r.id}>
                      <td style={{ fontWeight: 500 }}>{r.client_name}</td>
                      <td>
                        <span className="font-mono text-xs font-semibold" style={{ color: G.primary }}>
                          {FORM_META[r.return_type as FormType]?.full ?? r.return_type}
                        </span>
                      </td>
                      <td>{r.quarter}</td>
                      <td style={{ color: r.status === 'overdue' ? '#B42318' : G.primary, fontWeight: r.status === 'overdue' ? 600 : 400 }}>
                        {day(r.due_date)}
                      </td>
                      <td>{r.deductees}</td>
                      <td className="font-mono text-xs">{rupees(r.total_tds)}</td>
                      <td><StatusBadge status={r.status} /></td>
                      <td>{day(r.filed_date)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      </ContentCard>
    </div>
  )
}

// ── Clients ────────────────────────────────────────────────────────────────
function ClientsTab({ clients }: { clients: any[] }) {
  const { data: tans = [] } = useQuery({ queryKey: ['tans'], queryFn: complianceApi.tans })
  const { data: logins = [] } = useQuery({ queryKey: ['portal-logins'], queryFn: complianceApi.portalLogins })
  return (
    <ContentCard>
      <div className="p-5">
        <div className="flex items-center justify-between mb-1">
          <h3 className="text-sm font-semibold" style={{ color: G.primary }}>TRACES Logins</h3>
          <span className="text-xs px-2 py-0.5 rounded-full font-semibold" style={{ background: G.canvas, color: G.secondary }}>{tans.length} clients</span>
        </div>
        <p className="text-xs mb-4 flex items-center gap-1.5" style={{ color: G.icon }}><Lock className="h-3 w-3" />Passwords are kept encrypted and are never shown on the screen.</p>
        <div className="overflow-x-auto">
          <Table head={['S.No', 'Client Name', 'TAN', 'TRACES Username', 'TRACES Password', 'Login Status']} empty="No client has a TAN yet. Add it when you onboard a client."
            rows={tans.map((t, i) => {
              const l = logins.find(x => x.client_id === t.client_id && !x.portal_type.toUpperCase().startsWith('GST'))
              return [i + 1, clients.find(c => c.id === t.client_id)?.legal_name ?? '—', t.tan, l?.username ?? '—', l?.has_password ? 'Saved (encrypted)' : 'Not saved', l ? words(l.status) : 'No login added']
            })} />
        </div>
      </div>
    </ContentCard>
  )
}

function Table({ head, rows, empty, onDelete }: { head: string[]; rows: React.ReactNode[][]; empty: string; onDelete?: (i: number) => void }) {
  const cols = onDelete ? [...head, ''] : head
  return (
    <table className="w-full text-xs border-collapse">
      <thead><tr style={{ background: G.canvas }}>{cols.map((h, i) => <th key={i} className="text-left px-3 py-2.5 font-semibold border-b whitespace-nowrap" style={{ color: G.secondary, borderColor: G.border }}>{h}</th>)}</tr></thead>
      <tbody>
        {rows.map((r, i) => (
          <tr key={i} style={{ borderBottom: `1px solid ${G.border}` }}>
            {r.map((v, j) => <td key={j} className="px-3 py-2.5" style={{ color: G.primary }}>{v}</td>)}
            {onDelete && <td className="px-3 py-2.5"><button title="Delete" aria-label="Delete row" onClick={() => onDelete(i)}><Trash2 className="h-3.5 w-3.5" style={{ color: '#B42318' }} /></button></td>}
          </tr>
        ))}
        {rows.length === 0 && <tr><td colSpan={cols.length} className="px-3 py-6 text-center" style={{ color: G.icon }}>{empty}</td></tr>}
      </tbody>
    </table>
  )
}

// ── Returns ────────────────────────────────────────────────────────────────
type Field = { key: string; label: string; type?: string; options?: { value: string; label: string }[]; optional?: boolean }

function AddLine({ fields, label, onSave, busy }: { fields: Field[]; label: string; onSave: (v: Record<string, string | null>, done: () => void) => void; busy: boolean }) {
  const [open, setOpen] = useState(false)
  const [v, setV] = useState<Record<string, string>>({})
  if (!open) return <button className="mt-3 inline-flex items-center gap-1.5 text-xs font-semibold" style={{ color: G.brand }} onClick={() => setOpen(true)}><Plus className="h-3.5 w-3.5" />{label}</button>
  const ready = fields.every(f => f.optional || v[f.key]?.trim())
  return (
    <div className="mt-3 rounded-xl border p-3" style={{ background: G.canvas, borderColor: G.border }}>
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        {fields.map(f => f.options
          ? <Sel key={f.key} label={f.label} value={v[f.key] ?? ''} onChange={x => setV(o => ({ ...o, [f.key]: x }))} options={f.options} />
          : <label key={f.key} className="flex flex-col gap-1 text-[10px] font-semibold uppercase tracking-wider" style={{ color: G.secondary }}>{f.label}{f.optional ? ' (optional)' : ''}
              <input type={f.type ?? 'text'} value={v[f.key] ?? ''} onChange={e => setV(o => ({ ...o, [f.key]: e.target.value }))} className="rounded-xl border px-3 py-2 text-sm font-normal normal-case outline-none" style={{ background: G.white, borderColor: G.border, color: G.primary }} />
            </label>)}
      </div>
      <div className="flex gap-2 mt-3">
        <button disabled={!ready || busy} onClick={() => onSave(Object.fromEntries(fields.filter(f => v[f.key]?.trim()).map(f => [f.key, v[f.key].trim()])), () => { setV({}); setOpen(false) })}
          className="px-3 py-1.5 rounded-lg text-xs font-semibold text-white disabled:opacity-50" style={{ background: '#2B2F33' }}>{busy ? 'Saving…' : 'Save'}</button>
        <button onClick={() => setOpen(false)} className="px-3 py-1.5 rounded-lg text-xs font-semibold" style={{ color: G.secondary }}>Cancel</button>
      </div>
    </div>
  )
}

const CHALLAN_FIELDS: Field[] = [
  { key: 'bsr_code', label: 'BSR code (7 digits)' }, { key: 'challan_date', label: 'Date', type: 'date' }, { key: 'challan_no', label: 'Challan number' },
  { key: 'minor_head', label: 'Minor head', options: [{ value: '200', label: '200 — Paid by taxpayer' }, { value: '400', label: '400 — Regular assessment' }], optional: true },
  { key: 'tds_amount', label: 'Tax', type: 'number' }, { key: 'interest', label: 'Interest', type: 'number', optional: true }, { key: 'late_fee', label: 'Late fee', type: 'number', optional: true },
]

function ReturnsTab({ clients, returns }: { clients: any[]; returns: TdsReturn[] }) {
  const qc = useQueryClient()
  const { isAdmin } = usePermission()
  const { data: tans = [] } = useQuery({ queryKey: ['tans'], queryFn: complianceApi.tans })
  const [client, setClient] = useState('')
  const [form, setForm] = useState('')
  const [year, setYear] = useState('')
  const [quarter, setQuarter] = useState('')
  const [ack, setAck] = useState('')
  const chosen = Boolean(client && form && year && quarter)
  const saved = chosen ? returns.find(r => r.client_id === client && r.return_type === form && r.financial_year === year && r.quarter_code === quarter) : undefined
  const { data: d, isLoading } = useQuery({ queryKey: ['tds-return', saved?.id], queryFn: () => complianceApi.tdsReturn(saved!.id), enabled: Boolean(saved) })
  const act = useMutation({
    mutationFn: (fn: () => Promise<TdsReturnDetail>) => fn(),
    onSuccess: r => { qc.setQueryData(['tds-return', r.id], r); qc.invalidateQueries({ queryKey: ['tds-returns'] }) },
    onError: e => toast.error(problem(e)),
  })
  const run = (fn: () => Promise<TdsReturnDetail>, text: string, done?: () => void) => act.mutate(fn, { onSuccess: () => { toast.success(text); done?.() } })
  const hasTan = tans.some(t => t.client_id === client)
  const open = d && d.raw_status !== 'filed'
  const party = form === '24Q' ? 'employee' : form === '27EQ' ? 'collectee' : 'deductee'

  return (
    <div className="space-y-4">
      <ContentCard>
        <div className="p-5">
          <h3 className="text-sm font-semibold mb-4" style={{ color: G.primary }}>Choose a return</h3>
          <div className="grid grid-cols-1 sm:grid-cols-4 gap-4">
            <Sel label="Client" value={client} onChange={setClient} options={clients.map(c => ({ value: c.id, label: c.legal_name }))} />
            <Sel label="Form" value={form} onChange={setForm} options={FORM_TYPES.map(f => ({ value: f, label: `${f} — ${FORM_META[f].desc}` }))} />
            <Sel label="Financial year" value={year} onChange={setYear} options={YEARS.map(y => ({ value: y, label: y }))} />
            <Sel label="Quarter" value={quarter} onChange={setQuarter} options={QUARTERS.map(([value, label]) => ({ value, label }))} />
          </div>
          {chosen && !saved && (
            <div className="mt-4 flex items-center justify-between gap-3 rounded-xl border p-3" style={{ background: G.canvas, borderColor: G.border }}>
              <p className="text-xs" style={{ color: G.secondary }}>{hasTan ? 'This return has not been started.' : 'This client has no TAN, so a TDS return cannot be started.'}</p>
              {hasTan && <OutlineBtn onClick={() => run(() => complianceApi.createTdsReturn({ client_id: client, return_type: form, financial_year: year, quarter }), 'Draft return created')}><Plus className="h-3.5 w-3.5" />Start this return</OutlineBtn>}
            </div>
          )}
        </div>
      </ContentCard>

      {!chosen && <ContentCard><p className="p-8 text-center text-sm" style={{ color: G.icon }}>Choose the client, form, year and quarter above.</p></ContentCard>}
      {saved && isLoading && <ContentCard><p className="p-8 text-center text-sm" style={{ color: G.icon }}>Loading…</p></ContentCard>}
      {saved && d && (
        <div className="space-y-4">
          <SectionCard title={FORM_META[d.return_type as FormType].full} icon={ReceiptText}>
            <div className="flex flex-wrap items-center gap-3">
              <StatusBadge status={d.status} />
              <span className="text-xs" style={{ color: G.secondary }}>Due {day(d.due_date)}{d.assigned_to ? ` · ${d.assigned_to}` : ''}</span>
              {d.raw_status === 'filed' && <span className="text-xs" style={{ color: G.secondary }}>Filed {day(d.filed_date)} · Acknowledgement {d.ack_no ?? '—'}</span>}
              <div className="ml-auto flex flex-wrap items-center gap-2">
                {d.raw_status === 'draft' && <OutlineBtn onClick={() => run(() => complianceApi.setTdsStatus(d.id, { status: 'in_review' }), 'Sent for review')}><Send className="h-3.5 w-3.5" />Send for review</OutlineBtn>}
                {open && d.raw_status !== 'draft' && <OutlineBtn onClick={() => run(() => complianceApi.setTdsStatus(d.id, { status: 'draft' }), 'Moved back to draft')}><Save className="h-3.5 w-3.5" />Back to draft</OutlineBtn>}
                {open && isAdmin() && <>
                  <input value={ack} onChange={e => setAck(e.target.value)} placeholder="Acknowledgement number" aria-label="Acknowledgement number" className="rounded-xl border px-3 py-1.5 text-xs outline-none" style={{ background: G.white, borderColor: G.border, color: G.primary }} />
                  <OutlineBtn onClick={() => run(() => complianceApi.setTdsStatus(d.id, { status: 'filed', acknowledgement_number: ack }), 'Marked as filed', () => setAck(''))}><FileCheck className="h-3.5 w-3.5" />Mark as filed</OutlineBtn>
                </>}
              </div>
            </div>
            {open && <p className="text-[11px] mt-3" style={{ color: G.icon }}>AuditLens does not send the return to TRACES. File it on the portal, then enter the acknowledgement number here.</p>}
          </SectionCard>

          <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
            <SectionCard title={form === '27EQ' ? 'Collector' : 'Deductor'} icon={Building2}>
              <div className="grid grid-cols-2 gap-4">
                <FormField label="Name" value={d.deductor.name} /><FormField label="TAN" value={d.tan} mono /><FormField label="Category" value={words(d.deductor.category)} /><FormField label="PAN" value={d.deductor.pan ?? ''} mono />
                <div className="col-span-2"><FormField label="Address" value={d.deductor.address ?? ''} /></div>
              </div>
            </SectionCard>
            <SectionCard title="Totals" icon={Calendar}>
              <div className="grid grid-cols-2 gap-4">
                <FormField label="Period" value={d.quarter} /><FormField label={`Number of ${party}s`} value={String(d.deductee_rows.length)} />
                <FormField label="Amount paid" value={rupees(d.total_amount)} /><FormField label="Tax" value={rupees(d.total_tds)} /><FormField label="Deposited" value={rupees(d.total_deposited)} />
              </div>
            </SectionCard>
          </div>

          <SectionCard title="Challans" icon={ReceiptText}>
            <div className="overflow-x-auto">
              <Table head={['BSR code', 'Date', 'Number', 'Minor head', 'Tax', 'Interest', 'Late fee', 'Deposited']} empty="No challan entered yet"
                rows={d.challans.map(c => [c.bsr_code, day(c.challan_date), c.challan_no, c.minor_head ?? '—', rupees(c.tds_amount), rupees(c.interest), rupees(c.late_fee), rupees(c.deposit_amount)])}
                onDelete={open ? i => window.confirm('Delete this challan?') && run(() => complianceApi.deleteTdsLine(d.id, 'challans', d.challans[i].id), 'Challan deleted') : undefined} />
            </div>
            {open && <AddLine label="Add a challan" fields={CHALLAN_FIELDS} busy={act.isPending} onSave={(v, done) => run(() => complianceApi.addTdsLine(d.id, 'challans', v), 'Challan saved', done)} />}
          </SectionCard>

          {d.sections.length > 0 && <SectionCard title="Section-wise total" icon={FileCheck}>
            <div className="overflow-x-auto"><Table head={['Section', 'Nature', 'Amount', 'Tax', 'Rate']} empty="" rows={d.sections.map(s => [s.section, s.nature, rupees(s.amount), rupees(s.tds), s.rate == null ? '—' : `${Number(s.rate)}%`])} /></div>
          </SectionCard>}

          <SectionCard title={`${words(party)}s`} icon={Users}>
            <div className="overflow-x-auto">
              <Table head={['Name', 'PAN', 'Section', 'Amount', 'Tax', 'Rate', 'Challan']} empty={`No ${party} entered yet`}
                rows={d.deductee_rows.map(r => [r.deductee_name, r.pan ?? 'No PAN', r.section_code, rupees(r.amount_paid), rupees(r.tds_deducted), r.tds_rate == null ? '—' : `${Number(r.tds_rate)}%`, r.challan_no ?? '—'])}
                onDelete={open ? i => window.confirm('Delete this row?') && run(() => complianceApi.deleteTdsLine(d.id, 'deductees', d.deductee_rows[i].id), 'Row deleted') : undefined} />
            </div>
            {open && <AddLine label={`Add a ${party}`.replace('a e', 'an e')} busy={act.isPending} onSave={(v, done) => run(() => complianceApi.addTdsLine(d.id, 'deductees', { ...v, pan: v.pan?.toUpperCase() ?? null }), 'Row saved', done)}
              fields={[{ key: 'deductee_name', label: 'Name' }, { key: 'pan', label: 'PAN', optional: true }, { key: 'section_code', label: 'Section' }, { key: 'amount_paid', label: 'Amount', type: 'number' }, { key: 'tds_deducted', label: 'Tax', type: 'number' },
                { key: 'challan_id', label: 'Challan', optional: true, options: d.challans.map(c => ({ value: c.id, label: `${c.challan_no} — ${day(c.challan_date)}` })) }]} />}
          </SectionCard>
        </div>
      )}
    </div>
  )
}

// ── Reconciliation ─────────────────────────────────────────────────────────
function exportRun(run: ReconRun<TdsReconItem>) {
  saveCsv(`TDS reconciliation ${run.client_name} ${run.financial_year}`, ['Voucher', 'Date', 'PAN', 'Party', 'Amount paid', 'TDS books', 'TDS challan', 'AIS / 26AS', 'Status'],
    run.items.map(r => [r.voucher_no, r.voucher_date, r.pan, r.party_name, r.amount_paid, r.tds_books, r.tds_challan, r.tds_ais, r.match_status]))
}

function ReconciliationTab() {
  const { data: runs = [], isLoading } = useQuery({ queryKey: ['tds-recon'], queryFn: complianceApi.tdsRecon })
  const [runId, setRunId] = useState('')
  const [filter, setFilter] = useState<ReconFilter>('all')
  const run = runs.find(r => r.id === runId) ?? runs[0]
  const rows = run?.items ?? []
  const counts = { all: rows.length, mismatched: 0, partial: 0, matched: 0 } as Record<ReconFilter, number>
  rows.forEach(r => { counts[group(r.match_status)]++ })
  const filtered = rows.filter(r => filter === 'all' || group(r.match_status) === filter)

  return (
    <div className="space-y-4">
      <ContentCard>
        <div className="p-5">
          <div className="max-w-xl"><Sel label="Saved comparison" value={run?.id ?? ''} onChange={setRunId} options={runs.map(r => ({ value: r.id, label: `${r.client_name} — ${r.financial_year} (${[...new Set([r.period_from, r.period_to].filter(Boolean))].map(day).join(' to ')})` }))} /></div>
          <p className="text-xs mt-3" style={{ color: G.icon }}>{isLoading ? 'Loading…' : runs.length ? 'Comparing newly uploaded files is not built yet. This list shows the comparisons saved in the database.' : 'No comparison is saved yet. Comparing uploaded files is not built yet.'}</p>
        </div>
      </ContentCard>

      {/* Results */}
      {run && (
        <div className="space-y-4">
          {/* Summary cards */}
          <div className="grid grid-cols-3 gap-4">
            {([
              { key: 'mismatched', label: 'Mismatched',        count: counts.mismatched, color: '#B42318', bg: '#FEF2F2', Icon: AlertCircle },
              { key: 'partial',    label: 'Partially Matched', count: counts.partial,    color: '#D97706', bg: '#FFFBEB', Icon: Minus },
              { key: 'matched',    label: 'Matched',           count: counts.matched,    color: '#2F6B4F', bg: '#F0FDF4', Icon: Check },
            ] as const).map(s => (
              <button
                key={s.key}
                onClick={() => setFilter(s.key as ReconFilter)}
                className="rounded-2xl border p-4 text-left transition-all"
                style={{
                  background: filter === s.key ? s.bg : G.white,
                  borderColor: filter === s.key ? s.color : G.border,
                  boxShadow: filter === s.key ? `0 0 0 1.5px ${s.color}40` : '0 1px 3px rgba(43,47,51,0.06)',
                }}
              >
                <div className="flex items-center gap-2 mb-2">
                  <s.Icon className="h-4 w-4" style={{ color: s.color }} />
                  <span className="text-xs font-semibold" style={{ color: G.secondary }}>{s.label}</span>
                </div>
                <p className="text-3xl font-bold tabular-nums" style={{ color: s.color }}>{s.count}</p>
                <p className="text-[10px] mt-1" style={{ color: G.icon }}>transactions</p>
              </button>
            ))}
          </div>

          {/* Comparison table */}
          <ContentCard>
            <div className="p-4">
              <div className="flex items-center justify-between mb-4">
                <div className="flex rounded-xl overflow-hidden border" style={{ borderColor: G.border }}>
                  {(['all', 'mismatched', 'partial', 'matched'] as ReconFilter[]).map((f, i, arr) => {
                    const cnt = f === 'all' ? counts.all : f === 'mismatched' ? counts.mismatched : f === 'partial' ? counts.partial : counts.matched
                    return (
                      <button key={f} onClick={() => setFilter(f)}
                        className="px-3 py-1.5 text-xs font-semibold capitalize transition-colors"
                        style={{
                          background: filter === f ? '#2B2F33' : G.white,
                          color:      filter === f ? '#FFFFFF' : G.secondary,
                          borderRight: i < arr.length - 1 ? `1px solid ${G.border}` : undefined,
                        }}
                      >
                        {f === 'all' ? 'All' : f.charAt(0).toUpperCase() + f.slice(1)} ({cnt})
                      </button>
                    )
                  })}
                </div>
                <OutlineBtn onClick={() => exportRun(run)}>
                  <Download className="h-3.5 w-3.5" />Export
                </OutlineBtn>
              </div>

              <div className="overflow-x-auto">
                <table className="w-full text-xs border-collapse">
                  <thead>
                    <tr style={{ background: G.canvas }}>
                      {['#', 'Voucher', 'Date', 'PAN', 'Party', 'Amount Paid (₹)', 'TDS Books (₹)', 'TDS Challan (₹)', 'AIS / 26AS (₹)', 'Status'].map(h => (
                        <th key={h} className="text-left px-3 py-2.5 text-[10px] font-semibold border-b whitespace-nowrap"
                          style={{ color: G.secondary, borderColor: G.border }}>{h}</th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {filtered.map((r, i) => (
                      <tr key={r.item_id} style={{ borderBottom: `1px solid ${G.border}` }}
                        onMouseEnter={e => (e.currentTarget as HTMLElement).style.background = G.canvas}
                        onMouseLeave={e => (e.currentTarget as HTMLElement).style.background = 'transparent'}
                      >
                        <td className="px-3 py-2.5 font-mono" style={{ color: G.icon }}>{i + 1}</td>
                        <td className="px-3 py-2.5 font-mono font-semibold" style={{ color: G.primary }}>{r.voucher_no ?? '—'}</td>
                        <td className="px-3 py-2.5 whitespace-nowrap" style={{ color: G.secondary }}>{day(r.voucher_date)}</td>
                        <td className="px-3 py-2.5 font-mono text-[10px]" style={{ color: G.secondary }}>{r.pan ?? '—'}</td>
                        <td className="px-3 py-2.5 font-medium" style={{ color: G.primary }}>{r.party_name ?? '—'}</td>
                        <td className="px-3 py-2.5 font-mono" style={{ color: G.secondary }}>{rupees(r.amount_paid)}</td>
                        <td className="px-3 py-2.5 font-mono font-semibold" style={{ color: G.primary }}>{rupees(r.tds_books)}</td>
                        <td className="px-3 py-2.5 font-mono"
                          style={{ color: Number(r.tds_challan ?? 0) !== Number(r.tds_books ?? 0) ? '#D97706' : G.secondary }}>
                          {rupees(r.tds_challan)}
                        </td>
                        <td className="px-3 py-2.5 font-mono"
                          style={{ color: r.tds_ais == null ? '#B42318' : G.secondary }}>
                          {r.tds_ais == null ? <span style={{ color: '#B42318', fontWeight: 600 }}>Not in AIS</span> : rupees(r.tds_ais)}
                        </td>
                        <td className="px-3 py-2.5">
                          <span className="inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10px] font-semibold capitalize"
                            style={reconStatusStyle(group(r.match_status))}>
                            <ReconIcon status={group(r.match_status)} />
                            {words(r.match_status)}
                          </span>
                        </td>
                      </tr>
                    ))}
                    {filtered.length === 0 && (
                      <tr><td colSpan={10} className="px-3 py-8 text-center text-sm" style={{ color: G.icon }}>No records</td></tr>
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          </ContentCard>
        </div>
      )}
    </div>
  )
}


export function TDSPage() {
  const [activeTab, setActiveTab] = useState<MainTab>('overview')
  const qc = useQueryClient()

  const { data: returns = [] } = useQuery({
    queryKey: ['tds-returns'],
    queryFn: complianceApi.tdsReturns,
  })
  const { data: clients = [] } = useQuery({
    queryKey: ['clients-list'],
    queryFn: () => clientsApi.list().then(r => r.data),
  })

  return (
    <div className="p-4 md:p-6 max-w-[1400px] mx-auto" style={{ background: G.canvas }}>
      <PageHeader title="TDS Module" sub="Tax Deducted at Source — returns, credentials and reconciliation">
        <OutlineBtn onClick={() => qc.invalidateQueries()}><RefreshCw className="h-3.5 w-3.5" /></OutlineBtn>
      </PageHeader>

      {/* Tab bar */}
      <div className="mb-5 flex gap-1 p-1 rounded-2xl w-fit"
        style={{ background: G.white, border: `1px solid ${G.border}` }}>
        {MAIN_TABS.map(t => (
          <button
            key={t.key}
            onClick={() => setActiveTab(t.key)}
            className={cn('px-5 py-2 rounded-xl text-sm font-semibold transition-all')}
            style={{
              background: activeTab === t.key ? '#2B2F33' : 'transparent',
              color:      activeTab === t.key ? '#FFFFFF' : G.secondary,
            }}
          >
            {t.label}
          </button>
        ))}
      </div>

      {activeTab === 'overview'       && <OverviewTab        returns={returns} />}
      {activeTab === 'clients'        && <ClientsTab         clients={clients as any[]} />}
      {activeTab === 'returns'        && <ReturnsTab         clients={clients as any[]} returns={returns} />}
      {activeTab === 'reconciliation' && <ReconciliationTab />}
    </div>
  )
}