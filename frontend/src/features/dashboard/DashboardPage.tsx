/**
 * Dashboard Home — 5-ratio gray depth system
 *
 * Ratio 1  #F5F2EC  neutral-50   → app canvas background
 * Ratio 2  #E4DFD6  neutral-200  → card borders, dividers
 * Ratio 3  #8A8D91  neutral-400  → decorative icons, inactive / prev-month dates
 * Ratio 4  #5C5F63  neutral-600  → secondary text, timestamps, subheaders
 * Ratio 5  #2B2F33  neutral-900  → headings, metric numbers, active labels
 * Pure     #FFFFFF             → elevated card bodies (pop off canvas)
 */

import { useQuery } from '@tanstack/react-query'
import { useNavigate } from 'react-router-dom'
import { useState } from 'react'
import { CheckCircle2, MessageSquare } from 'lucide-react'
import {
  format, parseISO, differenceInCalendarDays, startOfDay, endOfDay,
  startOfMonth, endOfMonth, startOfWeek, endOfWeek, addDays, isWithinInterval,
} from 'date-fns'
import { workApi } from '@/shared/api/workcenter'
import { commsApi } from '@/shared/api/communications'
import { plannerApi } from '@/shared/api/planner'
import { isTaskOverdue, pendingFromClient } from '@/features/workcenter/workcenterUx'
import { day } from '@/shared/format'
import { usePermission } from '@/shared/hooks/usePermission'
import { cn } from '@/shared/components/cn'
import { DashboardRightPanel } from './DashboardRightPanel'
import { DashboardPersonalCard } from './DashboardPersonalCard'
import { G } from '@/shared/components/GrayKpi'

const channelDot: Record<string, string> = {
  whatsapp: '#2F6B4F', internal: '#2B2F33', email: '#3B6B8C', portal: '#6E7176',
}

// ─── Card wrapper ──────────────────────────────────────────
function Card({ children, className = '', onClick }: {
  children: React.ReactNode; className?: string; onClick?: () => void
}) {
  return (
    <div
      onClick={onClick}
      className={cn('rounded-2xl border', onClick && 'cursor-pointer', className)}
      style={{ background: G.white, borderColor: G.border, boxShadow: '0 1px 3px 0 rgba(43,47,51,0.06)' }}
    >
      {children}
    </div>
  )
}

// ─── KPI Metric Card ───────────────────────────────────────
// Pure white, gray scale only — no color pastels
function KpiCard({ label, value, sub, accent, urgent, onClick }: {
  label: string; value: number | string; sub?: string; accent: string; urgent?: boolean; onClick?: () => void
}) {
  return (
    <button
      className="rounded-xl border text-left w-full self-start overflow-hidden"
      style={{
        background: G.white,
        borderColor: G.border,
        boxShadow: '0 1px 2px 0 rgba(43,47,51,0.05)',
        borderTop: `2px solid ${accent}`,
        padding: '12px 14px 12px',
      }}
      onClick={onClick}
    >
      <p className="text-[22px] font-bold leading-none tabular-nums mb-1.5"
        style={{ color: urgent ? '#B42318' : G.primary }}>{value}</p>
      <p className="text-[11px] font-semibold leading-tight" style={{ color: G.primary }}>{label}</p>
      {sub && <p className="text-[10px] mt-0.5" style={{ color: G.muted }}>{sub}</p>}
    </button>
  )
}

// ─── Deadline item ─────────────────────────────────────────
function DeadlineItem({ task, onClick }: { task: any; onClick: () => void }) {
  const due = parseISO(task.deadline)
  const days = differenceInCalendarDays(due, new Date())
  const isOverdue = days < 0

  // Ratio 3 type labels — no colored badges
  const typeLabel: Record<string, string> = { gst_filing: 'GST', tds_filing: 'TDS', audit: 'Audit', notice: 'Notice', doc_request: 'Documents', client_followup: 'Follow-up', internal: 'Internal' }

  return (
    <li
      className="flex items-center gap-3 py-2.5 rounded-lg px-1 transition-colors cursor-pointer"
      style={{ borderBottom: `1px solid ${G.border}` }}
      onMouseEnter={e => (e.currentTarget.style.background = G.canvas)}
      onMouseLeave={e => (e.currentTarget.style.background = 'transparent')}
      onClick={onClick}
    >
      {/* Date column */}
      <div className="flex flex-col items-center w-9 shrink-0 text-center">
        {/* Ratio 3: month */}
        <span className="text-[9px] font-semibold uppercase" style={{ color: G.muted }}>
          {format(due, 'MMM')}
        </span>
        {/* Ratio 5: day (red if overdue) */}
        <span
          className="text-lg font-bold leading-tight tabular-nums"
          style={{ color: isOverdue ? '#B42318' : G.primary }}
        >
          {format(due, 'd')}
        </span>
      </div>

      {/* Ratio 2 vertical divider */}
      <div className="w-px h-8 shrink-0" style={{ background: G.border }} />

      <div className="min-w-0 flex-1">
        {/* Ratio 5: task title */}
        <p className="text-xs font-medium truncate" style={{ color: G.primary }}>{task.title}</p>

        <div className="flex items-center gap-2 mt-0.5">
          {/* Ratio 3: type label — plain, no color badge */}
          <span className="text-[9px] font-bold uppercase" style={{ color: G.muted }}>
            {typeLabel[task.task_type] ?? task.task_type}
          </span>
          {/* Ratio 4: countdown */}
          <span
            className="text-[10px] font-medium"
            style={{ color: isOverdue ? '#B42318' : days <= 3 ? '#D97706' : G.secondary }}
          >
            {isOverdue ? `${Math.abs(days)}d overdue` : days === 0 ? 'Due today' : `${days}d left`}
          </span>
        </div>
      </div>
    </li>
  )
}

// ─── Empty state ───────────────────────────────────────────
function Empty({ icon: Icon, text }: { icon: React.ElementType; text: string }) {
  return (
    <div className="flex flex-col items-center gap-2 py-8">
      <Icon className="h-8 w-8" style={{ color: G.muted }} />
      <p className="text-sm" style={{ color: G.secondary }}>{text}</p>
    </div>
  )
}

// ─── Main Dashboard ─────────────────────────────────────────
export function DashboardPage() {
  const navigate = useNavigate()
  const { canAccess } = usePermission()
  const { data: board } = useQuery({ queryKey: ['workcenter'], queryFn: workApi.board })
  const { data: threads = [] } = useQuery({ queryKey: ['threads'], queryFn: commsApi.listThreads })
  const { data: requests = [] } = useQuery({ queryKey: ['approvals'], queryFn: plannerApi.approvals })
  const items = board?.items ?? []
  const review = items.filter(i => i.queue === 'in_review')
  const approvals = requests.filter(r => r.status === 'pending').length
  const [period, setPeriod] = useState<'upcoming' | 'this_week' | 'month'>('upcoming')
  const [rightOpen, setRightOpen] = useState(() => localStorage.getItem('al-right-panel') !== '0')

  const kpis = [
    { label: 'Overdue', value: items.filter(isTaskOverdue).length, sub: 'Past due · not completed', accent: '#B42318', path: '/workcenter?kpi=overdue', urgent: true },
    { label: 'Pending from Client', value: items.filter(i => pendingFromClient(i) > 0).length, sub: 'Docs & clarifications', accent: '#D97706', path: '/workcenter?kpi=client', urgent: false },
    { label: 'Self Review', value: review.filter(i => i.self_review !== 'done').length, sub: 'Assignee review', accent: '#3D6B5E', path: '/workcenter?kpi=self', urgent: false },
    { label: 'Final Review', value: review.filter(i => i.self_review === 'done').length, sub: 'Senior / final', accent: '#4A4E53', path: '/workcenter?kpi=final', urgent: false },
    { label: 'Approvals', value: approvals, sub: 'Sign-off queue', accent: '#4A4E53', path: canAccess('users') ? '/users?tab=approvals' : '/workcenter?kpi=review', urgent: false },
  ]

  const now = new Date()
  const range = period === 'this_week'
    ? { start: startOfWeek(now, { weekStartsOn: 1 }), end: endOfWeek(now, { weekStartsOn: 1 }) }
    : period === 'month'
      ? { start: startOfMonth(now), end: endOfMonth(now) }
      : { start: startOfDay(now), end: endOfDay(addDays(now, 7)) } as const

  const periodDeadlines = items.filter(i => i.queue !== 'done' && i.due_date && isWithinInterval(parseISO(i.due_date), range))
    .sort((a, b) => a.due_date.localeCompare(b.due_date))
    .map(i => ({ id: i.id, title: i.title, deadline: i.due_date, task_type: i.type }))

  function setCalendarOpen(open: boolean) {
    setRightOpen(open)
    localStorage.setItem('al-right-panel', open ? '1' : '0')
  }

  const unreadCount = threads.reduce((n, t) => n + t.unread_count, 0)

  return (
    <div className="p-3 md:p-4 max-w-[1600px] mx-auto relative" style={{ background: G.canvas }}>

      <div className="flex gap-3 items-start">
        <div className="flex-1 min-w-0 flex flex-col gap-3">
          <div className="grid grid-cols-2 sm:grid-cols-3 xl:grid-cols-5 gap-2 items-start">
            {kpis.map(kpi => (
              <KpiCard
                key={kpi.label}
                label={kpi.label}
                value={kpi.value}
                sub={kpi.sub}
                accent={kpi.accent}
                urgent={kpi.urgent}
                onClick={() => navigate(kpi.path)}
              />
            ))}
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-3 items-stretch">
            <Card>
              <div className="p-4 h-full flex flex-col">
                <div className="flex flex-wrap items-center justify-between gap-2 pb-3 mb-1" style={{ borderBottom: `1px solid ${G.border}` }}>
                  <div>
                    <h2 className="text-sm font-semibold" style={{ color: G.primary }}>Tasks</h2>
                    <p className="text-[11px]" style={{ color: G.secondary }}>
                      {periodDeadlines.length} deadline{periodDeadlines.length === 1 ? '' : 's'} in this period
                    </p>
                  </div>
                  <div className="flex items-center gap-2">
                    <label className="text-[10px] font-bold uppercase" htmlFor="task-period" style={{ color: G.muted }}>Period</label>
                    <select id="task-period" value={period} onChange={e => setPeriod(e.target.value as typeof period)}
                      className="rounded-lg px-2 py-1.5 text-xs font-semibold" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                      <option value="upcoming">Upcoming week (default)</option>
                      <option value="this_week">This week</option>
                      <option value="month">This month</option>
                    </select>
                    <button type="button" className="text-xs font-semibold" style={{ color: '#3D6B5E' }}
                      onClick={() => navigate('/workcenter')}>View all</button>
                  </div>
                </div>
                {periodDeadlines.length === 0 ? (
                  <Empty icon={CheckCircle2} text="No task deadlines in this period" />
                ) : (
                  <ul className="flex-1">
                    {periodDeadlines.map((task: any) => (
                      <DeadlineItem key={`${task.id}-${task.deadline}`} task={task} onClick={() => navigate(`/workcenter?item=${task.id}`)} />
                    ))}
                  </ul>
                )}
              </div>
            </Card>

            <Card>
              <div className="p-4 h-full flex flex-col">
                <div className="flex items-center justify-between pb-3 mb-1" style={{ borderBottom: `1px solid ${G.border}` }}>
                  <div className="flex items-center gap-2">
                    <MessageSquare className="h-4 w-4" style={{ color: G.muted }} aria-hidden />
                    <h2 className="text-sm font-semibold" style={{ color: G.primary }}>Communication</h2>
                    {unreadCount > 0 && (
                      <span className="rounded-full px-2 py-0.5 text-[9px] font-bold" style={{ background: '#EEF4F2', color: '#3D6B5E' }}>
                        {unreadCount} unread
                      </span>
                    )}
                  </div>
                </div>
                <ul className="mt-3 flex-1">
                  {threads.length === 0 && <Empty icon={MessageSquare} text="No messages yet" />}
                  {threads.slice(0, 5).map(t => (
                    <li key={t.id} className="flex items-start gap-3 py-2.5" style={{ borderBottom: `1px solid ${G.border}` }}>
                      <div className="mt-1.5 h-2 w-2 shrink-0 rounded-full" style={{ background: channelDot[t.channel] ?? G.muted }} />
                      <div className="min-w-0 flex-1">
                        <p className="text-xs leading-snug truncate" style={{ color: G.primary, fontWeight: t.unread_count ? 600 : 400 }}>{t.is_group ? t.title : t.other_user_name}{t.client_name ? ` · ${t.client_name}` : ''}</p>
                        <p className="text-[11px] truncate mt-0.5" style={{ color: G.secondary }}>{t.last_message ?? 'No messages yet'}</p>
                      </div>
                      <span className="shrink-0 text-[10px] whitespace-nowrap mt-0.5" style={{ color: G.muted }}>{t.last_message_at ? day(t.last_message_at) : ''}</span>
                    </li>
                  ))}
                </ul>
                <div className="mt-3">
                  <button
                    type="button"
                    className="w-full rounded-lg py-2 text-xs font-semibold transition-colors"
                    style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary }}
                    onClick={() => navigate('/communication')}
                  >
                    Open Communication →
                  </button>
                </div>
              </div>
            </Card>
          </div>

          <DashboardPersonalCard />
        </div>

        <aside
          aria-label="Calendar"
          className={cn(
            'shrink-0 overflow-hidden transition-all duration-300 ease-out',
            rightOpen ? 'w-full max-w-[340px] opacity-100' : 'w-0 max-w-0 opacity-0 pointer-events-none'
          )}
        >
          <div className="w-[340px] max-w-full">
            <DashboardRightPanel onClose={() => setCalendarOpen(false)} />
          </div>
        </aside>
      </div>

      {!rightOpen && (
        <button
          type="button"
          onClick={() => setCalendarOpen(true)}
          className="flex fixed right-0 top-1/2 -translate-y-1/2 z-20 h-28 w-8 items-center justify-center rounded-l-xl border bg-white text-[10px] font-bold tracking-wide shadow-sm"
          style={{ borderColor: G.border, color: G.secondary, writingMode: 'vertical-rl' }}
          aria-label="Open calendar"
        >
          Calendar
        </button>
      )}
    </div>
  )
}
