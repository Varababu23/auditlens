/**
 * Work Center — Unified Compliance Operating System
 * Replaces: Workspace + Tasks + Notices
 */
import { createContext, useContext, useState, useMemo, useEffect } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import {
  Circle, Clock3, ScanEye, CheckCircle2, Plus,
  Search, X, Send,
  FileText, ReceiptText, Scale, ShieldAlert, FolderOpen,
  Users, MessageSquare, AlertCircle, Paperclip, Activity,
  TrendingUp, ChevronDown, Star, Calendar,
  Layers, CalendarClock, Bell, FileUp, ArrowRight,
  ChevronRight, Lock, LayoutGrid, List,
} from 'lucide-react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { toast } from 'sonner'
import { useOnce } from '@/shared/hooks/useOnce'
import { G } from '@/shared/components/GrayKpi'
import { cn } from '@/shared/components/cn'
import { usePermission } from '@/shared/hooks/usePermission'
import { useAuthStore } from '@/shared/hooks/useAuthStore'
import { useTaskPrefill } from '@/shared/hooks/useTaskPrefill'
import { MultiSelectFilter, FilterChips } from '@/shared/components/MultiSelectFilter'
import { AssigneePicker } from './AssigneePicker'
import { ReminderSettings } from './ReminderSettings'
import { workApi, type NewWork, type PendingAction, type ReminderPrefs, type TeamPerson, type WorkClient, type WorkDetail, type WorkItem, type WorkPatch, type WorkPriority as Priority, type WorkQueue as QueueId, type WorkType } from '@/shared/api/workcenter'
import { day, dayTime, problem } from '@/shared/format'
import { DEFAULT_REMINDERS, PRIORITY_RANK, pendingFromClient, reviewLabel, extraAssignees, isTaskOverdue } from './workcenterUx'

type ViewMode = 'list' | 'folder'

// The people and clients of the firm, loaded with the page
const Board = createContext<{ team: TeamPerson[]; clients: WorkClient[] }>({ team: [], clients: [] })

// ─── Priority config ─────────────────────────────────────────────────────────
const PRIORITY_CFG: Record<Priority, { label: string; color: string; bg: string; dot: string }> = {
  critical: { label: 'Critical', color: '#B42318', bg: '#FEF2F2', dot: '#B42318' },
  high: { label: 'High', color: '#D97706', bg: '#FFFBEB', dot: '#F59E0B' },
  medium: { label: 'Medium', color: '#3B6B8C', bg: '#EEF4F2', dot: '#3B6B8C' },
  low: { label: 'Low', color: '#6E7176', bg: '#EFEBE4', dot: '#8A8D91' },
}

const QUEUE_CFG: Record<QueueId, { label: string; icon: React.ElementType }> = {
  todo: { label: 'To Do', icon: Circle },
  in_progress: { label: 'In Progress', icon: Clock3 },
  in_review: { label: 'In Review', icon: ScanEye },
  done: { label: 'Done', icon: CheckCircle2 },
}

const TYPE_CFG: Record<WorkType, { label: string; icon: React.ElementType; color: string; bg: string }> = {
  gst_filing: { label: 'GST Filing', icon: FileText, color: '#3D6B5E', bg: '#EEF4F2' },
  tds_filing: { label: 'TDS Filing', icon: ReceiptText, color: '#5C5F63', bg: '#F5F3FF' },
  audit: { label: 'Audit', icon: Scale, color: '#3D6B5E', bg: '#F0FDFA' },
  notice: { label: 'Notice', icon: ShieldAlert, color: '#B42318', bg: '#FEF2F2' },
  doc_request: { label: 'Document Req.', icon: FolderOpen, color: '#D97706', bg: '#FFFBEB' },
  client_followup: { label: 'Client Follow-up', icon: Users, color: '#3B6B8C', bg: '#EEF4F2' },
  internal: { label: 'Internal Task', icon: Layers, color: '#6E7176', bg: '#EFEBE4' },
}

// ─── Helpers ──────────────────────────────────────────────────────────────────
function DaysBadge({ days }: { days: number }) {
  if (days < 0) return (
    <span className="text-[9px] font-bold px-1.5 py-0.5 rounded-full"
      style={{ background: '#FEF2F2', color: '#B42318' }}>
      {Math.abs(days)}d overdue
    </span>
  )
  if (days === 0) return (
    <span className="text-[9px] font-bold px-1.5 py-0.5 rounded-full"
      style={{ background: '#FEF2F2', color: '#B42318' }}>Due today</span>
  )
  if (days <= 3) return (
    <span className="text-[9px] font-bold px-1.5 py-0.5 rounded-full"
      style={{ background: '#FFFBEB', color: '#D97706' }}>{days}d left</span>
  )
  return (
    <span className="text-[9px] font-semibold px-1.5 py-0.5 rounded-full"
      style={{ background: G.canvas, color: G.secondary }}>{days}d left</span>
  )
}

function DueLabel({ dueDate, daysRemaining, queue }: { dueDate: string; daysRemaining: number; queue?: QueueId }) {
  if (queue !== 'done' && daysRemaining < 0) return (
    <span className="text-[10px] font-medium px-1.5 py-0.5 rounded-full"
      style={{ background: '#FEF2F2', color: '#B42318' }}>Overdue</span>
  )
  if (!dueDate) return <span className="text-[10px] font-medium" style={{ color: G.icon }}>No date</span>
  const formatted = new Date(dueDate).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })
  return (
    <span className="text-[10px] font-medium" style={{ color: '#5C5F63' }}>Due {formatted}</span>
  )
}

function TypeChip({ type }: { type: WorkType }) {
  const cfg = TYPE_CFG[type]
  const Icon = cfg.icon
  return (
    <span className="inline-flex items-center gap-1 text-[9px] font-semibold px-1.5 py-0.5 rounded-full"
      style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>
      <Icon className="h-2.5 w-2.5" style={{ color: cfg.color }} />{cfg.label}
    </span>
  )
}

function PriorityDot({ priority }: { priority: Priority }) {
  return <span className="h-2 w-2 rounded-full shrink-0 inline-block"
    style={{ background: PRIORITY_CFG[priority].dot }} />
}

function nameInitials(name: string) {
  const parts = name.trim().split(/\s+/).filter(Boolean)
  const first = parts[0]?.[0] ?? ''
  const last = parts.length > 1 ? parts[parts.length - 1][0] : ''
  return `${first}${last}`.toUpperCase()
}

function Avatar({ name, size = 'sm' }: { name: string; size?: 'sm' | 'xs' }) {
  const initials = nameInitials(name)
  return (
    <div className={cn('rounded-full flex items-center justify-center font-bold shrink-0', size === 'xs' ? 'h-5 w-5 text-[8px]' : 'h-6 w-6 text-[9px]')}
      style={{ background: '#3D6B5E', color: '#fff' }}
      title={name}
    >
      {initials}
    </div>
  )
}

const AVATAR_TONES = ['#3D6B5E', '#4A4E53', '#3B6B8C', '#2B2F33', '#5C5F63']

function avatarTone(name: string) {
  let n = 0
  for (let i = 0; i < name.length; i++) n = (n + name.charCodeAt(i) * (i + 1)) % AVATAR_TONES.length
  return AVATAR_TONES[n]
}

function itemAssigneeNames(item: WorkItem) {
  const { lead, others } = extraAssignees(item)
  return [...new Set([lead, ...others].filter(Boolean))]
}

function AssigneeAvatars({ item, size = 'sm' }: { item: WorkItem; size?: 'sm' | 'xs' }) {
  const names = itemAssigneeNames(item)
  if (names.length === 0) {
    return <span className="text-[11px]" style={{ color: G.icon }}>—</span>
  }
  const dim = size === 'xs' ? 'h-6 w-6 text-[8px]' : 'h-7 w-7 text-[10px]'
  return (
    <div className="flex items-center" role="list" aria-label={`Assigned to ${names.join(', ')}`}>
      {names.map((name, i) => (
        <div
          key={name}
          role="listitem"
          className="relative group"
          style={{ marginLeft: i === 0 ? 0 : -8, zIndex: names.length - i }}
        >
          <div
            className={cn('rounded-full flex items-center justify-center border-2 border-white shrink-0 font-bold leading-none tracking-tight', dim)}
            style={{ background: avatarTone(name), color: '#fff' }}
            title={name}
            aria-label={name}
          >
            {nameInitials(name)}
          </div>
          <span
            className="absolute left-1/2 -translate-x-1/2 bottom-[calc(100%+6px)] z-40 hidden group-hover:block whitespace-nowrap rounded-md px-2 py-1 text-[10px] font-semibold text-white pointer-events-none shadow-sm"
            style={{ background: G.primary }}
          >
            {name}
          </span>
        </div>
      ))}
    </div>
  )
}

function ProgressBar({ pct }: { pct: number }) {
  const color = pct === 100 ? '#2F6B4F' : pct >= 70 ? '#3D6B5E' : pct >= 40 ? '#D97706' : '#8A8D91'
  return (
    <div className="h-1 w-full rounded-full" style={{ background: G.border }}>
      <div className="h-1 rounded-full transition-all" style={{ width: `${pct}%`, background: color }} />
    </div>
  )
}

// ─── Work Item Card ────────────────────────────────────────────────────────────
function getCardBorderLeft(item: WorkItem): string {
  if (item.priority === 'critical') return '3px solid #B42318'
  return '1px solid #E4DFD6'
}

function WorkCard({ item, onClick, assignedBy }: { item: WorkItem; onClick: () => void; assignedBy?: string }) {
  const borderLeft = getCardBorderLeft(item)
  return (
    <div
      onClick={onClick}
      className="cursor-pointer select-none"
      style={{
        background: '#FFFFFF',
        border: '1px solid #E4DFD6',
        borderLeft,
        borderRadius: 12,
        boxShadow: '0 1px 3px rgba(43,47,51,0.06)',
        padding: '10px 12px',
        transition: 'box-shadow 0.15s, border-color 0.15s',
      }}
      onMouseEnter={e => {
        const el = e.currentTarget as HTMLElement
        el.style.boxShadow = '0 4px 14px rgba(43,47,51,0.10)'
        el.style.border = '1px solid #D5CFC4'
        el.style.borderLeft = borderLeft
      }}
      onMouseLeave={e => {
        const el = e.currentTarget as HTMLElement
        el.style.boxShadow = '0 1px 3px rgba(43,47,51,0.06)'
        el.style.border = '1px solid #E4DFD6'
        el.style.borderLeft = borderLeft
      }}
    >
      <div className="flex items-center justify-between mb-2">
        <TypeChip type={item.type} />
        <DueLabel dueDate={item.due_date} daysRemaining={item.days_remaining} queue={item.queue} />
      </div>
      <p className="text-xs font-semibold leading-tight mb-1" style={{ color: '#2B2F33' }}>{item.title}</p>
      <p className="text-[10px] mb-1" style={{ color: '#5C5F63' }}>{item.client}</p>
      {assignedBy && (
        <p className="text-[9px] mb-2" style={{ color: G.icon }}>Assigned by {assignedBy}</p>
      )}
      <div className="mb-2.5">
        <div className="flex justify-between items-center mb-1">
          <span className="text-[9px]" style={{ color: G.icon }}>Progress</span>
          <span className="text-[9px] font-semibold" style={{ color: G.secondary }}>{item.progress}%</span>
        </div>
        <ProgressBar pct={item.progress} />
      </div>
      <div className="flex items-center justify-between gap-2">
        <AssigneeAvatars item={item} size="xs" />
        <div className="flex items-center gap-1.5 shrink-0">
          <span className="text-[8px] font-bold px-1.5 py-0.5 rounded-full"
            style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>{reviewLabel(item)}</span>
          {pendingFromClient(item) > 0 && (
            <span className="text-[8px] font-semibold px-1.5 py-0.5 rounded-full"
              style={{ background: '#FFFBEB', color: '#92400E', border: '1px solid #FDE68A' }}>
              Pending from Client · {pendingFromClient(item)}
            </span>
          )}
        </div>
      </div>
    </div>
  )
}

// ─── List View Row ─────────────────────────────────────────────────────────────
function WorkRow({ item, onClick }: { item: WorkItem; onClick: () => void }) {
  const cfg = QUEUE_CFG[item.queue]
  const QIcon = cfg.icon
  const p = PRIORITY_CFG[item.priority]
  return (
    <tr
      onClick={onClick}
      className="cursor-pointer transition-colors"
      style={{ borderBottom: `1px solid ${G.border}` }}
      onMouseEnter={e => ((e.currentTarget as HTMLElement).style.background = G.canvas)}
      onMouseLeave={e => ((e.currentTarget as HTMLElement).style.background = 'transparent')}
    >
      <td className="px-3 py-2.5 text-xs font-semibold" style={{ color: G.primary }} title={item.client}>{item.client}</td>
      <td className="px-3 py-2.5">
        <div className="flex items-center gap-2 min-w-0">
          <PriorityDot priority={item.priority} />
          <p className="text-xs font-semibold truncate" title={item.title} style={{ color: G.primary }}>{item.title}</p>
        </div>
      </td>
      <td className="px-3 py-2.5"><TypeChip type={item.type} /></td>
      <td className="px-3 py-2.5">
        <span className="text-[9px] font-bold px-1.5 py-0.5 rounded" style={{ background: p.bg, color: p.color }}>{p.label}</span>
      </td>
      <td className="px-3 py-2.5">
        <span className="inline-flex items-center gap-1 text-[9px] font-semibold px-1.5 py-0.5 rounded-full"
          style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>
          <QIcon className="h-2.5 w-2.5" />{cfg.label}
        </span>
      </td>
      <td className="px-3 py-2.5">
        <DueLabel dueDate={item.due_date} daysRemaining={item.days_remaining} queue={item.queue} />
      </td>
      <td className="px-3 py-2.5" style={{ width: 110 }}>
        <div className="flex items-center gap-1.5">
          <div className="flex-1 h-1 rounded-full" style={{ background: G.border }}>
            <div className="h-1 rounded-full" style={{ width: `${item.progress}%`, background: item.progress === 100 ? '#2F6B4F' : '#3D6B5E' }} />
          </div>
          <span className="text-[9px] tabular-nums" style={{ color: G.icon }}>{item.progress}%</span>
        </div>
      </td>
      <td className="px-3 py-2.5 relative overflow-visible">
        <AssigneeAvatars item={item} />
      </td>
      <td className="px-3 py-2.5 text-[11px]" style={{ color: G.secondary }} title={item.remarks || ''}>
        {item.remarks || (pendingFromClient(item) > 0 ? `Pending from Client · ${pendingFromClient(item)}` : '—')}
      </td>
    </tr>
  )
}

// ─── List View Table ───────────────────────────────────────────────────────────
type SortCol = 'client' | 'title' | 'type' | 'priority' | 'status' | 'due' | 'progress' | 'assigned' | 'remarks'

function WorkListView({ items, onItemClick }: {
  items: WorkItem[]; onItemClick: (i: WorkItem) => void
}) {
  const [sortCol, setSortCol] = useState<SortCol>('priority')
  const [dir, setDir] = useState<'asc' | 'desc'>('asc')

  function toggle(col: SortCol) {
    if (sortCol === col) setDir(d => d === 'asc' ? 'desc' : 'asc')
    else { setSortCol(col); setDir(col === 'priority' || col === 'due' ? 'asc' : 'asc') }
  }

  const sorted = useMemo(() => {
    const copy = [...items]
    const mul = dir === 'asc' ? 1 : -1
    copy.sort((a, b) => {
      const va = {
        client: a.client, title: a.title, type: a.type, priority: String(PRIORITY_RANK[a.priority] ?? 9),
        status: a.queue, due: a.due_date, progress: String(a.progress).padStart(3, '0'),
        assigned: extraAssignees(a).lead, remarks: a.remarks ?? '',
      }[sortCol]
      const vb = {
        client: b.client, title: b.title, type: b.type, priority: String(PRIORITY_RANK[b.priority] ?? 9),
        status: b.queue, due: b.due_date, progress: String(b.progress).padStart(3, '0'),
        assigned: extraAssignees(b).lead, remarks: b.remarks ?? '',
      }[sortCol]
      return va.localeCompare(vb) * mul
    })
    return copy
  }, [items, sortCol, dir])

  const heads: { key: SortCol; label: string }[] = [
    { key: 'client', label: 'Client Name' },
    { key: 'title', label: 'Work Item' },
    { key: 'type', label: 'Type' },
    { key: 'priority', label: 'Priority' },
    { key: 'status', label: 'Status' },
    { key: 'due', label: 'Due' },
    { key: 'progress', label: 'Progress' },
    { key: 'assigned', label: 'Assigned To' },
    { key: 'remarks', label: 'Remarks' },
  ]

  if (items.length === 0) {
    return (
      <div className="flex flex-col items-center justify-center py-16 gap-2 rounded-2xl"
        style={{ background: G.white, border: `1px solid ${G.border}` }}>
        <CheckCircle2 className="h-8 w-8" style={{ color: G.icon, opacity: 0.5 }} />
        <p className="text-sm" style={{ color: G.icon }}>No work items</p>
      </div>
    )
  }

  return (
    <div className="rounded-2xl overflow-visible"
      style={{ background: G.white, border: `1px solid ${G.border}`, boxShadow: '0 1px 3px rgba(43,47,51,0.06)' }}>
      <div className="overflow-x-auto overflow-y-visible">
        <table className="w-full text-sm border-collapse">
          <thead>
            <tr style={{ background: G.canvas }}>
              {heads.map(h => (
                <th key={h.key}
                  className="text-left px-3 py-2.5 text-[9px] font-semibold uppercase tracking-wider border-b whitespace-nowrap"
                  style={{ color: G.secondary, borderColor: G.border }}>
                  <button type="button" className="inline-flex items-center gap-1" onClick={() => toggle(h.key)}>
                    {h.label}
                    <span aria-hidden>{sortCol === h.key ? (dir === 'asc' ? '▲' : '▼') : '↕'}</span>
                  </button>
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {sorted.map(item => (
              <WorkRow key={item.id} item={item} onClick={() => onItemClick(item)} />
            ))}
          </tbody>
        </table>
      </div>
    </div>
  )
}

// ─── Board Column ─────────────────────────────────────────────────────────────
function BoardColumn({ queueId, items, onCardClick }: {
  queueId: QueueId; items: WorkItem[]; onCardClick: (item: WorkItem) => void
}) {
  const cfg = QUEUE_CFG[queueId]
  const Icon = cfg.icon
  return (
    <div
      className="flex flex-col overflow-hidden"
      style={{
        minWidth: 268,
        maxWidth: 268,
        background: G.white,
        border: `1px solid ${G.border}`,
        borderRadius: 14,
      }}
    >
      <div
        className="px-3 py-2.5 flex items-center justify-between"
        style={{
          background: G.canvas,
          borderBottom: `1px solid ${G.border}`,
          borderRadius: '14px 14px 0 0',
          flexShrink: 0,
        }}
      >
        <div className="flex items-center gap-1.5">
          <Icon className="h-3.5 w-3.5" style={{ color: G.secondary }} />
          <span className="text-xs font-bold" style={{ color: G.primary }}>{cfg.label}</span>
          <span
            className="text-[10px] font-semibold px-1.5 py-0.5 rounded-full"
            style={{ background: G.border, color: G.secondary }}
          >
            {items.length}
          </span>
        </div>
        <button
          className="flex items-center justify-center rounded-lg transition-colors"
          style={{ color: G.icon, padding: '2px 4px' }}
          onMouseEnter={e => (e.currentTarget as HTMLElement).style.color = G.primary}
          onMouseLeave={e => (e.currentTarget as HTMLElement).style.color = G.icon}
          hidden
        >
          <Plus className="h-3.5 w-3.5" />
        </button>
      </div>
      <div
        className="flex flex-col gap-2 p-2 overflow-y-auto flex-1"
        style={{ maxHeight: 'calc(100vh - 280px)' }}
      >
        {items.length === 0 && (
          <div className="flex flex-col items-center justify-center py-8 gap-1">
            <CheckCircle2 className="h-6 w-6" style={{ color: G.icon, opacity: 0.4 }} />
            <p className="text-[10px]" style={{ color: G.icon }}>Nothing here</p>
          </div>
        )}
        {items.map(item => (
          <WorkCard key={item.id} item={item} onClick={() => onCardClick(item)} />
        ))}
      </div>
    </div>
  )
}

// ─── Detail Drawer (unchanged) ────────────────────────────────────────────────
type DrawerTab = 'overview' | 'documents' | 'queries' | 'comments'
const QUEUE_ORDER: QueueId[] = ['todo', 'in_progress', 'in_review', 'done']
const QUEUE_LABELS: Record<QueueId, string> = {
  todo: 'To Do', in_progress: 'In Progress', in_review: 'In Review', done: 'Done',
}

function ReviewAndAssignPanel({ item, isAdmin, onPatch }: { item: WorkItem; isAdmin: boolean; onPatch: (p: WorkPatch, message?: string) => void }) {
  const { team } = useContext(Board)
  const extras = extraAssignees(item)
  const [assignees, setAssignees] = useState(item.assignees)
  const [lead, setLead] = useState(extras.lead)
  const [reassign, setReassign] = useState(false)
  const [reminders, setReminders] = useState<ReminderPrefs>(item.reminders ?? DEFAULT_REMINDERS)
  const pendingDocs = item.pending_docs_list
  const pendingQueries = item.pending_queries_list

  const [remarks, setRemarks] = useState(item.remarks ?? '')

  function saveAssign() {
    if (!lead) { toast.error('Select a lead assignee'); return }
    const ids = assignees.map(n => team.find(t => t.name === n)?.id).filter(Boolean) as string[]
    const leadId = team.find(t => t.name === lead)?.id
    if (!leadId) { toast.error('Select a lead assignee'); return }
    onPatch({ assignee_ids: ids, lead_id: leadId }, 'Assignment saved')
    setReassign(false)
  }

  return (
    <div className="space-y-3">
      <div className="rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
        <p className="text-[10px] font-bold uppercase mb-2" style={{ color: G.icon }}>Review stages</p>
        <div className="grid grid-cols-2 gap-2">
          <div>
            <p className="text-[10px] font-semibold" style={{ color: G.secondary }}>1. Self Review</p>
            <select value={item.self_review ?? 'pending'} aria-label="Self review" onChange={e => onPatch({ self_review: e.target.value as 'pending' }, 'Review saved')}
              className="w-full mt-1 rounded-lg px-2 py-1.5 text-xs" style={{ border: `1px solid ${G.border}` }}>
              <option value="pending">Awaiting Self Review</option>
              <option value="done">Self review complete</option>
              <option value="returned">Returned for Changes</option>
            </select>
          </div>
          <div>
            <p className="text-[10px] font-semibold" style={{ color: G.secondary }}>2. Senior / Final Review</p>
            <select value={item.senior_review ?? 'pending'} aria-label="Final review" disabled={!isAdmin} onChange={e => onPatch({ senior_review: e.target.value as 'pending' }, 'Review saved')}
              className="w-full mt-1 rounded-lg px-2 py-1.5 text-xs" style={{ border: `1px solid ${G.border}` }}>
              <option value="pending">Awaiting Senior Review</option>
              <option value="done">Approved</option>
              <option value="returned">Returned for Changes</option>
            </select>
          </div>
        </div>
        {item.reviewed_by && <p className="text-[10px] mt-2" style={{ color: G.secondary }}>Approved by {item.reviewed_by}</p>}
      </div>

      <div className="rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
        <div className="flex items-center justify-between mb-2">
          <p className="text-[10px] font-bold uppercase" style={{ color: G.icon }}>Assignment</p>
          {isAdmin && <button type="button" className="text-[10px] font-bold" style={{ color: '#3D6B5E' }} onClick={() => setReassign(v => !v)}>Reassign</button>}
        </div>
        <p className="text-xs" style={{ color: G.primary }}>Lead: {lead}</p>
        {extras.others.length > 0 && <p className="text-[11px]" style={{ color: G.secondary }}>Also: {extras.others.join(', ')}</p>}
        {team.some(u => u.name === lead) && (
          <span className="text-[9px] font-bold px-1.5 py-0.5 rounded-full mt-1 inline-block"
            style={{ background: team.find(u => u.name === lead)?.is_ca ? '#EEF4F2' : '#EFEBE4', color: '#3A3F44' }}>
            {team.find(u => u.name === lead)?.is_ca ? 'CA' : 'Other than CA'}
          </span>
        )}
        {reassign && (
          <div className="mt-2 space-y-2">
            <AssigneePicker team={team} selected={assignees} lead={lead}
              onChange={(sel, ld) => { setAssignees(sel); setLead(ld) }} />
            <button type="button" onClick={saveAssign} className="rounded-lg px-3 py-1.5 text-xs font-bold text-white" style={{ background: G.primary }}>Save assignment</button>
          </div>
        )}
        {item.assignment_history.length > 0 && (
          <div className="mt-2 space-y-1">
            <p className="text-[10px] font-bold" style={{ color: G.icon }}>Assignment history</p>
            {item.assignment_history.map((h, i) => (
              <p key={i} className="text-[10px]" style={{ color: G.secondary }}>{dayTime(h.at)} · {h.to}{h.by && `, given by ${h.by}`}{h.ended && `, until ${dayTime(h.ended)}`}</p>
            ))}
          </div>
        )}
      </div>
      <div className="rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
        <p className="text-[10px] font-bold uppercase mb-1" style={{ color: G.icon }}>Remarks</p>
        <textarea rows={2} value={remarks} onChange={e => setRemarks(e.target.value)}
          placeholder="Blockers, pending documents, clarifications…"
          className="w-full rounded-lg px-2 py-1.5 text-xs" style={{ border: `1px solid ${G.border}` }} />
        <button type="button" className="mt-1 text-[10px] font-bold" style={{ color: '#3D6B5E' }}
          onClick={() => { onPatch({ remarks }, 'Remarks saved') }}>Save remarks</button>
      </div>

      {pendingFromClient(item) > 0 && (
        <div className="rounded-xl p-3 space-y-2" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
          <p className="text-[10px] font-bold uppercase" style={{ color: G.icon }}>Pending from Client · {pendingFromClient(item)}</p>
          <div>
            <p className="text-[11px] font-semibold" style={{ color: G.primary }}>Documents pending from client</p>
            {pendingDocs.length ? pendingDocs.map(d => <p key={d} className="text-[11px]" style={{ color: G.secondary }}>• {d}</p>) : <p className="text-[11px]" style={{ color: G.icon }}>None</p>}
          </div>
          <div>
            <p className="text-[11px] font-semibold" style={{ color: G.primary }}>Clarifications pending from client</p>
            {pendingQueries.length ? pendingQueries.map(d => <p key={d} className="text-[11px]" style={{ color: G.secondary }}>• {d}</p>) : <p className="text-[11px]" style={{ color: G.icon }}>None</p>}
          </div>
        </div>
      )}

      <ReminderSettings value={reminders} onChange={v => { setReminders(v); onPatch({ reminders: v }) }} dueDate={item.due_date} />
    </div>
  )
}

function DetailDrawer({ item: row, onClose, isArticle, isAdmin }: { item: WorkItem; onClose: () => void; isArticle: boolean; isAdmin: boolean }) {
  const qc = useQueryClient()
  const { data: full } = useQuery({ queryKey: ['work-item', row.id], queryFn: () => workApi.detail(row.id) })
  const item: WorkItem = full ?? row
  const change = useMutation({
    mutationFn: (v: { run: () => Promise<WorkDetail>; message?: string }) => v.run(),
    onSuccess: (d, v) => { qc.setQueryData(['work-item', row.id], d); qc.invalidateQueries({ queryKey: ['workcenter'] }); if (v.message) toast.success(v.message) },
    onError: e => toast.error(problem(e)),
  })
  const once = useOnce()
  const onPatch = (p: WorkPatch, message?: string) => change.mutate({ run: () => workApi.update(row.id, p), message })
  const navigate = useNavigate()
  const [tab, setTab] = useState<DrawerTab>('overview')
  const [newComment, setNewComment] = useState('')
  const [newQuery, setNewQuery] = useState('')
  const [extendDate, setExtendDate] = useState('')
  const [showExtend, setShowExtend] = useState(false)
  const [reminderDate, setReminderDate] = useState('')
  const [reminderNote, setReminderNote] = useState('')
  const [showReminder, setShowReminder] = useState(false)
  const currentQueue = item.queue
  const [answers, setAnswers] = useState<Record<string, string>>({})
  const [extendNote, setExtendNote] = useState('')

  const p = PRIORITY_CFG[item.priority]
  const tc = TYPE_CFG[item.type]
  const TIcon = tc.icon

  const canMoveTo = (target: QueueId): boolean => {
    if (target === currentQueue) return false
    if (target === 'done') return isAdmin
    if (isArticle) return currentQueue !== 'done'
    return true
  }

  const nextQueue = QUEUE_ORDER[QUEUE_ORDER.indexOf(currentQueue) + 1] as QueueId | undefined

  function moveStatus(target: QueueId) {
    onPatch({ queue: target }, `Moved to "${QUEUE_LABELS[target]}"`)
  }

  return (
    <>
      <div className="fixed inset-0 z-40 bg-black/20 backdrop-blur-sm" onClick={onClose} />
      <div className="fixed right-0 top-0 bottom-0 z-50 flex flex-col"
        style={{ width: 540, background: G.white, borderLeft: `1px solid ${G.border}`, boxShadow: '-8px 0 32px rgba(43,47,51,0.12)' }}>

        <div className="flex items-start gap-3 px-5 py-4" style={{ borderBottom: `1px solid ${G.border}` }}>
          <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl" style={{ background: tc.bg }}>
            <TIcon className="h-4 w-4" style={{ color: tc.color }} />
          </div>
          <div className="flex-1 min-w-0">
            <div className="flex items-center gap-2 mb-0.5">
              <TypeChip type={item.type} />
              <span className="text-[9px] font-bold px-1.5 py-0.5 rounded"
                style={{ background: p.bg, color: p.color }}>{p.label}</span>
            </div>
            <h2 className="text-sm font-bold leading-tight" style={{ color: G.primary }}>{item.title}</h2>
            <p className="text-xs mt-0.5" style={{ color: G.secondary }}>{item.client}</p>
          </div>
          <button onClick={onClose} className="p-1.5 rounded-lg transition-colors"
            style={{ background: G.canvas }}>
            <X className="h-4 w-4" style={{ color: G.secondary }} />
          </button>
        </div>

        <div className="px-5 py-3 flex items-center gap-2 flex-wrap" style={{ background: G.canvas, borderBottom: `1px solid ${G.border}` }}>
          {QUEUE_ORDER.map((q, i) => {
            const isCurrent = q === currentQueue
            const isDone = q === 'done'
            const locked = isDone && !isAdmin
            return (
              <div key={q} className="flex items-center gap-2">
                {i > 0 && <ChevronRight className="h-3 w-3 shrink-0" style={{ color: G.icon }} />}
                <button
                  disabled={!canMoveTo(q)}
                  onClick={() => canMoveTo(q) && moveStatus(q)}
                  className="flex items-center gap-1 px-2.5 py-1 rounded-lg text-[10px] font-semibold transition-all"
                  style={{
                    background: isCurrent ? G.primary : G.white,
                    color: isCurrent ? '#fff' : locked ? G.icon : G.secondary,
                    border: `1px solid ${isCurrent ? G.primary : G.border}`,
                    cursor: canMoveTo(q) ? 'pointer' : 'default',
                    opacity: !isCurrent && !canMoveTo(q) ? 0.55 : 1,
                  }}>
                  {locked && !isCurrent && <Lock className="h-2.5 w-2.5 mr-0.5" />}
                  {QUEUE_LABELS[q]}
                </button>
              </div>
            )
          })}
          <div className="flex-1" />
          <DaysBadge days={item.days_remaining} />
        </div>

        <div className="flex gap-1 px-5 py-2" style={{ borderBottom: `1px solid ${G.border}` }}>
          {(['overview', 'documents', 'queries', 'comments'] as DrawerTab[]).map(t => (
            <button key={t} onClick={() => setTab(t)}
              className="px-3 py-1.5 rounded-lg text-xs font-semibold capitalize transition-all"
              style={{ background: tab === t ? G.primary : 'transparent', color: tab === t ? '#fff' : G.secondary }}>
              {t}
              {t === 'queries' && item.open_queries > 0 && (
                <span className="ml-1 text-[9px] font-bold px-1 py-0.5 rounded-full"
                  style={{ background: '#E4DFD6', color: G.secondary }}>{item.open_queries}</span>
              )}
            </button>
          ))}
        </div>

        <div className="flex-1 overflow-y-auto px-5 py-4">
          {tab === 'overview' && (
            <div className="space-y-4">
              <p className="text-sm" style={{ color: G.secondary }}>{item.description}</p>
              <div className="grid grid-cols-3 gap-2">
                {[
                  { label: 'Progress', value: `${item.progress}%` },
                  { label: 'Lead Assignee', value: extraAssignees(item).lead },
                  { label: 'Due Date', value: day(item.due_date) },
                  { label: 'Priority Score', value: item.score },
                  { label: 'Review stage', value: reviewLabel(item) },
                  { label: 'Pending from Client', value: pendingFromClient(item) },
                ].map(m => (
                  <div key={m.label} className="rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                    <p className="text-[9px] font-semibold mb-1" style={{ color: G.icon }}>{m.label}</p>
                    <p className="text-sm font-bold" style={{ color: G.primary }}>{m.value}</p>
                  </div>
                ))}
              </div>
              <div className="flex items-center gap-3 rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                <div className="h-8 w-8 rounded-full flex items-center justify-center text-[10px] font-bold text-white shrink-0" style={{ background: '#2B2F33' }}>
                  {nameInitials(item.assigned_by)}
                </div>
                <div>
                  <p className="text-[9px] font-semibold" style={{ color: G.icon }}>Assigned by</p>
                  <p className="text-xs font-bold" style={{ color: G.primary }}>{item.assigned_by}</p>
                  <p className="text-[9px]" style={{ color: G.secondary }}>{item.assigned_by_email}</p>
                </div>
              </div>
              <ReviewAndAssignPanel key={item.id + item.assignee_ids.join()} item={item} isAdmin={isAdmin} onPatch={onPatch} />
              <div>
                <p className="text-[10px] font-bold uppercase tracking-wider mb-2" style={{ color: G.icon }}>Quick Actions</p>
                <div className="space-y-2">
                  <div className="rounded-xl overflow-hidden" style={{ border: `1px solid ${G.border}` }}>
                    <button onClick={() => setShowExtend(v => !v)}
                      className="w-full flex items-center gap-3 px-4 py-3 transition-colors text-left"
                      style={{ background: G.white }}>
                      <div className="h-7 w-7 rounded-lg flex items-center justify-center shrink-0"
                        style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                        <CalendarClock className="h-3.5 w-3.5" style={{ color: G.secondary }} />
                      </div>
                      <div className="flex-1">
                        <p className="text-xs font-semibold" style={{ color: G.primary }}>Request Deadline Extension</p>
                        <p className="text-[9px]" style={{ color: G.icon }}>Propose a new due date for this work item</p>
                      </div>
                      <ChevronRight className="h-3.5 w-3.5 shrink-0 transition-transform"
                        style={{ color: G.icon, transform: showExtend ? 'rotate(90deg)' : 'none' }} />
                    </button>
                    {showExtend && (
                      <div className="px-4 pb-3 pt-1 space-y-2" style={{ background: G.canvas, borderTop: `1px solid ${G.border}` }}>
                        <label className="text-[10px] font-semibold" style={{ color: G.secondary }}>Proposed new date</label>
                        <input type="date" value={extendDate} onChange={e => setExtendDate(e.target.value)}
                          className="w-full px-3 py-2 rounded-lg text-xs outline-none"
                          style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }} />
                        <input value={extendNote} onChange={e => setExtendNote(e.target.value)} placeholder="Why is more time needed?"
                          className="w-full px-3 py-2 rounded-lg text-xs outline-none"
                          style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }} />
                        <button disabled={change.isPending} onClick={() => { if (extendDate) once(() => change.mutateAsync({ run: () => workApi.extension(item.id, extendDate, extendNote || undefined), message: 'Request sent to the CA' }), () => { setShowExtend(false); setExtendDate(''); setExtendNote('') }) }}
                          className="px-3 py-1.5 rounded-lg text-xs font-semibold text-white"
                          style={{ background: G.primary }}>Send Request</button>
                      </div>
                    )}
                  </div>
                  <div className="rounded-xl overflow-hidden" style={{ border: `1px solid ${G.border}` }}>
                    <button onClick={() => setShowReminder(v => !v)}
                      className="w-full flex items-center gap-3 px-4 py-3 transition-colors text-left"
                      style={{ background: G.white }}>
                      <div className="h-7 w-7 rounded-lg flex items-center justify-center shrink-0"
                        style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                        <Bell className="h-3.5 w-3.5" style={{ color: G.secondary }} />
                      </div>
                      <div className="flex-1">
                        <p className="text-xs font-semibold" style={{ color: G.primary }}>Set Alert / Reminder</p>
                        <p className="text-[9px]" style={{ color: G.icon }}>Get notified before the deadline or a custom date</p>
                      </div>
                      <ChevronRight className="h-3.5 w-3.5 shrink-0 transition-transform"
                        style={{ color: G.icon, transform: showReminder ? 'rotate(90deg)' : 'none' }} />
                    </button>
                    {showReminder && (
                      <div className="px-4 pb-3 pt-1 space-y-2" style={{ background: G.canvas, borderTop: `1px solid ${G.border}` }}>
                        <label className="text-[10px] font-semibold" style={{ color: G.secondary }}>Remind me on</label>
                        <input type="datetime-local" value={reminderDate} onChange={e => setReminderDate(e.target.value)}
                          className="w-full px-3 py-2 rounded-lg text-xs outline-none"
                          style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }} />
                        <input value={reminderNote} onChange={e => setReminderNote(e.target.value)}
                          placeholder="Note (optional)…"
                          className="w-full px-3 py-2 rounded-lg text-xs outline-none"
                          style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }} />
                        <button disabled={change.isPending} onClick={() => { if (reminderDate) once(() => change.mutateAsync({ run: () => workApi.reminder(item.id, new Date(reminderDate).toISOString(), reminderNote || undefined), message: 'Reminder saved. It will show in your alerts.' }), () => { setShowReminder(false); setReminderDate(''); setReminderNote('') }) }}
                          className="px-3 py-1.5 rounded-lg text-xs font-semibold text-white"
                          style={{ background: G.primary }}>Set Reminder</button>
                      </div>
                    )}
                  </div>
                  <button
                    onClick={() => { onClose(); navigate('/communication') }}
                    className="w-full flex items-center gap-3 px-4 py-3 rounded-xl transition-colors text-left"
                    style={{ background: G.white, border: `1px solid ${G.border}` }}>
                    <div className="h-7 w-7 rounded-lg flex items-center justify-center shrink-0"
                      style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                      <FileUp className="h-3.5 w-3.5" style={{ color: G.secondary }} />
                    </div>
                    <div className="flex-1">
                      <p className="text-xs font-semibold" style={{ color: G.primary }}>Request Documents from Client</p>
                      <p className="text-[9px]" style={{ color: G.icon }}>Send a document request via Communication tab</p>
                    </div>
                    <ArrowRight className="h-3.5 w-3.5 shrink-0" style={{ color: G.icon }} />
                  </button>
                  {nextQueue && canMoveTo(nextQueue) && (
                    <button onClick={() => moveStatus(nextQueue)}
                      className="w-full flex items-center gap-3 px-4 py-3 rounded-xl transition-colors text-left"
                      style={{ background: G.white, border: `1px solid ${G.border}` }}>
                      <div className="h-7 w-7 rounded-lg flex items-center justify-center shrink-0"
                        style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                        <CheckCircle2 className="h-3.5 w-3.5" style={{ color: G.secondary }} />
                      </div>
                      <div className="flex-1">
                        <p className="text-xs font-semibold" style={{ color: G.primary }}>
                          Move to "{QUEUE_LABELS[nextQueue]}"
                        </p>
                        <p className="text-[9px]" style={{ color: G.icon }}>Advance this work item to the next stage</p>
                      </div>
                      <ArrowRight className="h-3.5 w-3.5 shrink-0" style={{ color: G.icon }} />
                    </button>
                  )}
                  {nextQueue && !canMoveTo(nextQueue) && nextQueue === 'done' && isArticle && (
                    <div className="w-full flex items-center gap-3 px-4 py-3 rounded-xl"
                      style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                      <Lock className="h-3.5 w-3.5 shrink-0" style={{ color: G.icon }} />
                      <p className="text-[10px]" style={{ color: G.icon }}>Only a CA Admin can mark this as Done</p>
                    </div>
                  )}
                </div>
              </div>
              {item.gstin && (
                <div className="rounded-xl p-3 space-y-2" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                  <p className="text-[10px] font-bold uppercase tracking-wider" style={{ color: G.secondary }}>GST Details</p>
                  {[['GSTIN', item.gstin], ['Period', item.return_period], ['Form', item.form_type]].map(([k, v]) => v && (
                    <div key={k} className="flex justify-between">
                      <span className="text-[10px]" style={{ color: G.icon }}>{k}</span>
                      <span className="text-[10px] font-semibold font-mono" style={{ color: G.primary }}>{v}</span>
                    </div>
                  ))}
                </div>
              )}
              {item.notice_no && (
                <div className="rounded-xl p-3 space-y-2" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                  <p className="text-[10px] font-bold uppercase tracking-wider" style={{ color: G.secondary }}>Notice Details</p>
                  {[['Notice No.', item.notice_no], ['Authority', item.authority], ['Type', item.severity]].map(([k, v]) => v && (
                    <div key={k} className="flex justify-between">
                      <span className="text-[10px]" style={{ color: G.icon }}>{k}</span>
                      <span className="text-[10px] font-semibold" style={{ color: G.primary }}>{v}</span>
                    </div>
                  ))}
                </div>
              )}
              {item.audit_type && (
                <div className="rounded-xl p-3 space-y-2" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                  <p className="text-[10px] font-bold uppercase tracking-wider" style={{ color: G.secondary }}>Audit Details</p>
                  {[['Type', item.audit_type], ['Stage', item.status]].map(([k, v]) => v && (
                    <div key={k} className="flex justify-between">
                      <span className="text-[10px]" style={{ color: G.icon }}>{k}</span>
                      <span className="text-[10px] font-semibold" style={{ color: G.primary }}>{v}</span>
                    </div>
                  ))}
                </div>
              )}
              {item.tags.length > 0 && (
                <div className="flex flex-wrap gap-1.5">
                  {item.tags.map(t => (
                    <span key={t} className="text-[9px] font-semibold px-2 py-0.5 rounded-full"
                      style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>#{t}</span>
                  ))}
                </div>
              )}
            </div>
          )}

          {tab === 'documents' && (
            <div className="space-y-3">
              <div className="flex items-center justify-between mb-1">
                <p className="text-xs font-semibold" style={{ color: G.primary }}>Required Documents</p>
                <button className="text-xs font-semibold" style={{ color: '#3D6B5E' }}
                  onClick={() => navigate('/documents')}>Open Documents</button>
              </div>
              {full?.documents.length === 0 && <p className="text-xs" style={{ color: G.icon }}>No documents were asked for this work.</p>}
              {full?.documents.map(doc => (
                <div key={doc.id} className="flex items-center gap-3 rounded-xl p-3"
                  style={{ background: doc.received ? '#F0FDF4' : '#FFFBEB', border: `1px solid ${doc.received ? '#86EFAC' : '#FCD34D'}` }}>
                  <Paperclip className="h-3.5 w-3.5 shrink-0" style={{ color: doc.received ? '#2F6B4F' : '#D97706' }} />
                  <div className="flex-1 min-w-0">
                    <p className="text-xs font-medium truncate" style={{ color: G.primary }}>{doc.name}</p>
                    <p className="text-[9px]" style={{ color: G.secondary }}>{doc.required ? 'Required' : 'Optional'}</p>
                  </div>
                  <span className="text-[9px] font-bold px-1.5 py-0.5 rounded-full shrink-0"
                    style={{ background: doc.received ? '#DCFCE7' : '#FEF9C3', color: doc.received ? '#15803D' : '#A16207' }}>
                    {doc.received ? 'Received' : 'Pending'}
                  </span>
                </div>
              ))}
            </div>
          )}

          {tab === 'queries' && (
            <div className="space-y-3">
              {full?.queries.length === 0 && <p className="text-xs" style={{ color: G.icon }}>No queries yet.</p>}
              {full?.queries.map(q => {
                const open = q.status === 'open'
                return (
                  <div key={q.id} className="rounded-xl p-3" style={{ background: open ? '#FFFBEB' : G.canvas, border: `1.5px solid ${open ? '#FCD34D' : G.border}` }}>
                    <div className="flex items-center gap-2 mb-2">
                      <Avatar name={q.by} size="xs" />
                      <span className="text-[10px] font-semibold" style={{ color: G.primary }}>{q.by}</span>
                      <span className="text-[9px]" style={{ color: G.icon }}>{dayTime(q.raised_at)}</span>
                      <span className="ml-auto text-[9px] font-bold px-1.5 py-0.5 rounded-full" style={{ background: open ? '#FEF3C7' : '#DCFCE7', color: open ? '#92400E' : '#15803D' }}>{open ? 'Open' : 'Resolved'}</span>
                    </div>
                    <p className="text-xs" style={{ color: G.secondary }}>{q.question}</p>
                    {q.response && <p className="text-xs mt-1 font-medium" style={{ color: G.primary }}>Answer: {q.response}</p>}
                    {open && (
                      <div className="flex gap-2 mt-2">
                        <input value={answers[q.id] ?? ''} onChange={e => setAnswers(a => ({ ...a, [q.id]: e.target.value }))} placeholder="Answer (optional)"
                          className="flex-1 rounded-lg px-2 py-1 text-[11px] outline-none" style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }} />
                        <button disabled={change.isPending} onClick={() => change.mutate({ run: () => workApi.resolveQuery(item.id, q.id, answers[q.id] || undefined), message: 'Query closed' })}
                          className="text-[10px] font-semibold px-2 py-1 rounded-lg" style={{ background: '#F0FDF4', color: '#2F6B4F' }}>Mark Resolved</button>
                      </div>
                    )}
                  </div>
                )
              })}
              <div className="flex gap-2">
                <input value={newQuery} onChange={e => setNewQuery(e.target.value)}
                  placeholder="Raise a new query…"
                  className="flex-1 rounded-xl px-3 py-2 text-xs outline-none"
                  style={{ background: G.canvas, border: `1.5px solid ${G.border}`, color: G.primary }} />
                <button disabled={change.isPending} onClick={() => { if (newQuery.trim()) once(() => change.mutateAsync({ run: () => workApi.query(item.id, newQuery.trim()), message: 'Query sent to the CA' }), () => setNewQuery('')) }}
                  className="px-3 py-2 rounded-xl text-xs font-semibold text-white"
                  style={{ background: '#3D6B5E' }}>
                  <Send className="h-3.5 w-3.5" />
                </button>
              </div>
            </div>
          )}

          {tab === 'comments' && (
            <div className="space-y-3">
              {full?.comments.length === 0 && <p className="text-xs" style={{ color: G.icon }}>No comments yet.</p>}
              {full?.comments.map(c => (
                <div key={c.id} className="flex gap-2.5">
                  <Avatar name={c.author} size="xs" />
                  <div className="flex-1 rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                    <div className="flex items-center gap-2 mb-1">
                      <span className="text-[10px] font-semibold" style={{ color: G.primary }}>{c.author}</span>
                      <span className="text-[9px]" style={{ color: G.icon }}>{dayTime(c.created_at)}</span>
                    </div>
                    <p className="text-xs" style={{ color: G.secondary }}>{c.text}</p>
                  </div>
                </div>
              ))}
              <div className="flex gap-2 mt-2">
                <input value={newComment} onChange={e => setNewComment(e.target.value)}
                  placeholder="Add a comment…"
                  className="flex-1 rounded-xl px-3 py-2 text-xs outline-none"
                  style={{ background: G.canvas, border: `1.5px solid ${G.border}`, color: G.primary }} />
                <button disabled={change.isPending} onClick={() => { if (newComment.trim()) once(() => change.mutateAsync({ run: () => workApi.comment(item.id, newComment.trim()) }), () => setNewComment('')) }}
                  className="px-3 py-2 rounded-xl text-xs font-semibold text-white"
                  style={{ background: '#3D6B5E' }}>
                  <Send className="h-3.5 w-3.5" />
                </button>
              </div>
            </div>
          )}
        </div>
      </div>
    </>
  )
}

// ─── Choices in the create form ───────────────────────────────────────────────
const GST_RETURN_TYPES = ['GSTR-1', 'GSTR-1A', 'GSTR-3B', 'GSTR-9', 'GSTR-9C']
const TDS_RETURN_TYPES = ['138-TDS (24Q)', '140-TDS (26Q)', '144-TDS (27Q)', '143-TDS (27EQ)']
const AUDIT_TYPES = ['Statutory Audit', 'Tax Audit', 'Internal Audit', 'GST Audit']
const NOTICE_TYPES = ['GST SCN', 'IT Scrutiny', 'Assessment Notice', 'Demand Notice']
const MONTHS = ['April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December', 'January', 'February', 'March']
const QUARTERS = ['Q1 (Apr–Jun)', 'Q2 (Jul–Sep)', 'Q3 (Oct–Dec)', 'Q4 (Jan–Mar)']

// ─── Create Work Item Modal (3-step: Company → Module → Task) ─────────────────
const WORK_CATEGORIES = [
  { id: 'gst_filing', label: 'GST', icon: FileText, color: '#3D6B5E', desc: 'GSTR-1, GSTR-3B, GSTR-9, GSTR-9C', moduleKey: 'gst_enabled' as const },
  { id: 'tds_filing', label: 'TDS', icon: ReceiptText, color: '#5C5F63', desc: '138-TDS, 140-TDS, 144-TDS, 143-TDS', moduleKey: 'tds_enabled' as const },
  { id: 'audit', label: 'Audit', icon: Scale, color: '#3D6B5E', desc: 'Statutory Audit, Tax Audit, Internal Audit', moduleKey: 'audit_enabled' as const },
  { id: 'notice', label: 'Government Notice', icon: ShieldAlert, color: '#B42318', desc: 'GST SCN, IT Notice, Assessment' },
  { id: 'doc_request', label: 'Document Request', icon: FolderOpen, color: '#D97706', desc: 'Collect documents from client' },
  { id: 'client_followup', label: 'Client Follow-up', icon: Users, color: '#3B6B8C', desc: 'Pending responses, clarifications' },
  { id: 'internal', label: 'Internal Task', icon: Layers, color: '#6E7176', desc: 'Admin, team, or internal work' },
]

const OTHERS_MODULE = {
  id: 'others',
  label: 'Others',
  icon: Layers,
  color: '#6E7176',
  desc: 'Custom task — describe the work required',
}

type SelectableModule = WorkType | 'others'

function getEligibleModules(clientId: string, c?: WorkClient) {
  if (clientId === 'others') return WORK_CATEGORIES.filter(c => c.moduleKey)
  if (!c) return []
  return WORK_CATEGORIES.filter(cat => {
    if (cat.moduleKey === 'gst_enabled') return c.gst_enabled
    if (cat.moduleKey === 'tds_enabled') return c.tds_enabled
    if (cat.moduleKey === 'audit_enabled') return c.audit_enabled
    return cat.id !== 'internal'
  })
}

function gstAutoDueDate(returnType: string, periodMonth: string): string {
  if (!periodMonth) return ''
  const parsed = new Date(`1 ${periodMonth}`)
  if (isNaN(parsed.getTime())) return ''
  const y = parsed.getFullYear()
  const m = parsed.getMonth()
  const nextM = (m + 1) % 12
  const nextY = m === 11 ? y + 1 : y
  const dayMap: Record<string, number> = {
    'GSTR-1': 11, 'GSTR-1A': 13, 'GSTR-3B': 20, 'GSTR-2B': 14, 'GSTR-9': 31, 'GSTR-9C': 31,
  }
  if (returnType === 'GSTR-9' || returnType === 'GSTR-9C') return `${y + 1}-12-31`
  const day = dayMap[returnType] ?? 20
  return `${nextY}-${String(nextM + 1).padStart(2, '0')}-${String(day).padStart(2, '0')}`
}

function CreateModal({ onClose, onSubmit, saving, initialDueDate }: {
  onClose: () => void
  onSubmit: (item: NewWork) => void
  saving: boolean
  initialDueDate?: string
}) {
  const { team, clients } = useContext(Board)
  const [step, setStep] = useState<1 | 2 | 3>(1)
  const [clientId, setClientId] = useState('')
  const [otherCompanyName, setOtherCompanyName] = useState('')
  const [selectedCat, setSelectedCat] = useState<SelectableModule | ''>('')
  const [title, setTitle] = useState('')
  const [assignees, setAssignees] = useState<string[]>([])
  const [lead, setLead] = useState('')
  const [reminders, setReminders] = useState<ReminderPrefs>(DEFAULT_REMINDERS)
  const [priority, setPriority] = useState<Priority>('medium')
  const [dueDate, setDueDate] = useState(initialDueDate ?? '')
  const [taskDeadline, setTaskDeadline] = useState('')
  const [gstFilingDueDate, setGstFilingDueDate] = useState('')
  const [description, setDescription] = useState('')
  const [gstin, setGstin] = useState('')
  const [gstReturnType, setGstReturnType] = useState('')
  const [month, setMonth] = useState('')
  const [tdsReturnType, setTdsReturnType] = useState('')
  const [quarter, setQuarter] = useState('')
  const [auditType, setAuditType] = useState('')
  const [noticeNo, setNoticeNo] = useState('')
  const [authority, setAuthority] = useState('')
  const [noticeType, setNoticeType] = useState('')

  const isOthersCompany = clientId === 'others'
  const selectedClient = clients.find(c => c.id === clientId)
  const client = isOthersCompany ? otherCompanyName.trim() : (selectedClient?.name ?? '')
  const tan = selectedClient?.tan ?? ''
  const eligibleModules = getEligibleModules(clientId, selectedClient)

  const fyNow = new Date().getMonth() < 3 ? new Date().getFullYear() - 1 : new Date().getFullYear()
  const [fy, setFy] = useState(`${fyNow}-${String(fyNow + 1).slice(2)}`)
  const FY_OPTIONS = [1, 0, -1, -2].map(n => `${fyNow + n}-${String(fyNow + n + 1).slice(2)}`)
  const monthYear = month ? `${month} ${Number(fy.slice(0, 4)) + (['January', 'February', 'March'].includes(month) ? 1 : 0)}` : ''
  const gstComputedDue = gstAutoDueDate(gstReturnType, monthYear)
  const displayedGstFilingDue = gstFilingDueDate || gstComputedDue
  const isOthersModule = selectedCat === 'others'
  const isGstModule = selectedCat === 'gst_filing'

  const stepLabels: Record<number, string> = { 1: 'Select Company', 2: 'Select Module', 3: 'Task Details' }
  const canContinueStep1 = !!clientId && (!isOthersCompany || !!otherCompanyName.trim())
  const canContinueStep2 = !!selectedCat

  const canSubmit = (() => {
    if (!client || !lead || assignees.length === 0 || !selectedCat) return false
    if (isOthersModule) return !!description.trim() && !!dueDate
    if (isGstModule) return !!taskDeadline && !!gstReturnType && !!month
    return !!dueDate
  })()

  function resetModuleFields() {
    setSelectedCat('')
    setGstin(''); setGstReturnType(''); setMonth('')
    setTdsReturnType(''); setQuarter('')
    setAuditType(''); setNoticeNo(''); setAuthority(''); setNoticeType('')
    setDescription(''); setDueDate(''); setTaskDeadline(''); setGstFilingDueDate('')
  }

  function handleClientChange(id: string) {
    setClientId(id)
    resetModuleFields()
    if (id !== 'others') setOtherCompanyName('')
  }

  function handleSubmit() {
    if (!canSubmit || !selectedCat) return
    const workType: WorkType = isOthersModule ? 'internal' : (selectedCat as WorkType)
    const finalDueDate = isGstModule ? taskDeadline : dueDate
    const finalDescription = isOthersModule
      ? description.trim()
      : isGstModule && displayedGstFilingDue
        ? `${description ? description + '\n\n' : ''}GST filing due: ${displayedGstFilingDue}`
        : description

    const name = isOthersModule ? description.trim().split('\n')[0].slice(0, 120)
      : isGstModule ? `${gstReturnType} Filing: ${monthYear}`
      : selectedCat === 'tds_filing' ? `TDS Return ${tdsReturnType || ''}: ${quarter ? `${quarter} ` : ''}FY ${fy}`.replace('  ', ' ')
      : selectedCat === 'audit' ? `${auditType || 'Audit'} FY ${fy}`
      : selectedCat === 'notice' ? `${noticeType || 'Notice'}${noticeNo ? ` ${noticeNo}` : ''}`
      : WORK_CATEGORIES.find(c => c.id === selectedCat)!.label
    const ids = assignees.map(n => team.find(t => t.name === n)!.id)
    onSubmit({
      type: workType, title: title.trim() || name, description: finalDescription || undefined,
      ...(isOthersCompany ? { client_name: otherCompanyName.trim() } : { client_id: clientId }),
      priority, due_date: finalDueDate, assignee_ids: ids, lead_id: team.find(t => t.name === lead)!.id, reminders,
      tags: isOthersModule ? ['Others'] : [],
      ...(['gst_filing', 'tds_filing', 'audit'].includes(selectedCat) && { fy }),
      ...(isGstModule && { gstin: gstin || undefined, form_type: gstReturnType, return_period: monthYear }),
      ...(selectedCat === 'tds_filing' && { form_type: tdsReturnType || undefined, quarter: quarter || undefined }),
      ...(selectedCat === 'audit' && { audit_type: auditType || undefined }),
      ...(selectedCat === 'notice' && { notice_no: noticeNo || undefined, authority: authority || undefined, severity: noticeType || undefined }),
    })
  }

  const inputBase: React.CSSProperties = {
    background: G.canvas, border: `1px solid ${G.border}`, color: G.primary,
    borderRadius: 10, padding: '8px 12px', width: '100%', fontSize: 12, outline: 'none',
  }
  const labelCls = 'block text-[10px] font-semibold uppercase tracking-wider mb-1'

  return (
    <div className="fixed inset-0 z-50 bg-black/30 backdrop-blur-sm flex items-center justify-center p-4">
      <div className="w-full flex flex-col"
        style={{ maxWidth: 560, maxHeight: '88vh', background: G.white, border: `1px solid ${G.border}`, borderRadius: 16 }}>
        <div className="px-5 py-4 flex items-center justify-between flex-shrink-0"
          style={{ borderBottom: `1px solid ${G.border}` }}>
          <div>
            <div className="flex items-center gap-2 mb-0.5">
              {[1, 2, 3].map(s => (
                <div key={s} className="flex items-center gap-1">
                  <div className="flex h-5 w-5 items-center justify-center rounded-full text-[9px] font-bold"
                    style={{
                      background: s < step ? '#2F6B4F' : s === step ? '#3D6B5E' : G.border,
                      color: s <= step ? '#fff' : G.icon,
                    }}>
                    {s < step ? '✓' : s}
                  </div>
                  {s < 3 && <div className="w-6 h-px" style={{ background: s < step ? '#2F6B4F' : G.border }} />}
                </div>
              ))}
            </div>
            <h2 className="text-sm font-bold mt-1" style={{ color: G.primary }}>{stepLabels[step]}</h2>
          </div>
          <button onClick={onClose} className="p-1.5 rounded-lg" style={{ background: G.canvas }}>
            <X className="h-4 w-4" style={{ color: G.secondary }} />
          </button>
        </div>

        <div className="overflow-y-auto flex-1 p-4">
          {step === 1 && (
            <div className="space-y-3">
              <p className="text-xs" style={{ color: G.secondary }}>
                Select the company this task belongs to. Enabled modules will be shown in the next step.
              </p>
              <div>
                <label className={labelCls} style={{ color: G.icon }}>Company *</label>
                <select value={clientId} onChange={e => handleClientChange(e.target.value)}
                  className="appearance-none" style={inputBase}>
                  <option value="">Select company…</option>
                  {clients.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}
                  <option value="others">Others</option>
                </select>
              </div>
              {isOthersCompany && (
                <div>
                  <label className={labelCls} style={{ color: G.icon }}>Company Name *</label>
                  <input value={otherCompanyName} onChange={e => setOtherCompanyName(e.target.value)}
                    placeholder="Enter company or client name…" style={inputBase} />
                </div>
              )}
              {selectedClient && (
                <div className="rounded-xl px-3 py-2.5" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                  <p className="text-[10px] font-semibold mb-1.5" style={{ color: G.icon }}>Enabled modules</p>
                  <div className="flex flex-wrap gap-1.5">
                    {selectedClient.gst_enabled && (
                      <span className="text-[9px] px-1.5 py-0.5 rounded font-bold" style={{ background: '#EEF4F2', color: '#3B6B8C' }}>GST</span>
                    )}
                    {selectedClient.tds_enabled && (
                      <span className="text-[9px] px-1.5 py-0.5 rounded font-bold" style={{ background: '#FFFBEB', color: '#D97706' }}>TDS</span>
                    )}
                    {selectedClient.audit_enabled && (
                      <span className="text-[9px] px-1.5 py-0.5 rounded font-bold" style={{ background: '#F0FDF4', color: '#2F6B4F' }}>Audit</span>
                    )}
                    {!selectedClient.gst_enabled && !selectedClient.tds_enabled && !selectedClient.audit_enabled && (
                      <span className="text-[10px]" style={{ color: G.icon }}>No modules enabled</span>
                    )}
                  </div>
                </div>
              )}
            </div>
          )}

          {step === 2 && (
            <div className="space-y-3">
              <div className="flex items-center gap-2 px-3 py-2 rounded-xl" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                <span className="text-[10px] font-semibold" style={{ color: G.icon }}>Company</span>
                <span className="text-xs font-bold" style={{ color: G.primary }}>{client}</span>
              </div>
              <p className="text-xs" style={{ color: G.secondary }}>
                {isOthersCompany
                  ? 'Choose a module for this task, or select Others for a custom task.'
                  : 'Modules enabled for this company. Select Others for a custom task outside standard modules.'}
              </p>
              <div className="grid grid-cols-2 gap-2">
                {eligibleModules.map(cat => {
                  const Icon = cat.icon
                  const active = selectedCat === cat.id
                  return (
                    <button key={cat.id} onClick={() => setSelectedCat(cat.id as SelectableModule)}
                      className="flex items-start gap-3 rounded-xl p-3 text-left transition-all"
                      style={{
                        background: active ? cat.color + '12' : G.canvas,
                        border: `1.5px solid ${active ? cat.color : G.border}`,
                      }}>
                      <div className="h-8 w-8 rounded-lg flex items-center justify-center shrink-0"
                        style={{ background: cat.color + '18' }}>
                        <Icon className="h-4 w-4" style={{ color: cat.color }} />
                      </div>
                      <div>
                        <p className="text-xs font-semibold" style={{ color: active ? cat.color : G.primary }}>{cat.label}</p>
                        <p className="text-[9px] mt-0.5" style={{ color: G.icon }}>{cat.desc}</p>
                      </div>
                    </button>
                  )
                })}
                {(() => {
                  const cat = OTHERS_MODULE
                  const Icon = cat.icon
                  const active = selectedCat === 'others'
                  return (
                    <button onClick={() => setSelectedCat('others')}
                      className="flex items-start gap-3 rounded-xl p-3 text-left transition-all"
                      style={{
                        background: active ? cat.color + '12' : G.canvas,
                        border: `1.5px solid ${active ? cat.color : G.border}`,
                      }}>
                      <div className="h-8 w-8 rounded-lg flex items-center justify-center shrink-0"
                        style={{ background: cat.color + '18' }}>
                        <Icon className="h-4 w-4" style={{ color: cat.color }} />
                      </div>
                      <div>
                        <p className="text-xs font-semibold" style={{ color: active ? cat.color : G.primary }}>{cat.label}</p>
                        <p className="text-[9px] mt-0.5" style={{ color: G.icon }}>{cat.desc}</p>
                      </div>
                    </button>
                  )
                })()}
              </div>
              {!isOthersCompany && eligibleModules.length === 0 && (
                <p className="text-xs px-3 py-2 rounded-xl" style={{ background: '#FFFBEB', color: '#92400E', border: '1px solid #FDE68A' }}>
                  No modules are enabled for this company. Use Others to create a custom task.
                </p>
              )}
            </div>
          )}

          {step === 3 && (
            <div className="space-y-3">
              <div className="flex items-center gap-2 px-3 py-2 rounded-xl" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                <span className="text-[10px] font-semibold" style={{ color: G.icon }}>Company</span>
                <span className="text-xs font-bold" style={{ color: G.primary }}>{client}</span>
                <div className="w-px h-3" style={{ background: G.border }} />
                <span className="text-[10px] font-semibold" style={{ color: G.icon }}>Module</span>
                <span className="text-xs font-bold" style={{ color: '#3D6B5E' }}>
                  {isOthersModule ? OTHERS_MODULE.label : WORK_CATEGORIES.find(c => c.id === selectedCat)?.label}
                </span>
              </div>

              <div>
                <label className={labelCls} style={{ color: G.icon }}>Title (filled in for you if left empty)</label>
                <input value={title} onChange={e => setTitle(e.target.value)} maxLength={255} style={inputBase} />
              </div>
              {['gst_filing', 'tds_filing', 'audit'].includes(selectedCat) && (
                <div>
                  <label className={labelCls} style={{ color: G.icon }}>Financial Year</label>
                  <select value={fy} onChange={e => setFy(e.target.value)} className="appearance-none" style={inputBase}>
                    {FY_OPTIONS.map(y => <option key={y} value={y}>{y}</option>)}
                  </select>
                </div>
              )}

              {isOthersModule && (
                <>
                  <AssigneePicker
                    team={team}
                    selected={assignees}
                    lead={lead}
                    onChange={(sel, ld) => { setAssignees(sel); setLead(ld) }}
                  />
                  <div>
                    <label className={labelCls} style={{ color: G.icon }}>Priority</label>
                    <select value={priority} onChange={e => setPriority(e.target.value as Priority)} className="appearance-none" style={inputBase}>
                      <option value="critical">Critical</option><option value="high">High</option>
                      <option value="medium">Medium</option><option value="low">Low</option>
                    </select>
                  </div>
                  <div>
                    <label className={labelCls} style={{ color: G.icon }}>Due Date *</label>
                    <input type="date" value={dueDate} onChange={e => setDueDate(e.target.value)} style={inputBase} />
                  </div>
                  <div>
                    <label className={labelCls} style={{ color: G.icon }}>Task Description *</label>
                    <textarea rows={4} value={description} onChange={e => setDescription(e.target.value)}
                      placeholder="Describe the task — what needs to be done, context, and any relevant details…"
                      style={{ ...inputBase, resize: 'vertical' }} />
                    {!description.trim() && (
                      <p className="text-[10px] mt-1" style={{ color: '#B42318' }}>Description is required for Others tasks.</p>
                    )}
                  </div>
                  <ReminderSettings value={reminders} onChange={setReminders} dueDate={dueDate} />
                </>
              )}

              {!isOthersModule && (
                <>
                  <AssigneePicker
                    team={team}
                    selected={assignees}
                    lead={lead}
                    onChange={(sel, ld) => { setAssignees(sel); setLead(ld) }}
                  />
                  <div>
                    <label className={labelCls} style={{ color: G.icon }}>Priority</label>
                    <select value={priority} onChange={e => setPriority(e.target.value as Priority)} className="appearance-none" style={inputBase}>
                      <option value="critical">Critical</option><option value="high">High</option>
                      <option value="medium">Medium</option><option value="low">Low</option>
                    </select>
                  </div>

                  {isGstModule && (
                    <>
                      <div>
                        <label className={labelCls} style={{ color: G.icon }}>GSTIN</label>
                        <select value={gstin} onChange={e => setGstin(e.target.value)} className="appearance-none" style={inputBase}>
                          <option value="">Select GSTIN…</option>
                          {(selectedClient?.gstins ?? []).map(g => <option key={g} value={g}>{g}</option>)}
                        </select>
                      </div>
                      <div className="grid grid-cols-2 gap-3">
                        <div>
                          <label className={labelCls} style={{ color: G.icon }}>Return Type *</label>
                          <select value={gstReturnType} onChange={e => setGstReturnType(e.target.value)} className="appearance-none" style={inputBase}>
                            <option value="">Select…</option>
                            {GST_RETURN_TYPES.map(r => <option key={r} value={r}>{r}</option>)}
                          </select>
                        </div>
                        <div>
                          <label className={labelCls} style={{ color: G.icon }}>Month *</label>
                          <select value={month} onChange={e => setMonth(e.target.value)} className="appearance-none" style={inputBase}>
                            <option value="">Select…</option>
                            {MONTHS.map(m => <option key={m} value={m}>{m}</option>)}
                          </select>
                        </div>
                      </div>
                      <div className="rounded-xl p-3" style={{ background: displayedGstFilingDue ? '#EEF4F2' : G.canvas, border: `1px solid ${displayedGstFilingDue ? '#3D6B5E44' : G.border}` }}>
                        <div className="flex items-center justify-between mb-1.5">
                          <label className={labelCls} style={{ color: displayedGstFilingDue ? '#3D6B5E' : G.icon }}>GST Filing Due Date</label>
                          {gstComputedDue && !gstFilingDueDate && (
                            <span className="text-[9px] font-bold px-2 py-0.5 rounded-full" style={{ background: '#3D6B5E18', color: '#3D6B5E' }}>Auto-computed</span>
                          )}
                        </div>
                        <input type="date" value={displayedGstFilingDue} onChange={e => setGstFilingDueDate(e.target.value)}
                          style={{ ...inputBase, background: '#fff' }} />
                        {displayedGstFilingDue ? (
                          <p className="text-[10px] mt-1.5" style={{ color: '#3D6B5E' }}>
                            Statutory due date for {gstReturnType || 'return'} ({month || 'period'}) — override if needed.
                          </p>
                        ) : (
                          <p className="text-[10px] mt-1" style={{ color: G.icon }}>Select Return Type + Month to auto-fill the GST filing due date.</p>
                        )}
                      </div>
                      <div className="rounded-xl p-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                        <label className={labelCls} style={{ color: G.icon }}>Task Deadline *</label>
                        <input type="date" value={taskDeadline} onChange={e => setTaskDeadline(e.target.value)}
                          style={{ ...inputBase, background: G.white }} />
                        <p className="text-[10px] mt-1.5" style={{ color: G.secondary }}>
                          Internal deadline for your team (can be before the GST filing due date).
                        </p>
                      </div>
                    </>
                  )}

                  {!isGstModule && (
                    <div>
                      <label className={labelCls} style={{ color: G.icon }}>Due Date *</label>
                      <input type="date" value={dueDate} onChange={e => setDueDate(e.target.value)} style={inputBase} />
                    </div>
                  )}

                  {selectedCat === 'tds_filing' && (
                    <>
                      <div>
                        <label className={labelCls} style={{ color: G.icon }}>TAN (Auto-filled)</label>
                        <input value={tan} disabled style={{ ...inputBase, opacity: 0.6 }} />
                      </div>
                      <div className="grid grid-cols-2 gap-3">
                        <div>
                          <label className={labelCls} style={{ color: G.icon }}>Return Type</label>
                          <select value={tdsReturnType} onChange={e => setTdsReturnType(e.target.value)} className="appearance-none" style={inputBase}>
                            <option value="">Select…</option>
                            {TDS_RETURN_TYPES.map(r => <option key={r} value={r}>{r}</option>)}
                          </select>
                        </div>
                        <div>
                          <label className={labelCls} style={{ color: G.icon }}>Quarter</label>
                          <select value={quarter} onChange={e => setQuarter(e.target.value)} className="appearance-none" style={inputBase}>
                            <option value="">Select…</option>
                            {QUARTERS.map(q => <option key={q} value={q}>{q}</option>)}
                          </select>
                        </div>
                      </div>
                    </>
                  )}
                  {selectedCat === 'audit' && (
                    <div>
                      <label className={labelCls} style={{ color: G.icon }}>Audit Type</label>
                      <select value={auditType} onChange={e => setAuditType(e.target.value)} className="appearance-none" style={inputBase}>
                        <option value="">Select…</option>
                        {AUDIT_TYPES.map(a => <option key={a} value={a}>{a}</option>)}
                      </select>
                    </div>
                  )}
                  {selectedCat === 'notice' && (
                    <>
                      <div>
                        <label className={labelCls} style={{ color: G.icon }}>Notice Number</label>
                        <input value={noticeNo} onChange={e => setNoticeNo(e.target.value)} style={inputBase} />
                      </div>
                      <div className="grid grid-cols-2 gap-3">
                        <div>
                          <label className={labelCls} style={{ color: G.icon }}>Authority</label>
                          <input value={authority} onChange={e => setAuthority(e.target.value)} style={inputBase} />
                        </div>
                        <div>
                          <label className={labelCls} style={{ color: G.icon }}>Notice Type</label>
                          <select value={noticeType} onChange={e => setNoticeType(e.target.value)} className="appearance-none" style={inputBase}>
                            <option value="">Select…</option>
                            {NOTICE_TYPES.map(n => <option key={n} value={n}>{n}</option>)}
                          </select>
                        </div>
                      </div>
                    </>
                  )}
                  <ReminderSettings value={reminders} onChange={setReminders} dueDate={isGstModule ? taskDeadline || dueDate : dueDate} />
                  <div>
                    <label className={labelCls} style={{ color: G.icon }}>Notes (optional)</label>
                    <textarea rows={2} value={description} onChange={e => setDescription(e.target.value)}
                      placeholder="Additional notes…" style={{ ...inputBase, resize: 'vertical' }} />
                  </div>
                </>
              )}
            </div>
          )}
        </div>

        <div className="px-4 pb-4 pt-3 flex items-center gap-3 flex-shrink-0" style={{ borderTop: `1px solid ${G.border}` }}>
          {step > 1 && (
            <button onClick={() => setStep((s) => (s - 1) as 1 | 2 | 3)}
              className="px-4 py-2.5 rounded-xl text-sm font-semibold"
              style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>
              ← Back
            </button>
          )}
          <div className="flex-1" />
          {step < 3 ? (
            <button
              disabled={step === 1 ? !canContinueStep1 : !canContinueStep2}
              onClick={() => setStep((s) => (s + 1) as 1 | 2 | 3)}
              className="px-5 py-2.5 rounded-xl text-sm font-bold text-white disabled:opacity-40"
              style={{ background: G.primary }}>
              Continue →
            </button>
          ) : (
            <button disabled={!canSubmit || saving} onClick={handleSubmit}
              className="px-5 py-2.5 rounded-xl text-sm font-bold text-white disabled:opacity-40"
              style={{ background: '#3D6B5E' }}>
              {saving ? 'Saving…' : 'Create Work Item'}
            </button>
          )}
        </div>
      </div>
    </div>
  )
}

// ─── Ops Panel (admin/article — unchanged) ────────────────────────────────────
function OpsPanel({
  items, currentUserName, isArticle: isArticleView, pendingActions, adminView, onResolve,
}: {
  items: WorkItem[]
  currentUserName?: string
  isArticle: boolean
  pendingActions: PendingAction[]
  adminView: boolean
  onResolve?: (id: string, approve: boolean) => void
}) {
  const { team } = useContext(Board)
  if (adminView) {
    return (
      <div className="flex flex-col gap-4 h-full overflow-y-auto">
        <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="flex items-center gap-2 mb-3">
            <Users className="h-3.5 w-3.5" style={{ color: G.secondary }} />
            <p className="text-xs font-bold" style={{ color: G.primary }}>Team Overview</p>
          </div>
          {team.map(member => {
            const memberItems = items.filter(i => i.assigned_to === member.name || i.assignees?.includes(member.name) || i.lead_assignee === member.name)
            const active = memberItems.filter(i => i.queue !== 'done').length
            const done = memberItems.filter(i => i.queue === 'done').length
            const total = active + done
            const pct = total > 0 ? (done / total) * 100 : 0
            return (
              <div key={member.id} className="mb-3 last:mb-0">
                <div className="flex items-center justify-between mb-1">
                  <div>
                    <p className="text-xs font-semibold" style={{ color: G.primary }}>{member.name}</p>
                    <p className="text-[9px]" style={{ color: G.icon }}>{member.role}</p>
                  </div>
                  <p className="text-[10px]" style={{ color: G.secondary }}>{active} active · {done} done</p>
                </div>
                <div className="h-1.5 w-full rounded-full" style={{ background: G.canvas }}>
                  <div className="h-1.5 rounded-full" style={{ width: `${pct}%`, background: G.primary }} />
                </div>
              </div>
            )
          })}
        </div>
        <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="flex items-center gap-2 mb-3">
            <AlertCircle className="h-3.5 w-3.5" style={{ color: G.secondary }} />
            <p className="text-xs font-bold" style={{ color: G.primary }}>Pending Actions</p>
            {pendingActions.length > 0 && (
              <span className="text-[9px] font-bold px-1.5 py-0.5 rounded-full ml-auto"
                style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>
                {pendingActions.length}
              </span>
            )}
          </div>
          {pendingActions.length === 0 ? (
            <p className="text-[10px]" style={{ color: G.icon }}>No pending actions.</p>
          ) : (
            <div className="space-y-2">
              {pendingActions.map(action => {
                const cfg = ADMIN_PENDING_TYPE_CFG[action.type]
                const Icon = cfg.icon
                return (
                  <div key={action.id} className="rounded-xl p-3"
                    style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                    <div className="flex items-center gap-1.5 mb-1.5">
                      <Icon className="h-3 w-3 shrink-0" style={{ color: G.secondary }} />
                      <span className="text-[9px] font-semibold" style={{ color: G.secondary }}>{cfg.label}</span>
                      <span className="text-[9px] ml-auto" style={{ color: G.icon }}>{dayTime(action.created_at)}</span>
                    </div>
                    <p className="text-[10px] font-semibold truncate mb-0.5" style={{ color: G.primary }}>{action.work_item_title}</p>
                    <p className="text-[9px] mb-0.5" style={{ color: G.secondary }}>{action.client}</p>
                    <p className="text-[9px] mb-2" style={{ color: G.icon }}>by {action.requested_by}{action.new_date ? ` · Proposed: ${day(action.new_date)}` : ''}</p>
                    {action.note && <p className="text-[9px] mb-2" style={{ color: G.secondary }}>{action.note}</p>}
                    <div className="flex gap-2">
                      <button onClick={() => onResolve?.(action.id, true)} className="text-[10px] font-semibold px-2.5 py-1 rounded-lg text-white" style={{ background: G.primary }}>
                        {action.type === 'extension_request' ? 'Approve new date' : 'Mark Done'}
                      </button>
                      {action.type === 'extension_request' && (
                        <button onClick={() => onResolve?.(action.id, false)} className="text-[10px] font-semibold px-2.5 py-1 rounded-lg" style={{ background: G.white, border: `1px solid ${G.border}`, color: '#B42318' }}>Not approved</button>
                      )}
                    </div>
                  </div>
                )
              })}
            </div>
          )}
        </div>
        <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="flex items-center gap-2 mb-3">
            <Calendar className="h-3.5 w-3.5" style={{ color: '#3B6B8C' }} />
            <p className="text-xs font-bold" style={{ color: G.primary }}>Upcoming Deadlines</p>
          </div>
          <div className="space-y-2">
            {[...items].filter(i => i.queue !== 'done').sort((a, b) => a.days_remaining - b.days_remaining).slice(0, 4).map(item => (
              <div key={item.id} className="flex items-center gap-2">
                <TypeChip type={item.type} />
                <div className="flex-1 min-w-0">
                  <p className="text-[10px] font-semibold truncate" style={{ color: G.primary }}>{item.title}</p>
                </div>
                <Avatar name={item.assigned_to} size="xs" />
                <DaysBadge days={item.days_remaining} />
              </div>
            ))}
          </div>
        </div>
      </div>
    )
  }

  const filtered = isArticleView && currentUserName ? items.filter(i => i.assigned_to === currentUserName || i.assignees?.includes(currentUserName) || i.lead_assignee === currentUserName) : items
  const overdue = filtered.filter(i => i.days_remaining < 0 && i.queue !== 'done')
  const today = filtered.filter(i => i.days_remaining >= 0 && i.days_remaining <= 1 && i.queue !== 'done')
  const upcoming = filtered.filter(i => i.days_remaining > 1 && i.days_remaining <= 5 && i.queue !== 'done')
  const highRisk = filtered.filter(i => i.score >= 70 && i.queue !== 'done').slice(0, 3)
  const myPending = isArticleView && currentUserName
    ? pendingActions.filter(a => a.requested_by === currentUserName) : []

  const PENDING_TYPE_CFG: Record<PendingAction['type'], { icon: React.ElementType; label: string }> = {
    in_review: { icon: ScanEye, label: 'Ready for Review' },
    extension_request: { icon: CalendarClock, label: 'Extension Request' },
    doc_request: { icon: FileUp, label: 'Doc Request' },
    query: { icon: MessageSquare, label: 'Query' },
  }

  return (
    <div className="flex flex-col gap-4 h-full overflow-y-auto">
      {isArticleView && (
        <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="flex items-center gap-2 mb-3">
            <Send className="h-3.5 w-3.5" style={{ color: G.secondary }} />
            <p className="text-xs font-bold" style={{ color: G.primary }}>Sent to Admin</p>
          </div>
          {myPending.length === 0 ? (
            <p className="text-[10px]" style={{ color: G.icon }}>No pending requests.</p>
          ) : (
            <div className="space-y-2">
              {myPending.slice(0, 3).map(a => {
                const cfg = PENDING_TYPE_CFG[a.type]
                const Icon = cfg.icon
                return (
                  <div key={a.id} className="flex items-center gap-2 rounded-lg p-2"
                    style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                    <Icon className="h-3 w-3 shrink-0" style={{ color: G.icon }} />
                    <div className="flex-1 min-w-0">
                      <p className="text-[10px] font-semibold truncate" style={{ color: G.primary }}>{a.work_item_title}</p>
                      <p className="text-[9px]" style={{ color: G.icon }}>{cfg.label} · {dayTime(a.created_at)}</p>
                    </div>
                  </div>
                )
              })}
            </div>
          )}
        </div>
      )}
      <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
        <div className="flex items-center gap-2 mb-3">
          <Star className="h-3.5 w-3.5" style={{ color: '#F59E0B' }} />
          <p className="text-xs font-bold" style={{ color: G.primary }}>Today's Focus</p>
        </div>
        <div className="space-y-2">
          {today.slice(0, 3).map(item => (
            <div key={item.id} className="flex items-center gap-2">
              <PriorityDot priority={item.priority} />
              <div className="flex-1 min-w-0">
                <p className="text-[10px] font-semibold truncate" style={{ color: G.primary }}>{item.title}</p>
                <p className="text-[9px]" style={{ color: G.icon }}>{item.client}</p>
              </div>
              <DaysBadge days={item.days_remaining} />
            </div>
          ))}
          {today.length === 0 && <p className="text-[10px]" style={{ color: G.icon }}>No items due today</p>}
        </div>
      </div>
      {overdue.length > 0 && (
        <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="flex items-center gap-2 mb-3">
            <AlertCircle className="h-3.5 w-3.5" style={{ color: G.secondary }} />
            <p className="text-xs font-bold" style={{ color: G.primary }}>Overdue
              <span className="ml-1 text-[9px] font-semibold px-1.5 py-0.5 rounded-full"
                style={{ background: G.canvas, color: G.secondary }}>{overdue.length}</span>
            </p>
          </div>
          <div className="space-y-2">
            {overdue.map(item => (
              <div key={item.id} className="flex-1 min-w-0">
                <p className="text-[10px] font-semibold truncate" style={{ color: G.primary }}>{item.title}</p>
                <p className="text-[9px]" style={{ color: G.secondary }}>{item.client} · {Math.abs(item.days_remaining)}d overdue</p>
              </div>
            ))}
          </div>
        </div>
      )}
      <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
        <div className="flex items-center gap-2 mb-3">
          <Calendar className="h-3.5 w-3.5" style={{ color: '#3B6B8C' }} />
          <p className="text-xs font-bold" style={{ color: G.primary }}>Upcoming (3–5 days)</p>
        </div>
        <div className="space-y-2">
          {upcoming.slice(0, 4).map(item => (
            <div key={item.id} className="flex items-center gap-2">
              <TypeChip type={item.type} />
              <div className="flex-1 min-w-0">
                <p className="text-[10px] font-semibold truncate" style={{ color: G.primary }}>{item.title}</p>
              </div>
              <span className="text-[9px] font-semibold shrink-0" style={{ color: '#3B6B8C' }}>{item.days_remaining}d</span>
            </div>
          ))}
        </div>
      </div>
      <div className="rounded-2xl p-4" style={{ background: G.white, border: `1px solid ${G.border}` }}>
        <div className="flex items-center gap-2 mb-3">
          <TrendingUp className="h-3.5 w-3.5" style={{ color: '#B42318' }} />
          <p className="text-xs font-bold" style={{ color: G.primary }}>High Risk</p>
        </div>
        <div className="space-y-2">
          {highRisk.map(item => (
            <div key={item.id} className="flex items-center gap-2 rounded-lg p-2"
              style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
              <div className="h-6 w-6 rounded-full flex items-center justify-center shrink-0 text-[9px] font-bold text-white"
                style={{ background: item.score >= 90 ? '#B42318' : item.score >= 75 ? '#D97706' : '#3B6B8C' }}>
                {item.score}
              </div>
              <div className="flex-1 min-w-0">
                <p className="text-[10px] font-semibold truncate" style={{ color: G.primary }}>{item.title}</p>
                <p className="text-[9px]" style={{ color: G.icon }}>{item.client}</p>
              </div>
            </div>
          ))}
        </div>
      </div>
    </div>
  )
}

const ADMIN_PENDING_TYPE_CFG: Record<PendingAction['type'], { icon: React.ElementType; label: string }> = {
  in_review: { icon: ScanEye, label: 'Ready for Review' },
  extension_request: { icon: CalendarClock, label: 'Extension Request' },
  doc_request: { icon: FileUp, label: 'Doc Request' },
  query: { icon: MessageSquare, label: 'Query' },
}

// ─── Team Swimlane (admin) ────────────────────────────────────────────────────
function TeamSwimlaneView({ items, onItemClick }: { items: WorkItem[]; onItemClick: (i: WorkItem) => void }) {
  const { team } = useContext(Board)
  return (
    <div className="flex flex-col gap-3">
      {team.map(member => {
            const memberItems = items.filter(i => i.assigned_to === member.name || i.assignees?.includes(member.name) || i.lead_assignee === member.name)
        const activeCount = memberItems.filter(i => i.queue !== 'done').length
        const doneCount = memberItems.filter(i => i.queue === 'done').length
        const total = memberItems.length
        const pct = total > 0 ? Math.round((doneCount / total) * 100) : 0
        return (
          <div key={member.id} className="flex rounded-2xl overflow-hidden"
            style={{ background: G.white, border: `1px solid ${G.border}`, minHeight: 130 }}>
            <div className="w-44 shrink-0 flex flex-col justify-center gap-2 px-4 py-3"
              style={{ borderRight: `1px solid ${G.border}`, background: G.canvas }}>
              <div className="flex items-center gap-2">
                <div className="h-8 w-8 rounded-full flex items-center justify-center text-[10px] font-bold text-white shrink-0"
                  style={{ background: G.primary }}>
                  {member.name.split(' ').map((n: string) => n[0]).join('')}
                </div>
                <div>
                  <p className="text-xs font-bold leading-tight" style={{ color: G.primary }}>{member.name}</p>
                  <p className="text-[9px]" style={{ color: G.icon }}>{member.role}</p>
                </div>
              </div>
              <p className="text-[9px]" style={{ color: G.secondary }}>{activeCount} active · {doneCount} done</p>
              <div className="h-1 rounded-full overflow-hidden" style={{ background: G.border }}>
                <div className="h-1 rounded-full" style={{ width: `${pct}%`, background: G.primary }} />
              </div>
            </div>
            <div className="flex gap-2 p-3 overflow-x-auto flex-1" style={{ scrollbarWidth: 'thin', alignItems: 'flex-start' }}>
              {memberItems.length === 0 ? (
                <div className="flex items-center justify-center w-full py-4">
                  <p className="text-[10px]" style={{ color: G.icon }}>No work assigned</p>
                </div>
              ) : memberItems.sort((a, b) => b.score - a.score).map(item => (
                <div key={item.id} style={{ minWidth: 220, maxWidth: 220 }}>
                  <WorkCard item={item} onClick={() => onItemClick(item)} />
                </div>
              ))}
            </div>
          </div>
        )
      })}
    </div>
  )
}

// ─── Client Group View (admin) ────────────────────────────────────────────────
function ClientGroupView({ items, onItemClick }: { items: WorkItem[]; onItemClick: (i: WorkItem) => void }) {
  const clients = Array.from(new Set(items.map(i => i.client))).sort()
  return (
    <div className="flex flex-col gap-4">
      {clients.map(clientName => {
        const clientItems = items.filter(i => i.client === clientName).sort((a, b) => b.score - a.score)
        return (
          <div key={clientName} className="rounded-2xl overflow-hidden"
            style={{ background: G.white, border: `1px solid ${G.border}` }}>
            <div className="px-4 py-3 flex items-center gap-3"
              style={{ background: G.canvas, borderBottom: `1px solid ${G.border}` }}>
              <div className="h-7 w-7 rounded-lg flex items-center justify-center text-[10px] font-bold"
                style={{ background: G.border, color: G.secondary }}>
                {clientName.slice(0, 2).toUpperCase()}
              </div>
              <p className="text-sm font-bold" style={{ color: G.primary }}>{clientName}</p>
              <span className="text-[9px] font-semibold px-1.5 py-0.5 rounded-full"
                style={{ background: G.border, color: G.secondary }}>{clientItems.length} items</span>
            </div>
            <table className="w-full text-xs">
              <thead>
                <tr style={{ borderBottom: `1px solid ${G.border}` }}>
                  {['Work Item', 'Type', 'Assigned To', 'Priority', 'Due', 'Status', 'Progress'].map(h => (
                    <th key={h} className="text-left px-4 py-2 text-[10px] font-semibold"
                      style={{ color: G.icon }}>{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {clientItems.map(item => {
                  const p = PRIORITY_CFG[item.priority]
                  return (
                    <tr key={item.id} onClick={() => onItemClick(item)}
                      className="cursor-pointer transition-colors"
                      style={{ borderBottom: `1px solid ${G.border}` }}>
                      <td className="px-4 py-2.5">
                        <div className="flex items-center gap-1.5">
                          <PriorityDot priority={item.priority} />
                          <span className="font-semibold truncate max-w-[160px]" style={{ color: G.primary }}>{item.title}</span>
                        </div>
                      </td>
                      <td className="px-4 py-2.5"><TypeChip type={item.type} /></td>
                      <td className="px-4 py-2.5">
                        <AssigneeAvatars item={item} size="xs" />
                      </td>
                      <td className="px-4 py-2.5">
                        <span className="text-[9px] font-bold px-1.5 py-0.5 rounded"
                          style={{ background: p.bg, color: p.color }}>{p.label}</span>
                      </td>
                      <td className="px-4 py-2.5"><DueLabel dueDate={item.due_date} daysRemaining={item.days_remaining} queue={item.queue} /></td>
                      <td className="px-4 py-2.5">
                        <span className="text-[9px] px-1.5 py-0.5 rounded-full"
                          style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}>{item.status}</span>
                      </td>
                      <td className="px-4 py-2.5 w-24">
                        <div className="flex items-center gap-1">
                          <div className="flex-1 h-1 rounded-full" style={{ background: G.border }}>
                            <div className="h-1 rounded-full" style={{ width: `${item.progress}%`, background: G.primary }} />
                          </div>
                          <span className="text-[9px] shrink-0" style={{ color: G.icon }}>{item.progress}%</span>
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        )
      })}
    </div>
  )
}

// ─── View Toggle component ────────────────────────────────────────────────────
function ViewToggle({ view, onChange }: { view: ViewMode; onChange: (v: ViewMode) => void }) {
  return (
    <div className="flex rounded-xl overflow-hidden shrink-0"
      style={{ border: `1px solid ${G.border}`, background: G.white }}>
      <button onClick={() => onChange('list')}
        className="flex items-center justify-center h-[34px] w-[34px] transition-all"
        style={{
          background: view === 'list' ? G.primary : 'transparent',
          color: view === 'list' ? '#FFFFFF' : G.icon,
        }}
        title="List view">
        <List className="h-3.5 w-3.5" />
      </button>
      <button onClick={() => onChange('folder')}
        className="flex items-center justify-center h-[34px] w-[34px] transition-all"
        style={{
          background: view === 'folder' ? G.primary : 'transparent',
          color: view === 'folder' ? '#FFFFFF' : G.icon,
          borderLeft: `1px solid ${G.border}`,
        }}
        title="Folder / Board view">
        <LayoutGrid className="h-3.5 w-3.5" />
      </button>
    </div>
  )
}

// ══════════════════════════════════════════════════════════════════════════════
// Main Page
// ══════════════════════════════════════════════════════════════════════════════
export function WorkCenterPage() {
  const { isArticle, isAdmin } = usePermission()
  const currentUser = useAuthStore(s => s.user)
  const articleView = isArticle()
  const adminView = isAdmin()

  const [searchParams, setSearchParams] = useSearchParams()
  const consumePrefill = useTaskPrefill(s => s.consume)
  const [search, setSearch] = useState('')
  const [filterType, setFilterType] = useState<string[]>([])
  const [filterPriority, setFilterPriority] = useState<string[]>([])
  const [filterStatus, setFilterStatus] = useState<string[]>([])
  const [filterAssignedTo, setFilterAssignedTo] = useState<string[]>([])
  const [filterCompany, setFilterCompany] = useState<string[]>([])
  const [filterFy, setFilterFy] = useState<string[]>([])
  const [dueFrom, setDueFrom] = useState('')
  const [dueTo, setDueTo] = useState('')
  const [sortBy, setSortBy] = useState<'priority' | 'due_asc' | 'due_desc' | 'priority_low'>('priority')
  const [viewMode, setViewMode] = useState<ViewMode>('list')
  const qc = useQueryClient()
  const { data: board, isLoading } = useQuery({ queryKey: ['workcenter'], queryFn: workApi.board })
  const workItems = board?.items ?? []
  const [selectedItem, setSelectedItem] = useState<WorkItem | null>(null)
  const [showCreate, setShowCreate] = useState(false)
  const [createDue, setCreateDue] = useState<string | undefined>()
  const [showRequests, setShowRequests] = useState(false)
  const [adminTab, setAdminTab] = useState<'team' | 'client' | 'board'>('board')

  useEffect(() => {
    const pre = consumePrefill()
    const due = searchParams.get('due') || pre.dueDate
    const open = searchParams.get('create') === '1' || pre.openCreate
    if (due) setCreateDue(due)
    if (open) setShowCreate(true)
    if (open || due) {
      const next = new URLSearchParams(searchParams)
      next.delete('create'); next.delete('due')
      setSearchParams(next, { replace: true })
    }
  }, [])

  const resolve = useMutation({
    mutationFn: (v: { id: string; approve: boolean }) => workApi.resolveAction(v.id, v.approve),
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['workcenter'] }); toast.success('Saved') }, onError: e => toast.error(problem(e)),
  })
  const create = useMutation({
    mutationFn: workApi.create,
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['workcenter'] }); setShowCreate(false); toast.success('Work item created') }, onError: e => toast.error(problem(e)),
  })
  useEffect(() => { // a link such as /workcenter?item=… opens that work
    const it = board?.items.find(i => i.id === searchParams.get('item'))
    if (it) setSelectedItem(it)
  }, [board, searchParams])
  const closeDrawer = () => {
    setSelectedItem(null)
    if (searchParams.has('item')) { const next = new URLSearchParams(searchParams); next.delete('item'); setSearchParams(next, { replace: true }) }
  }

  const allItems = useMemo(() => {
    let items = workItems
    if (search) items = items.filter(i =>
      i.title.toLowerCase().includes(search.toLowerCase()) ||
      i.client.toLowerCase().includes(search.toLowerCase())
    )
    if (filterType.length) items = items.filter(i => filterType.includes(i.type))
    if (filterPriority.length) items = items.filter(i => filterPriority.includes(i.priority))
    if (filterStatus.length) items = items.filter(i => filterStatus.includes(i.queue))
    if (filterAssignedTo.length) items = items.filter(i => {
      const names = [i.assigned_to, i.lead_assignee, ...(i.assignees ?? [])]
      return names.some(n => n && filterAssignedTo.includes(n))
    })
    if (filterCompany.length) items = items.filter(i => filterCompany.includes(i.client))
    if (filterFy.length) items = items.filter(i => !!i.fy && filterFy.includes(i.fy))
    if (dueFrom) items = items.filter(i => i.due_date >= dueFrom)
    if (dueTo) items = items.filter(i => i.due_date <= dueTo)
    const kpi = searchParams.get('kpi')
    if (kpi === 'overdue') items = items.filter(i => isTaskOverdue(i))
    if (kpi === 'client') items = items.filter(i => pendingFromClient(i) > 0)
    if (kpi === 'self') items = items.filter(i => i.queue === 'in_review' && i.self_review !== 'done')
    if (kpi === 'final') items = items.filter(i => i.queue === 'in_review' && i.self_review === 'done')
    if (kpi === 'review') items = items.filter(i => i.queue === 'in_review')
    const rank = (a: WorkItem, b: WorkItem) => (PRIORITY_RANK[a.priority] ?? 9) - (PRIORITY_RANK[b.priority] ?? 9)
    items = [...items].sort((a, b) => {
      const p = rank(a, b)
      if (sortBy === 'priority') return p || a.due_date.localeCompare(b.due_date)
      if (sortBy === 'priority_low') return -rank(a, b) || a.due_date.localeCompare(b.due_date)
      if (sortBy === 'due_asc') return a.due_date.localeCompare(b.due_date) || p
      return b.due_date.localeCompare(a.due_date) || p
    })
    return items
  }, [workItems, search, filterType, filterPriority, filterStatus, filterAssignedTo, filterCompany, filterFy, dueFrom, dueTo, sortBy, currentUser?.full_name, articleView, searchParams])

  function resetFilters() {
    setFilterType([]); setFilterPriority([]); setFilterStatus([]); setFilterAssignedTo([]); setFilterCompany([]); setFilterFy([]); setDueFrom(''); setDueTo(''); setSearch('')
  }

  const chips = [
    ...filterCompany.map(v => ({ key: `c:${v}`, label: v })),
    ...filterType.map(v => ({ key: `t:${v}`, label: TYPE_CFG[v as WorkType]?.label ?? v })),
    ...filterAssignedTo.map(v => ({ key: `a:${v}`, label: v })),
    ...filterPriority.map(v => ({ key: `p:${v}`, label: PRIORITY_CFG[v as Priority]?.label ?? v })),
    ...filterStatus.map(v => ({ key: `s:${v}`, label: QUEUE_CFG[v as QueueId]?.label ?? v })),
    ...filterFy.map(v => ({ key: `fy:${v}`, label: v })),
    ...(dueFrom || dueTo ? [{ key: 'due', label: `Due ${dueFrom || '…'} → ${dueTo || '…'}` }] : []),
  ]
  function removeChip(key: string) {
    const [kind, ...rest] = key.split(':')
    const v = rest.join(':')
    if (kind === 'c') setFilterCompany(x => x.filter(i => i !== v))
    if (kind === 't') setFilterType(x => x.filter(i => i !== v))
    if (kind === 'a') setFilterAssignedTo(x => x.filter(i => i !== v))
    if (kind === 'p') setFilterPriority(x => x.filter(i => i !== v))
    if (kind === 's') setFilterStatus(x => x.filter(i => i !== v))
    if (kind === 'fy') setFilterFy(x => x.filter(i => i !== v))
    if (kind === 'due') { setDueFrom(''); setDueTo('') }
  }

  const queues: QueueId[] = ['todo', 'in_progress', 'in_review', 'done']
  const queuedItems = (qid: QueueId) => allItems.filter(i => i.queue === qid).sort((a, b) => b.score - a.score)

  // Whether to use admin's special views (team/client) — only meaningful in board mode
  const useAdminGroupedView = !articleView && viewMode === 'folder' && adminTab !== 'board'

  return (
    <Board.Provider value={{ team: board?.team ?? [], clients: board?.clients ?? [] }}>
    <div className="flex h-full" style={{ background: G.canvas }}>

      {/* ── Main content ────────────────────────────────────────── */}
      <div className="flex-1 min-w-0 flex flex-col overflow-hidden">

        {/* Top header — title + ALL controls in one row */}
        <div className="px-6 pt-5 pb-4 flex-shrink-0"
          style={{ borderBottom: `1px solid ${G.border}`, background: G.white }}>

          <div className="flex items-center gap-4 flex-wrap">
            {/* Title block */}
            <div className="shrink-0">
              <h1 className="text-xl font-bold leading-tight" style={{ color: G.primary }}>
                {articleView ? 'My Work' : 'Work Center'}
              </h1>
              <p className="text-[10px] mt-0.5" style={{ color: G.secondary }}>
                {articleView
                  ? 'Assigned tasks, filings & notices'
                  : 'All compliance operations'}
              </p>
            </div>

            <div className="relative w-56 shrink-0">
              <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-3.5 w-3.5" style={{ color: G.icon }} />
              <input value={search} onChange={e => setSearch(e.target.value)}
                placeholder="Search items, clients…"
                className="w-full pl-8 pr-3 py-[7px] rounded-xl text-xs outline-none"
                style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.primary }} />
            </div>

            <div className="flex-1" />

            {/* View toggle (list/folder) */}
            <ViewToggle view={viewMode} onChange={setViewMode} />

            {/* Admin grouping selector — only when in folder mode */}
            {!articleView && viewMode === 'folder' && (
              <div className="flex gap-1 shrink-0">
                {([
                  { id: 'board', label: 'Board' },
                  { id: 'team', label: 'By Team' },
                  { id: 'client', label: 'By Client' },
                ] as const).map(v => (
                  <button key={v.id} onClick={() => setAdminTab(v.id)}
                    className="px-3 py-[7px] rounded-xl text-xs font-semibold transition-colors"
                    style={{
                      background: adminTab === v.id ? G.primary : G.white,
                      color: adminTab === v.id ? '#fff' : G.secondary,
                      border: `1px solid ${adminTab === v.id ? G.primary : G.border}`,
                    }}>
                    {v.label}
                  </button>
                ))}
              </div>
            )}

            <button onClick={() => setShowRequests(v => !v)}
              className="flex items-center gap-1.5 rounded-xl px-3 py-[7px] text-xs font-semibold shrink-0"
              style={{ background: showRequests ? G.primary : G.white, color: showRequests ? '#fff' : G.secondary, border: `1px solid ${G.border}` }}>
              <AlertCircle className="h-3.5 w-3.5" />{articleView ? 'My requests' : 'Requests'} ({board?.actions.length ?? 0})
            </button>
            <button onClick={() => setShowCreate(true)}
              className="flex items-center gap-1.5 rounded-xl px-3.5 py-[7px] text-xs font-bold text-white shrink-0"
              style={{ background: G.primary, boxShadow: '0 4px 12px rgba(43,47,51,0.18)' }}>
              <Plus className="h-3.5 w-3.5" />Create
            </button>
          </div>
        </div>

        {/* Main content area — list or folder views */}
        <div className="flex-1 overflow-auto p-5">

          {isLoading ? <p className="text-sm" style={{ color: G.icon }}>Loading…</p> : viewMode === 'list' ? (
            /* LIST VIEW — same table for both article and admin */
            <WorkListView
              items={allItems}
              onItemClick={setSelectedItem}
            />
          ) : (
            /* FOLDER VIEW */
            articleView ? (
              /* Article: 4-column kanban */
              <div className="flex gap-3" style={{ minWidth: 'max-content', alignItems: 'flex-start' }}>
                {queues.map(qid => (
                  <BoardColumn key={qid} queueId={qid} items={queuedItems(qid)}
                    onCardClick={setSelectedItem} />
                ))}
              </div>
            ) : adminTab === 'team' ? (
              <TeamSwimlaneView items={allItems} onItemClick={setSelectedItem} />
            ) : adminTab === 'client' ? (
              <ClientGroupView items={allItems} onItemClick={setSelectedItem} />
            ) : (
              /* Admin board */
              <div className="flex gap-3" style={{ minWidth: 'max-content', alignItems: 'flex-start' }}>
                {queues.map(qid => (
                  <BoardColumn key={qid} queueId={qid} items={queuedItems(qid)}
                    onCardClick={setSelectedItem} />
                ))}
              </div>
            )
          )}
        </div>
      </div>

      {showRequests && (
        <aside className="w-72 shrink-0 p-4 overflow-y-auto" style={{ borderLeft: `1px solid ${G.border}` }}>
          <OpsPanel items={workItems} currentUserName={currentUser?.full_name} isArticle={articleView} adminView={adminView}
            pendingActions={board?.actions ?? []} onResolve={(id, approve) => resolve.mutate({ id, approve })} />
        </aside>
      )}

      {selectedItem && <DetailDrawer key={selectedItem.id} item={selectedItem} onClose={closeDrawer} isArticle={articleView} isAdmin={adminView} />}

      {/* ── Create Modal ─────────────────────────────────────────── */}
      {showCreate && (
        <CreateModal
          onClose={() => setShowCreate(false)}
          onSubmit={b => create.mutate(b)}
          saving={create.isPending}
          initialDueDate={createDue}
        />
      )}
    </div>
    </Board.Provider>
  )
}
