import { useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import {
  CheckSquare, Bell, Calendar, MessageSquare, FileText, AlertTriangle, Plus, Trash2, User,
  type LucideIcon,
} from 'lucide-react'
import { toast } from 'sonner'
import { useAuthStore } from '@/shared/hooks/useAuthStore'
import { useTaskPrefill } from '@/shared/hooks/useTaskPrefill'
import { plannerApi, type PersonalKind } from '@/shared/api/planner'
import { workApi } from '@/shared/api/workcenter'
import { commsApi } from '@/shared/api/communications'
import { documentsApi } from '@/shared/api/documents'
import { alertsApi } from '@/shared/api/alerts'
import { day, problem } from '@/shared/format'
import { G } from '@/shared/components/GrayKpi'

const KINDS: { id: PersonalKind | 'all'; label: string }[] = [
  { id: 'all', label: 'All' },
  { id: 'task', label: 'My tasks' },
  { id: 'reminder', label: 'Reminders' },
  { id: 'meeting', label: 'Meetings' },
  { id: 'communication', label: 'Comms' },
  { id: 'document', label: 'Documents' },
  { id: 'alert', label: 'Alerts' },
]

const KIND_META: Record<PersonalKind, { label: string; icon: LucideIcon; color: string }> = {
  task: { label: 'Task', icon: CheckSquare, color: '#3D6B5E' },
  reminder: { label: 'Reminder', icon: Bell, color: '#D97706' },
  meeting: { label: 'Meeting', icon: Calendar, color: '#5C5F63' },
  communication: { label: 'Message', icon: MessageSquare, color: '#3B6B8C' },
  document: { label: 'Document', icon: FileText, color: '#3D6B5E' },
  alert: { label: 'Alert', icon: AlertTriangle, color: '#B42318' },
}

export function DashboardPersonalCard() {
  const navigate = useNavigate()
  const user = useAuthStore(s => s.user)
  const setPrefill = useTaskPrefill(s => s.setPrefill)
  const qc = useQueryClient()
  const { data: events = [] } = useQuery({ queryKey: ['events'], queryFn: plannerApi.events })
  const { data: created = [] } = useQuery({ queryKey: ['personal-items'], queryFn: plannerApi.items })
  const { data: board } = useQuery({ queryKey: ['workcenter'], queryFn: workApi.board })
  const { data: threads = [] } = useQuery({ queryKey: ['threads'], queryFn: commsApi.listThreads })
  const { data: documents = [] } = useQuery({ queryKey: ['documents', 'all'], queryFn: () => documentsApi.list() })
  const { data: alerts = [] } = useQuery({ queryKey: ['alerts', 'unread'], queryFn: () => alertsApi.list(true).then(r => r.data) })
  const [filter, setFilter] = useState<PersonalKind | 'all'>('all')
  const [creating, setCreating] = useState<PersonalKind | null>(null)
  const [title, setTitle] = useState('')
  const [detail, setDetail] = useState('')

  const mine = useMemo(() => {
    const rows: { id: string; kind: PersonalKind; title: string; detail: string; at: string; own?: boolean }[] = []
    if (!user) return rows
    board?.items.filter(t => t.queue !== 'done' && (t.assignee_ids.includes(user.id) || t.assigned_by === user.full_name)).forEach(t => rows.push({
      id: `task-${t.id}`, kind: 'task', title: t.title, detail: `${t.assignee_ids.includes(user.id) ? 'Assigned to me' : `Given by me to ${t.assigned_to}`} · ${t.client}`, at: t.due_date,
    }))
    events.filter(e => !e.completed).forEach(e => rows.push({
      id: `event-${e.id}`, kind: e.type === 'Meetings' ? 'meeting' : 'reminder', title: e.title,
      detail: `${e.type}${e.start_time ? ` · ${e.start_time}${e.end_time ? `–${e.end_time}` : ''}` : ''}`, at: `${e.date}T${e.start_time || '00:00'}`,
    }))
    threads.filter(t => t.unread_count > 0).forEach(t => rows.push({ id: `th-${t.id}`, kind: 'communication', title: t.is_group ? (t.title ?? 'Group') : (t.other_user_name ?? t.client_name ?? t.title ?? 'Chat'), detail: t.last_message ?? `${t.unread_count} unread`, at: t.last_message_at ?? t.created_at }))
    documents.slice(0, 2).forEach(d => rows.push({ id: `doc-${d.id}`, kind: 'document', title: d.original_file_name, detail: `${d.client_name ?? 'Firm'} · ${d.is_verified ? 'Verified' : 'Not checked yet'}`, at: d.uploaded_at }))
    alerts.slice(0, 3).forEach(a => rows.push({ id: `al-${a.id}`, kind: 'alert', title: a.title, detail: a.message, at: a.created_at }))
    created.forEach(i => rows.push({ id: i.id, kind: i.kind, title: i.title, detail: i.detail, at: i.at, own: true }))
    return rows.sort((a, b) => (b.at ?? '').localeCompare(a.at ?? ''))
  }, [user, events, created, board, threads, documents, alerts])

  const shown = filter === 'all' ? mine : mine.filter(i => i.kind === filter)

  const refresh = () => { qc.invalidateQueries({ queryKey: ['personal-items'] }); qc.invalidateQueries({ queryKey: ['events'] }) }
  const save = useMutation({
    mutationFn: async (kind: PersonalKind) => {
      // a meeting or reminder belongs in the calendar, the rest in the personal list
      if (kind === 'meeting' || kind === 'reminder') {
        const n = new Date(), pad = (x: number) => String(x).padStart(2, '0')
        await plannerApi.saveEvent(null, { title: title.trim(), description: detail.trim(), date: `${n.getFullYear()}-${pad(n.getMonth() + 1)}-${pad(n.getDate())}`, type: kind === 'meeting' ? 'Meetings' : 'Internal Reminders', remind_minutes: 30, shared_with: [], completed: false })
      } else await plannerApi.addItem({ kind, title: title.trim(), detail: detail.trim() || undefined })
    },
    onSuccess: (_, kind) => { refresh(); toast.success(kind === 'meeting' || kind === 'reminder' ? 'Saved in your calendar for today. You can change the date there.' : 'Saved to your list'); setTitle(''); setDetail(''); setCreating(null) },
    onError: e => toast.error(problem(e)),
  })
  const remove = useMutation({ mutationFn: plannerApi.deleteItem, onSuccess: refresh, onError: e => toast.error(problem(e)) })

  function saveCreate() {
    if (!creating || !title.trim()) toast.error('Enter a title')
    else save.mutate(creating)
  }

  const firstName = user?.full_name.split(' ')[0] ?? 'you'

  return (
    <div className="rounded-2xl border bg-white" style={{ borderColor: G.border, boxShadow: '0 1px 3px rgba(43,47,51,0.06)' }}>
      <div className="p-4" style={{ borderBottom: `1px solid ${G.border}` }}>
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="h-10 w-10 rounded-xl flex items-center justify-center text-white text-sm font-bold" style={{ background: G.primary }}>
              {user ? user.full_name.split(' ').map(n => n[0]).join('').slice(0, 2) : <User className="h-4 w-4" />}
            </div>
            <div>
              <h2 className="text-sm font-bold" style={{ color: G.primary }}>{`${firstName}'s personal space`}</h2>
              <p className="text-[11px]" style={{ color: G.secondary }}>
                Your own tasks, reminders, meetings, messages, documents and alerts — separate from firm-wide work.
              </p>
            </div>
          </div>
          <div className="flex flex-wrap gap-1.5">
            {([
              { kind: 'task' as const, label: 'Create task' },
              { kind: 'reminder' as const, label: 'Create reminder' },
              { kind: 'meeting' as const, label: 'Create meeting' },
              { kind: 'communication' as const, label: 'New message' },
              { kind: 'document' as const, label: 'Add document note' },
            ]).map(b => (
              <button key={b.kind} type="button"
                className="rounded-lg px-2.5 py-1.5 text-[11px] font-bold inline-flex items-center gap-1"
                style={{ background: creating === b.kind ? G.brand : G.canvas, color: creating === b.kind ? '#fff' : G.secondary, border: `1px solid ${G.border}` }}
                onClick={() => { setCreating(c => c === b.kind ? null : b.kind); setTitle(''); setDetail('') }}>
                <Plus className="h-3 w-3" />{b.label}
              </button>
            ))}
          </div>
        </div>

        {creating && (
          <div className="mt-3 rounded-xl p-3 space-y-2" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
            <p className="text-[10px] font-bold uppercase" style={{ color: G.muted }}>New {KIND_META[creating].label.toLowerCase()}</p>
            <input value={title} onChange={e => setTitle(e.target.value)} placeholder="Title"
              className="w-full rounded-lg px-2 py-1.5 text-xs outline-none" style={{ background: '#fff', border: `1px solid ${G.border}` }} />
            <input value={detail} onChange={e => setDetail(e.target.value)} placeholder="Note (optional)"
              className="w-full rounded-lg px-2 py-1.5 text-xs outline-none" style={{ background: '#fff', border: `1px solid ${G.border}` }} />
            <div className="flex flex-wrap gap-2">
              <button type="button" className="rounded-lg px-3 py-1.5 text-xs font-bold text-white" style={{ background: G.brand }} onClick={saveCreate}>Save to my space</button>
              {creating === 'task' && (
                <button type="button" className="rounded-lg px-3 py-1.5 text-xs font-semibold border"
                  onClick={() => { setPrefill({ openCreate: true }); navigate('/workcenter?create=1') }}>
                  Open full task form
                </button>
              )}
              {creating === 'communication' && (
                <button type="button" className="rounded-lg px-3 py-1.5 text-xs font-semibold border"
                  onClick={() => navigate('/communication')}>Open Communication</button>
              )}
              {creating === 'document' && (
                <button type="button" className="rounded-lg px-3 py-1.5 text-xs font-semibold border"
                  onClick={() => navigate('/documents')}>Open Documents</button>
              )}
              <button type="button" className="text-xs font-semibold" style={{ color: G.secondary }} onClick={() => setCreating(null)}>Cancel</button>
            </div>
          </div>
        )}
      </div>

      <div className="px-4 pt-3 flex gap-1 flex-wrap">
        {KINDS.map(k => (
          <button key={k.id} type="button" onClick={() => setFilter(k.id)}
            className="rounded-full px-2.5 py-1 text-[10px] font-bold"
            style={filter === k.id ? { background: G.brand, color: '#fff' } : { background: G.canvas, color: G.secondary, border: `1px solid ${G.border}` }}>
            {k.label}
          </button>
        ))}
      </div>

      <div className="p-4 pt-2 max-h-80 overflow-y-auto">
        {shown.length === 0 ? (
          <p className="text-xs py-6 text-center" style={{ color: G.secondary }}>Nothing in this view yet. Use the create buttons above.</p>
        ) : shown.map(item => {
          const meta = KIND_META[item.kind]
          const Icon = meta.icon
          return (
            <div key={`${item.own ? "own" : "from"}-${item.id}`} className="flex items-start gap-3 py-2.5" style={{ borderBottom: `1px solid ${G.border}` }}>
              <div className="h-7 w-7 rounded-lg flex items-center justify-center shrink-0" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                <Icon className="h-3.5 w-3.5" style={{ color: meta.color }} />
              </div>
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2">
                  <span className="text-[9px] font-bold uppercase" style={{ color: meta.color }}>{meta.label}</span>
                  <span className="text-[10px]" style={{ color: G.muted }}>{item.at ? day(item.at) : 'No date'}</span>
                </div>
                <p className="text-xs font-semibold truncate" style={{ color: G.primary }}>{item.title}</p>
                <p className="text-[11px] truncate" style={{ color: G.secondary }}>{item.detail}</p>
              </div>
              {item.own && <button type="button" aria-label={`Delete ${item.title}`} onClick={() => { if (confirm('Delete this from your list?')) remove.mutate(item.id) }}><Trash2 className="h-3.5 w-3.5" style={{ color: G.muted }} /></button>}
            </div>
          )
        })}
      </div>
    </div>
  )
}
