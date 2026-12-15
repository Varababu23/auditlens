import { useRef, useState } from 'react'
import { Navigate, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import {
  ArrowLeft, LayoutDashboard, MessageSquare, FolderOpen, Upload,
  AlertTriangle, FileText, Bell, Download, FilePlus, KeyRound, Pencil,
} from 'lucide-react'
import { Mail as MailIcon, Smartphone } from 'lucide-react'
import { toast } from 'sonner'
import { commsApi, type ExternalChannel } from '@/shared/api/communications'
import { clientsApi } from '@/shared/api/clients'
import { useAuthStore } from '@/shared/hooks/useAuthStore'
import { SkeletonCard } from '@/shared/components/Skeleton'
import { complianceApi } from '@/shared/api/compliance'
import { G, DarkBtn, OutlineBtn } from '@/shared/components/GrayKpi'
import { DocEmpty, DocPrimaryTabs, DocSubTabs, StatusPill } from '@/features/documents/docsUi'
import { CommunicationPage } from '@/features/communication/CommunicationPage'
import { usePermission } from '@/shared/hooks/usePermission'
import { PhotoPicker } from '@/shared/components/PhotoPicker'
import { ACCEPTED_FILES, categoryLabel, dayOf, documentsApi, errorText, requestsApi, type RequestItem } from '@/shared/api/documents'
import { ClientLoginDialog, RequestDocumentsDialog } from './ClientDocDialogs'
import { EditClientDialog } from './EditClientDialog'
import type { Client } from '@/shared/types'
import {
  clientLabel,
  filingTone,
  toFilings,
} from './clientProfileData'

type ProfileTab = 'overview' | 'communication' | 'documents'
type DocSub = 'filing' | 'requests'

const ROLE_LABEL: Record<string, string> = { super_admin: 'Super Admin', admin: 'CA Admin', article: 'Article' }

function useFileRequests(clientId?: string | number) {
  const id = String(clientId ?? '')
  return useQuery({ queryKey: ['document-requests', id], queryFn: () => requestsApi.list(id), enabled: Boolean(id) })
}

function StatusLabel({ status }: { status: string }) {
  const label = status.replace(/_/g, ' ')
  return <StatusPill label={label} tone={filingTone(status)} />
}

function OverviewTab({ client, onOpenDocs, onOpenComm }: {
  client: Client
  onOpenDocs: () => void
  onOpenComm: () => void
}) {
  const { data } = useQuery({ queryKey: ['client-filings', client.id], queryFn: () => complianceApi.clientFilings(client.id) })
  const filings = data ? toFilings(data) : []
  const { data: requests = [] } = useFileRequests(client.id)

  const overdue = filings.filter(f => f.status === 'overdue').length
  const pending = filings.filter(f => !['overdue', 'filed', 'done', 'completed', 'closed', 'resolved'].includes(f.status)).length
  const openReqs = requests.filter(r => r.status !== 'received').length

  const requestAlerts = [
    ...requests.filter(r => r.status !== 'received').map(r => ({
      id: r.id,
      title: r.status === 'overdue' ? 'Overdue document request' : 'Document requested',
      body: `${r.name} — ${r.related}`,
      by: `${r.requested_by ?? 'Firm'} · ${ROLE_LABEL[r.requested_by_role ?? ''] ?? 'CA team'}`,
      tone: r.status === 'overdue' ? 'warn' as const : 'muted' as const,
    })),
  ]

  return (
    <div className="flex-1 min-h-0 overflow-auto p-4 md:p-5 space-y-4">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        {[
          { label: 'Filings tracked', value: filings.length },
          { label: 'Pending / in review', value: pending },
          { label: 'Overdue', value: overdue },
          { label: 'Open doc requests', value: openReqs },
        ].map(k => (
          <div key={k.label} className="rounded-xl px-4 py-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
            <p className="text-lg font-bold tabular-nums" style={{ color: G.primary }}>{k.value}</p>
            <p className="text-[11px]" style={{ color: G.secondary }}>{k.label}</p>
          </div>
        ))}
      </div>

      <div className="grid lg:grid-cols-5 gap-4">
        <div className="lg:col-span-3 rounded-xl overflow-hidden" style={{ border: `1px solid ${G.border}` }}>
          <div className="flex items-center justify-between px-4 py-2.5" style={{ background: G.canvas, borderBottom: `1px solid ${G.border}` }}>
            <p className="text-xs font-bold uppercase tracking-wide" style={{ color: G.secondary }}>Filing status</p>
          </div>
          {filings.length === 0 ? (
            <DocEmpty title="No filings on file" hint="GST, TDS, audit, and notice work for this client will appear here." />
          ) : (
            <table className="w-full">
              <thead>
                <tr style={{ color: G.secondary, borderBottom: `1px solid ${G.border}` }}>
                  {['Module', 'Return / matter', 'Period', 'Due', 'Status'].map(h => (
                    <th key={h} className="text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {filings.map(f => (
                  <tr key={f.id} className="hover:bg-[var(--color-bg)]" style={{ borderBottom: `1px solid ${G.border}` }}>
                    <td className="px-4 py-2.5"><StatusPill label={f.module} tone="muted" /></td>
                    <td className="px-4 py-2.5 text-[13px] font-semibold" style={{ color: G.primary }}>{f.title}</td>
                    <td className="px-4 py-2.5 text-[12px]" style={{ color: G.secondary }}>{f.period}</td>
                    <td className="px-4 py-2.5 text-[12px] tabular-nums" style={{ color: G.secondary }}>{f.due}</td>
                    <td className="px-4 py-2.5"><StatusLabel status={f.status} /></td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>

        <div className="lg:col-span-2 rounded-xl overflow-hidden flex flex-col" style={{ border: `1px solid ${G.border}` }}>
          <div className="flex items-center gap-2 px-4 py-2.5" style={{ background: G.canvas, borderBottom: `1px solid ${G.border}` }}>
            <Bell className="h-3.5 w-3.5" style={{ color: G.icon }} />
            <p className="text-xs font-bold uppercase tracking-wide" style={{ color: G.secondary }}>Document request alerts</p>
          </div>
          {requestAlerts.length === 0 ? (
            <DocEmpty title="No document alerts" hint="Requests raised by CA Admin or Article will show here." />
          ) : (
            <ul className="divide-y flex-1 overflow-auto" style={{ borderColor: G.border }}>
              {requestAlerts.map(a => (
                <li key={a.id} className="px-4 py-3">
                  <div className="flex items-start gap-2">
                    <AlertTriangle className="h-3.5 w-3.5 mt-0.5 shrink-0" style={{ color: a.tone === 'warn' ? '#92400E' : G.icon }} />
                    <div className="min-w-0">
                      <p className="text-[13px] font-semibold" style={{ color: G.primary }}>{a.title}</p>
                      <p className="text-xs mt-0.5" style={{ color: G.secondary }}>{a.body}</p>
                      <p className="text-[10px] mt-1 font-semibold" style={{ color: G.icon }}>{a.by}</p>
                    </div>
                  </div>
                </li>
              ))}
            </ul>
          )}
          <div className="flex gap-2 px-4 py-3" style={{ borderTop: `1px solid ${G.border}` }}>
            <OutlineBtn onClick={onOpenDocs}>Open requests</OutlineBtn>
            <OutlineBtn onClick={onOpenComm}>Message client</OutlineBtn>
          </div>
        </div>
      </div>
    </div>
  )
}

export function DocumentsTab({ client }: { client: Client }) {
  const [sub, setSub] = useState<DocSub>('requests')
  const [busyId, setBusyId] = useState<string | null>(null)
  const [dialog, setDialog] = useState<'request' | 'login' | null>(null)
  const pending = useRef<RequestItem | null>(null)
  const fileRef = useRef<HTMLInputElement>(null)
  const qc = useQueryClient()
  const { user, isClient, isSuperAdmin } = usePermission()
  const clientId = String(client.id)

  const { data: allDocs = [], isLoading: docsLoading, error: docsError } = useQuery({
    queryKey: ['documents', clientId], queryFn: () => documentsApi.list({ client_id: clientId }),
  })
  const docs = allDocs.filter(d => d.module !== 'communication')
  const { data: requests = [], isLoading: requestsLoading, error: requestsError } = useFileRequests(clientId)

  function pickFile(r: RequestItem) {
    if (busyId) return
    pending.current = r
    fileRef.current?.click()
  }

  async function onFile(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0]
    const r = pending.current
    e.target.value = ''
    if (!file || !r) return
    setBusyId(r.id)
    try {
      if (r.document_id) {
        await documentsApi.replace(r.document_id, file)
      } else {
        const doc = await documentsApi.upload(file, { client_id: clientId, module: 'tasks', category: 'requested' })
        await requestsApi.attach(r.id, doc.id)
      }
      toast.success(`Uploaded “${file.name}” for “${r.name}”.`)
    } catch (err) {
      toast.error(errorText(err))
    }
    setBusyId(null)
    qc.invalidateQueries({ queryKey: ['document-requests'] })
    qc.invalidateQueries({ queryKey: ['documents'] })
  }

  // a request goes to the client by WhatsApp or e-mail; the whole request (all its open items) is sent once
  async function sendBy(r: RequestItem, channel: ExternalChannel) {
    if (busyId) return
    setBusyId(`send-${r.request_id}`)
    try {
      const res = await commsApi.sendRequest(r.request_id, channel)
      if (res.delivery_status === 'failed') toast.error(`Not delivered: ${res.delivery_error ?? 'unknown reason'}`)
      else toast.success(`“${r.related}” sent by ${channel === 'email' ? 'e-mail' : 'WhatsApp'} to ${res.to}`)
      qc.invalidateQueries({ queryKey: ['client-threads'] })
    } catch (err) {
      toast.error(errorText(err))
    }
    setBusyId(null)
  }

  async function download(id: string) {
    try {
      await documentsApi.download(id)
    } catch (err) {
      toast.error(errorText(err))
    }
  }

  const openCount = requests.filter(r => r.status !== 'received').length
  // a client may replace only what they uploaded themselves
  const canReplace = (r: RequestItem) => !isClient() || r.uploaded_by === String(user?.id)

  return (
    <div className="flex-1 min-h-0 flex flex-col">
      <input ref={fileRef} type="file" accept={ACCEPTED_FILES} className="hidden" onChange={onFile} />
      {dialog === 'request' && <RequestDocumentsDialog client={client} onClose={() => setDialog(null)} />}
      {dialog === 'login' && <ClientLoginDialog client={client} onClose={() => setDialog(null)} />}
      {!isClient() && (
        <div className="flex justify-end gap-2 px-4 py-2 shrink-0" style={{ borderBottom: `1px solid ${G.border}` }}>
          {isSuperAdmin() && <OutlineBtn onClick={() => setDialog('login')}><KeyRound className="h-3.5 w-3.5" />Client login</OutlineBtn>}
          <DarkBtn className="!text-xs !py-1.5" onClick={() => setDialog('request')}><FilePlus className="h-3.5 w-3.5" />Request documents</DarkBtn>
        </div>
      )}
      <DocSubTabs
        active={sub}
        onChange={setSub}
        tabs={[
          { id: 'requests', label: `File requests · ${openCount}` },
          { id: 'filing', label: `Filing documents · ${docs.length}` },
        ]}
      />

      {sub === 'requests' && (
        <div className="flex-1 min-h-0 overflow-auto">
          {requests.length === 0 ? (
            <DocEmpty title={requestsLoading ? 'Loading…' : requestsError ? 'Requests could not be loaded' : 'No file requests'} hint={requestsError ? errorText(requestsError) : "When CA Admin or Article request papers for a filing, upload slots appear here."} />
          ) : (
            <table className="w-full">
              <thead className="sticky top-0" style={{ background: G.white }}>
                <tr style={{ color: G.secondary, borderBottom: `1px solid ${G.border}` }}>
                  {['Document requested', 'Related filing', 'Requested by', 'Status', ''].map(h => (
                    <th key={h || 'act'} className="text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2.5">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {requests.map(r => {
                  const done = r.status === 'received'
                  return (
                    <tr key={r.id} className="hover:bg-[var(--color-bg)]" style={{ borderBottom: `1px solid ${G.border}` }}>
                      <td className="px-4 py-3">
                        <div className="flex items-center gap-2">
                          <span className="flex h-8 w-8 items-center justify-center rounded-lg shrink-0"
                            style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                            <FileText className="h-3.5 w-3.5" style={{ color: G.icon }} />
                          </span>
                          <div>
                            <p className="text-[13px] font-semibold" style={{ color: G.primary }}>{r.name}</p>
                            {r.file_name && <p className="text-[11px]" style={{ color: G.secondary }}>File: {r.file_name}</p>}
                          </div>
                        </div>
                      </td>
                      <td className="px-4 py-3 text-[12px]" style={{ color: G.secondary }}>{r.related}{r.due_date && !done ? ` · due ${r.due_date}` : ''}</td>
                      <td className="px-4 py-3">
                        <p className="text-[13px]" style={{ color: G.primary }}>{r.requested_by ?? 'Firm'}</p>
                        <p className="text-[10px] font-semibold uppercase" style={{ color: G.icon }}>{ROLE_LABEL[r.requested_by_role ?? ''] ?? ''}</p>
                      </td>
                      <td className="px-4 py-3">
                        <StatusPill
                          label={done ? 'Uploaded' : r.status}
                          tone={done ? 'ok' : r.status === 'overdue' ? 'warn' : 'muted'}
                        />
                      </td>
                      <td className="px-4 py-3">
                        <div className="flex gap-2">
                          {(!done || (r.document_id && canReplace(r))) && (
                            <DarkBtn className={`!text-xs !py-1.5 ${busyId ? 'opacity-50' : ''}`} onClick={() => pickFile(r)}>
                              <Upload className="h-3.5 w-3.5" />{busyId === r.id ? 'Uploading…' : done ? 'Replace' : 'Upload'}
                            </DarkBtn>
                          )}
                          {r.document_id && (
                            <OutlineBtn onClick={() => download(r.document_id!)}><Download className="h-3.5 w-3.5" />Download</OutlineBtn>
                          )}
                          {!isClient() && !done && (
                            <>
                              <OutlineBtn className="whitespace-nowrap" onClick={() => sendBy(r, 'whatsapp')}><Smartphone className="h-3.5 w-3.5" />{busyId === `send-${r.request_id}` ? 'Sending…' : 'WhatsApp'}</OutlineBtn>
                              <OutlineBtn className="whitespace-nowrap" onClick={() => sendBy(r, 'email')}><MailIcon className="h-3.5 w-3.5" />E-mail</OutlineBtn>
                            </>
                          )}
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          )}
        </div>
      )}

      {sub === 'filing' && (
        <div className="flex-1 min-h-0 overflow-auto">
          {docs.length === 0 ? (
            <DocEmpty title={docsLoading ? 'Loading…' : docsError ? 'Documents could not be loaded' : 'No filing documents yet'} hint={docsError ? errorText(docsError) : "Acknowledgements, workings, and papers tagged to this client’s filings appear here."} />
          ) : (
            <table className="w-full">
              <thead className="sticky top-0" style={{ background: G.white }}>
                <tr style={{ color: G.secondary, borderBottom: `1px solid ${G.border}` }}>
                  {['Document', 'Category', 'Related filing', 'Date', 'Source', ''].map(h => (
                    <th key={h || 'act'} className="text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2.5">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {docs.map(d => (
                  <tr key={d.id} className="hover:bg-[var(--color-bg)]" style={{ borderBottom: `1px solid ${G.border}` }}>
                    <td className="px-4 py-3">
                      <div className="flex items-center gap-2">
                        <span className="flex h-8 w-8 items-center justify-center rounded-lg shrink-0"
                          style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                          <FileText className="h-3.5 w-3.5" style={{ color: G.brand }} />
                        </span>
                        <span className="text-[13px] font-semibold" style={{ color: G.primary }}>{d.file_name}<span className="block text-[11px] font-normal" style={{ color: G.secondary }}>{d.original_file_name}</span></span>
                      </div>
                    </td>
                    <td className="px-4 py-3"><StatusPill label={categoryLabel(d)} tone="muted" /></td>
                    <td className="px-4 py-3 text-[12px]" style={{ color: G.secondary }}>{d.related || (d.financial_year ? `FY ${d.financial_year}` : '—')}</td>
                    <td className="px-4 py-3 text-[12px] tabular-nums" style={{ color: G.secondary }}>{dayOf(d.uploaded_at)}</td>
                    <td className="px-4 py-3 text-[12px]" style={{ color: G.secondary }}>{d.uploaded_by_role === 'client' ? 'Client' : 'Firm'}{d.uploaded_by_name ? ` · ${d.uploaded_by_name}` : ''}</td>
                    <td className="px-4 py-3">
                      <button type="button" className="text-xs font-semibold" style={{ color: G.brand }} onClick={() => download(d.id)}>Download</button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      )}
    </div>
  )
}

export function ClientDetailPage() {
  const { id } = useParams<{ id: string }>()
  const navigate = useNavigate()
  const authUser = useAuthStore(s => s.user)
  const isClientUser = authUser?.role === 'client'
  const { isAdmin, canDo } = usePermission()
  const [editOpen, setEditOpen] = useState(false)
  const [params, setParams] = useSearchParams()
  const tab = (['overview', 'communication', 'documents'].includes(params.get('tab') || '')
    ? params.get('tab')
    : 'overview') as ProfileTab

  const { data: client, isLoading } = useQuery({
    queryKey: ['client', id],
    queryFn: () => clientsApi.get(id!).then(r => r.data),
  })

  const { data: requests = [] } = useFileRequests(client?.id)

  function setTab(next: ProfileTab) {
    const nextParams = new URLSearchParams(params)
    if (next === 'overview') nextParams.delete('tab')
    else nextParams.set('tab', next)
    setParams(nextParams, { replace: true })
  }

  if (isLoading) {
    return (
      <div className="p-6 space-y-4">
        <SkeletonCard /><SkeletonCard /><SkeletonCard />
      </div>
    )
  }

  if (!client) return <p className="p-6" style={{ color: '#B42318' }}>Client not found</p>

  if (isClientUser) {
    const t = params.get('tab')
    if (t === 'communication') return <Navigate to="/communication" replace />
    if (t === 'documents') return <Navigate to="/documents" replace />
  }

  return (
    <div className="h-full min-h-0 flex flex-col p-3 md:p-4" style={{ background: G.canvas }}>
      <div className="flex-1 min-h-0 flex flex-col rounded-2xl overflow-hidden"
        style={{ background: G.white, border: `1px solid ${G.border}`, boxShadow: '0 1px 2px rgba(43,47,51,0.04)' }}>
        <div className="flex items-start justify-between gap-3 px-4 pt-3.5 pb-2 shrink-0">
          <div className="flex items-start gap-3 min-w-0">
            {!isClientUser && (
            <button
              type="button"
              className="flex h-8 w-8 items-center justify-center rounded-lg mt-0.5 shrink-0"
              style={{ background: G.canvas, border: `1px solid ${G.border}` }}
              onClick={() => navigate('/clients')}
              aria-label="Back to clients"
            >
              <ArrowLeft className="h-4 w-4" style={{ color: G.secondary }} />
            </button>
            )}
            {/* the logo: changed by the CA, the super admin or the client's own login (the server checks the same) */}
            <PhotoPicker kind="client" id={String(client.id)} name={client.trade_name || client.legal_name} canChange={isClientUser || (isAdmin() && canDo('clients', 'edit'))} />
            <div className="min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <h1 className="text-lg font-bold leading-tight" style={{ color: G.primary }}>{client.legal_name}</h1>
                <span className="rounded-full text-[10px] font-bold px-2 py-0.5"
                  style={{
                    background: client.is_active ? '#F0FDF4' : G.canvas,
                    border: `1px solid ${client.is_active ? '#BBF7D0' : G.border}`,
                    color: client.is_active ? '#166534' : G.icon,
                  }}>
                  {client.is_active ? 'Active' : 'Inactive'}
                </span>
              </div>
              <p className="text-[11px] mt-0.5" style={{ color: G.secondary }}>
                {clientLabel(client)}
                {client.gstin ? ` · ${client.gstin}` : ''}
                {client.assigned_admin ? ` · CA ${client.assigned_admin.full_name}` : ''}
                {client.assigned_article ? ` · Article ${client.assigned_article.full_name}` : ''}
              </p>
            </div>
          </div>
          {isAdmin() && canDo('clients', 'edit') && <OutlineBtn onClick={() => setEditOpen(true)}><Pencil className="h-3.5 w-3.5" />Edit</OutlineBtn>}
        </div>
        {editOpen && <EditClientDialog client={client} onClose={() => setEditOpen(false)} />}

        {!isClientUser && (
        <DocPrimaryTabs
          active={tab}
          onChange={setTab}
          tabs={[
            { id: 'overview', label: 'Overview', icon: LayoutDashboard },
            { id: 'communication', label: 'Communication', icon: MessageSquare },
            { id: 'documents', label: 'Documents', icon: FolderOpen, count: requests.filter(r => r.status !== 'received').length },
          ]}
        />
        )}

        {(isClientUser || tab === 'overview') && (
          <OverviewTab
            client={client}
            onOpenDocs={() => isClientUser ? navigate('/documents') : setTab('documents')}
            onOpenComm={() => isClientUser ? navigate('/communication') : setTab('communication')}
          />
        )}
        {!isClientUser && tab === 'communication' && (
          <div className="flex-1 min-h-0">
            <CommunicationPage scopedClientId={String(client.id)} />
          </div>
        )}
        {!isClientUser && tab === 'documents' && <DocumentsTab client={client} />}
      </div>
    </div>
  )
}

export function ClientDocumentsPage() {
  const user = useAuthStore(s => s.user)
  const { data: client, isLoading } = useQuery({
    queryKey: ['client', user?.client_id],
    queryFn: () => clientsApi.get(user!.client_id!).then(r => r.data),
    enabled: Boolean(user?.client_id),
  })

  if (!isLoading && !client) {
    return <DocEmpty title="Your login is not linked to a client yet" hint="Please ask your CA firm to link it, then sign in again." />
  }
  if (isLoading || !client) {
    return (
      <div className="p-6 space-y-4">
        <SkeletonCard /><SkeletonCard />
      </div>
    )
  }

  return (
    <div className="h-full min-h-0 flex flex-col p-3 md:p-4" style={{ background: G.canvas }}>
      <div className="flex-1 min-h-0 flex flex-col rounded-2xl overflow-hidden"
        style={{ background: G.white, border: `1px solid ${G.border}`, boxShadow: '0 1px 2px rgba(43,47,51,0.04)' }}>
        <div className="px-4 pt-3.5 pb-2 shrink-0">
          <h1 className="text-lg font-bold leading-tight" style={{ color: G.primary }}>Documents</h1>
          <p className="text-[11px] mt-0.5" style={{ color: G.secondary }}>
            Filing papers and requests for {clientLabel(client)}
          </p>
        </div>
        <DocumentsTab client={client} />
      </div>
    </div>
  )
}
