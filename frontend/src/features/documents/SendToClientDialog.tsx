import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { Share2 } from 'lucide-react'
import { toast } from 'sonner'
import { G, DarkBtn, OutlineBtn } from '@/shared/components/GrayKpi'
import { commsApi, type ChatContact } from '@/shared/api/communications'
import { errorText } from '@/shared/api/documents'

interface OutgoingMessage {
  content: string
  subject?: string
  documentIds?: string[]
}

/** Sends a real chat message to a client's login. `prepare` runs after a person is chosen, e.g. to upload a file first. */
export function SendToClientDialog({ title, note, clientId, prepare, onClose, onSent }: {
  title: string
  note: string
  clientId?: string
  prepare: (to: ChatContact) => Promise<OutgoingMessage>
  onClose: () => void
  onSent?: () => void
}) {
  const navigate = useNavigate()
  const [picked, setPicked] = useState('')
  const [busy, setBusy] = useState(false)
  const { data = [], isLoading } = useQuery({ queryKey: ['contacts'], queryFn: commsApi.contacts })
  const people = data.filter(c => c.client_id && (!clientId || c.client_id === clientId))
  const personId = picked || (people.length === 1 ? people[0].id : '')

  async function send() {
    const to = people.find(p => p.id === personId)
    if (!to || busy) return
    setBusy(true)
    try {
      const { content, subject, documentIds } = await prepare(to)
      const thread = await commsApi.openThread(to.id)
      await commsApi.sendMessage(thread.id, { content, subject, documentIds })
      toast.success(`Sent to ${to.full_name} (${to.client_name}).`)
      onSent?.()
      navigate(`/communication?thread=${thread.id}`)
    } catch (err) {
      toast.error(errorText(err))
      setBusy(false)
    }
  }

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4" style={{ background: 'rgba(43,47,51,0.4)' }}
      onClick={e => { if (e.target === e.currentTarget && !busy) onClose() }}>
      <div role="dialog" aria-label={title} className="w-full max-w-md rounded-2xl bg-white p-5" style={{ border: `1px solid ${G.border}` }}>
        <h3 className="text-sm font-bold mb-2" style={{ color: G.primary }}>{title}</h3>
        <p className="text-xs mb-3" style={{ color: G.secondary }}>{note}</p>
        {!isLoading && people.length === 0 ? (
          <p className="text-xs mb-3 font-semibold" style={{ color: '#92400E' }}>
            {clientId ? 'This client has' : 'Your clients have'} no login yet. A super admin can create one on the client’s Documents tab.
          </p>
        ) : (
          <select value={personId} onChange={e => setPicked(e.target.value)} aria-label="Send to"
            className="w-full rounded-xl px-3 py-2 text-sm mb-3" style={{ border: `1px solid ${G.border}` }}>
            <option value="">Select customer…</option>
            {people.map(p => <option key={p.id} value={p.id}>{p.client_name} — {p.full_name}</option>)}
          </select>
        )}
        <div className="flex gap-2">
          <OutlineBtn onClick={onClose}>Cancel</OutlineBtn>
          <DarkBtn className={personId && !busy ? '' : 'opacity-50'} onClick={send}><Share2 className="h-3.5 w-3.5" />{busy ? 'Sending…' : 'Send in Communication'}</DarkBtn>
        </div>
      </div>
    </div>
  )
}
