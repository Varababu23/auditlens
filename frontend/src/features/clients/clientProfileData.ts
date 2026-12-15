import type { Client } from '@/shared/types'
import type { AuditRow, GstReturn, Notice, TdsReturn } from '@/shared/api/compliance'
import { day, words } from '@/shared/format'

export function clientLabel(c: Client) {
  return c.trade_name || c.legal_name
}

export type ProfileFiling = {
  id: string
  module: 'GST' | 'TDS' | 'Audit' | 'Notice'
  title: string
  period: string
  due: string
  status: string
}

export function toFilings(d: { gst: GstReturn[]; tds: TdsReturn[]; audits: AuditRow[]; notices: Notice[] }): ProfileFiling[] {
  return [
    ...d.gst.map(r => ({ id: `gst-${r.id}`, module: 'GST' as const, title: r.return_type, period: r.period, due: day(r.due_date), status: r.status })),
    ...d.tds.map(r => ({ id: `tds-${r.id}`, module: 'TDS' as const, title: `Form ${r.return_type}`, period: r.quarter, due: day(r.due_date), status: r.status })),
    ...d.audits.map(a => ({ id: `aud-${a.id}`, module: 'Audit' as const, title: `${words(a.type)} audit`, period: `FY ${a.financial_year}`, due: day(a.due_date), status: a.status })),
    ...d.notices.map(n => ({ id: `ntc-${n.id}`, module: 'Notice' as const, title: n.sub_type || n.type, period: n.notice_no ?? '—', due: day(n.due_date), status: n.status })),
  ]
}

export function filingTone(status: string): 'ok' | 'warn' | 'muted' {
  const s = status.toLowerCase()
  if (['filed', 'done', 'completed', 'closed', 'resolved'].includes(s)) return 'ok'
  if (['overdue', 'danger', 'critical'].some(x => s.includes(x))) return 'warn'
  return 'muted'
}
