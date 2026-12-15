import { useState, useRef, useEffect, useMemo } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import axios from 'axios'
import {
  Send, Search, Users, Mail, MessageSquare, Smartphone, Globe, Paperclip, ArrowLeft,
  Check, CheckCheck, Plus, User, X, Lock, AlertCircle, Inbox, ShieldCheck, Eye, UserPlus,
} from 'lucide-react'
import { format, isToday, isYesterday, parseISO } from 'date-fns'
import {
  commsApi, CHANNEL_LABEL, PURPOSE_LABEL,
  type Channel, type ChatAttachment, type ChatMessage, type ChatThread, type ExternalChannel, type Purpose,
} from '@/shared/api/communications'
import { clientsApi } from '@/shared/api/clients'
import { ACCEPTED_FILES, documentsApi, errorText, fileSize } from '@/shared/api/documents'
import { useAuthStore } from '@/shared/hooks/useAuthStore'
import { cn } from '@/shared/components/cn'
import { Avatar } from '@/shared/components/Avatar'
import { toast } from 'sonner'
import { Modal } from '@/shared/components/Modal'
import { CommAdminPanel } from './CommAdminPanel'

export const C = {
  canvas: '#F5F2EC',
  white: '#FFFFFF',
  border: '#E4DFD6',
  icon: '#8A8D91',
  secondary: '#5C5F63',
  primary: '#2B2F33',
  accent: '#3D6B5E',
  charcoal: '#2B2F33',
  highlight: '#EFEBE4',
  danger: '#B42318',
} as const

const CHANNEL_ACCENT: Record<Channel, string> = {
  internal: C.accent,
  whatsapp: '#2F6B4F',
  email: C.charcoal,
  portal: C.icon,
}
const CHANNEL_ICON: Record<Channel, React.ElementType> = { internal: Users, whatsapp: Smartphone, email: Mail, portal: Globe }
const EXTERNAL: Channel[] = ['whatsapp', 'email']
const isExternal = (ch?: Channel) => Boolean(ch && EXTERNAL.includes(ch))

const ROLE_LABEL: Record<string, string> = { super_admin: 'Super Admin', admin: 'CA Admin', article: 'Article', client: 'Client' }

/** Which list the left side shows. Team = internal chats, Clients = portal/WhatsApp/e-mail, All and Admin = Super Admin only. */
type Mode = 'team' | 'clients' | 'all' | 'admin'
type ClientView = 'mine' | 'all' | 'unassigned'

export function ChannelBadge({ channel, size = 'sm' }: { channel: Channel; size?: 'xs' | 'sm' }) {
  const Icon = CHANNEL_ICON[channel]
  return (
    <span className="inline-flex items-center gap-1 rounded-full font-semibold uppercase tracking-wide shrink-0"
      style={{
        background: C.canvas, border: `1px solid ${C.border}`, color: CHANNEL_ACCENT[channel],
        padding: size === 'xs' ? '1px 6px' : '2px 8px', fontSize: size === 'xs' ? '9px' : '10px',
      }}>
      <Icon className={size === 'xs' ? 'h-2.5 w-2.5' : 'h-3 w-3'} />
      {CHANNEL_LABEL[channel]}
    </span>
  )
}

function msgTime(iso: string) {
  const d = parseISO(iso)
  if (isToday(d)) return format(d, 'h:mm a')
  if (isYesterday(d)) return 'Yesterday'
  return format(d, 'd MMM')
}

function threadName(t: ChatThread) {
  if (t.is_group) return t.title ?? 'Group'
  if (isExternal(t.channel)) return t.client_name ?? t.external_address ?? 'Unknown sender'
  return t.other_user_name ?? t.title ?? 'Chat'
}

function threadSubtitle(t: ChatThread) {
  if (t.status === 'unassigned') return `Unknown sender · ${t.external_address ?? ''}`
  if (isExternal(t.channel)) return [CHANNEL_LABEL[t.channel], t.assigned_to ? `with ${t.assigned_to}` : ''].filter(Boolean).join(' · ')
  if (t.is_group) return ['Team group', t.client_name, t.engagement_name].filter(Boolean).join(' · ')
  return t.client_name ?? ROLE_LABEL[t.other_user_role ?? ''] ?? ''
}

function ThreadListItem({ thread, isActive, onClick }: { thread: ChatThread; isActive: boolean; onClick: () => void }) {
  const preview = thread.last_message ?? threadSubtitle(thread)
  return (
    <button type="button" onClick={onClick}
      className="flex w-full items-center gap-3 rounded-2xl px-3 py-3 text-left transition-all"
      style={{ background: isActive ? '#EEF4F2' : 'transparent', border: isActive ? `1px solid ${C.accent}33` : '1px solid transparent' }}
      onMouseEnter={e => { if (!isActive) (e.currentTarget as HTMLElement).style.background = C.canvas }}
      onMouseLeave={e => { if (!isActive) (e.currentTarget as HTMLElement).style.background = 'transparent' }}>
      <div className="relative shrink-0">
        <Avatar name={threadName(thread)} size="md" />
        <div className="absolute -bottom-0.5 -right-0.5 h-3 w-3 rounded-full ring-2 ring-white" style={{ background: CHANNEL_ACCENT[thread.channel] }} />
      </div>
      <div className="min-w-0 flex-1">
        <div className="flex items-center justify-between gap-2 mb-0.5">
          <p className="text-sm font-semibold truncate flex items-center gap-1" style={{ color: C.primary }}>
            {thread.is_sensitive && <Lock className="h-3 w-3 shrink-0" aria-label="Sensitive" />}
            {thread.is_group && <Users className="h-3 w-3 shrink-0" aria-label="Group" />}
            <span className="truncate">{threadName(thread)}</span>
            {thread.channel !== 'internal' && <ChannelBadge channel={thread.channel} size="xs" />}
          </p>
          <span className="shrink-0 text-[10px] tabular-nums" style={{ color: C.icon }}>
            {thread.last_message_at ? msgTime(thread.last_message_at) : ''}
          </span>
        </div>
        <p className="text-xs truncate" style={{ color: C.secondary }}>{preview}</p>
      </div>
      {(thread.failed_count ?? 0) > 0 && <AlertCircle className="h-4 w-4 shrink-0" style={{ color: C.danger }} aria-label="A message was not delivered" />}
      {(thread.unread_count ?? 0) > 0 && (
        <span className="flex h-5 min-w-[20px] shrink-0 items-center justify-center rounded-full text-[10px] font-bold px-1.5 text-white" style={{ background: C.accent }}>
          {thread.unread_count}
        </span>
      )}
    </button>
  )
}

async function download(a: ChatAttachment) {
  try {
    await documentsApi.download(a.document_id)
  } catch (err) {
    toast.error(errorText(err))
  }
}

/** Delivery of a message sent to a client: sent, delivered, read or failed (with the reason). */
function DeliveryMark({ msg, onDark }: { msg: ChatMessage; onDark: boolean }) {
  const s = msg.delivery_status
  const dim = onDark ? 'rgba(255,255,255,0.7)' : C.icon
  if (s === 'failed') return <span className="text-[10px] font-semibold flex items-center gap-1" style={{ color: C.danger }}><AlertCircle className="h-3 w-3" />Not delivered{msg.delivery_error ? `: ${msg.delivery_error}` : ''}</span>
  if (s === 'read') return <span className="text-[10px] flex items-center gap-0.5" style={{ color: C.accent }}><CheckCheck className="h-3 w-3" />Read</span>
  if (s === 'delivered') return <span className="text-[10px] flex items-center gap-0.5" style={{ color: dim }}><CheckCheck className="h-3 w-3" />Delivered</span>
  if (s === 'sent' || s === 'queued') return <span className="text-[10px] flex items-center gap-0.5" style={{ color: dim }}><Check className="h-3 w-3" />{s === 'sent' ? 'Sent' : 'Waiting'}</span>
  return null
}

function MessageBubble({ msg, right, showName, clientName }: { msg: ChatMessage; right: boolean; showName: boolean; clientName?: string }) {
  const name = msg.sender_name
    ?? (msg.direction === 'in' ? [clientName, msg.external_address].filter(Boolean).join(' · ') || 'Client' : 'AuditLens (automatic)')
  const tag = msg.purpose && msg.purpose !== 'message' ? PURPOSE_LABEL[msg.purpose] : null
  const external = isExternal(msg.channel)
  return (
    <div className={cn('flex items-end gap-2.5 max-w-[75%]', right ? 'ml-auto flex-row-reverse' : '')}>
      <Avatar name={name} size="sm" />
      <div className="min-w-0">
        {showName && <p className="text-[11px] font-semibold mb-1 px-1" style={{ color: C.secondary }}>{name}</p>}
        <div className="rounded-2xl px-4 py-2.5"
          style={right
            ? { background: C.accent, borderBottomRightRadius: 4 }
            : { background: C.white, border: `1px solid ${C.border}`, borderBottomLeftRadius: 4 }}>
          {(tag || msg.document_request) && (
            <p className="text-[10px] font-bold uppercase tracking-wide mb-1" style={{ color: right ? 'rgba(255,255,255,0.8)' : C.accent }}>
              {[tag, msg.document_request].filter(Boolean).join(' · ')}
            </p>
          )}
          {msg.subject && <p className="text-xs font-bold mb-1" style={{ color: right ? '#FFFFFF' : C.primary }}>{msg.subject}</p>}
          {msg.content && <p className="text-sm leading-relaxed whitespace-pre-wrap break-words" style={{ color: right ? '#FFFFFF' : C.primary }}>{msg.content}</p>}
          {msg.attachments.length > 0 && (
            <div className="mt-2 space-y-1.5">
              {msg.attachments.map(a => (
                <button type="button" key={a.id} title={`Download ${a.file_name}`} onClick={() => download(a)}
                  className="flex w-full items-center gap-2 rounded-xl px-3 py-2 text-left"
                  style={{ background: right ? 'rgba(255,255,255,0.12)' : C.canvas, border: `1px solid ${right ? 'rgba(255,255,255,0.18)' : C.border}` }}>
                  <Paperclip className="h-3.5 w-3.5 shrink-0" style={{ color: right ? 'rgba(255,255,255,0.75)' : C.icon }} />
                  <span className="text-xs flex-1 truncate" style={{ color: right ? '#FFFFFF' : C.secondary }}>{a.file_name}</span>
                  <span className="text-[10px] shrink-0" style={{ color: right ? 'rgba(255,255,255,0.5)' : C.icon }}>{a.file_size_bytes ? fileSize(a.file_size_bytes) : ''}</span>
                </button>
              ))}
            </div>
          )}
        </div>
        <div className={cn('flex items-center gap-2 mt-1 px-1 flex-wrap', right ? 'justify-end' : '')}>
          <span className="text-[10px]" style={{ color: C.icon }}>{msgTime(msg.created_at)}</span>
          {external && msg.direction === 'out' && <DeliveryMark msg={msg} onDark={false} />}
          {!external && right && <CheckCheck className="h-3 w-3" style={{ color: msg.is_read ? C.accent : C.border }} aria-label={msg.is_read ? 'Seen' : 'Sent'} />}
        </div>
      </div>
    </div>
  )
}

function DateDivider({ date }: { date: string }) {
  const d = parseISO(date)
  const label = isToday(d) ? 'Today' : isYesterday(d) ? 'Yesterday' : format(d, 'd MMM yyyy')
  return (
    <div className="flex items-center gap-3 my-5">
      <div className="flex-1 h-px" style={{ background: C.border }} />
      <span className="text-[11px] font-medium px-2" style={{ color: C.icon }}>{label}</span>
      <div className="flex-1 h-px" style={{ background: C.border }} />
    </div>
  )
}

const inputStyle = { background: C.canvas, border: `1px solid ${C.border}`, color: C.primary }
const inputCls = 'w-full rounded-xl px-3 py-2 text-sm outline-none'

function Pill({ active, onClick, children }: { active: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button type="button" onClick={onClick} className="shrink-0 rounded-full px-3 py-1 text-[11px] font-semibold transition-all"
      style={active ? { background: C.accent, color: '#fff' } : { background: C.canvas, border: `1px solid ${C.border}`, color: C.secondary }}>
      {children}
    </button>
  )
}

function PrimaryBtn({ disabled, onClick, children }: { disabled?: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button type="button" disabled={disabled} onClick={onClick}
      className="inline-flex items-center justify-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold text-white disabled:opacity-40" style={{ background: C.accent }}>
      {children}
    </button>
  )
}

type DraftFile = { file: File; documentId?: string }
type NewKind = 'person' | 'group' | 'client'

function NewMessageDialog({ clientId, staff, onClose, onOpened }: {
  clientId?: string
  staff: boolean
  onClose: () => void
  onOpened: (id: string, mode: Mode) => void
}) {
  const qc = useQueryClient()
  const [kind, setKind] = useState<NewKind>(clientId && staff ? 'client' : 'person')
  const [q, setQ] = useState('')
  const [busy, setBusy] = useState(false)
  // group
  const [title, setTitle] = useState('')
  const [members, setMembers] = useState<string[]>([])
  const [sensitive, setSensitive] = useState(false)
  const [groupClient, setGroupClient] = useState(clientId ?? '')
  // client message by WhatsApp / e-mail
  const [toClient, setToClient] = useState(clientId ?? '')
  const [channel, setChannel] = useState<ExternalChannel>('whatsapp')
  const [purpose, setPurpose] = useState<Purpose>('message')
  const [subject, setSubject] = useState('')
  const [text, setText] = useState('')

  const { data = [], isLoading, error } = useQuery({ queryKey: ['contacts'], queryFn: commsApi.contacts })
  const { data: clients = [] } = useQuery({ queryKey: ['clients'], queryFn: () => clientsApi.list().then(r => r.data), enabled: staff })
  const people = data.filter(c => (!clientId || kind !== 'person' || c.client_id === clientId)
    && `${c.full_name} ${c.code} ${c.client_name ?? ''}`.toLowerCase().includes(q.toLowerCase()))
  const team = people.filter(c => c.role !== 'client')

  const refresh = () => ['threads', 'client-threads', 'all-threads'].forEach(k => qc.invalidateQueries({ queryKey: [k] }))

  async function run(fn: () => Promise<void>) {
    setBusy(true)
    try { await fn() } catch (err) { toast.error(errorText(err)) }
    setBusy(false)
  }

  const openPerson = (id: string) => run(async () => {
    const thread = await commsApi.openThread(id)
    refresh()
    onOpened(thread.id, thread.channel === 'internal' ? 'team' : 'clients')
  })
  const makeGroup = () => run(async () => {
    const thread = await commsApi.createGroup({ title: title.trim(), participant_ids: members, is_sensitive: sensitive, client_id: groupClient || undefined })
    refresh()
    onOpened(thread.id, 'team')
  })
  const sendClient = () => run(async () => {
    const r = await commsApi.sendToClient({ client_id: toClient, channel, content: text.trim(), purpose, subject: channel === 'email' && subject.trim() ? subject.trim() : undefined })
    if (r.delivery_status === 'failed') toast.error(`Not delivered: ${r.delivery_error ?? 'unknown reason'}`)
    else toast.success(`Sent by ${CHANNEL_LABEL[channel]} to ${r.to}`)
    refresh()
    onOpened(r.conversation_id, 'clients')
  })

  return (
    <Modal open onOpenChange={o => { if (!o) onClose() }} title="New message" size="md">
      {staff && (
        <div className="flex gap-1 mb-3">
          <Pill active={kind === 'person'} onClick={() => setKind('person')}>Person</Pill>
          <Pill active={kind === 'group'} onClick={() => setKind('group')}>Team group</Pill>
          <Pill active={kind === 'client'} onClick={() => setKind('client')}>Client by WhatsApp / E-mail</Pill>
        </div>
      )}

      {kind !== 'client' && (
        <input type="text" aria-label="Search people" placeholder="Search people…" value={q} onChange={e => setQ(e.target.value)}
          className={cn(inputCls, 'mb-3')} style={inputStyle} />
      )}

      {kind === 'person' && (
        <div className="max-h-72 overflow-y-auto">
          {people.map(c => (
            <button key={c.id} type="button" disabled={busy} onClick={() => openPerson(c.id)} className="flex w-full items-center gap-3 rounded-xl px-2 py-2 text-left hover:bg-neutral-50">
              <Avatar name={c.full_name} size="sm" />
              <span className="min-w-0">
                <span className="block text-sm font-semibold truncate" style={{ color: C.primary }}>{c.full_name}</span>
                <span className="block text-xs truncate" style={{ color: C.secondary }}>{c.code} · {c.client_name ?? ROLE_LABEL[c.role]}</span>
              </span>
            </button>
          ))}
          {people.length === 0 && (
            <p className="text-sm py-4 text-center" style={{ color: C.secondary }}>
              {isLoading ? 'Loading…' : error ? errorText(error) : clientId && !q ? 'This client has no login yet. A super admin can create one on the Documents tab.' : 'No people found'}
            </p>
          )}
        </div>
      )}

      {kind === 'group' && (
        <div className="space-y-3">
          <p className="text-xs" style={{ color: C.secondary }}>A team group is internal. Clients can never see it or be added to it.</p>
          <input type="text" aria-label="Group name" placeholder="Group name, e.g. Sunrise audit team" value={title} maxLength={255}
            onChange={e => setTitle(e.target.value)} className={inputCls} style={inputStyle} />
          <div className="max-h-48 overflow-y-auto rounded-xl p-1" style={{ border: `1px solid ${C.border}` }}>
            {team.map(c => (
              <label key={c.id} className="flex items-center gap-3 rounded-lg px-2 py-1.5 cursor-pointer hover:bg-neutral-50">
                <input type="checkbox" checked={members.includes(c.id)}
                  onChange={e => setMembers(m => e.target.checked ? [...m, c.id] : m.filter(x => x !== c.id))} />
                <span className="text-sm" style={{ color: C.primary }}>{c.full_name}</span>
                <span className="text-xs" style={{ color: C.icon }}>{ROLE_LABEL[c.role]}</span>
              </label>
            ))}
            {team.length === 0 && <p className="text-sm py-3 text-center" style={{ color: C.secondary }}>No team members found</p>}
          </div>
          <select aria-label="About client" value={groupClient} onChange={e => setGroupClient(e.target.value)} className={inputCls} style={inputStyle}>
            <option value="">Not about one client</option>
            {clients.map(c => <option key={c.id} value={c.id}>{c.trade_name || c.legal_name}</option>)}
          </select>
          <label className="flex items-center gap-2 text-sm" style={{ color: C.primary }}>
            <input type="checkbox" checked={sensitive} onChange={e => setSensitive(e.target.checked)} />
            Sensitive: the Super Admin must give a reason to read it
          </label>
          <div className="flex justify-end">
            <PrimaryBtn disabled={busy || !title.trim() || members.length === 0} onClick={makeGroup}><Users className="h-4 w-4" />Create group</PrimaryBtn>
          </div>
        </div>
      )}

      {kind === 'client' && (
        <div className="space-y-3">
          <select aria-label="Client" value={toClient} onChange={e => setToClient(e.target.value)} className={inputCls} style={inputStyle} disabled={Boolean(clientId)}>
            <option value="">Choose a client…</option>
            {clients.map(c => <option key={c.id} value={c.id}>{c.trade_name || c.legal_name}</option>)}
          </select>
          <div className="flex gap-2">
            <select aria-label="Channel" value={channel} onChange={e => setChannel(e.target.value as ExternalChannel)} className={inputCls} style={inputStyle}>
              <option value="whatsapp">WhatsApp</option>
              <option value="email">E-mail</option>
            </select>
            <select aria-label="Type" value={purpose} onChange={e => setPurpose(e.target.value as Purpose)} className={inputCls} style={inputStyle}>
              {(['message', 'query', 'query_reply', 'update'] as Purpose[]).map(p => <option key={p} value={p}>{PURPOSE_LABEL[p]}</option>)}
            </select>
          </div>
          {channel === 'email' && (
            <input type="text" aria-label="Subject" placeholder="Subject" value={subject} maxLength={500} onChange={e => setSubject(e.target.value)} className={inputCls} style={inputStyle} />
          )}
          <textarea aria-label="Message" placeholder="Message to the client…" value={text} maxLength={4000} rows={4}
            onChange={e => setText(e.target.value)} className={inputCls} style={inputStyle} />
          <p className="text-xs" style={{ color: C.secondary }}>It goes to the client's mobile or e-mail on file. To share files, use the portal chat.</p>
          <div className="flex justify-end">
            <PrimaryBtn disabled={busy || !toClient || !text.trim()} onClick={sendClient}><Send className="h-4 w-4" />Send</PrimaryBtn>
          </div>
        </div>
      )}
    </Modal>
  )
}

function AddPeopleDialog({ thread, onClose }: { thread: ChatThread; onClose: () => void }) {
  const qc = useQueryClient()
  const [ids, setIds] = useState<string[]>([])
  const [busy, setBusy] = useState(false)
  const { data = [] } = useQuery({ queryKey: ['contacts'], queryFn: commsApi.contacts })
  const team = data.filter(c => c.role !== 'client' && !(thread.participants ?? []).includes(c.id))
  async function save() {
    setBusy(true)
    try {
      await commsApi.updateThread(thread.id, { add_ids: ids })
      ;['threads', 'all-threads'].forEach(k => qc.invalidateQueries({ queryKey: [k] }))
      onClose()
    } catch (err) {
      toast.error(errorText(err))
    }
    setBusy(false)
  }
  return (
    <Modal open onOpenChange={o => { if (!o) onClose() }} title={`Add people to ${thread.title ?? 'the group'}`} size="sm">
      <div className="max-h-64 overflow-y-auto mb-3">
        {team.map(c => (
          <label key={c.id} className="flex items-center gap-3 rounded-lg px-2 py-1.5 cursor-pointer hover:bg-neutral-50">
            <input type="checkbox" checked={ids.includes(c.id)} onChange={e => setIds(m => e.target.checked ? [...m, c.id] : m.filter(x => x !== c.id))} />
            <span className="text-sm" style={{ color: C.primary }}>{c.full_name}</span>
            <span className="text-xs" style={{ color: C.icon }}>{ROLE_LABEL[c.role]}</span>
          </label>
        ))}
        {team.length === 0 && <p className="text-sm py-3 text-center" style={{ color: C.secondary }}>Everyone in the team is already in this group</p>}
      </div>
      <div className="flex justify-end"><PrimaryBtn disabled={busy || ids.length === 0} onClick={save}><UserPlus className="h-4 w-4" />Add</PrimaryBtn></div>
    </Modal>
  )
}

/** An e-mail or WhatsApp from an unknown number/address: link it to a client. */
function AssignBar({ thread, onDone }: { thread: ChatThread; onDone: (id: string) => void }) {
  const qc = useQueryClient()
  const [clientId, setClientId] = useState('')
  const [busy, setBusy] = useState(false)
  const { data: clients = [] } = useQuery({ queryKey: ['clients'], queryFn: () => clientsApi.list().then(r => r.data) })
  async function go() {
    setBusy(true)
    try {
      const r = await commsApi.assign(thread.id, clientId)
      ;['threads', 'client-threads', 'all-threads', 'comm-overview'].forEach(k => qc.invalidateQueries({ queryKey: [k] }))
      toast.success('Linked to the client. Earlier messages from this client were kept.')
      onDone(r.conversation_id)
    } catch (err) {
      toast.error(errorText(err))
    }
    setBusy(false)
  }
  return (
    <div className="flex flex-wrap items-center gap-2">
      <span className="text-sm" style={{ color: C.primary }}>This sender is not linked to a client.</span>
      <select aria-label="Client to link" value={clientId} onChange={e => setClientId(e.target.value)} className="rounded-xl px-3 py-2 text-sm outline-none flex-1 min-w-[180px]" style={inputStyle}>
        <option value="">Choose the client…</option>
        {clients.map(c => <option key={c.id} value={c.id}>{c.trade_name || c.legal_name}</option>)}
      </select>
      <PrimaryBtn disabled={busy || !clientId} onClick={go}>Link to client</PrimaryBtn>
    </div>
  )
}

/** `scopedClientId` shows only the conversations with that client (client profile page). */
export function CommunicationPage({ scopedClientId }: { scopedClientId?: string } = {}) {
  const user = useAuthStore(s => s.user)
  const navigate = useNavigate()
  const qc = useQueryClient()
  const [searchParams] = useSearchParams()
  const role = user?.role ?? ''
  const staff = role !== 'client'
  const isSA = role === 'super_admin'
  const canAssign = isSA || role === 'admin'
  const meId = String(user?.id ?? '')
  const scoped = Boolean(scopedClientId) || !staff
  const [mode, setMode] = useState<Mode>(searchParams.get('view') === 'clients' ? 'clients' : 'team')
  const [clientView, setClientView] = useState<ClientView>(isSA ? 'all' : 'mine')
  const [search, setSearch] = useState('')
  const [channelFilter, setChannelFilter] = useState<Channel | 'all'>('all')
  const [pickedId, setPickedId] = useState<string | null>(searchParams.get('thread'))
  const [drafts, setDrafts] = useState<Record<string, { text: string; files: DraftFile[] }>>({})
  const [purpose, setPurpose] = useState<Purpose>('message')
  const [reasons, setReasons] = useState<Record<string, string>>({})
  const [reasonDraft, setReasonDraft] = useState('')
  const [sending, setSending] = useState(false)
  const [composeOpen, setComposeOpen] = useState(false)
  const [addOpen, setAddOpen] = useState(false)
  const [mobileShowThread, setMobileShowThread] = useState(Boolean(searchParams.get('thread')))
  const listRef = useRef<HTMLDivElement>(null)
  const fileRef = useRef<HTMLInputElement>(null)

  // the lists
  const mine = useQuery({ queryKey: ['threads'], queryFn: commsApi.listThreads, refetchInterval: 10_000 })
  const clientList = useQuery({
    queryKey: ['client-threads', scopedClientId ? 'all' : clientView, scopedClientId ?? null],
    queryFn: () => commsApi.clientThreads(scopedClientId ? 'all' : clientView, scopedClientId),
    enabled: staff && (mode === 'clients' || Boolean(scopedClientId)), refetchInterval: 10_000,
  })
  const everything = useQuery({ queryKey: ['all-threads'], queryFn: commsApi.allThreads, enabled: isSA && mode === 'all', refetchInterval: 15_000 })

  const threads = useMemo(() => {
    if (!staff) return mine.data ?? []
    if (scopedClientId) {
      const out = new Map<string, ChatThread>()
      for (const t of [...(clientList.data ?? []), ...(mine.data ?? [])]) if (t.client_id === scopedClientId && t.channel !== 'internal') out.set(t.id, t)
      return [...out.values()].sort((a, b) => (b.last_message_at ?? b.created_at).localeCompare(a.last_message_at ?? a.created_at))
    }
    if (mode === 'clients') return clientList.data ?? []
    if (mode === 'all') return everything.data ?? []
    return (mine.data ?? []).filter(t => t.channel === 'internal')
  }, [staff, scopedClientId, mode, mine.data, clientList.data, everything.data])
  const listQuery = !staff ? mine : scopedClientId || mode === 'clients' ? clientList : mode === 'all' ? everything : mine

  const { data: hits = [] } = useQuery({
    queryKey: ['comm-search', search.trim()], queryFn: () => commsApi.search(search.trim()),
    enabled: staff && search.trim().length >= 2 && !scopedClientId,
  })

  const filteredThreads = threads.filter(t => {
    if (channelFilter !== 'all' && t.channel !== channelFilter) return false
    return `${t.title ?? ''} ${t.other_user_name ?? ''} ${t.client_name ?? ''} ${t.external_address ?? ''}`.toLowerCase().includes(search.toLowerCase())
  })

  const wanted = searchParams.get('client')?.toLowerCase()
  const selected = threads.find(t => t.id === pickedId)
    ?? (pickedId ? undefined : wanted ? threads.find(t => t.client_name?.toLowerCase().includes(wanted)) : filteredThreads[0])
  const selectedId = selected?.id ?? null
  const reason = selectedId ? reasons[selectedId] : undefined
  const draft = (selectedId && drafts[selectedId]) || { text: '', files: [] as DraftFile[] }
  const setDraft = (id: string, change: Partial<typeof draft>) =>
    setDrafts(all => ({ ...all, [id]: { ...(all[id] ?? { text: '', files: [] }), ...change } }))

  const { data: threadMsgs = [], error: msgError } = useQuery({
    queryKey: ['messages', selectedId, reason ?? null], queryFn: () => commsApi.getMessages(selectedId!, reason),
    enabled: Boolean(selectedId), refetchInterval: 5_000, retry: (n, err) => !(axios.isAxiosError(err) && err.response?.status === 428) && n < 2,
  })
  const needsReason = axios.isAxiosError(msgError) && msgError.response?.status === 428

  const external = isExternal(selected?.channel)
  const member = selected?.is_member !== false
  // a Super Admin who is not in an internal or portal chat only reads it
  const readOnly = Boolean(selected) && !member && !external
  const unassigned = selected?.status === 'unassigned'

  const refreshLists = () => ['threads', 'client-threads', 'all-threads'].forEach(k => qc.invalidateQueries({ queryKey: [k] }))

  // Opening a chat marks the other side's messages as read. On a phone the chat may be hidden behind the list.
  const hasUnread = !readOnly && threadMsgs.some(m => !m.is_read && m.sender_id !== meId && (!external || m.direction === 'in'))
  useEffect(() => {
    if (!selectedId || !hasUnread || (!mobileShowThread && !window.matchMedia('(min-width: 768px)').matches)) return
    commsApi.markRead(selectedId).then(() => {
      refreshLists()
      qc.invalidateQueries({ queryKey: ['messages', selectedId] })
    }).catch(() => undefined) // tried again when the next messages arrive
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectedId, hasUnread, mobileShowThread, qc])

  // only the message box scrolls to the newest message, never the page around it
  useEffect(() => { const el = listRef.current; if (el) el.scrollTop = el.scrollHeight }, [threadMsgs.length, selectedId])
  useEffect(() => { setPurpose('message') }, [selectedId])

  const canSend = Boolean(draft.text.trim() || (!external && draft.files.length)) && !sending

  const handleSend = async () => {
    if (!selected || !canSend) return
    const id = selected.id
    const { text, files } = draft
    setSending(true)
    try {
      const ready = [...files] // files already uploaded in a failed attempt are not uploaded again
      const clientId = selected.client_id ?? (role === 'client' ? String(user?.client_id ?? '') : undefined)
      if (!external) {
        for (const [i, f] of ready.entries()) {
          if (f.documentId) continue
          const target = { module: 'communication', category: 'attachment' }
          const doc = await documentsApi.upload(f.file, clientId !== undefined && selected.channel !== 'internal' ? { ...target, client_id: clientId } : { ...target, owner_scope: 'staff' })
          ready[i] = { ...f, documentId: doc.id }
          setDraft(id, { files: [...ready] })
        }
      }
      const sent = await commsApi.sendMessage(id, { content: text.trim(), documentIds: external ? [] : ready.map(f => f.documentId!), purpose: external ? purpose : undefined })
      if (sent.delivery_status === 'failed') toast.error(`Not delivered: ${sent.delivery_error ?? 'unknown reason'}`)
      setDraft(id, { text: '', files: [] })
      qc.invalidateQueries({ queryKey: ['messages', id] })
      refreshLists()
      if (ready.length) qc.invalidateQueries({ queryKey: ['documents'] })
    } catch (err) {
      toast.error(errorText(err))
    }
    setSending(false)
  }

  const selectThread = (id: string) => {
    setPickedId(id)
    setMobileShowThread(true)
  }
  const switchMode = (m: Mode) => {
    setMode(m)
    setPickedId(null)
    setChannelFilter('all')
  }
  const openHit = (threadId: string, channel: Channel) => {
    const inTeam = (mine.data ?? []).some(t => t.id === threadId && t.channel === 'internal')
    if (channel === 'internal') setMode(inTeam || !isSA ? 'team' : 'all')
    else { setMode('clients'); setClientView('all') }
    setSearch('')
    selectThread(threadId)
  }

  const filters: (Channel | 'all')[] = mode === 'team' ? [] : mode === 'all' ? ['all', 'internal', 'portal', 'whatsapp', 'email'] : ['all', 'portal', 'whatsapp', 'email']
  const isOwner = selected?.participants?.[0] === meId

  return (
    <div className={cn('flex overflow-hidden', scoped ? 'h-full min-h-0' : 'h-[calc(100vh-56px)]')} style={{ background: C.canvas }}>
      {composeOpen && (
        <NewMessageDialog clientId={scopedClientId} staff={staff} onClose={() => setComposeOpen(false)}
          onOpened={(id, m) => { setComposeOpen(false); if (!scopedClientId) setMode(m); if (m === 'clients') setClientView('all'); selectThread(id) }} />
      )}
      {addOpen && selected && <AddPeopleDialog thread={selected} onClose={() => setAddOpen(false)} />}

      {/* ── Conversation list (left panel) ─────────────────────── */}
      <aside className={cn('flex flex-col shrink-0 w-full md:w-[340px] lg:w-[360px]', mobileShowThread ? 'hidden md:flex' : 'flex')}
        style={{ background: C.white, borderRight: `1px solid ${C.border}` }}>
        <div className="px-4 pt-5 pb-3 shrink-0" style={{ borderBottom: `1px solid ${C.border}` }}>
          <h2 className="text-lg font-bold mb-3" style={{ color: C.primary }}>{scopedClientId ? 'Client messages' : 'Messages'}</h2>

          {staff && !scopedClientId && (
            <div className="grid gap-1 mb-3 rounded-xl p-1" style={{ background: C.canvas, gridTemplateColumns: `repeat(${isSA ? 4 : 2}, minmax(0, 1fr))` }}>
              {([['team', 'Team', Users], ['clients', 'Clients', Inbox], ...(isSA ? [['all', 'All', Eye], ['admin', 'Admin', ShieldCheck]] : [])] as [Mode, string, React.ElementType][]).map(([m, label, Icon]) => (
                <button key={m} type="button" onClick={() => switchMode(m)}
                  className="flex items-center justify-center gap-1 rounded-lg py-1.5 text-xs font-semibold"
                  style={mode === m ? { background: C.white, color: C.primary, boxShadow: '0 1px 2px rgba(0,0,0,0.08)' } : { color: C.secondary }}>
                  <Icon className="h-3.5 w-3.5" />{label}
                </button>
              ))}
            </div>
          )}

          {mode !== 'admin' && (
            <>
              <button type="button" onClick={() => setComposeOpen(true)}
                className="w-full flex items-center justify-center gap-2 rounded-xl py-2.5 text-sm font-semibold text-white mb-3 transition-all active:scale-[0.98]"
                style={{ background: C.accent }}>
                <Plus className="h-4 w-4" />New Message
              </button>
              <div className="relative mb-3">
                <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 pointer-events-none" style={{ color: C.icon }} />
                <input type="text" placeholder={staff && !scopedClientId ? 'Search names and messages…' : 'Search…'} value={search} onChange={e => setSearch(e.target.value)}
                  className="w-full rounded-xl pl-9 pr-3 py-2 text-sm outline-none" style={inputStyle} />
              </div>
              {mode === 'clients' && !scopedClientId && (
                <div className="flex gap-1 mb-2">
                  <Pill active={clientView === 'mine'} onClick={() => { setClientView('mine'); setPickedId(null) }}>My clients</Pill>
                  <Pill active={clientView === 'all'} onClick={() => { setClientView('all'); setPickedId(null) }}>All clients</Pill>
                  <Pill active={clientView === 'unassigned'} onClick={() => { setClientView('unassigned'); setPickedId(null) }}>Not linked</Pill>
                </div>
              )}
              {filters.length > 0 && (
                <div className="flex gap-1 overflow-x-auto no-scrollbar pb-1">
                  {filters.map(ch => <Pill key={ch} active={channelFilter === ch} onClick={() => setChannelFilter(ch)}>{ch === 'all' ? 'All' : CHANNEL_LABEL[ch]}</Pill>)}
                </div>
              )}
            </>
          )}
        </div>

        {mode !== 'admin' && (
          <div className="flex-1 overflow-y-auto py-3">
            {filteredThreads.length === 0 && hits.length === 0 ? (
              <div className="flex flex-col items-center gap-2 py-16 px-4">
                <MessageSquare className="h-10 w-10" style={{ color: C.border }} />
                <p className="text-sm text-center" style={{ color: C.secondary }}>
                  {listQuery.isLoading ? 'Loading…' : listQuery.error ? errorText(listQuery.error) : threads.length ? 'No conversations found'
                    : mode === 'clients' && clientView === 'unassigned' ? 'No messages from unknown senders.' : 'No conversations yet. Use New Message to start one.'}
                </p>
              </div>
            ) : (
              <div className="space-y-0.5 px-1">
                {filteredThreads.map(t => <ThreadListItem key={t.id} thread={t} isActive={selectedId === t.id} onClick={() => selectThread(t.id)} />)}
              </div>
            )}
            {hits.length > 0 && (
              <div className="mt-3 px-1">
                <p className="text-[11px] font-semibold uppercase tracking-wider px-3 mb-2" style={{ color: C.icon }}>In messages</p>
                {hits.slice(0, 30).map(h => (
                  <button key={h.id} type="button" onClick={() => openHit(h.thread_id, h.channel)} className="w-full text-left rounded-xl px-3 py-2 hover:bg-neutral-50">
                    <span className="flex items-center gap-2 mb-0.5">
                      <ChannelBadge channel={h.channel} size="xs" />
                      <span className="text-xs font-semibold truncate" style={{ color: C.primary }}>{h.title}</span>
                      <span className="ml-auto text-[10px] shrink-0" style={{ color: C.icon }}>{msgTime(h.created_at)}</span>
                    </span>
                    <span className="block text-xs truncate" style={{ color: C.secondary }}>{h.content}</span>
                  </button>
                ))}
              </div>
            )}
          </div>
        )}
        {mode === 'admin' && (
          <div className="p-4 text-sm space-y-2" style={{ color: C.secondary }}>
            <p>Channel settings, delivery problems, client answers still awaited and the log of who read which conversation.</p>
            <p>Only the Super Admin sees this.</p>
          </div>
        )}
      </aside>

      {/* ── Right panel ─────────────────────── */}
      <main className={cn('flex flex-col flex-1 min-w-0', mobileShowThread || mode === 'admin' ? 'flex' : 'hidden md:flex')} style={{ background: C.canvas }}>
        {mode === 'admin' && isSA ? (
          <CommAdminPanel onOpenThread={(id, channel) => openHit(id, channel)} />
        ) : !selected ? (
          <div className="flex flex-1 flex-col items-center justify-center gap-3">
            <div className="flex h-16 w-16 items-center justify-center rounded-2xl" style={{ background: C.white, border: `1px solid ${C.border}` }}>
              <MessageSquare className="h-8 w-8" style={{ color: C.icon }} />
            </div>
            <p className="text-sm font-medium" style={{ color: C.secondary }}>Select a conversation</p>
          </div>
        ) : (
          <>
            <div className="flex items-center gap-3 px-5 py-4 shrink-0" style={{ background: C.white, borderBottom: `1px solid ${C.border}` }}>
              <button type="button" className="md:hidden shrink-0" aria-label="Back" style={{ color: C.secondary }} onClick={() => setMobileShowThread(false)}>
                <ArrowLeft className="h-5 w-5" />
              </button>
              <Avatar name={threadName(selected)} size="lg" />
              <div className="min-w-0 flex-1">
                <p className="text-base font-bold truncate flex items-center gap-1.5" style={{ color: C.primary }}>
                  {selected.is_sensitive && <Lock className="h-3.5 w-3.5 shrink-0" aria-label="Sensitive" />}
                  {threadName(selected)}
                </p>
                <p className="text-xs truncate" style={{ color: C.secondary }}>{threadSubtitle(selected)}</p>
              </div>
              <ChannelBadge channel={selected.channel} />
              {selected.is_group && member && staff && (isOwner || isSA) && (
                <button type="button" onClick={() => setAddOpen(true)} className="hidden sm:flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-semibold"
                  style={{ background: C.canvas, border: `1px solid ${C.border}`, color: C.secondary }}>
                  <UserPlus className="h-3.5 w-3.5" />Add people
                </button>
              )}
              {staff && !scopedClientId && selected.client_id && (
                <button type="button" onClick={() => navigate(`/clients/${selected.client_id}`)}
                  className="hidden sm:flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-semibold"
                  style={{ background: C.canvas, border: `1px solid ${C.border}`, color: C.secondary }}>
                  <User className="h-3.5 w-3.5" />View Profile
                </button>
              )}
            </div>

            {readOnly && (
              <div className="flex items-center gap-2 px-5 py-2 text-xs shrink-0" style={{ background: '#FFF7E6', borderBottom: `1px solid ${C.border}`, color: C.primary }}>
                <Eye className="h-3.5 w-3.5 shrink-0" />
                You are reading this as Super Admin. You are not in this chat, and every opening is logged.
              </div>
            )}
            {selected.channel !== 'internal' && !unassigned && (
              <div className="flex items-center gap-2 px-5 py-2 text-xs shrink-0" style={{ background: '#EEF4F2', borderBottom: `1px solid ${C.accent}22`, color: C.primary }}>
                {(() => { const I = CHANNEL_ICON[selected.channel]; return <I className="h-3.5 w-3.5 shrink-0" style={{ color: CHANNEL_ACCENT[selected.channel] }} /> })()}
                <span>
                  {external ? `Replies go by ${CHANNEL_LABEL[selected.channel]} to the client's ${selected.channel === 'email' ? 'e-mail' : 'mobile'} on file` : 'Client portal chat'}
                  {selected.client_name ? ` · ${selected.client_name}` : ''}
                </span>
              </div>
            )}

            <div ref={listRef} className="flex-1 overflow-y-auto px-5 py-4">
              {needsReason ? (
                <div className="max-w-md mx-auto mt-10 rounded-2xl p-5 space-y-3" style={{ background: C.white, border: `1px solid ${C.border}` }}>
                  <p className="text-sm font-semibold flex items-center gap-2" style={{ color: C.primary }}><Lock className="h-4 w-4" />This conversation is marked sensitive</p>
                  <p className="text-xs" style={{ color: C.secondary }}>Write why you need to read it. The reason is saved in the access log.</p>
                  <input type="text" aria-label="Reason" value={reasonDraft} maxLength={500} onChange={e => setReasonDraft(e.target.value)} placeholder="e.g. Quality review of the audit file"
                    className={inputCls} style={inputStyle} />
                  <PrimaryBtn disabled={!reasonDraft.trim()} onClick={() => { setReasons(r => ({ ...r, [selected.id]: reasonDraft.trim() })); setReasonDraft('') }}>Open</PrimaryBtn>
                </div>
              ) : msgError ? (
                <p className="text-sm text-center" style={{ color: C.danger }}>{errorText(msgError)}</p>
              ) : null}
              {threadMsgs.map((msg, i) => {
                const prev = i > 0 ? threadMsgs[i - 1] : null
                const showDateDiv = !prev || format(parseISO(msg.created_at), 'yyyyMMdd') !== format(parseISO(prev.created_at), 'yyyyMMdd')
                const mineMsg = Boolean(msg.sender_id) && msg.sender_id === meId
                // staff see the firm's side on the right; a client sees their own side on the right
                const right = mineMsg || (selected.channel !== 'internal' && (staff ? msg.direction === 'out' : msg.direction === 'in'))
                const showName = !mineMsg && (selected.is_group || selected.channel !== 'internal' || readOnly)
                return (
                  <div key={msg.id} className="mb-3">
                    {showDateDiv && <DateDivider date={msg.created_at} />}
                    <MessageBubble msg={msg} right={right} showName={showName} clientName={selected.client_name} />
                  </div>
                )
              })}
            </div>

            {unassigned ? (
              <div className="px-5 py-4 shrink-0" style={{ background: C.white, borderTop: `1px solid ${C.border}` }}>
                {canAssign
                  ? <AssignBar thread={selected} onDone={id => { setMode('clients'); setClientView('all'); selectThread(id) }} />
                  : <p className="text-sm" style={{ color: C.secondary }}>This sender is not linked to a client yet. A CA Admin or the Super Admin can link it.</p>}
              </div>
            ) : !readOnly && !needsReason && (
              <div className="px-5 py-4 shrink-0" style={{ background: C.white, borderTop: `1px solid ${C.border}` }}>
                {draft.files.length > 0 && (
                  <div className="flex flex-wrap gap-2 mb-3">
                    {draft.files.map((f, i) => (
                      <span key={`${f.file.name}-${i}`} className="inline-flex items-center gap-2 rounded-xl px-3 py-1.5 text-xs" style={{ background: C.canvas, border: `1px solid ${C.border}`, color: C.secondary }}>
                        <Paperclip className="h-3.5 w-3.5 shrink-0" />
                        <span className="max-w-[200px] truncate">{f.file.name}</span>
                        <span style={{ color: C.icon }}>{fileSize(f.file.size)}</span>
                        <button type="button" aria-label={`Remove ${f.file.name}`} disabled={sending}
                          onClick={() => setDraft(selected.id, { files: draft.files.filter((_, n) => n !== i) })}><X className="h-3.5 w-3.5" /></button>
                      </span>
                    ))}
                  </div>
                )}
                <input ref={fileRef} type="file" multiple accept={ACCEPTED_FILES} className="hidden" aria-label="Attach files"
                  onChange={e => {
                    const picked = Array.from(e.target.files ?? []).map(file => ({ file }))
                    e.target.value = ''
                    setDraft(selected.id, { files: [...draft.files, ...picked] })
                  }} />
                <div className="flex items-center gap-3">
                  {external ? (
                    <select aria-label="Message type" value={purpose} onChange={e => setPurpose(e.target.value as Purpose)}
                      className="rounded-xl px-2 py-2.5 text-xs outline-none shrink-0" style={inputStyle}>
                      {(['message', 'query', 'query_reply', 'update'] as Purpose[]).map(p => <option key={p} value={p}>{PURPOSE_LABEL[p]}</option>)}
                    </select>
                  ) : (
                    <button type="button" aria-label="Attach file" disabled={sending} onClick={() => fileRef.current?.click()}
                      className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl transition-colors" style={{ background: C.canvas, border: `1px solid ${C.border}`, color: C.secondary }}>
                      <Plus className="h-5 w-5" />
                    </button>
                  )}
                  <div className="flex-1 flex items-center gap-2 rounded-2xl px-4 py-2" style={{ background: C.canvas, border: `1px solid ${C.border}` }}>
                    <input type="text" value={draft.text} disabled={sending}
                      onChange={e => setDraft(selected.id, { text: e.target.value })}
                      onKeyDown={e => { if (e.key === 'Enter') { e.preventDefault(); handleSend() } }}
                      placeholder={external ? `Message by ${CHANNEL_LABEL[selected.channel]}…` : 'Type a message…'}
                      className="flex-1 bg-transparent text-sm outline-none min-w-0 py-1" style={{ color: C.primary }} />
                  </div>
                  <button type="button" disabled={!canSend} onClick={handleSend}
                    className="flex items-center gap-2 shrink-0 rounded-xl px-5 py-2.5 text-sm font-semibold text-white transition-all active:scale-[0.98] disabled:opacity-40" style={{ background: C.accent }}>
                    {sending ? 'Sending…' : 'Send'}<Send className="h-4 w-4" />
                  </button>
                </div>
              </div>
            )}
          </>
        )}
      </main>
    </div>
  )
}
