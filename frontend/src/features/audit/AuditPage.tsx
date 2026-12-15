/** Audit — every audit, answer, finding and signature on this page comes from and is saved to the database. */
import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import {
  ChevronRight, Plus, FileText, Download, CheckCircle2, AlertTriangle, Clock, Activity, FileCheck, Folder, Eye,
  PenLine, BarChart2, Shield, Upload, AlertCircle, TrendingUp, RefreshCw, XCircle, CheckSquare, ClipboardList, Star, Settings, ArrowLeft,
} from 'lucide-react'
import { toast } from 'sonner'
import { complianceApi, type AuditDetail, type AuditRow } from '@/shared/api/compliance'
import { ACCEPTED_FILES, documentsApi, errorText } from '@/shared/api/documents'
import { workApi } from '@/shared/api/workcenter'
import { G } from '@/shared/components/GrayKpi'
import { day, dayTime, initials, problem, rupees, saveCsv, words } from '@/shared/format'
import { usePermission } from '@/shared/hooks/usePermission'
import { CHECKLIST, PLANNING, QUESTIONNAIRES, REVIEW, TAX_FORMS } from './auditQuestions'

// ─── Shared parts ───────────────────────────────────────────────────────────
function Badge({ label, color = G.border, text = G.secondary }: { label: string; color?: string; text?: string }) {
  return (
    <span className="inline-flex items-center px-2 py-0.5 rounded-full text-[10px] font-semibold"
      style={{ background: color + '22', color: text, border: `1px solid ${color}44` }}>{label}</span>
  )
}

function SevBadge({ sev }: { sev: string }) {
  const map: Record<string, [string, string]> = {
    critical: ['#B42318', '#FEF2F2'], high: ['#EF4444', '#FEF2F2'], medium: ['#F59E0B', '#FFFBEB'], low: ['#2F6B4F', '#F0FDF4'],
  }
  const [c, bg] = map[sev] ?? [G.muted, G.canvas]
  return <span className="inline-flex items-center px-2 py-0.5 rounded-full text-[10px] font-bold"
    style={{ background: bg, color: c, border: `1px solid ${c}33` }}>{words(sev)}</span>
}

function Pct({ value }: { value: number }) {
  const color = value === 100 ? '#2F6B4F' : value >= 60 ? G.accent : value >= 30 ? '#F59E0B' : '#EF4444'
  return (
    <div className="flex items-center gap-1.5">
      <div className="relative w-16 h-1.5 rounded-full" style={{ background: G.border }}>
        <div className="absolute inset-y-0 left-0 rounded-full" style={{ width: `${value}%`, background: color }} />
      </div>
      <span className="text-[10px] font-bold tabular-nums" style={{ color }}>{value}%</span>
    </div>
  )
}

function MiniAvatar({ initials, color, size = 6 }: { initials: string; color: string; size?: number }) {
  return (
    <div className={`flex h-${size} w-${size} shrink-0 items-center justify-center rounded-full text-[9px] font-bold text-white`}
      style={{ background: color }}>{initials}</div>
  )
}

function InnerTabs({ tabs, active, onChange }: { tabs: string[]; active: string; onChange: (t: string) => void }) {
  return (
    <div className="flex gap-1 mb-4 p-1 rounded-xl" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
      {tabs.map(t => (
        <button key={t} onClick={() => onChange(t)}
          className="px-3 py-1.5 rounded-lg text-xs font-semibold transition-all"
          style={{ background: active === t ? G.white : 'transparent', color: active === t ? G.primary : G.secondary,
            boxShadow: active === t ? '0 1px 3px rgba(43,47,51,0.08)' : 'none' }}>
          {t}
        </button>
      ))}
    </div>
  )
}

function FieldRow({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-col gap-0.5">
      <span className="text-[10px] font-bold uppercase tracking-wide" style={{ color: G.muted }}>{label}</span>
      <span className="text-sm font-medium" style={{ color: G.primary }}>{value}</span>
    </div>
  )
}


// ─── Audit types ────────────────────────────────────────────────────────────
const AUDIT_TYPES = [
  'statutory',
  'tax',
  'internal',
  'stock',
  'gst',
  'transfer_pricing',
  'concurrent',
  'special_purpose',
]

const AUDIT_TYPE_META: Record<string, { label: string; icon: typeof FileCheck; desc: string; color: string }> = {
  'statutory': {
    label: 'Statutory Audit',
    icon: FileCheck,
    desc: 'Annual statutory audit under Companies Act with CARO compliance',
    color: '#3D6B5E',
  },
  'tax': {
    label: 'Tax Audit (u/s 44AB)',
    icon: FileText,
    desc: 'Tax audit report u/s 44AB — Forms 3CA, 3CB, 3CD & 3CE',
    color: '#6E7176',
  },
  'internal': {
    label: 'Internal Audit',
    icon: Shield,
    desc: 'Internal controls review and operational risk assessment',
    color: '#2F6B4F',
  },
  'stock': {
    label: 'Stock Audit',
    icon: BarChart2,
    desc: 'Physical stock verification and inventory valuation audit',
    color: '#F59E0B',
  },
  'gst': {
    label: 'GST Audit',
    icon: RefreshCw,
    desc: 'GST compliance audit — returns, ITC reconciliation & filings',
    color: '#0EA5E9',
  },
  'transfer_pricing': {
    label: 'Transfer Pricing Audit',
    icon: TrendingUp,
    desc: 'Related-party transactions and arm\'s-length pricing review',
    color: '#EC4899',
  },
  'concurrent': {
    label: 'Concurrent Audit',
    icon: Activity,
    desc: 'Continuous audit during the financial year for banks & PSUs',
    color: '#6366F1',
  },
  'special_purpose': {
    label: 'Special Purpose Audit',
    icon: Star,
    desc: 'Custom-scope audit for specific regulatory or lender requirements',
    color: '#6E7176',
  },
}

function AuditTypeSelection({
  audits,
  visibleTypes,
  onSelect,
  onToggleVisibility,
  onShowAll,
  showSettings,
  setShowSettings,
}: {
  audits: AuditRow[]
  visibleTypes: Set<string>
  onSelect: (type: string) => void
  onToggleVisibility: (type: string) => void
  onShowAll: () => void
  showSettings: boolean
  setShowSettings: (v: boolean | ((prev: boolean) => boolean)) => void
}) {
  const visibleList = AUDIT_TYPES.filter(t => visibleTypes.has(t))

  return (
    <>
      <div className="flex items-start justify-between mb-6">
        <div>
          <h1 className="text-xl font-bold" style={{ color: G.primary }}>Audit</h1>
          <p className="text-sm mt-0.5" style={{ color: G.secondary }}>
            Select an audit type to open engagements and workflow stages
          </p>
        </div>

        <div className="relative shrink-0">
          <button
            onClick={() => setShowSettings(v => !v)}
            title="Customize visible audit types"
            className="flex items-center gap-1.5 px-3 py-2 rounded-xl transition-all"
            style={{
              background: showSettings ? G.accent + '15' : G.white,
              border: `1px solid ${showSettings ? G.accent : G.border}`,
              color: showSettings ? G.accent : G.secondary,
            }}
          >
            <Settings className="h-3.5 w-3.5" />
            <span className="text-xs font-semibold">Customize</span>
          </button>

          {showSettings && (
            <>
              <div className="fixed inset-0 z-40" onClick={() => setShowSettings(false)} />
              <div
                className="absolute right-0 top-full mt-2 z-50 rounded-2xl shadow-xl"
                style={{ background: G.white, border: `1px solid ${G.border}`, width: 300 }}
              >
                <div className="flex items-center justify-between px-4 py-3" style={{ borderBottom: `1px solid ${G.border}` }}>
                  <div>
                    <p className="text-xs font-bold" style={{ color: G.primary }}>Customize Audit Types</p>
                    <p className="text-[10px]" style={{ color: G.muted }}>Choose which types appear on this page</p>
                  </div>
                  <button
                    onClick={() => setShowSettings(false)}
                    className="flex h-6 w-6 items-center justify-center rounded-lg"
                    style={{ background: G.canvas, color: G.muted }}>
                    <XCircle className="h-3.5 w-3.5" />
                  </button>
                </div>

                <div className="p-2 max-h-72 overflow-y-auto">
                  {AUDIT_TYPES.map(t => {
                    const isOn = visibleTypes.has(t)
                    return (
                      <button
                        key={t}
                        onClick={() => onToggleVisibility(t)}
                        className="w-full flex items-center gap-3 px-3 py-2 rounded-xl transition-all"
                        style={{ background: isOn ? G.accent + '08' : 'transparent' }}
                      >
                        <FileCheck className="h-3.5 w-3.5 shrink-0" style={{ color: isOn ? G.accent : G.muted }} />
                        <span className="flex-1 text-xs font-medium text-left" style={{ color: isOn ? G.primary : G.muted }}>{AUDIT_TYPE_META[t].label}</span>
                        <div className="relative h-4 w-7 rounded-full shrink-0"
                          style={{ background: isOn ? G.accent : G.border }}>
                          <div className="absolute top-0.5 h-3 w-3 rounded-full bg-white shadow transition-all"
                            style={{ left: isOn ? '14px' : '2px' }} />
                        </div>
                      </button>
                    )
                  })}
                </div>

                <div className="flex items-center justify-between px-4 py-2.5" style={{ borderTop: `1px solid ${G.border}` }}>
                  <button
                    onClick={onShowAll}
                    className="text-[11px] font-semibold"
                    style={{ color: G.accent }}>
                    Show All
                  </button>
                  <span className="text-[10px]" style={{ color: G.muted }}>
                    {visibleTypes.size} of {AUDIT_TYPES.length} shown
                  </span>
                </div>
              </div>
            </>
          )}
        </div>
      </div>

      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-4">
        {visibleList.map(t => {
          const meta = AUDIT_TYPE_META[t]
          const Icon = meta.icon
          const count = audits.filter(a => a.type === t).length
          return (
            <button
              key={t}
              onClick={() => onSelect(t)}
              className="rounded-2xl p-5 text-left transition-all group"
              style={{
                background: G.white,
                border: `1px solid ${G.border}`,
                boxShadow: '0 1px 3px 0 rgba(43,47,51,0.06)',
              }}
              onMouseEnter={e => {
                ;(e.currentTarget as HTMLElement).style.borderColor = meta.color + '66'
                ;(e.currentTarget as HTMLElement).style.boxShadow = '0 4px 16px 0 rgba(43,47,51,0.10)'
              }}
              onMouseLeave={e => {
                ;(e.currentTarget as HTMLElement).style.borderColor = G.border
                ;(e.currentTarget as HTMLElement).style.boxShadow = '0 1px 3px 0 rgba(43,47,51,0.06)'
              }}
            >
              <div className="flex items-start justify-between mb-4">
                <div
                  className="flex h-10 w-10 items-center justify-center rounded-xl"
                  style={{ background: meta.color + '14', border: `1px solid ${meta.color}33` }}
                >
                  <Icon className="h-5 w-5" style={{ color: meta.color }} />
                </div>
                <ChevronRight className="h-4 w-4 opacity-0 group-hover:opacity-100 transition-opacity" style={{ color: G.muted }} />
              </div>
              <p className="text-2xl font-bold leading-none mb-1.5 tabular-nums" style={{ color: G.primary }}>
                {count}
              </p>
              <p className="text-sm font-bold mb-1" style={{ color: G.primary }}>{meta.label}</p>
              <p className="text-[11px] leading-snug" style={{ color: G.secondary }}>{meta.desc}</p>
              <p className="text-[10px] mt-2 font-semibold" style={{ color: G.muted }}>
                {count === 1 ? '1 audit' : `${count} audits`}
              </p>
            </button>
          )
        })}
      </div>
    </>
  )
}

const TABS = [
  { id: 'preliminary',    label: 'Preliminary Audit',     icon: ClipboardList },
  { id: 'clauses',        label: 'Clauses',               icon: BarChart2     },
  { id: 'tax_forms',      label: 'Tax Audit Forms',       icon: FileCheck     },
  { id: 'reconciliation', label: 'Reconciliation',        icon: RefreshCw     },
  { id: 'documentation',  label: 'Docs & Working Papers', icon: FileText      },
  { id: 'checklist',      label: 'Audit Checklist',       icon: CheckSquare   },
  { id: 'observations',   label: 'Observations',          icon: AlertCircle   },
  { id: 'review',         label: 'Review',                icon: Eye           },
  { id: 'signoff',        label: 'Sign-Off',              icon: PenLine       },
]
const tabsFor = (type: string) => TABS.filter(t => t.id !== 'tax_forms' || type === 'tax')
  .map(t => t.id === 'clauses' && type === 'statutory' ? { ...t, label: 'CARO 2020' } : t.id === 'clauses' && type === 'tax' ? { ...t, label: 'Form 3CD' } : t)
const YEARS = ['2024-25', '2025-26', '2026-27']
const EXTRA = Object.keys(QUESTIONNAIRES).concat('Planning', 'Review', 'CARO', Object.keys(TAX_FORMS))

// ─── Small form parts ───────────────────────────────────────────────────────
const box: React.CSSProperties = { border: `1px solid ${G.border}`, background: G.white, color: G.primary }
const inputClass = 'w-full rounded-lg px-2.5 py-1.5 text-xs outline-none disabled:opacity-60'
const Empty = ({ text }: { text: string }) => <p className="rounded-xl p-6 text-center text-xs" style={{ background: G.canvas, color: G.muted }}>{text}</p>
const SmallBtn = ({ children, onClick, strong, disabled }: { children: React.ReactNode; onClick: () => void; strong?: boolean; disabled?: boolean }) => (
  <button type="button" disabled={disabled} onClick={onClick} className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-semibold disabled:opacity-50"
    style={strong ? { background: G.accent, color: '#fff', border: '1px solid transparent' } : { background: G.canvas, color: G.secondary, border: `1px solid ${G.border}` }}>{children}</button>
)
function Select({ value, onChange, options, disabled, label }: { value: string; onChange: (v: string) => void; options: (string | [string, string])[]; disabled?: boolean; label: string }) {
  return (
    <select aria-label={label} disabled={disabled} value={value} onChange={e => onChange(e.target.value)} className={inputClass} style={box}>
      {options.map(o => { const [v, l] = typeof o === 'string' ? [o, words(o)] : o; return <option key={v} value={v}>{l}</option> })}
    </select>
  )
}
/** A text box that saves when you leave it. */
function SavedText({ value, onSave, disabled, label, type = 'text' }: { value: string; onSave: (v: string) => void; disabled?: boolean; label: string; type?: string }) {
  return <input key={value} type={type} aria-label={label} placeholder={disabled ? '' : label} disabled={disabled} defaultValue={value} className={inputClass} style={box}
    onBlur={e => { const v = e.target.value.trim(); if (v !== value) onSave(v) }} onKeyDown={e => e.key === 'Enter' && (e.target as HTMLInputElement).blur()} />
}

type F = { key: string; label: string; type?: string; options?: (string | [string, string])[]; optional?: boolean; first?: string }
function AddForm({ button, fields, onSave, start = false, onClose }: { button: string; fields: F[]; onSave: (v: Record<string, string>) => Promise<unknown>; start?: boolean; onClose?: () => void }) {
  const blank = Object.fromEntries(fields.map(f => [f.key, f.first ?? '']))
  const [open, setOpen] = useState(start)
  const [v, setV] = useState<Record<string, string>>(blank)
  const [busy, setBusy] = useState(false)
  const close = () => { setOpen(false); setV(blank); onClose?.() }
  if (!open) return <SmallBtn onClick={() => setOpen(true)}><Plus className="h-3.5 w-3.5" />{button}</SmallBtn>
  return (
    <div className="rounded-xl p-4 w-full" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
        {fields.map(f => (
          <label key={f.key} className="flex flex-col gap-1 text-[10px] font-bold uppercase tracking-wide" style={{ color: G.muted }}>{f.label}{f.optional ? ' (optional)' : ''}
            {f.options ? <Select label={f.label} value={v[f.key]} onChange={x => setV(o => ({ ...o, [f.key]: x }))} options={f.first ? f.options : [['', '— Select —'], ...f.options]} />
              : <input type={f.type ?? 'text'} value={v[f.key]} onChange={e => setV(o => ({ ...o, [f.key]: e.target.value }))} className={inputClass + ' font-normal normal-case'} style={box} />}
          </label>
        ))}
      </div>
      <div className="flex gap-2 mt-3">
        <SmallBtn strong disabled={busy || fields.some(f => !f.optional && !v[f.key].trim())} onClick={async () => {
          setBusy(true)
          try { await onSave(Object.fromEntries(Object.entries(v).filter(([, x]) => x.trim()).map(([k, x]) => [k, x.trim()]))); close() } catch { /* the message is already on the screen */ } finally { setBusy(false) }
        }}>{busy ? 'Saving…' : 'Save'}</SmallBtn>
        <SmallBtn onClick={close}>Cancel</SmallBtn>
      </div>
    </div>
  )
}

function Table({ head, children }: { head: string[]; children: React.ReactNode }) {
  return (
    <div className="overflow-x-auto rounded-xl" style={{ border: `1px solid ${G.border}` }}>
      <table className="w-full text-xs border-collapse">
        <thead><tr style={{ background: G.canvas }}>{head.map(h => <th key={h} className="text-left px-3 py-2 font-semibold whitespace-nowrap" style={{ color: G.secondary, borderBottom: `1px solid ${G.border}` }}>{h}</th>)}</tr></thead>
        <tbody>{children}</tbody>
      </table>
    </div>
  )
}
const Row = ({ cells }: { cells: React.ReactNode[] }) => <tr style={{ borderBottom: `1px solid ${G.border}` }}>{cells.map((c, i) => <td key={i} className="px-3 py-2 align-middle" style={{ color: G.primary }}>{c}</td>)}</tr>

// ─── What every tab receives ────────────────────────────────────────────────
interface Tab { a: AuditDetail; locked: boolean; save: (fn: () => Promise<AuditDetail>, text?: string) => Promise<AuditDetail> }

const answerOf = (a: AuditDetail, section: string, question: string) => a.answers.find(x => x.section === section && x.question === question)
const yesNo = (v: string) => /^(yes|no|n\/a)$/i.test(v) ? (v.toLowerCase() === 'n/a' ? 'N/A' : words(v.toLowerCase())) : v

/** Questions with an answer, proof, place and remark. Each change is saved at once. */
function Questions({ a, locked, save, section, questions, canAdd }: Tab & { section: string; questions: string[]; canAdd?: boolean }) {
  const own = a.answers.filter(x => x.section === section && !questions.includes(x.question))
  const rows = [...questions.map(q => ({ q, type: 'yes_no_na' })), ...own.map(x => ({ q: x.question, type: x.type }))]
  return (
    <div className="space-y-3">
      <Table head={['No.', 'Question', 'Answer', 'Documentation', 'Location', 'Remarks']}>
        {rows.map(({ q, type }, i) => {
          const x = answerOf(a, section, q)
          const now = { answer: yesNo(x?.answer ?? ''), documentation: x?.documentation ?? '', location: x?.location ?? '', remarks: x?.remarks ?? '' }
          const put = (b: Partial<typeof now>) => void save(() => complianceApi.saveAnswer(a.id, { section, question: q, type: x?.type ?? type, ...now, ...b })).catch(() => {})
          const text = !type.startsWith('yes_no')
          return <Row key={q} cells={[i + 1, <span className="block min-w-[240px]">{q}</span>,
            text ? <SavedText label="Answer" value={now.answer} disabled={locked} onSave={answer => put({ answer })} />
              : <div className="w-20"><Select label="Answer" value={now.answer} disabled={locked} onChange={answer => put({ answer })} options={[['', '—'], 'Yes', 'No', ['N/A', 'N/A']]} /></div>,
            <div className="w-24"><Select label="Documentation" value={now.documentation} disabled={locked} onChange={documentation => put({ documentation })} options={[['', '—'], 'Obtained', 'Pending', ['N/A', 'N/A']]} /></div>,
            <div className="w-28"><SavedText label="Location" value={now.location} disabled={locked} onSave={location => put({ location })} /></div>,
            <div className="min-w-[140px]"><SavedText label="Remarks" value={now.remarks} disabled={locked} onSave={remarks => put({ remarks })} /></div>]} />
        })}
      </Table>
      {canAdd && !locked && <AddForm button="Add a question" fields={[{ key: 'question', label: 'Question' }, { key: 'type', label: 'Answer type', first: 'yes_no_na', options: [['yes_no_na', 'Yes / No / N/A'], ['text', 'Text']] }]}
        onSave={v => save(() => complianceApi.saveAnswer(a.id, { section, question: v.question, type: v.type, answer: '' }), 'Question added')} />}
    </div>
  )
}

/** A tick list. A tick is saved as the answer "Yes". */
function Ticks({ a, locked, save, section, items }: Tab & { section: string; items: string[] }) {
  return (
    <ul className="space-y-2">
      {items.map(q => {
        const x = answerOf(a, section, q), on = x?.answer?.toLowerCase() === 'yes'
        return (
          <li key={q}><label className="flex items-center gap-3 text-sm cursor-pointer" style={{ color: on ? G.secondary : G.primary }}>
            <input type="checkbox" checked={on} disabled={locked} onChange={e => { const answer = e.target.checked ? 'Yes' : ''; void save(() => complianceApi.saveAnswer(a.id, { section, question: q, answer })).catch(() => {}) }} />
            {q}{on && x?.answered_by && <span className="text-[10px]" style={{ color: G.muted }}>{x.answered_by}, {day(x.responded_at)}</span>}
          </label></li>
        )
      })}
    </ul>
  )
}

const team = (a: AuditRow) => ([['Partner', a.partner, '#3D6B5E'], ['Manager', a.manager, '#2F6B4F'], ['Auditor', a.auditor, '#F59E0B']] as const).filter(t => t[1]).map(([role, name, color]) => ({ role, name: name!, color }))

// ─── Preliminary ────────────────────────────────────────────────────────────
function Planning(t: Tab) {
  const { a, locked, save } = t
  const { isAdmin } = usePermission()
  const [sub, setSub] = useState('Details')
  const fixed = locked || !isAdmin()
  const { data: board } = useQuery({ queryKey: ['workcenter'], queryFn: workApi.board })
  const people = board?.team ?? []
  const put = (b: Record<string, string | null>) => void save(() => complianceApi.updateAudit(a.id, b), 'Plan saved').catch(() => {})
  return (
    <>
      <InnerTabs tabs={['Details', 'Materiality', 'Team', 'Checklist', 'Stages']} active={sub} onChange={setSub} />
      {sub === 'Details' && (
        <div className="grid grid-cols-2 md:grid-cols-3 gap-4">
          <FieldRow label="Client" value={a.client} /><FieldRow label="Audit code" value={a.audit_code} /><FieldRow label="Audit type" value={AUDIT_TYPE_META[a.type]?.label ?? words(a.type)} />
          <FieldRow label="Financial year" value={a.financial_year} /><FieldRow label="Audit period" value={`${day(a.audit_period_from)} – ${day(a.audit_period_to)}`} /><FieldRow label="Status" value={words(a.status)} />
          <FieldRow label="PAN" value={a.pan ?? '—'} /><FieldRow label="GSTIN" value={a.gstin ?? '—'} /><FieldRow label="CIN" value={a.cin ?? '—'} />
          <div><p className="text-[10px] font-bold uppercase tracking-wide mb-1" style={{ color: G.muted }}>Due date</p><SavedText label="Due date" type="date" value={a.due_date ?? ''} disabled={fixed} onSave={v => put({ target_completion_date: v || null })} /></div>
        </div>
      )}
      {sub === 'Materiality' && (
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
          {([['materiality_overall', 'Overall materiality'], ['materiality_performance', 'Performance materiality'], ['materiality_trivial', 'Trivial threshold']] as const).map(([k, label]) => (
            <div key={k} className="rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
              <p className="text-[10px] font-bold uppercase tracking-wide mb-1" style={{ color: G.muted }}>{label}</p>
              <p className="text-xl font-bold mb-2" style={{ color: G.primary }}>{rupees(a[k])}</p>
              {!fixed && <SavedText label={label} type="number" value={a[k] == null ? '' : String(Number(a[k]))} onSave={v => put({ [k]: v || null })} />}
            </div>
          ))}
        </div>
      )}
      {sub === 'Team' && (
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
          <div className="rounded-xl p-3" style={{ background: G.canvas }}><FieldRow label="Partner" value={a.partner ?? '—'} /></div>
          <div className="rounded-xl p-3" style={{ background: G.canvas }}><p className="text-[10px] font-bold uppercase tracking-wide mb-1" style={{ color: G.muted }}>Manager</p>
            <Select label="Manager" disabled={fixed} value={a.assigned_manager_id ?? ''} onChange={v => put({ assigned_manager_id: v || null })} options={[['', '—'], ...people.filter(p => p.is_ca).map(p => [p.id, p.name] as [string, string])]} /></div>
          <div className="rounded-xl p-3" style={{ background: G.canvas }}><p className="text-[10px] font-bold uppercase tracking-wide mb-1" style={{ color: G.muted }}>Auditor</p>
            <Select label="Auditor" disabled={fixed} value={a.assigned_auditor_id ?? ''} onChange={v => put({ assigned_auditor_id: v || null })} options={[['', '—'], ...people.map(p => [p.id, p.name] as [string, string])]} /></div>
        </div>
      )}
      {sub === 'Checklist' && <Ticks {...t} section="Planning" items={PLANNING} />}
      {sub === 'Stages' && (
        <Table head={['Stage', 'Status']}>
          {a.stages.map(s => <Row key={s.id} cells={[s.name, <div className="w-40"><Select label={s.name} disabled={locked} value={s.status} options={['not_started', 'in_progress', 'completed', ['na', 'Not applicable']]}
            onChange={v => void save(() => complianceApi.setStage(a.id, s.id, v), 'Stage saved').catch(() => {})} /></div>]} />)}
        </Table>
      )}
    </>
  )
}

function Risks({ a, locked, save }: Tab) {
  const scale: [string, string][] = [['1', '1 — Very low'], ['2', '2 — Low'], ['3', '3 — Medium'], ['4', '4 — High'], ['5', '5 — Very high']]
  return (
    <div className="space-y-3">
      {a.risks.length === 0 ? <Empty text="No risk recorded yet" /> : (
        <Table head={['Area', 'Likelihood', 'Impact', 'Score', 'Overall', 'Comment']}>
          {a.risks.map(r => <Row key={r.id} cells={[r.area, r.likelihood ?? '—', r.impact ?? '—', r.score == null ? '—' : Number(r.score), <SevBadge sev={r.overall_risk} />, r.comment || '—']} />)}
        </Table>
      )}
      {!locked && <AddForm button="Add a risk" fields={[{ key: 'area', label: 'Area' }, { key: 'likelihood', label: 'Likelihood', options: scale }, { key: 'impact', label: 'Impact', options: scale }, { key: 'comment', label: 'Comment', optional: true }]}
        onSave={v => save(() => complianceApi.addRisk(a.id, { area: v.area, likelihood: Number(v.likelihood), impact: Number(v.impact), comment: v.comment }), 'Risk saved')} />}
    </div>
  )
}

function Questionnaires(t: Tab) {
  const [sub, setSub] = useState(Object.keys(QUESTIONNAIRES)[0])
  const { a, locked, save } = t
  return (
    <>
      <InnerTabs tabs={Object.keys(QUESTIONNAIRES)} active={sub} onChange={setSub} />
      <div className="space-y-3">
        {QUESTIONNAIRES[sub].map(q => {
          const x = answerOf(a, sub, q)
          return (
            <div key={sub + q} className="rounded-xl p-4" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
              <div className="flex items-start justify-between gap-3 mb-2"><p className="text-sm font-medium" style={{ color: G.primary }}>{q}</p>
                <Badge label={x?.answer ? 'Answered' : 'Pending'} color={x?.answer ? '#2F6B4F' : '#F59E0B'} text={x?.answer ? '#2F6B4F' : '#92400E'} /></div>
              <SavedText label="Enter response…" value={x?.answer ?? ''} disabled={locked} onSave={answer => void save(() => complianceApi.saveAnswer(a.id, { section: sub, question: q, type: 'text', answer }), 'Answer saved').catch(() => {})} />
            </div>
          )
        })}
      </div>
    </>
  )
}

function ManagementResponses({ a, locked, save }: Tab) {
  if (!a.observations.length) return <Empty text="No observation to respond to" />
  return (
    <div className="space-y-3">
      {a.observations.map(o => (
        <div key={o.id} className="rounded-xl p-4" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
          <div className="flex items-center gap-2 mb-2"><span className="font-mono text-[10px]" style={{ color: G.muted }}>{o.no}</span><p className="flex-1 text-sm font-medium" style={{ color: G.primary }}>{o.title}</p><SevBadge sev={o.severity} /></div>
          <SavedText label="Management response" value={o.response} disabled={locked} onSave={response => void save(() => complianceApi.updateObservation(a.id, o.id, { response }), 'Response saved').catch(() => {})} />
        </div>
      ))}
    </div>
  )
}

function Preliminary(t: Tab) {
  const [sub, setSub] = useState('Planning')
  return (
    <>
      <InnerTabs tabs={['Planning', 'Risk Assessment', 'Questionnaires', 'Management Response']} active={sub} onChange={setSub} />
      {sub === 'Planning' && <Planning {...t} />}
      {sub === 'Risk Assessment' && <Risks {...t} />}
      {sub === 'Questionnaires' && <Questionnaires {...t} />}
      {sub === 'Management Response' && <ManagementResponses {...t} />}
    </>
  )
}

// ─── Clauses (CARO 2020 / Form 3CD) ─────────────────────────────────────────
function Clauses(t: Tab) {
  const { a, locked, save } = t
  const applies = answerOf(a, 'CARO', 'Is CARO 2020 applicable to this company?')
  return (
    <div className="space-y-4">
      {a.type === 'statutory' && <Questions {...t} section="CARO" questions={['Is CARO 2020 applicable to this company?']} />}
      {applies?.answer?.toLowerCase() === 'no' ? <Empty text={`CARO 2020 does not apply to this audit${applies.remarks ? ` — ${applies.remarks}` : ''}`} /> : <>
        {a.clauses.length === 0 ? <Empty text="No clause added yet" /> : (
          <Table head={['Clause', 'Title', 'Risk', 'Status', 'Evidence', 'Observations', 'Comment']}>
            {a.clauses.map(c => <Row key={c.id} cells={[<span className="font-mono font-semibold whitespace-nowrap">{c.no}</span>, <span className="block min-w-[200px]">{c.title}</span>, c.risk ? <SevBadge sev={c.risk} /> : '—',
              <div className="w-32"><Select label="Status" disabled={locked} value={c.status} options={['pending', 'in_progress', 'completed', 'not_applicable']} onChange={status => void save(() => complianceApi.updateClause(a.id, c.id, { status }), 'Clause saved').catch(() => {})} /></div>,
              c.evidence, c.observations, <div className="min-w-[180px]"><SavedText label="Comment" value={c.comment ?? ''} disabled={locked} onSave={comment => void save(() => complianceApi.updateClause(a.id, c.id, { comment }), 'Comment saved').catch(() => {})} /></div>]} />)}
          </Table>
        )}
        {!locked && <AddForm button="Add a clause" fields={[{ key: 'no', label: 'Clause number' }, { key: 'title', label: 'Title' }, { key: 'risk', label: 'Risk', first: 'medium', options: ['low', 'medium', 'high'] }]}
          onSave={v => save(() => complianceApi.addClause(a.id, { no: v.no, title: v.title, risk: v.risk }), 'Clause added')} />}
        <p className="text-[11px]" style={{ color: G.muted }}>The first list is only a starting point. Check it against the current law and add the clauses that are missing.</p>
      </>}
    </div>
  )
}

function TaxForms(t: Tab) {
  const [form, setForm] = useState(Object.keys(TAX_FORMS)[0])
  return (
    <>
      <InnerTabs tabs={Object.keys(TAX_FORMS)} active={form} onChange={setForm} />
      <p className="text-xs mb-3" style={{ color: G.secondary }}>{TAX_FORMS[form].about}. The clauses of Form 3CD are in their own tab.</p>
      <Questions key={form} {...t} section={form} questions={TAX_FORMS[form].questions} canAdd />
    </>
  )
}

// ─── Reconciliation ─────────────────────────────────────────────────────────
function Reconciliation({ a }: Tab) {
  const [sub, setSub] = useState('GST')
  const gst = useQuery({ queryKey: ['gst-recon'], queryFn: complianceApi.gstRecon })
  const tds = useQuery({ queryKey: ['tds-recon'], queryFn: complianceApi.tdsRecon })
  const filings = useQuery({ queryKey: ['client-filings', a.client_id], queryFn: () => complianceApi.clientFilings(a.client_id) })
  const g = (gst.data ?? []).filter(r => r.client_id === a.client_id), d = (tds.data ?? []).filter(r => r.client_id === a.client_id)
  const returns = (sub === 'GST' ? filings.data?.gst : filings.data?.tds)?.filter(r => r.financial_year === a.financial_year) ?? []
  return (
    <>
      <InnerTabs tabs={['GST', 'TDS']} active={sub} onChange={setSub} />
      <p className="text-xs font-semibold mb-2" style={{ color: G.primary }}>Returns for {a.financial_year}</p>
      {returns.length === 0 ? <Empty text="No return for this year" /> : (
        <Table head={['Return', 'Period', 'Due', 'Filed', 'Status']}>{returns.map(r => <Row key={r.id} cells={[r.return_type, 'period' in r ? r.period : r.quarter, day(r.due_date), day(r.filed_date), words(r.status)]} />)}</Table>
      )}
      <p className="text-xs font-semibold mt-5 mb-2" style={{ color: G.primary }}>Differences found</p>
      {sub === 'GST' && (g.length === 0 ? <Empty text="No GST comparison saved for this client" /> : g.map(r => (
        <div key={r.id} className="mb-4"><p className="text-[11px] mb-1" style={{ color: G.muted }}>{words(r.recon_type)} · {r.financial_year} · {r.items.length} records</p>
          <Table head={['Invoice', 'Party', 'Books', 'Portal', 'Difference', 'Status']}>{r.items.filter(i => i.match_status !== 'matched').map(i => <Row key={i.item_id} cells={[i.invoice_no ?? '—', i.party_name ?? '—', rupees(i.books_amount), rupees(i.portal_amount), rupees(i.difference), words(i.match_status)]} />)}</Table></div>)))}
      {sub === 'TDS' && (d.length === 0 ? <Empty text="No TDS comparison saved for this client" /> : d.map(r => (
        <div key={r.id} className="mb-4"><p className="text-[11px] mb-1" style={{ color: G.muted }}>{words(r.recon_type)} · {r.financial_year} · {r.items.length} records</p>
          <Table head={['Voucher', 'Party', 'TDS books', 'TDS challan', 'AIS / 26AS', 'Status']}>{r.items.filter(i => i.match_status !== 'matched').map(i => <Row key={i.item_id} cells={[i.voucher_no ?? '—', i.party_name ?? '—', rupees(i.tds_books), rupees(i.tds_challan), rupees(i.tds_ais), words(i.match_status)]} />)}</Table></div>)))}
    </>
  )
}

// ─── Documents and working papers ───────────────────────────────────────────
function Documentation({ a, locked, save }: Tab) {
  const [sub, setSub] = useState('Documents')
  const { isAdmin } = usePermission()
  const file = useRef<HTMLInputElement>(null)
  const [target, setTarget] = useState<{ kind: 'document' | 'paper'; id: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const pick = (kind: 'document' | 'paper', id: string) => { setTarget({ kind, id }); file.current?.click() }
  async function send(e: React.ChangeEvent<HTMLInputElement>) {
    const f = e.target.files?.[0]; e.target.value = ''
    if (!f || !target) return
    setBusy(true)
    let doc
    try { doc = await documentsApi.upload(f, { client_id: a.client_id, document_type: 'Audit', financial_year: a.financial_year }) } catch (err) { toast.error(errorText(err)); setBusy(false); return }
    await save(() => target.kind === 'document' ? complianceApi.receiveDocument(a.id, target.id, doc.id) : complianceApi.updatePaper(a.id, target.id, { document_id: doc.id }), `“${f.name}” saved`).catch(() => {})
    setBusy(false)
  }
  const open = (id: string) => documentsApi.download(id).catch(err => toast.error(errorText(err)))
  return (
    <>
      <input ref={file} type="file" accept={ACCEPTED_FILES} className="hidden" onChange={send} />
      <InnerTabs tabs={['Documents', 'Working Papers']} active={sub} onChange={setSub} />
      {sub === 'Documents' && <div className="space-y-3">
        {a.documents.length === 0 ? <Empty text="No document asked for yet" /> : (
          <Table head={['Document', 'Request', 'Asked by', 'Due', 'Status', '']}>
            {a.documents.map(d => <Row key={d.id} cells={[d.name, d.request, d.contact ?? '—', day(d.due_date), <Badge label={d.received ? 'Received' : 'Pending'} color={d.received ? '#2F6B4F' : '#F59E0B'} text={d.received ? '#2F6B4F' : '#92400E'} />,
              d.document_id ? <SmallBtn onClick={() => open(d.document_id!)}><Download className="h-3.5 w-3.5" />Download</SmallBtn> : locked ? '—' : <SmallBtn disabled={busy} onClick={() => pick('document', d.id)}><Upload className="h-3.5 w-3.5" />{busy ? 'Uploading…' : 'Upload'}</SmallBtn>]} />)}
          </Table>
        )}
        {!locked && <AddForm button="Ask for a document" fields={[{ key: 'name', label: 'Document' }, { key: 'due', label: 'Due date', type: 'date', optional: true }]} onSave={v => save(() => complianceApi.askDocument(a.id, { name: v.name, due: v.due }), 'Request saved. The client can see it in their documents.')} />}
      </div>}
      {sub === 'Working Papers' && <div className="space-y-3">
        {a.papers.length === 0 ? <Empty text="No working paper yet" /> : (
          <Table head={['Ref.', 'Title', 'Prepared by', 'Reviewed by', 'Status', 'File']}>
            {a.papers.map(p => <Row key={p.id} cells={[<span className="font-mono">{p.ref ?? '—'}</span>, p.title, p.preparer ?? '—', p.reviewer ?? '—',
              <div className="w-28"><Select label="Status" disabled={locked} value={p.status} options={[...new Set([p.status, 'draft', 'in_review', ...(isAdmin() ? ['approved'] : [])])]} onChange={status => void save(() => complianceApi.updatePaper(a.id, p.id, { status }), 'Working paper saved').catch(() => {})} /></div>,
              <div className="flex gap-2">{p.document_id && <SmallBtn onClick={() => open(p.document_id!)}><Download className="h-3.5 w-3.5" />Download</SmallBtn>}{!locked && <SmallBtn disabled={busy} onClick={() => pick('paper', p.id)}><Upload className="h-3.5 w-3.5" />{p.document_id ? 'New file' : 'Upload'}</SmallBtn>}</div>]} />)}
          </Table>
        )}
        {!locked && <AddForm button="Add a working paper" fields={[{ key: 'title', label: 'Title' }, { key: 'description', label: 'Description', optional: true }]} onSave={v => save(() => complianceApi.addPaper(a.id, { title: v.title, description: v.description }), 'Working paper added')} />}
      </div>}
    </>
  )
}

function Checklist(t: Tab) {
  const more = [...new Set(t.a.answers.map(x => x.section))].filter(s => !(s in CHECKLIST) && !EXTRA.includes(s))
  return (
    <div className="space-y-6">
      {[...Object.keys(CHECKLIST), ...more].map((s, i) => (
        <div key={s}><p className="text-sm font-bold mb-2" style={{ color: G.primary }}>{i + 1}. {s}</p><Questions {...t} section={s} questions={CHECKLIST[s] ?? []} canAdd /></div>
      ))}
    </div>
  )
}

// ─── Observations, review, sign-off ─────────────────────────────────────────
function Observations({ a, locked, save }: Tab) {
  return (
    <div className="space-y-3">
      {!locked && <AddForm button="New observation" onSave={v => save(() => complianceApi.addObservation(a.id, v as any), 'Observation saved')}
        fields={[{ key: 'title', label: 'Title' }, { key: 'description', label: 'Details', optional: true }, { key: 'severity', label: 'Severity', first: 'medium', options: ['low', 'medium', 'high', 'critical'] }, { key: 'area', label: 'Area', optional: true },
          { key: 'clause_id', label: 'Clause', optional: true, options: a.clauses.map(c => [c.id, `${c.no} ${c.title}`]) }, { key: 'due', label: 'Due date', type: 'date', optional: true }]} />}
      {a.observations.length === 0 && <Empty text="No observation yet" />}
      {a.observations.map(o => (
        <div key={o.id} className="rounded-xl p-4" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
          <div className="flex flex-wrap items-center gap-2 mb-1">
            <span className="font-mono text-[10px]" style={{ color: G.muted }}>{o.no}</span><p className="flex-1 text-sm font-semibold" style={{ color: G.primary }}>{o.title}</p><SevBadge sev={o.severity} />
            <div className="w-36"><Select label="Status" disabled={locked} value={o.status} options={['open', ['mgmt_pending', 'Waiting for management'], 'under_review', 'resolved']} onChange={status => void save(() => complianceApi.updateObservation(a.id, o.id, { status }), 'Observation saved').catch(() => {})} /></div>
          </div>
          {o.description !== o.title && <p className="text-xs mb-2" style={{ color: G.secondary }}>{o.description}</p>}
          <p className="text-[11px] mb-2" style={{ color: G.muted }}>{[o.area, o.owner, o.due && `Due ${day(o.due)}`].filter(Boolean).join(' · ')}</p>
          <SavedText label="Management response" value={o.response} disabled={locked} onSave={response => void save(() => complianceApi.updateObservation(a.id, o.id, { response }), 'Response saved').catch(() => {})} />
        </div>
      ))}
    </div>
  )
}

function waiting(a: AuditDetail) {
  const n = (count: number, text: string) => count ? [`${count} ${text}`] : []
  return [...n(a.observations.filter(o => o.status !== 'resolved').length, 'observation(s) not resolved'), ...n(a.papers.filter(p => !['approved', 'completed'].includes(p.status)).length, 'working paper(s) not approved'),
    ...n(a.clauses.filter(c => !['completed', 'not_applicable'].includes(c.status)).length, 'clause(s) not finished'), ...n(a.documents.filter(d => !d.received).length, 'document(s) not received')]
}

function Review(t: Tab) {
  const left = waiting(t.a)
  return (
    <div className="space-y-4">
      {left.length > 0 && <div className="rounded-xl p-4" style={{ background: '#FFFBEB', border: '1px solid #FCD34D66' }}>
        <div className="flex items-center gap-2 mb-1"><AlertTriangle className="h-4 w-4" style={{ color: '#F59E0B' }} /><p className="text-sm font-semibold" style={{ color: '#92400E' }}>Still to do</p></div>
        <ul className="text-xs space-y-1 pl-6 list-disc" style={{ color: '#78350F' }}>{left.map(x => <li key={x}>{x}</li>)}</ul>
      </div>}
      <Ticks {...t} section="Review" items={t.a.type === 'statutory' ? REVIEW : REVIEW.filter(r => !r.startsWith('CARO'))} />
    </div>
  )
}

function SignOff({ a, locked, save }: Tab) {
  const { user } = usePermission()
  const [note, setNote] = useState('')
  const me = String(user?.id ?? '')
  const levels = [['auditor', 'Auditor', a.auditor, a.assigned_auditor_id], ['manager', 'Manager', a.manager, a.assigned_manager_id], ['partner', 'Partner', a.partner, a.assigned_partner_id]] as const
  const mine = [levels[2], levels[1], levels[0]].find(l => l[3] === me)
  const canSign = !locked && mine && !a.sign_offs.some(s => s.level === mine[0])
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
        {levels.map(([level, label, name]) => {
          const s = a.sign_offs.find(x => x.level === level)
          return (
            <div key={level} className="rounded-xl p-4" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
              <p className="text-[10px] font-bold uppercase tracking-wide mb-2" style={{ color: G.muted }}>{label}</p>
              <p className="text-sm font-semibold mb-1" style={{ color: G.primary }}>{s?.name ?? name ?? '—'}</p>
              <Badge label={s ? `Signed ${dayTime(s.signed_at)}` : 'Not signed'} color={s ? '#2F6B4F' : '#F59E0B'} text={s ? '#2F6B4F' : '#92400E'} />
              {s?.comments && <p className="text-xs mt-2" style={{ color: G.secondary }}>{s.comments}</p>}
            </div>
          )
        })}
      </div>
      {canSign && <div className="flex gap-2"><input value={note} onChange={e => setNote(e.target.value)} placeholder="Comment (optional)" aria-label="Comment" className={inputClass} style={box} />
        <SmallBtn strong onClick={() => window.confirm(`Sign this audit as ${mine[1].toLowerCase()}? A signature cannot be taken back.`) && void save(() => complianceApi.signOff(a.id, note || undefined), 'Audit signed').catch(() => {})}><PenLine className="h-3.5 w-3.5" />Sign</SmallBtn></div>}
      <p className="text-xs" style={{ color: G.muted }}>The audit can be completed after the manager signs.</p>
    </div>
  )
}

// ─── Right side ─────────────────────────────────────────────────────────────
function Summary({ a }: { a: AuditDetail }) {
  const card = 'rounded-2xl p-4', st = { background: G.white, border: `1px solid ${G.border}` }
  const open = a.observations.filter(o => o.status !== 'resolved')
  const due = [...open.filter(o => o.due).map(o => ({ text: o.title, date: o.due! })), ...a.documents.filter(d => !d.received && d.due_date).map(d => ({ text: d.name, date: d.due_date! }))].sort((x, y) => x.date.localeCompare(y.date)).slice(0, 5)
  const today = new Date().toLocaleDateString('en-CA')
  return (
    <div className="space-y-3">
      <div className={card} style={st}>
        <p className="text-xs font-bold mb-2" style={{ color: G.primary }}>Audit health</p>
        <p className="text-3xl font-bold mb-2" style={{ color: a.health_score >= 75 ? '#2F6B4F' : a.health_score >= 50 ? '#F59E0B' : '#EF4444' }}>{a.health_score}<span className="text-xs font-normal" style={{ color: G.muted }}> / 100</span></p>
        <Pct value={Math.round(Number(a.progress))} /><p className="text-[10px] mt-1" style={{ color: G.muted }}>Stages finished. Health goes down for each open observation.</p>
      </div>
      <div className="grid grid-cols-2 gap-2">
        {[{ label: 'Open observations', value: open.length, icon: AlertCircle }, { label: 'Missing documents', value: a.documents.filter(d => !d.received).length, icon: Folder },
          { label: 'Open clauses', value: a.clauses.filter(c => !['completed', 'not_applicable'].includes(c.status)).length, icon: Clock }, { label: 'High risks', value: a.risks.filter(r => ['high', 'critical'].includes(r.overall_risk)).length, icon: AlertTriangle }].map(s => (
          <div key={s.label} className="rounded-xl p-3" style={st}><s.icon className="h-4 w-4 mb-1" style={{ color: s.value ? '#F59E0B' : G.muted }} /><p className="text-lg font-bold" style={{ color: G.primary }}>{s.value}</p><p className="text-[10px]" style={{ color: G.muted }}>{s.label}</p></div>
        ))}
      </div>
      <div className={card} style={st}><p className="text-xs font-bold mb-3" style={{ color: G.primary }}>Deadlines</p>
        {due.length === 0 && <p className="text-[11px]" style={{ color: G.muted }}>Nothing due</p>}
        {due.map((d, i) => <div key={i} className="flex gap-2 mb-2 text-[11px]"><p className="flex-1" style={{ color: G.secondary }}>{d.text}</p><span style={{ color: d.date < today ? '#EF4444' : G.muted }}>{day(d.date)}</span></div>)}</div>
      <div className={card} style={st}><p className="text-xs font-bold mb-3" style={{ color: G.primary }}>Team</p>
        {team(a).map(m => <div key={m.role} className="flex items-center gap-2 mb-2"><MiniAvatar initials={initials(m.name)} color={m.color} size={7} /><div><p className="text-xs font-semibold" style={{ color: G.primary }}>{m.name}</p><p className="text-[10px]" style={{ color: G.muted }}>{m.role}</p></div></div>)}</div>
      <div className={card} style={st}><p className="text-xs font-bold mb-3" style={{ color: G.primary }}>Recent activity</p>
        {a.activity.length === 0 && <p className="text-[11px]" style={{ color: G.muted }}>No activity yet</p>}
        {a.activity.map((x, i) => <div key={i} className="mb-2"><p className="text-[11px]" style={{ color: G.secondary }}>{x.new_values?.title ?? words(x.action)}</p><p className="text-[10px]" style={{ color: G.muted }}>{x.name ?? 'System'} · {dayTime(x.created_at)}</p></div>)}</div>
    </div>
  )
}

function exportSummary(a: AuditDetail) {
  saveCsv(`Audit summary ${a.audit_code}`, ['Part', 'Number', 'Title', 'Status', 'Level', 'Comment'], [
    ['Audit', a.audit_code, `${a.client} — ${AUDIT_TYPE_META[a.type]?.label ?? a.type} ${a.financial_year}`, a.status, '', ''],
    ...a.clauses.map(c => ['Clause', c.no, c.title, c.status, c.risk, c.comment]), ...a.observations.map(o => ['Observation', o.no, o.title, o.status, o.severity, o.response]),
    ...a.risks.map(r => ['Risk', '', r.area, '', r.overall_risk, r.comment]), ...a.papers.map(p => ['Working paper', p.ref, p.title, p.status, '', p.description]),
    ...a.answers.map(x => ['Answer', x.section, x.question, x.answer, x.documentation, x.remarks]), ...a.sign_offs.map(s => ['Signature', s.level, s.name, s.signed_at, '', s.comments])])
}

// ─── One audit type ─────────────────────────────────────────────────────────
function AuditWork({ type, audits, onBack }: { type: string; audits: AuditRow[]; onBack: () => void }) {
  const qc = useQueryClient()
  const { isAdmin } = usePermission()
  const list = audits.filter(a => a.type === type)
  const [id, setId] = useState('')
  const [tab, setTab] = useState('')
  const [adding, setAdding] = useState(false)
  const current = list.find(a => a.id === id) ?? list[0]
  const { data: a, error } = useQuery({ queryKey: ['audit', current?.id], queryFn: () => complianceApi.audit(current!.id), enabled: Boolean(current) })
  const { data: board } = useQuery({ queryKey: ['workcenter'], queryFn: workApi.board })
  const act = useMutation({ mutationFn: (fn: () => Promise<AuditDetail>) => fn(), onError: e => toast.error(problem(e)),
    onSuccess: r => { qc.setQueryData(['audit', r.id], r); qc.invalidateQueries({ queryKey: ['audits'] }) } })
  const save: Tab['save'] = async (fn, text) => { const r = await act.mutateAsync(fn); if (text) toast.success(text); return r }
  const meta = AUDIT_TYPE_META[type], tabs = tabsFor(type), active = tabs.find(t => t.id === tab) ?? tabs[0]
  const locked = a?.status === 'completed'
  const t = a && { a, locked: Boolean(locked), save }

  return (
    <>
      <div className="flex flex-wrap items-center gap-3 mb-4">
        <SmallBtn onClick={onBack}><ArrowLeft className="h-3.5 w-3.5" />All Audit Types</SmallBtn>
        <div className="flex items-center gap-2"><meta.icon className="h-4 w-4" style={{ color: meta.color }} /><h1 className="text-sm font-bold" style={{ color: G.primary }}>{meta.label}</h1></div>
        {isAdmin() && !adding && <div className="ml-auto"><SmallBtn strong onClick={() => setAdding(true)}><Plus className="h-3.5 w-3.5" />New audit</SmallBtn></div>}
      </div>
      {adding && <div className="mb-3"><AddForm start button="New audit" onClose={() => setAdding(false)}
        fields={[{ key: 'client_id', label: 'Client', options: (board?.clients ?? []).map(c => [c.id, c.name]) }, { key: 'financial_year', label: 'Financial year', options: YEARS }, { key: 'due_date', label: 'Due date', type: 'date', optional: true },
          { key: 'auditor_id', label: 'Auditor', optional: true, options: (board?.team ?? []).map(p => [p.id, p.name]) }]}
        onSave={async v => { const r = await save(() => complianceApi.createAudit({ client_id: v.client_id, financial_year: v.financial_year, due_date: v.due_date, auditor_id: v.auditor_id, audit_type: type }), 'Audit started'); setId(r.id); setTab('') }} /></div>}

      {!current && !adding && <Empty text={`No ${meta.label.toLowerCase()} yet.${isAdmin() ? ' Press “New audit” to start one.' : ''}`} />}
      {error && <Empty text={problem(error)} />}
      {current && !a && !error && <Empty text="Loading…" />}
      {a && t && <>
        <div className="rounded-2xl mb-3 p-5 flex flex-wrap items-end gap-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="flex-1 min-w-[240px]"><p className="text-[10px] font-bold uppercase tracking-wide mb-1" style={{ color: G.muted }}>Audit</p>
            <Select label="Audit" value={a.id} onChange={v => { setId(v); setTab('') }} options={list.map(x => [x.id, `${x.client} — FY ${x.financial_year} (${x.audit_code})`])} /></div>
          <FieldRow label="Period" value={`${day(a.audit_period_from)} – ${day(a.audit_period_to)}`} /><FieldRow label="Due" value={day(a.due_date)} /><FieldRow label="Status" value={words(a.status)} />
          <div className="flex flex-wrap gap-2">
            <SmallBtn onClick={() => exportSummary(a)}><Download className="h-3.5 w-3.5" />Export summary</SmallBtn>
            {isAdmin() && !locked && <SmallBtn strong onClick={() => window.confirm('Complete this audit? It cannot be changed afterwards.') && void save(() => complianceApi.completeAudit(a.id), 'Audit completed').catch(() => {})}><CheckCircle2 className="h-3.5 w-3.5" />Complete audit</SmallBtn>}
          </div>
        </div>
        {locked && <p className="rounded-xl px-4 py-2.5 mb-3 text-xs" style={{ background: '#F0FDF4', color: '#2F6B4F' }}>This audit is completed and can no longer be changed.</p>}

        <div className="grid grid-cols-1 xl:grid-cols-[minmax(0,1fr)_280px] gap-3 items-start">
          <div className="rounded-2xl min-w-0" style={{ background: G.white, border: `1px solid ${G.border}` }}>
            <div className="flex overflow-x-auto px-3 rounded-t-2xl" style={{ background: G.canvas, borderBottom: `1px solid ${G.border}` }}>
              {tabs.map(x => <button key={x.id} onClick={() => setTab(x.id)} className="flex items-center gap-1.5 px-3.5 py-3 shrink-0 whitespace-nowrap text-[11px]"
                style={{ color: active.id === x.id ? G.accent : G.secondary, fontWeight: active.id === x.id ? 700 : 500, borderBottom: `2px solid ${active.id === x.id ? G.accent : 'transparent'}` }}><x.icon className="h-3.5 w-3.5" />{x.label}</button>)}
            </div>
            <div className="p-5" key={a.id}>
              {active.id === 'preliminary' && <Preliminary {...t} />}
              {active.id === 'clauses' && <Clauses {...t} />}
              {active.id === 'tax_forms' && <TaxForms {...t} />}
              {active.id === 'reconciliation' && <Reconciliation {...t} />}
              {active.id === 'documentation' && <Documentation {...t} />}
              {active.id === 'checklist' && <Checklist {...t} />}
              {active.id === 'observations' && <Observations {...t} />}
              {active.id === 'review' && <Review {...t} />}
              {active.id === 'signoff' && <SignOff {...t} />}
            </div>
          </div>
          <Summary a={a} />
        </div>
      </>}
    </>
  )
}

export function AuditPage() {
  const { data: audits = [] } = useQuery({ queryKey: ['audits'], queryFn: complianceApi.audits })
  const [type, setType] = useState('')
  const [visible, setVisible] = useState<Set<string>>(() => new Set(AUDIT_TYPES))
  const [settings, setSettings] = useState(false)
  return (
    <div className="p-3 md:p-4 max-w-[1600px] mx-auto" style={{ background: G.canvas }}>
      {type ? <AuditWork key={type} type={type} audits={audits} onBack={() => setType('')} /> : (
        <AuditTypeSelection audits={audits} visibleTypes={visible} onSelect={setType} onShowAll={() => setVisible(new Set(AUDIT_TYPES))} showSettings={settings} setShowSettings={setSettings}
          onToggleVisibility={t => setVisible(p => { const n = new Set(p); if (n.has(t)) { if (n.size > 1) n.delete(t) } else n.add(t); return n })} />
      )}
    </div>
  )
}
