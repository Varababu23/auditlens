/**
 * GST Module v2
 * Tabs: Overview | Clients | Returns | Reconciliation
 */
import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import {
  FileText, CheckCircle2, AlertTriangle, Upload,
  RefreshCw, Check, AlertCircle,
  Minus, ChevronDown, Plus, Pencil, Trash2,
  BarChart2, Send, Save, ArrowLeftRight, X, Lock,
} from 'lucide-react'
import { complianceApi, type GstReturn, type GstReturnDetail, type GstReconItem, type GstRegistration, type SheetRow } from '@/shared/api/compliance'
import { day, money, problem, rupees, words } from '@/shared/format'
import { usePermission } from '@/shared/hooks/usePermission'
import { clientsApi } from '@/shared/api/clients'
import { toast } from 'sonner'
import {
  G, PageHeader, OutlineBtn, ContentCard,
} from '@/shared/components/GrayKpi'
import { cn } from '@/shared/components/cn'

// ─── Constants ───────────────────────────────────────────────────────────────
type MainTab = 'overview' | 'clients' | 'returns' | 'reconciliation'
const MAIN_TABS: { key: MainTab; label: string }[] = [
  { key: 'overview',       label: 'Overview' },
  { key: 'clients',        label: 'Clients' },
  { key: 'returns',        label: 'Returns' },
  { key: 'reconciliation', label: 'Reconciliation' },
]

const RETURN_TYPES = ['GSTR-1', 'GSTR-1A', 'GSTR-3B', 'GSTR-9', 'GSTR-9C'] as const
const LIST_TYPES = [...RETURN_TYPES, 'GSTR-7'] as const
const MONTHS = ['April','May','June','July','August','September','October','November','December','January','February','March']
const YEARS  = ['2024-25','2025-26','2026-27']

// Valid statuses (only 3 states)
type ReturnStatus = 'save_draft' | 'submitted' | 'filed'
function mapStatus(raw: string): ReturnStatus {
  if (raw === 'filed') return 'filed'
  if (raw === 'pending' || raw === 'in_review') return 'submitted'
  return 'save_draft'
}
function StatusPill({ status }: { status: ReturnStatus }) {
  const cfg = {
    save_draft: { label: 'Draft', bg: '#EFEBE4', color: '#6E7176' },
    submitted:  { label: 'In review',  bg: '#EEF4F2', color: '#3B6B8C' },
    filed:      { label: 'Filed',      bg: '#F0FDF4', color: '#2F6B4F' },
  }[status]
  return (
    <span className="inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10px] font-semibold"
      style={{ background: cfg.bg, color: cfg.color }}>
      {status === 'filed' && <Check className="h-2.5 w-2.5" />}
      {status === 'submitted' && <Send className="h-2.5 w-2.5" />}
      {status === 'save_draft' && <Save className="h-2.5 w-2.5" />}
      {cfg.label}
    </span>
  )
}

// ─── Sheet types ─────────────────────────────────────────────────────────────
type SheetDef = { key: string; section: string; label: string; cols: string[] }

// GSTR-1 / GSTR-1A sheets
const GSTR1_SHEETS: SheetDef[] = [
  {
    key: 'b2b', section: '4A, 4B, 6B, 6C', label: 'B2B, SEZ, DE Invoices',
    cols: ['GSTIN', 'Receiver', 'Inv No', 'Inv Date', 'Inv Value (₹)', 'PoS', 'Rate', 'Taxable (₹)', 'IGST (₹)', 'CGST (₹)', 'SGST (₹)'],
  },
  {
    key: 'b2cl', section: '5', label: 'B2C (Large) Invoices',
    cols: ['Inv No', 'Inv Date', 'Inv Value (₹)', 'Place of Supply', 'Rate', 'Taxable (₹)', 'IGST (₹)'],
  },
  {
    key: 'b2cs', section: '7', label: 'B2C (Others)',
    cols: ['Type', 'Place of Supply', 'Rate', 'Taxable (₹)', 'CGST (₹)', 'SGST (₹)', 'IGST (₹)', 'Cess (₹)'],
  },
  {
    key: 'cdnr', section: '9B (R)', label: 'CDN — Registered',
    cols: ['GSTIN', 'Receiver', 'Note No', 'Note Date', 'Type', 'PoS', 'Taxable (₹)', 'IGST (₹)', 'CGST (₹)', 'SGST (₹)'],
  },
  {
    key: 'cdnur', section: '9B (U)', label: 'CDN — Unregistered',
    cols: ['UR Type', 'Note No', 'Note Date', 'Type', 'Note Value (₹)', 'Place of Supply', 'Rate', 'Taxable (₹)', 'IGST (₹)'],
  },
  {
    key: 'exemp', section: '8A–8D', label: 'Nil / Exempt / Non-GST',
    cols: ['Description', 'Nature', 'Inter-State (₹)', 'Intra-State (₹)'],
  },
  {
    key: 'hsn', section: '12', label: 'HSN-wise Summary',
    cols: ['HSN', 'Description', 'UQC', 'Qty', 'Total Value (₹)', 'Rate', 'Taxable (₹)', 'IGST (₹)', 'CGST (₹)', 'SGST (₹)', 'Cess (₹)'],
  },
  {
    key: 'docs', section: '13', label: 'Documents Issued',
    cols: ['Nature of Document', 'Sr No From', 'Sr No To', 'Total Issued', 'Cancelled'],
  },
]

// GSTR-3B sheets — Section 6.1 updated: no Cess col, added Cess/Interest/Late Fee rows
const GSTR3B_SHEETS: SheetDef[] = [
  {
    key: '3_1', section: '3.1', label: 'Outward Supplies',
    cols: ['Nature of Supplies', 'Total Taxable (₹)', 'IGST (₹)', 'CGST (₹)', 'SGST (₹)', 'Cess (₹)'],
  },
  {
    key: '4', section: '4', label: 'Eligible ITC',
    cols: ['Details', 'IGST (₹)', 'CGST (₹)', 'SGST (₹)', 'Cess (₹)'],
  },
  {
    key: '5', section: '5', label: 'Exempt / Nil / Non-GST',
    cols: ['Details', 'Inter-State (₹)', 'Intra-State (₹)'],
  },
  {
    // Section 6.1 updated: removed Cess col, added Additional Cash Required, added Cess/Interest/Late Fee rows
    key: '6_1', section: '6.1', label: 'Tax Payment',
    cols: ['Tax Head', 'Tax Payable (₹)', 'ITC Paid (₹)', 'Cash Paid (₹)', 'Additional Cash Required (₹)'],
  },
]

const ANNUAL_SHEETS: SheetDef[] = [
  {
    key: 'annual', section: 'Pt.II', label: 'Details of Outward & Inward Supplies',
    cols: ['Particulars', 'As per Books (₹)', 'As per Returns (₹)'],
  },
]

function getSheetsForType(rt: string): SheetDef[] {
  if (rt === 'GSTR-1' || rt === 'GSTR-1A') return GSTR1_SHEETS
  if (rt === 'GSTR-3B') return GSTR3B_SHEETS
  return ANNUAL_SHEETS
}

const RECON_LABEL: Record<string, string> = {
  books_vs_2b: 'Books vs GSTR-2B', books_vs_gstr2b: 'Books vs GSTR-2B', books_vs_gstr1: 'Books vs GSTR-1', gstr3b_vs_gstr1: 'GSTR-3B vs GSTR-1', gstr3b_vs_gstr2b: 'GSTR-3B vs GSTR-2B',
  sales_recon: 'Sales reconciliation', purchase_recon: 'Purchase reconciliation',
}
const show = (v: string | number | null, col: string) => v == null || v === '' ? '—' : col.includes('₹') ? money(v) : col.includes('Date') ? day(String(v)) : col === 'Rate' ? `${Number(v)}%` : col === 'Type' ? words(String(v)) : String(v)

// ══════════════════════════════════════════════════════════════════════════
// Shared Atoms
// ══════════════════════════════════════════════════════════════════════════

function Sel({ label, value, onChange, options, disabled }: {
  label: string; value: string; onChange: (v: string) => void
  options: { value: string; label: string }[]; disabled?: boolean
}) {
  return (
    <div className="flex flex-col gap-1 min-w-0">
      <label className="text-[10px] font-semibold uppercase tracking-wider truncate"
        style={{ color: G.secondary }}>{label}</label>
      <div className="relative">
        <select value={value} onChange={e => onChange(e.target.value)} disabled={disabled}
          className="appearance-none w-full rounded-xl border px-3 py-2 pr-8 text-sm outline-none transition-colors disabled:opacity-50"
          style={{ background: G.white, borderColor: G.border, color: value ? G.primary : G.icon }}>
          <option value="">— Select —</option>
          {options.map(o => <option key={o.value} value={o.value}>{o.label}</option>)}
        </select>
        <ChevronDown className="pointer-events-none absolute right-2.5 top-1/2 -translate-y-1/2 h-3.5 w-3.5"
          style={{ color: G.icon }} />
      </div>
    </div>
  )
}

function SectionTile({ sheet, count, active, onClick }: { sheet: SheetDef; count: number; active: boolean; onClick: () => void }) {
  return (
    <button onClick={onClick} className="rounded-xl border text-left transition-all w-full"
      style={{
        background: G.white,
        borderColor: active ? '#3D6B5E' : G.border,
        boxShadow: active ? '0 0 0 2px rgba(61,107,94,0.2)' : '0 1px 3px rgba(43,47,51,0.06)',
      }}>
      <div className="px-2.5 py-2 rounded-t-xl flex flex-col justify-center"
        style={{ background: '#1E3A5F', minHeight: 50 }}>
        <p className="text-[9px] font-bold text-white leading-tight">{sheet.section}</p>
        <p className="text-[8.5px] leading-tight mt-0.5" style={{ color: '#93C5FD' }}>{sheet.label}</p>
      </div>
      <div className="px-2.5 py-2 flex items-center gap-1.5">
        <CheckCircle2 className="h-3.5 w-3.5 flex-shrink-0"
          style={{ color: count > 0 ? '#2F6B4F' : G.icon }} />
        <span className="text-sm font-bold tabular-nums"
          style={{ color: count > 0 ? G.primary : G.icon }}>{count}</span>
      </div>
    </button>
  )
}

// Rows of one section. Every add, change and delete is saved in the database at once.
function SheetTable({ sheet, rows, returnId, locked }: { sheet: SheetDef; rows: SheetRow[]; returnId: string; locked: boolean }) {
  const qc = useQueryClient()
  const [editing, setEditing] = useState<string | null>(null) // a row id, or 'new'
  const [buf, setBuf] = useState<string[]>([])
  const done = (r: GstReturnDetail) => { qc.setQueryData(['gst-return', returnId], r); setEditing(null) }
  const fail = (e: any) => toast.error(problem(e))
  const save = useMutation({ mutationFn: () => complianceApi.saveGstRow(returnId, sheet.key, editing === 'new' ? null : editing, buf), onSuccess: r => { done(r); toast.success('Saved') }, onError: fail })
  const remove = useMutation({ mutationFn: (id: string) => complianceApi.deleteGstRow(returnId, sheet.key, id), onSuccess: r => { done(r); toast.success('Row deleted') }, onError: fail })
  const annual = sheet.key === 'annual'
  const cols = annual ? [...sheet.cols, 'Difference (₹)'] : sheet.cols
  const head = 'text-left px-3 py-2 text-[10px] font-semibold border-b whitespace-nowrap'
  const inputs = sheet.cols.map((c, ci) => (
    <td key={c} className="px-3 py-2 whitespace-nowrap">
      <input value={buf[ci] ?? ''} aria-label={c} placeholder={c.includes('Date') ? 'DD-MM-YYYY' : c === 'PoS' || c === 'Place of Supply' ? '24-Gujarat' : ''}
        onChange={e => setBuf(b => b.map((v, i) => i === ci ? e.target.value : v))}
        className="w-full min-w-[70px] rounded px-1.5 py-0.5 text-xs outline-none"
        style={{ border: '1px solid #3D6B5E', background: '#EEF4F2', color: G.primary }} />
    </td>
  ))
  const saveButtons = (
    <div className="flex items-center gap-1">
      <button onClick={() => save.mutate()} disabled={save.isPending} className="px-2 py-0.5 rounded text-[10px] font-semibold text-white disabled:opacity-50" style={{ background: '#2F6B4F' }}>Save</button>
      <button onClick={() => setEditing(null)} className="px-2 py-0.5 rounded text-[10px] font-semibold" style={{ background: G.canvas, color: G.secondary }}>Cancel</button>
    </div>
  )
  return (
    <div>
      {!locked && (
        <div className="flex justify-end mb-2">
          <button onClick={() => { setEditing('new'); setBuf(sheet.cols.map(() => '')) }}
            className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl text-xs font-semibold text-white" style={{ background: '#3D6B5E' }}>
            <Plus className="h-3.5 w-3.5" />Add Record
          </button>
        </div>
      )}
      <div className="overflow-x-auto">
        <table className="w-full text-xs border-collapse">
          <thead>
            <tr style={{ background: G.canvas }}>
              {['#', ...cols, ...(locked ? [] : ['Actions'])].map(c => <th key={c} className={head} style={{ color: G.secondary, borderColor: G.border }}>{c}</th>)}
            </tr>
          </thead>
          <tbody>
            {rows.length === 0 && editing !== 'new' && (
              <tr><td colSpan={cols.length + 2} className="px-3 py-8 text-center text-xs" style={{ color: G.icon }}>No records in this section</td></tr>
            )}
            {rows.map((row, ri) => (
              <tr key={row.id} style={{ borderBottom: `1px solid ${G.border}` }}>
                <td className="px-3 py-2 font-mono text-[10px]" style={{ color: G.icon }}>{ri + 1}</td>
                {editing === row.id ? inputs : row.values.map((v, ci) => (
                  <td key={ci} className="px-3 py-2 whitespace-nowrap"
                    style={{ color: ci === 0 ? G.primary : G.secondary, fontWeight: ci === 0 ? 500 : 400, fontFamily: sheet.cols[ci].includes('₹') ? 'monospace' : 'inherit' }}>{show(v, sheet.cols[ci])}</td>
                ))}
                {annual && <td className="px-3 py-2 font-mono" style={{ color: G.secondary }}>{money(Number(row.values[1] ?? 0) - Number(row.values[2] ?? 0))}</td>}
                {!locked && (
                  <td className="px-3 py-2">
                    {editing === row.id ? saveButtons : (
                      <div className="flex items-center gap-1.5">
                        <button onClick={() => { setEditing(row.id); setBuf(row.values.map(v => v == null ? '' : String(v))) }}
                          className="flex items-center gap-1 px-1.5 py-0.5 rounded text-[10px] font-semibold" style={{ background: '#EEF4F2', color: '#3B6B8C' }}>
                          <Pencil className="h-2.5 w-2.5" />Edit
                        </button>
                        <button onClick={() => { if (confirm('Delete this row?')) remove.mutate(row.id) }}
                          className="flex items-center gap-1 px-1.5 py-0.5 rounded text-[10px] font-semibold" style={{ background: '#FEF2F2', color: '#B42318' }}>
                          <Trash2 className="h-2.5 w-2.5" />Delete
                        </button>
                      </div>
                    )}
                  </td>
                )}
              </tr>
            ))}
            {editing === 'new' && (
              <tr style={{ borderBottom: `1px solid ${G.border}` }}>
                <td className="px-3 py-2 text-[10px]" style={{ color: G.icon }}>New</td>{inputs}{annual && <td />}<td className="px-3 py-2">{saveButtons}</td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  )
}

// Totals worked out from the saved rows of this return
function SummaryView({ data, onClose }: { data: GstReturnDetail; onClose: () => void }) {
  const defs = getSheetsForType(data.return_type)
  const sum = (key: string, col: string) => {
    const i = defs.find(d => d.key === key)?.cols.findIndex(c => c.startsWith(col)) ?? -1
    return i < 0 ? 0 : (data.sheets[key] ?? []).reduce((t, r) => t + Number(r.values[i] ?? 0), 0)
  }
  const lines = defs.map(d => ({
    label: `${d.section} ${d.label}`, count: (data.sheets[d.key] ?? []).length,
    taxable: sum(d.key, 'Taxable') + sum(d.key, 'Total Taxable'), igst: sum(d.key, 'IGST'), cgst: sum(d.key, 'CGST'), sgst: sum(d.key, 'SGST'), cess: sum(d.key, 'Cess'),
  }))
  const invoices = ['b2b', 'b2cl'].reduce((n, k) => n + (data.sheets[k] ?? []).length, 0)
  const outward = data.return_type === 'GSTR-3B' ? ['3_1'] : ['b2b', 'b2cl', 'b2cs']
  const taxable = outward.reduce((t, k) => t + sum(k, 'Taxable') + sum(k, 'Total Taxable'), 0)
  const tax = outward.reduce((t, k) => t + sum(k, 'IGST') + sum(k, 'CGST') + sum(k, 'SGST') + sum(k, 'Cess'), 0)
  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <div>
          <h3 className="text-base font-bold" style={{ color: G.primary }}>Return Summary — {data.return_type}</h3>
          <p className="text-xs mt-0.5" style={{ color: G.icon }}>{data.client_name} · {data.period} · added up from the saved rows</p>
        </div>
        <button onClick={onClose} className="flex items-center gap-1 rounded-xl px-3 py-1.5 text-xs font-semibold"
          style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>
          <X className="h-3.5 w-3.5" />Close Summary
        </button>
      </div>
      <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
        {[
          { label: 'Invoices listed', value: String(invoices), sub: 'B2B and B2C large' },
          { label: 'Outward taxable value', value: rupees(taxable), sub: outward.length > 1 ? 'B2B + B2C' : 'Section 3.1' },
          { label: 'Outward tax', value: rupees(tax), sub: 'IGST + CGST + SGST + cess' },
          { label: 'Net tax payable', value: rupees(data.amount), sub: 'saved with the return' },
        ].map(c => (
          <div key={c.label} className="rounded-xl border p-3" style={{ background: G.white, borderColor: G.border }}>
            <p className="text-[10px] font-semibold mb-1" style={{ color: G.secondary }}>{c.label}</p>
            <p className="text-lg font-bold tabular-nums" style={{ color: G.primary }}>{c.value}</p>
            <p className="text-[9px] mt-0.5" style={{ color: G.icon }}>{c.sub}</p>
          </div>
        ))}
      </div>
      <div className="overflow-x-auto">
        <table className="w-full text-xs border-collapse">
          <thead>
            <tr style={{ background: G.canvas }}>
              {['Section', 'Rows', 'Taxable (₹)', 'IGST (₹)', 'CGST (₹)', 'SGST (₹)', 'Cess (₹)'].map(h => (
                <th key={h} className="text-left px-3 py-2 text-[10px] font-semibold border-b whitespace-nowrap" style={{ color: G.secondary, borderColor: G.border }}>{h}</th>
              ))}
            </tr>
          </thead>
          <tbody>
            {lines.map(l => (
              <tr key={l.label} style={{ borderBottom: `1px solid ${G.border}` }}>
                <td className="px-3 py-2 font-medium" style={{ color: G.primary }}>{l.label}</td>
                {[l.count, l.taxable, l.igst, l.cgst, l.sgst, l.cess].map((v, i) => <td key={i} className="px-3 py-2 font-mono" style={{ color: G.secondary }}>{i === 0 ? v : v ? money(v) : '—'}</td>)}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  )
}

// ══════════════════════════════════════════════════════════════════════════
// Tab: Overview
// ══════════════════════════════════════════════════════════════════════════
function OverviewTab({ returns }: { returns: GstReturn[] }) {
  const mapped = returns.map(r => ({ ...r, _status: mapStatus(r.filing_status) }))
  const stats = {
    total:      mapped.length,
    filed:      mapped.filter(r => r._status === 'filed').length,
    pending:    mapped.filter(r => r._status !== 'filed').length,
    submitted:  mapped.filter(r => r._status === 'submitted').length,
    save_draft: mapped.filter(r => r._status === 'save_draft').length,
  }

  const byType = LIST_TYPES.map(rt => {
    const rts = mapped.filter(r => r.return_type === rt)
    return {
      type: rt,
      total:     rts.length,
      filed:     rts.filter(r => r._status === 'filed').length,
      submitted: rts.filter(r => r._status === 'submitted').length,
      draft:     rts.filter(r => r._status === 'save_draft').length,
    }
  }).filter(r => r.total > 0)

  return (
    <div className="space-y-5">
      {/* KPI cards */}
      <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-5 gap-4">
        {([
          { label: 'Total Returns', value: stats.total,      icon: FileText,     color: G.icon,    bg: G.canvas },
          { label: 'Filed',         value: stats.filed,      icon: CheckCircle2, color: '#2F6B4F', bg: '#F0FDF4' },
          { label: 'Pending Returns', value: stats.pending,  icon: AlertTriangle, color: '#B45309', bg: '#FFFBEB' },
          { label: 'In Review',     value: stats.submitted,  icon: Send,         color: '#3B6B8C', bg: '#EEF4F2' },
          { label: 'Draft',         value: stats.save_draft, icon: Save,         color: '#D97706', bg: '#FFFBEB' },
        ] as const).map(s => (
          <div key={s.label} className="rounded-2xl border p-4" style={{ background: G.white, borderColor: G.border }}>
            <div className="flex items-center justify-between mb-3">
              <span className="text-xs font-semibold" style={{ color: G.secondary }}>{s.label}</span>
              <div className="h-7 w-7 rounded-lg flex items-center justify-center" style={{ background: s.bg }}>
                <s.icon className="h-3.5 w-3.5" style={{ color: s.color }} />
              </div>
            </div>
            <p className="text-3xl font-bold tabular-nums" style={{ color: s.color === G.icon ? G.primary : s.color }}>{s.value}</p>
          </div>
        ))}
      </div>

      {/* Return-type breakdown */}
      <ContentCard>
        <div className="p-5">
          <h3 className="text-sm font-semibold mb-4" style={{ color: G.primary }}>Return-type Breakdown</h3>
          <div className="overflow-x-auto">
            <table className="w-full text-sm border-collapse">
              <thead>
                <tr style={{ background: G.canvas }}>
                  {['Return Type','Total','Filed','In Review','Draft','Completion'].map(h => (
                    <th key={h} className="text-left px-4 py-2.5 text-xs font-semibold border-b"
                      style={{ color: G.secondary, borderColor: G.border }}>{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {byType.length === 0
                  ? <tr><td colSpan={6} className="px-4 py-8 text-center text-sm" style={{ color: G.icon }}>No returns data</td></tr>
                  : byType.map(r => {
                    const pct = r.total ? Math.round((r.filed / r.total) * 100) : 0
                    return (
                      <tr key={r.type} style={{ borderBottom: `1px solid ${G.border}` }}>
                        <td className="px-4 py-3 font-mono text-xs font-semibold" style={{ color: G.primary }}>{r.type}</td>
                        <td className="px-4 py-3 font-semibold" style={{ color: G.primary }}>{r.total}</td>
                        <td className="px-4 py-3" style={{ color: '#2F6B4F', fontWeight: 500 }}>{r.filed}</td>
                        <td className="px-4 py-3" style={{ color: '#3B6B8C' }}>{r.submitted}</td>
                        <td className="px-4 py-3" style={{ color: '#D97706' }}>{r.draft}</td>
                        <td className="px-4 py-3">
                          <div className="flex items-center gap-2">
                            <div className="flex-1 h-1.5 rounded-full" style={{ background: G.canvas }}>
                              <div className="h-full rounded-full"
                                style={{ width: `${pct}%`, background: pct >= 80 ? '#2F6B4F' : pct >= 50 ? '#3B6B8C' : '#D97706' }} />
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

          {/* All Returns — no Amount column */}
          <div className="mt-6 pt-5" style={{ borderTop: `1px solid ${G.border}` }}>
            <h3 className="text-sm font-semibold mb-4" style={{ color: G.primary }}>All Returns</h3>
            <div className="overflow-x-auto">
              <table className="w-full text-xs border-collapse">
                <thead>
                  <tr style={{ background: G.canvas }}>
                    {['Client','Return','Period','Due Date','Status','Assigned To','Filed On'].map(h => (
                      <th key={h} className="text-left px-4 py-2.5 text-[10px] font-semibold border-b whitespace-nowrap"
                        style={{ color: G.secondary, borderColor: G.border }}>{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {mapped.map(r => (
                    <tr key={r.id} style={{ borderBottom: `1px solid ${G.border}` }}
                      onMouseEnter={e => (e.currentTarget as HTMLElement).style.background = G.canvas}
                      onMouseLeave={e => (e.currentTarget as HTMLElement).style.background = 'transparent'}>
                      <td className="px-4 py-2.5 font-semibold text-xs" style={{ color: G.primary }}>{r.client_name}</td>
                      <td className="px-4 py-2.5"><span className="font-mono text-xs font-semibold">{r.return_type}</span></td>
                      <td className="px-4 py-2.5 text-xs" style={{ color: G.secondary }}>{r.period}</td>
                      <td className="px-4 py-2.5 text-xs" style={{ color: G.primary }}>{day(r.due_date)}{r.status === 'overdue' && <span className="ml-1.5 text-[9px] font-bold" style={{ color: '#B42318' }}>Late</span>}</td>
                      <td className="px-4 py-2.5"><StatusPill status={r._status} /></td>
                      <td className="px-4 py-2.5 text-xs" style={{ color: G.secondary }}>{r.assigned_to ?? '—'}</td>
                      <td className="px-4 py-2.5 text-xs" style={{ color: G.secondary }}>{day(r.filed_date)}</td>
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

// ══════════════════════════════════════════════════════════════════════════
// Tab: Clients
// ══════════════════════════════════════════════════════════════════════════
function ClientsTab({ clients }: { clients: any[] }) {
  const { data: logins = [] } = useQuery({ queryKey: ['portal-logins'], queryFn: complianceApi.portalLogins })
  const gstClients = clients.filter(c => c.gst_enabled)
  return (
    <ContentCard>
      <div className="p-5">
        <div className="flex items-center justify-between mb-1">
          <h3 className="text-sm font-semibold" style={{ color: G.primary }}>GST Portal Logins</h3>
          <span className="text-xs px-2 py-0.5 rounded-full font-semibold" style={{ background: G.canvas, color: G.secondary }}>{gstClients.length} clients</span>
        </div>
        <p className="text-xs mb-4 flex items-center gap-1.5" style={{ color: G.icon }}><Lock className="h-3 w-3" />Passwords are kept encrypted and are never shown on the screen.</p>
        <div className="overflow-x-auto">
          <table className="w-full text-sm border-collapse">
            <thead>
              <tr style={{ background: G.canvas }}>
                {['S.No', 'Client Name', 'GSTIN', 'State', 'Portal Username', 'Portal Password', 'Login Status'].map(h => (
                  <th key={h} className="text-left px-4 py-2.5 text-xs font-semibold border-b whitespace-nowrap" style={{ color: G.secondary, borderColor: G.border }}>{h}</th>
                ))}
              </tr>
            </thead>
            <tbody>
              {gstClients.map((c, idx) => {
                const login = logins.find(l => l.client_id === c.id && l.portal_type.toUpperCase().startsWith('GST'))
                return (
                  <tr key={c.id} style={{ borderBottom: `1px solid ${G.border}` }}>
                    <td className="px-4 py-3 font-mono text-xs" style={{ color: G.icon }}>{idx + 1}</td>
                    <td className="px-4 py-3 font-semibold" style={{ color: G.primary }}>{c.legal_name}</td>
                    <td className="px-4 py-3 font-mono text-xs" style={{ color: G.primary }}>{c.gstin ?? '—'}</td>
                    <td className="px-4 py-3 text-xs" style={{ color: G.secondary }}>{c.state ?? '—'}</td>
                    <td className="px-4 py-3 font-mono text-xs" style={{ color: G.secondary }}>{login?.username ?? '—'}</td>
                    <td className="px-4 py-3 text-xs" style={{ color: login?.has_password ? '#2F6B4F' : G.icon }}>{login?.has_password ? 'Saved (encrypted)' : 'Not saved'}</td>
                    <td className="px-4 py-3 text-xs" style={{ color: G.secondary }}>{login ? words(login.status) : 'No login added'}</td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
      </div>
    </ContentCard>
  )
}

// ══════════════════════════════════════════════════════════════════════════
// Tab: Returns
// ══════════════════════════════════════════════════════════════════════════
function ReturnsTab({ clients, returns, registrations }: { clients: any[]; returns: GstReturn[]; registrations: GstRegistration[] }) {
  const qc = useQueryClient()
  const { isAdmin } = usePermission()
  const [client, setClient] = useState('')
  const [gstin, setGstin] = useState('')
  const [year, setYear] = useState('')
  const [month, setMonth] = useState('')
  const [returnType, setReturnType] = useState('')
  const [activeSheet, setActiveSheet] = useState('')
  const [showSummary, setShowSummary] = useState(false)
  const [ack, setAck] = useState('')
  const [filing, setFiling] = useState(false)

  const annual = returnType === 'GSTR-9' || returnType === 'GSTR-9C'
  const period = annual ? `FY ${year}` : month && year ? `${month} ${Number(year.slice(0, 4)) + (['January', 'February', 'March'].includes(month) ? 1 : 0)}` : ''
  const ready = !!gstin && !!year && !!returnType && (annual || !!month)
  const found = ready ? returns.find(r => r.gstin === gstin && r.return_type === returnType && r.period === period) : undefined
  const { data } = useQuery({ queryKey: ['gst-return', found?.id], queryFn: () => complianceApi.gstReturn(found!.id), enabled: !!found })
  const sheets = returnType ? getSheetsForType(returnType) : []
  const selSheet = sheets.find(s => s.key === activeSheet) ?? sheets[0]
  const locked = data?.filing_status === 'filed'

  const refresh = (r: GstReturnDetail) => { qc.setQueryData(['gst-return', r.id], r); return qc.invalidateQueries({ queryKey: ['gst-returns'] }) }
  const fail = (e: any) => toast.error(problem(e))
  const create = useMutation({
    mutationFn: (mode: 'nil' | 'online') => complianceApi.createGstReturn({ gst_registration_id: registrations.find(r => r.gstin === gstin)!.id, return_type: returnType, financial_year: year, period, mode }),
    onSuccess: r => { refresh(r); toast.success('Draft created') }, onError: fail,
  })
  const move = useMutation({
    mutationFn: (b: { status: string; acknowledgement_number?: string }) => complianceApi.setGstStatus(data!.id, b),
    onSuccess: r => { refresh(r); setFiling(false); setAck(''); toast.success(r.filing_status === 'filed' ? 'Marked as filed' : r.filing_status === 'in_review' ? 'Sent for review' : 'Moved back to draft') }, onError: fail,
  })
  const reset = () => { setActiveSheet(''); setShowSummary(false); setFiling(false) }

  return (
    <div className="space-y-4">
      <ContentCard>
        <div className="p-4 space-y-4">
          <div className="grid grid-cols-2 sm:grid-cols-5 gap-3">
            <Sel label="Client" value={client} onChange={v => { setClient(v); setGstin(registrations.find(r => r.client_id === v)?.gstin ?? ''); reset() }}
              options={clients.filter(c => c.gst_enabled).map(c => ({ value: c.id, label: c.legal_name }))} />
            <Sel label="GSTIN" value={gstin} onChange={v => { setGstin(v); reset() }} disabled={!client}
              options={registrations.filter(r => r.client_id === client).map(r => ({ value: r.gstin, label: r.gstin }))} />
            <Sel label="Financial Year" value={year} onChange={v => { setYear(v); reset() }} disabled={!gstin} options={YEARS.map(y => ({ value: y, label: y }))} />
            <Sel label="Return Type" value={returnType} onChange={v => { setReturnType(v); reset() }} disabled={!gstin} options={RETURN_TYPES.map(r => ({ value: r, label: r }))} />
            <Sel label="Month" value={annual ? '' : month} onChange={v => { setMonth(v); reset() }} disabled={!gstin || annual} options={MONTHS.map(m => ({ value: m, label: m }))} />
          </div>

          {ready && !found && (
            <div className="flex flex-wrap items-center gap-3 pt-3" style={{ borderTop: `1px solid ${G.border}` }}>
              <p className="text-xs flex-1" style={{ color: G.secondary }}>No {returnType} is saved for {period} yet.</p>
              <button onClick={() => create.mutate('nil')} disabled={create.isPending} className="rounded-xl px-3 py-2 text-xs font-semibold disabled:opacity-50"
                style={{ background: '#FFFBEB', border: '1.5px solid #FCD34D', color: '#92400E' }}>Create nil return</button>
              <button onClick={() => create.mutate('online')} disabled={create.isPending} className="flex items-center gap-1.5 rounded-xl px-4 py-2 text-xs font-semibold text-white disabled:opacity-50"
                style={{ background: '#2B2F33' }}><Pencil className="h-3.5 w-3.5" />Prepare online</button>
              <button onClick={() => toast.info('Reading figures from an Excel file is not built yet. Please type them with “Prepare online”.')} className="flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-semibold"
                style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.icon }}><Upload className="h-3.5 w-3.5" />Import file (not ready)</button>
            </div>
          )}

          {data && (
            <div className="pt-3 flex items-center gap-2 flex-wrap" style={{ borderTop: `1px solid ${G.border}` }}>
              <CheckCircle2 className="h-4 w-4 flex-shrink-0" style={{ color: '#2F6B4F' }} />
              <span className="text-sm font-medium" style={{ color: G.primary }}>{data.return_type} — {data.period}</span>
              <StatusPill status={mapStatus(data.filing_status)} />
              {data.preparation_mode === 'nil' && <span className="text-xs px-2 py-0.5 rounded-full font-semibold" style={{ background: '#FFFBEB', color: '#92400E' }}>Nil return</span>}
              <span className="text-xs" style={{ color: G.icon }}>Due {day(data.due_date)}{data.filed_date ? ` · filed ${day(data.filed_date)}` : ''}{data.acknowledgement_number ? ` · ARN ${data.acknowledgement_number}` : ''}</span>
            </div>
          )}
        </div>
      </ContentCard>

      {data && showSummary && <ContentCard><div className="p-5"><SummaryView data={data} onClose={() => setShowSummary(false)} /></div></ContentCard>}

      {data && !showSummary && (
        <div className="space-y-4">
          {data.preparation_mode === 'nil' ? (
            <ContentCard>
              <div className="p-8 flex flex-col items-center gap-2">
                <FileText className="h-8 w-8" style={{ color: '#D97706' }} />
                <p className="text-base font-bold" style={{ color: G.primary }}>Nil return</p>
                <p className="text-sm" style={{ color: G.secondary }}>{data.return_type} · {data.period} · no transactions to report</p>
              </div>
            </ContentCard>
          ) : (
            <>
              <div className="grid grid-cols-3 sm:grid-cols-5 md:grid-cols-7 xl:grid-cols-9 gap-2">
                {sheets.map(sheet => <SectionTile key={sheet.key} sheet={sheet} count={(data.sheets[sheet.key] ?? []).length} active={selSheet?.key === sheet.key} onClick={() => setActiveSheet(sheet.key)} />)}
              </div>
              {selSheet && (
                <ContentCard>
                  <div className="p-4">
                    <h3 className="text-sm font-semibold mb-3" style={{ color: G.primary }}>{selSheet.section} — {selSheet.label}</h3>
                    <SheetTable key={data.id + selSheet.key} sheet={selSheet} rows={data.sheets[selSheet.key] ?? []} returnId={data.id} locked={locked} />
                  </div>
                </ContentCard>
              )}
            </>
          )}

          <div className="flex flex-wrap items-center gap-3 justify-end pt-1">
            {!locked && <p className="text-xs mr-auto" style={{ color: G.icon }}>Rows are saved as you enter them. AuditLens does not send returns to the GST portal: file there, then enter the ARN here.</p>}
            {data.preparation_mode !== 'nil' && (
              <button onClick={() => setShowSummary(true)} className="flex items-center gap-2 rounded-xl px-4 py-2.5 text-sm font-semibold" style={{ background: G.white, border: `1.5px solid ${G.border}`, color: G.secondary }}>
                <BarChart2 className="h-4 w-4" />View Summary
              </button>
            )}
            {data.filing_status === 'draft' && (
              <button onClick={() => move.mutate({ status: 'in_review' })} disabled={move.isPending} className="flex items-center gap-2 rounded-xl px-4 py-2.5 text-sm font-semibold" style={{ background: '#EEF4F2', border: '1.5px solid #BFDBFE', color: '#3B6B8C' }}>
                <Send className="h-4 w-4" />Send for review
              </button>
            )}
            {data.filing_status === 'in_review' && (
              <button onClick={() => move.mutate({ status: 'draft' })} disabled={move.isPending} className="rounded-xl px-4 py-2.5 text-sm font-semibold" style={{ background: G.white, border: `1.5px solid ${G.border}`, color: G.secondary }}>Back to draft</button>
            )}
            {!locked && isAdmin() && !filing && (
              <button onClick={() => setFiling(true)} className="flex items-center gap-2 rounded-xl px-5 py-2.5 text-sm font-bold text-white" style={{ background: '#2F6B4F' }}><Check className="h-4 w-4" />Mark as filed</button>
            )}
            {filing && (
              <form className="flex items-center gap-2" onSubmit={e => { e.preventDefault(); move.mutate({ status: 'filed', acknowledgement_number: ack }) }}>
                <input autoFocus value={ack} onChange={e => setAck(e.target.value)} placeholder="Acknowledgement number (ARN)" aria-label="Acknowledgement number"
                  className="rounded-xl px-3 py-2.5 text-sm outline-none w-64" style={{ border: `1.5px solid ${G.border}`, background: G.white, color: G.primary }} />
                <button type="submit" disabled={!ack.trim() || move.isPending} className="rounded-xl px-4 py-2.5 text-sm font-bold text-white disabled:opacity-50" style={{ background: '#2F6B4F' }}>Save</button>
                <button type="button" onClick={() => setFiling(false)} className="text-xs font-semibold" style={{ color: G.secondary }}>Cancel</button>
              </form>
            )}
          </div>
        </div>
      )}
    </div>
  )
}

// ══════════════════════════════════════════════════════════════════════════
// Tab: Reconciliation
// ══════════════════════════════════════════════════════════════════════════
type ReconFilter = 'all' | 'mismatched' | 'partial' | 'matched'
const group = (s: string): ReconFilter => s === 'matched' ? 'matched' : s === 'partial' ? 'partial' : 'mismatched'

function ReconciliationTab() {
  const qc = useQueryClient()
  const { data: runs = [], isLoading } = useQuery({ queryKey: ['gst-recon'], queryFn: complianceApi.gstRecon })
  const [runId, setRunId] = useState('')
  const [filter, setFilter] = useState<ReconFilter>('all')
  const [editId, setEditId] = useState<string | null>(null)
  const [editBuf, setEditBuf] = useState({ inv: '', books: '', portal: '' })
  const run = runs.find(r => r.id === runId) ?? runs[0]
  const rows = run?.items ?? []
  const saved = () => qc.invalidateQueries({ queryKey: ['gst-recon'] })
  const clean = (v: string) => v.replace(/[,₹\s]/g, '') || null
  const save = useMutation({
    mutationFn: () => complianceApi.saveReconItem(editId!, { invoice_no: editBuf.inv, books_amount: clean(editBuf.books), portal_amount: clean(editBuf.portal) }),
    onSuccess: () => { saved(); setEditId(null); toast.success('Record saved') }, onError: e => toast.error(problem(e)),
  })
  const auto = useMutation({ mutationFn: () => complianceApi.autoMatch(run!.id), onSuccess: r => { saved(); toast.success(r.matched ? `${r.matched} record(s) within ₹500 matched` : 'No record is within ₹500') }, onError: e => toast.error(problem(e)) })
  const startEdit = (r: GstReconItem) => { setEditId(r.item_id); setEditBuf({ inv: r.invoice_no ?? '', books: String(r.books_amount ?? ''), portal: String(r.portal_amount ?? '') }) }
  const filtered = rows.filter(r => filter === 'all' || group(r.match_status) === filter)
  const counts = { all: rows.length, mismatched: 0, partial: 0, matched: 0 } as Record<ReconFilter, number>
  rows.forEach(r => { counts[group(r.match_status)]++ })

  return (
    <div className="space-y-4">
      <ContentCard>
        <div className="p-4 space-y-3">
          {isLoading ? <p className="text-sm" style={{ color: G.icon }}>Loading…</p> : runs.length === 0 ? <p className="text-sm" style={{ color: G.icon }}>No reconciliation is saved yet.</p> : (
            <div className="max-w-xl">
              <Sel label="Saved reconciliation" value={run?.id ?? ''} onChange={v => { setRunId(v); setEditId(null) }}
                options={runs.map(r => ({ value: r.id, label: `${r.client_name} · ${RECON_LABEL[r.recon_type] ?? words(r.recon_type)} · ${day(r.period_from)} to ${day(r.period_to)}` }))} />
            </div>
          )}
          {run && <p className="text-xs" style={{ color: G.secondary }}>Compared files: {run.file_a ?? '—'} and {run.file_b ?? '—'}</p>}
          <p className="text-xs" style={{ color: G.icon }}>Comparing two newly uploaded Excel files is not built yet. Saved comparisons can be checked and corrected here.</p>
        </div>
      </ContentCard>

      {/* Reconciliation results */}
      {run && (
        <div className="space-y-4">
          {/* Summary cards */}
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
            {([
              { key: 'all',        label: 'All Records',       cnt: counts.all,        color: G.secondary, bg: G.canvas,  Icon: ArrowLeftRight },
              { key: 'mismatched', label: 'Mismatched',        cnt: counts.mismatched, color: '#B42318',   bg: '#FEF2F2', Icon: AlertCircle },
              { key: 'partial',    label: 'Partially Matched', cnt: counts.partial,    color: '#D97706',   bg: '#FFFBEB', Icon: Minus },
              { key: 'matched',    label: 'Matched',           cnt: counts.matched,    color: '#2F6B4F',   bg: '#F0FDF4', Icon: Check },
            ] as const).map(s => (
              <button key={s.key} onClick={() => setFilter(s.key as ReconFilter)}
                className="rounded-2xl border p-4 text-left transition-all"
                style={{
                  background: filter === s.key ? s.bg : G.white,
                  borderColor: filter === s.key ? s.color : G.border,
                  boxShadow: filter === s.key ? `0 0 0 1.5px ${s.color}30` : '0 1px 3px rgba(43,47,51,0.06)',
                }}>
                <div className="flex items-center gap-2 mb-2">
                  <s.Icon className="h-4 w-4" style={{ color: s.color }} />
                  <span className="text-xs font-semibold" style={{ color: G.secondary }}>{s.label}</span>
                </div>
                <p className="text-2xl font-bold tabular-nums" style={{ color: s.color === G.secondary ? G.primary : s.color }}>{s.cnt}</p>
              </button>
            ))}
          </div>

          {/* Table */}
          <ContentCard>
            <div className="p-4">
              <div className="flex items-center justify-between mb-4">
                <div>
                  <h3 className="text-sm font-semibold" style={{ color: G.primary }}>
                    {RECON_LABEL[run.recon_type] ?? words(run.recon_type)} — {run.client_name}, FY {run.financial_year}
                  </h3>
                  <p className="text-[11px] mt-0.5" style={{ color: G.icon }}>Correct a row here. The difference and status are worked out again when you save.</p>
                </div>
                <button onClick={() => auto.mutate()} disabled={auto.isPending}
                  className="flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-semibold"
                  style={{ background: '#F0FDF4', border: '1px solid #86EFAC', color: '#2F6B4F' }}>
                  <Check className="h-3.5 w-3.5" />Auto-Match
                </button>
              </div>

              <div className="overflow-x-auto">
                <table className="w-full text-xs border-collapse">
                  <thead>
                    <tr style={{ background: G.canvas }}>
                      {['#','Invoice No','Date','GSTIN','Party','Books (₹)','Portal (₹)','Difference (₹)','Status','Actions'].map(h => (
                        <th key={h} className="text-left px-3 py-2.5 text-[10px] font-semibold border-b whitespace-nowrap"
                          style={{ color: G.secondary, borderColor: G.border }}>{h}</th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {filtered.map((r, i) => {
                      const status = group(r.match_status)
                      const statusStyle = status === 'matched' ? { bg: '#F0FDF4', color: '#2F6B4F' }
                        : status === 'partial'   ? { bg: '#FFFBEB', color: '#D97706' }
                        : { bg: '#FEF2F2', color: '#B42318' }
                      const isEditing = editId === r.item_id
                      const canEdit = status !== 'matched'
                      return (
                        <tr key={r.item_id} style={{ borderBottom: `1px solid ${G.border}`, background: isEditing ? '#F5F2EC' : 'transparent' }}
                          onMouseEnter={e => { if (!isEditing) (e.currentTarget as HTMLElement).style.background = G.canvas }}
                          onMouseLeave={e => { if (!isEditing) (e.currentTarget as HTMLElement).style.background = 'transparent' }}>
                          <td className="px-3 py-2.5 font-mono" style={{ color: G.icon }}>{i + 1}</td>
                          <td className="px-3 py-2.5 font-mono font-semibold" style={{ color: G.primary }}>
                            {isEditing ? <input value={editBuf.inv} onChange={e => setEditBuf(b => ({ ...b, inv: e.target.value }))}
                              className="w-24 rounded px-1.5 py-0.5 text-xs outline-none" style={{ border: '1px solid #3D6B5E', background: '#EEF4F2' }} />
                              : r.invoice_no}
                          </td>
                          <td className="px-3 py-2.5 whitespace-nowrap" style={{ color: G.secondary }}>{day(r.invoice_date)}</td>
                          <td className="px-3 py-2.5 font-mono text-[10px]" style={{ color: G.secondary }}>{r.gstin}</td>
                          <td className="px-3 py-2.5 font-medium" style={{ color: G.primary }}>{r.party_name}</td>
                          <td className="px-3 py-2.5 font-mono">
                            {isEditing ? <input value={editBuf.books} onChange={e => setEditBuf(b => ({ ...b, books: e.target.value }))}
                              className="w-20 rounded px-1.5 py-0.5 text-xs outline-none" style={{ border: '1px solid #3D6B5E', background: '#EEF4F2' }} />
                              : <span style={{ color: G.primary }}>{rupees(r.books_amount)}</span>}
                          </td>
                          <td className="px-3 py-2.5 font-mono">
                            {isEditing ? <input value={editBuf.portal} onChange={e => setEditBuf(b => ({ ...b, portal: e.target.value }))}
                              className="w-20 rounded px-1.5 py-0.5 text-xs outline-none" style={{ border: '1px solid #3D6B5E', background: '#EEF4F2' }} />
                              : r.portal_amount == null ? <span style={{ color: '#B42318', fontWeight: 600 }}>Not found</span>
                                : <span style={{ color: G.secondary }}>{rupees(r.portal_amount)}</span>}
                          </td>
                          <td className="px-3 py-2.5 font-mono font-semibold"
                            style={{ color: status === 'matched' ? G.icon : status === 'partial' ? '#D97706' : '#B42318' }}>
                            {Number(r.difference) ? rupees(Math.abs(Number(r.difference))) : '—'}
                          </td>
                          <td className="px-3 py-2.5">
                            <span className="inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10px] font-semibold capitalize"
                              style={{ background: statusStyle.bg, color: statusStyle.color }}>
                              {status === 'matched' ? <Check className="h-3 w-3" />
                                : status === 'partial' ? <Minus className="h-3 w-3" />
                                : <AlertCircle className="h-3 w-3" />}
                              {words(r.match_status)}
                            </span>
                          </td>
                          <td className="px-3 py-2.5">
                            {isEditing
                              ? <div className="flex items-center gap-1">
                                  <button onClick={() => save.mutate()} disabled={save.isPending}
                                    className="px-2 py-0.5 rounded text-[10px] font-semibold text-white"
                                    style={{ background: '#2F6B4F' }}>Save</button>
                                  <button onClick={() => setEditId(null)}
                                    className="px-2 py-0.5 rounded text-[10px] font-semibold"
                                    style={{ background: G.canvas, color: G.secondary }}>Cancel</button>
                                </div>
                              : canEdit && (
                                  <button onClick={() => startEdit(r)}
                                    className="flex items-center gap-1 px-2 py-0.5 rounded text-[10px] font-semibold"
                                    style={{ background: '#EEF4F2', color: '#3B6B8C' }}>
                                    <Pencil className="h-2.5 w-2.5" />Edit
                                  </button>
                                )}
                          </td>
                        </tr>
                      )
                    })}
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

// ══════════════════════════════════════════════════════════════════════════
// Main Page
// ══════════════════════════════════════════════════════════════════════════
export function GSTPage() {
  const [activeTab, setActiveTab] = useState<MainTab>('overview')

  const { data: returns = [] } = useQuery({
    queryKey: ['gst-returns'],
    queryFn: complianceApi.gstReturns,
  })
  const { data: clients = [] } = useQuery({
    queryKey: ['clients-list'],
    queryFn: () => clientsApi.list().then(r => r.data),
  })

  const { data: registrations = [] } = useQuery({ queryKey: ['gst-registrations'], queryFn: complianceApi.gstRegistrations })
  const qc = useQueryClient()

  return (
    <div className="p-4 md:p-6 max-w-[1400px] mx-auto" style={{ background: G.canvas }}>
      <PageHeader title="GST Module" sub="Goods & Services Tax filings, portal logins and reconciliation">
        <OutlineBtn onClick={() => qc.invalidateQueries()}><RefreshCw className="h-3.5 w-3.5" /></OutlineBtn>
      </PageHeader>

      <div className="mb-5 flex gap-1 p-1 rounded-2xl w-fit"
        style={{ background: G.white, border: `1px solid ${G.border}` }}>
        {MAIN_TABS.map(t => (
          <button key={t.key} onClick={() => setActiveTab(t.key)}
            className={cn('px-5 py-2 rounded-xl text-sm font-semibold transition-all')}
            style={{ background: activeTab === t.key ? '#2B2F33' : 'transparent', color: activeTab === t.key ? '#FFFFFF' : G.secondary }}>
            {t.label}
          </button>
        ))}
      </div>

      {activeTab === 'overview'       && <OverviewTab returns={returns} />}
      {activeTab === 'clients'        && <ClientsTab clients={clients as any[]} />}
      {activeTab === 'returns'        && <ReturnsTab clients={clients as any[]} returns={returns} registrations={registrations} />}
      {activeTab === 'reconciliation' && <ReconciliationTab />}
    </div>
  )
}
