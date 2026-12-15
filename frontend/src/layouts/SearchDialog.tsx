import { useEffect, useMemo, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useNavigate } from 'react-router-dom'
import { Briefcase, FileText, Search, User as UserIcon, ClipboardList } from 'lucide-react'
import { Modal } from '@/shared/components/Modal'
import { G } from '@/shared/components/GrayKpi'
import { clientsApi } from '@/shared/api/clients'
import { documentsApi } from '@/shared/api/documents'
import { usersApi } from '@/shared/api/users'
import { workApi } from '@/shared/api/workcenter'
import { usePermission } from '@/shared/hooks/usePermission'

interface Hit { key: string; kind: string; title: string; detail: string; go: () => void }

/** One search over what this person may already see: clients, documents, work items and people. Nothing new is sent to the server. */
export function SearchDialog({ onClose }: { onClose: () => void }) {
  const nav = useNavigate()
  const { isClient, isSuperAdmin, isAdmin, canAccess } = usePermission()
  const staff = !isClient()
  const [q, setQ] = useState('')
  const clients = useQuery({ queryKey: ['clients'], queryFn: () => clientsApi.list().then(r => r.data), enabled: staff && canAccess('clients') })
  const docs = useQuery({ queryKey: ['documents', 'search'], queryFn: () => documentsApi.list(), enabled: canAccess('documents') || isClient() })
  const work = useQuery({ queryKey: ['workcenter'], queryFn: () => workApi.board(), enabled: staff })
  const people = useQuery({ queryKey: ['users'], queryFn: () => usersApi.list().then(r => r.data), enabled: isSuperAdmin() || isAdmin() })

  const hits = useMemo<Hit[]>(() => {
    const words = q.trim().toLowerCase().split(/\s+/).filter(Boolean)
    if (!words.length) return []
    const has = (...texts: (string | undefined | null)[]) => { const t = texts.filter(Boolean).join(' ').toLowerCase(); return words.every(w => t.includes(w)) }
    const go = (path: string) => () => { onClose(); nav(path) }
    return [
      ...(clients.data ?? []).filter(c => has(c.legal_name, c.trade_name, c.pan, c.contact_name, c.contact_email, c.contact_phone))
        .map(c => ({ key: `c${c.id}`, kind: 'Client', title: c.legal_name, detail: [c.trade_name, c.pan].filter(Boolean).join(' · '), go: go(`/clients/${c.id}`) })),
      ...(work.data?.items ?? []).filter(i => has(i.title, i.client, i.code))
        .map(i => ({ key: `w${i.id}`, kind: 'Work', title: i.title, detail: [i.client, i.status].filter(Boolean).join(' · '), go: go(`/workcenter?item=${i.id}`) })),
      ...(docs.data ?? []).filter(d => has(d.original_file_name, d.name, d.client_name, d.document_type, d.financial_year))
        .map(d => ({ key: `d${d.id}`, kind: 'Document', title: d.original_file_name, detail: [d.client_name, d.document_type, d.financial_year].filter(Boolean).join(' · '), go: go(d.client_id && staff ? `/clients/${d.client_id}?tab=documents` : '/documents') })),
      ...(people.data ?? []).filter(u => has(u.full_name, u.email, u.code, u.phone))
        .map(u => ({ key: `u${u.id}`, kind: 'Person', title: u.full_name, detail: [u.code, u.email].filter(Boolean).join(' · '), go: go(`/users?user=${u.id}`) })),
    ].slice(0, 40)
  }, [q, clients.data, work.data, docs.data, people.data, nav, onClose, staff])

  const [active, setActive] = useState(0)
  useEffect(() => setActive(0), [q])
  const icon = { Client: Briefcase, Work: ClipboardList, Document: FileText, Person: UserIcon } as Record<string, typeof Search>
  const loading = [clients, docs, work, people].some(x => x.isFetching)

  return (
    <Modal open onOpenChange={o => { if (!o) onClose() }} title="Search" size="md">
      <div className="flex items-center gap-2 rounded-xl px-3 py-2" style={{ border: `1px solid ${G.border}` }}>
        <Search className="h-4 w-4 shrink-0" style={{ color: G.icon }} />
        <input autoFocus value={q} onChange={e => setQ(e.target.value)} placeholder="Client, PAN, document, work item or person…"
          className="flex-1 bg-transparent text-sm outline-none" aria-label="Search"
          onKeyDown={e => {
            if (e.key === 'ArrowDown') { e.preventDefault(); setActive(a => Math.min(a + 1, hits.length - 1)) }
            if (e.key === 'ArrowUp') { e.preventDefault(); setActive(a => Math.max(a - 1, 0)) }
            if (e.key === 'Enter' && hits[active]) hits[active].go()
          }} />
      </div>
      <ul className="mt-3 max-h-[50vh] overflow-auto" role="listbox">
        {hits.map((h, i) => {
          const Icon = icon[h.kind]
          return (
            <li key={h.key} role="option" aria-selected={i === active}>
              <button type="button" onClick={h.go} onMouseEnter={() => setActive(i)}
                className="w-full flex items-center gap-3 rounded-lg px-3 py-2 text-left"
                style={{ background: i === active ? G.canvas : 'transparent' }}>
                <Icon className="h-4 w-4 shrink-0" style={{ color: G.brand }} />
                <span className="min-w-0 flex-1">
                  <span className="block text-sm font-semibold truncate" style={{ color: G.primary }}>{h.title}</span>
                  <span className="block text-xs truncate" style={{ color: G.secondary }}>{h.kind}{h.detail ? ` · ${h.detail}` : ''}</span>
                </span>
              </button>
            </li>
          )
        })}
      </ul>
      {q.trim() && !hits.length && <p className="mt-3 text-sm" style={{ color: G.secondary }}>{loading ? 'Searching…' : 'Nothing found.'}</p>}
    </Modal>
  )
}
