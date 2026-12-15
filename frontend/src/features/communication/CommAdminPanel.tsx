import { useEffect, useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { format, parseISO } from 'date-fns'
import { AlertCircle, Clock, Inbox, Lock, Save, Send, ShieldCheck } from 'lucide-react'
import { toast } from 'sonner'
import { commsApi, CHANNEL_LABEL, type Channel, type ChannelSetting, type ExternalChannel } from '@/shared/api/communications'
import { errorText } from '@/shared/api/documents'

const C = {
  white: '#FFFFFF', canvas: '#F5F2EC', border: '#E4DFD6', icon: '#8A8D91', secondary: '#5C5F63', primary: '#2B2F33', accent: '#3D6B5E', danger: '#B42318',
} as const
const inputStyle = { background: C.canvas, border: `1px solid ${C.border}`, color: C.primary }
const inputCls = 'w-full rounded-xl px-3 py-2 text-sm outline-none'
const when = (iso?: string) => (iso ? format(parseISO(iso), 'd MMM yyyy, h:mm a') : '')

function Card({ title, icon: Icon, children, right }: { title: string; icon: React.ElementType; children: React.ReactNode; right?: React.ReactNode }) {
  return (
    <section className="rounded-2xl p-5" style={{ background: C.white, border: `1px solid ${C.border}` }}>
      <div className="flex items-center gap-2 mb-3">
        <Icon className="h-4 w-4" style={{ color: C.accent }} />
        <h3 className="text-sm font-bold" style={{ color: C.primary }}>{title}</h3>
        <div className="ml-auto">{right}</div>
      </div>
      {children}
    </section>
  )
}

const PROVIDERS: Record<ExternalChannel, { value: ChannelSetting['provider']; label: string }[]> = {
  whatsapp: [{ value: 'test', label: 'Test channel (inside AuditLens)' }, { value: 'meta', label: 'WhatsApp Business Cloud API (Meta)' }],
  email: [{ value: 'test', label: 'Test channel (inside AuditLens)' }, { value: 'gmail', label: 'Gmail API' }],
}

function SettingCard({ s }: { s: ChannelSetting }) {
  const qc = useQueryClient()
  const [v, setV] = useState(s)
  const [busy, setBusy] = useState(false)
  useEffect(() => setV(s), [s])
  async function save() {
    setBusy(true)
    try {
      await commsApi.saveSettings(s.channel, {
        provider: v.provider, is_enabled: v.is_enabled, sender_address: v.sender_address ?? '', auto_reminders: v.auto_reminders, reminder_days: v.reminder_days,
      })
      toast.success(`${CHANNEL_LABEL[s.channel]} settings saved`)
      qc.invalidateQueries({ queryKey: ['comm-overview'] })
    } catch (err) {
      toast.error(errorText(err))
    }
    setBusy(false)
  }
  return (
    <div className="rounded-xl p-4 space-y-3" style={{ border: `1px solid ${C.border}` }}>
      <div className="flex items-center justify-between">
        <p className="text-sm font-semibold" style={{ color: C.primary }}>{CHANNEL_LABEL[s.channel]}</p>
        <label className="flex items-center gap-2 text-xs font-semibold" style={{ color: v.is_enabled ? C.accent : C.secondary }}>
          <input type="checkbox" checked={v.is_enabled} onChange={e => setV({ ...v, is_enabled: e.target.checked })} />
          {v.is_enabled ? 'On' : 'Off'}
        </label>
      </div>
      <select aria-label={`${s.channel} provider`} value={v.provider} onChange={e => setV({ ...v, provider: e.target.value as ChannelSetting['provider'] })} className={inputCls} style={inputStyle}>
        {PROVIDERS[s.channel].map(p => <option key={p.value} value={p.value}>{p.label}</option>)}
      </select>
      <input aria-label={`${s.channel} sender`} placeholder={s.channel === 'email' ? 'Firm e-mail address, e.g. office@firm.in' : 'Firm WhatsApp number, e.g. +91 90000 00000'}
        value={v.sender_address ?? ''} maxLength={255} onChange={e => setV({ ...v, sender_address: e.target.value })} className={inputCls} style={inputStyle} />
      <div className="flex items-center gap-3 text-xs" style={{ color: C.primary }}>
        <label className="flex items-center gap-2"><input type="checkbox" checked={v.auto_reminders} onChange={e => setV({ ...v, auto_reminders: e.target.checked })} />Automatic reminders</label>
        <label className="flex items-center gap-2">
          <input type="number" min={0} max={30} aria-label="Days before due date" value={v.reminder_days}
            onChange={e => setV({ ...v, reminder_days: Math.max(0, Math.min(30, Number(e.target.value) || 0)) })} className="w-14 rounded-lg px-2 py-1 outline-none" style={inputStyle} />
          days before the due date
        </label>
      </div>
      {v.provider !== 'test' && (
        <p className="text-[11px]" style={{ color: C.secondary }}>
          The real channel needs its keys in the server settings file{s.channel === 'whatsapp' ? ', and Meta must reach the server at a public HTTPS address (/api/v1/webhooks/whatsapp)' : ''}.
          Until then, sending fails and shows as not delivered.
        </p>
      )}
      <div className="flex justify-end">
        <button type="button" disabled={busy} onClick={save} className="inline-flex items-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold text-white disabled:opacity-40" style={{ background: C.accent }}>
          <Save className="h-4 w-4" />Save
        </button>
      </div>
    </div>
  )
}

function toBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const r = new FileReader()
    r.onload = () => resolve(String(r.result).split(',')[1] ?? '')
    r.onerror = () => reject(new Error('The file could not be read'))
    r.readAsDataURL(file)
  })
}

/** Test channel only: a message as if a client had sent it, to try the matching, files and alerts. */
function TestInbound({ channels, onOpen }: { channels: ExternalChannel[]; onOpen: (id: string, ch: Channel) => void }) {
  const qc = useQueryClient()
  const [channel, setChannel] = useState<ExternalChannel>(channels[0])
  const [sender, setSender] = useState('')
  const [subject, setSubject] = useState('')
  const [text, setText] = useState('')
  const [files, setFiles] = useState<File[]>([])
  const [busy, setBusy] = useState(false)
  async function go() {
    setBusy(true)
    try {
      const r = await commsApi.testInbound({
        channel, sender: sender.trim(), content: text, subject: subject.trim() || undefined,
        files: await Promise.all(files.map(async f => ({ file_name: f.name, data_base64: await toBase64(f) }))),
      })
      ;['threads', 'client-threads', 'all-threads', 'comm-overview', 'documents'].forEach(k => qc.invalidateQueries({ queryKey: [k] }))
      toast.success(r.client_id ? 'Received and linked to the client' : 'Received. The sender is unknown, so it waits under Clients → Not linked')
      setText(''); setFiles([])
      if (r.conversation_id) onOpen(r.conversation_id, channel)
    } catch (err) {
      toast.error(errorText(err))
    }
    setBusy(false)
  }
  return (
    <div className="space-y-3">
      <p className="text-xs" style={{ color: C.secondary }}>Acts as a client writing to the firm. Nothing leaves AuditLens.</p>
      <div className="flex gap-2">
        <select aria-label="Test channel" value={channel} onChange={e => setChannel(e.target.value as ExternalChannel)} className={inputCls} style={inputStyle}>
          {channels.map(c => <option key={c} value={c}>{CHANNEL_LABEL[c]}</option>)}
        </select>
        <input aria-label="From" placeholder={channel === 'email' ? 'From e-mail' : 'From mobile number'} value={sender} onChange={e => setSender(e.target.value)} className={inputCls} style={inputStyle} />
      </div>
      {channel === 'email' && <input aria-label="Test subject" placeholder="Subject" value={subject} onChange={e => setSubject(e.target.value)} className={inputCls} style={inputStyle} />}
      <textarea aria-label="Test message" rows={3} placeholder="Message" value={text} onChange={e => setText(e.target.value)} className={inputCls} style={inputStyle} />
      <input type="file" multiple aria-label="Test files" onChange={e => setFiles(Array.from(e.target.files ?? []))} className="text-xs" />
      <div className="flex justify-end">
        <button type="button" disabled={busy || sender.trim().length < 3 || (!text.trim() && files.length === 0)} onClick={go}
          className="inline-flex items-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold text-white disabled:opacity-40" style={{ background: C.accent }}>
          <Send className="h-4 w-4" />Receive test message
        </button>
      </div>
    </div>
  )
}

export function CommAdminPanel({ onOpenThread }: { onOpenThread: (id: string, channel: Channel) => void }) {
  const { data, isLoading, error } = useQuery({ queryKey: ['comm-overview'], queryFn: commsApi.overview, refetchInterval: 30_000 })
  if (isLoading) return <p className="p-6 text-sm" style={{ color: C.secondary }}>Loading…</p>
  if (error || !data) return <p className="p-6 text-sm" style={{ color: C.danger }}>{errorText(error)}</p>

  const counts = data.counts
  const sum = (f: (c: (typeof counts)[number]) => boolean) => counts.filter(f).reduce((n, c) => n + c.n, 0)
  const tiles = [
    { label: 'Sent to clients', n: sum(c => c.direction === 'out' && c.channel !== 'portal') },
    { label: 'Received from clients', n: sum(c => c.direction === 'in') },
    { label: 'Not delivered', n: sum(c => c.status === 'failed'), bad: true },
    { label: 'Not linked to a client', n: data.unassigned, bad: data.unassigned > 0 },
  ]
  const testChannels = data.settings.filter(s => s.provider === 'test' && s.is_enabled).map(s => s.channel)

  return (
    <div className="flex-1 overflow-y-auto p-5 space-y-4">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        {tiles.map(t => (
          <div key={t.label} className="rounded-2xl p-4" style={{ background: C.white, border: `1px solid ${C.border}` }}>
            <p className="text-2xl font-bold tabular-nums" style={{ color: t.bad && t.n > 0 ? C.danger : C.primary }}>{t.n}</p>
            <p className="text-xs" style={{ color: C.secondary }}>{t.label}{t.label.startsWith('Not linked') ? '' : ' · last 30 days'}</p>
          </div>
        ))}
      </div>

      <Card title="Channels" icon={ShieldCheck}>
        <div className="grid md:grid-cols-2 gap-3">{data.settings.map(s => <SettingCard key={s.channel} s={s} />)}</div>
      </Card>

      <Card title="Not delivered" icon={AlertCircle}>
        {data.failed.length === 0 ? <p className="text-sm" style={{ color: C.secondary }}>Every message was delivered.</p> : (
          <div className="divide-y" style={{ borderColor: C.border }}>
            {data.failed.map(f => (
              <button key={f.id} type="button" onClick={() => onOpenThread(f.thread_id, f.channel)} className="w-full text-left py-2 hover:bg-neutral-50">
                <p className="text-sm font-semibold" style={{ color: C.primary }}>{f.client ?? 'Unknown'} · {CHANNEL_LABEL[f.channel]} to {f.to_address}</p>
                <p className="text-xs truncate" style={{ color: C.secondary }}>{f.content}</p>
                <p className="text-xs" style={{ color: C.danger }}>{f.error} · {when(f.sent_at)}</p>
              </button>
            ))}
          </div>
        )}
      </Card>

      <Card title="Waiting for the client" icon={Clock}>
        {data.pending_responses.length === 0 ? <p className="text-sm" style={{ color: C.secondary }}>No document request is waiting for an answer.</p> : (
          <table className="w-full text-sm">
            <thead><tr className="text-left text-[10px] uppercase tracking-wider" style={{ color: C.icon }}><th className="py-1">Client</th><th>Request</th><th>Asked</th><th>Due</th></tr></thead>
            <tbody>
              {data.pending_responses.map(p => (
                <tr key={p.id} style={{ borderTop: `1px solid ${C.border}` }}>
                  <td className="py-2 font-semibold" style={{ color: C.primary }}>{p.client}</td>
                  <td style={{ color: C.secondary }}>{p.title}</td>
                  <td className="text-xs" style={{ color: C.secondary }}>{when(p.asked_at)} · {CHANNEL_LABEL[p.channel]}</td>
                  <td className="text-xs font-semibold" style={{ color: p.overdue ? C.danger : C.secondary }}>{p.due_date ?? '–'}{p.overdue ? ' · overdue' : ''}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Card>

      {testChannels.length > 0 && (
        <Card title="Test: receive a client message" icon={Inbox}>
          <TestInbound channels={testChannels} onOpen={onOpenThread} />
        </Card>
      )}

      <Card title="Access log" icon={Lock} right={<span className="text-[11px]" style={{ color: C.icon }}>Conversations the Super Admin opened without being in them</span>}>
        {data.access_log.length === 0 ? <p className="text-sm" style={{ color: C.secondary }}>Nothing opened yet.</p> : (
          <table className="w-full text-sm">
            <thead><tr className="text-left text-[10px] uppercase tracking-wider" style={{ color: C.icon }}><th className="py-1">When</th><th>Who</th><th>Conversation</th><th>Reason</th></tr></thead>
            <tbody>
              {data.access_log.map(a => (
                <tr key={a.id} style={{ borderTop: `1px solid ${C.border}` }}>
                  <td className="py-2 text-xs" style={{ color: C.secondary }}>{when(a.opened_at)}</td>
                  <td style={{ color: C.primary }}>{a.who}</td>
                  <td style={{ color: C.primary }}>{a.is_sensitive && <Lock className="inline h-3 w-3 mr-1" />}{a.conversation} <span className="text-xs" style={{ color: C.icon }}>({CHANNEL_LABEL[a.channel]})</span></td>
                  <td className="text-xs" style={{ color: C.secondary }}>{a.reason ?? '–'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Card>
    </div>
  )
}
