import { useMemo, useRef, useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import {
  Upload, FileText, Share2, Eye, Printer, X,
  Inbox, Send, ClipboardList, LayoutTemplate, Download,
} from 'lucide-react'
import { toast } from 'sonner'
import { G, DarkBtn, OutlineBtn } from '@/shared/components/GrayKpi'
import { DOC_TEMPLATES } from '@/shared/library'
import { ChecklistsPanel } from './ChecklistsPanel'
import { SendToClientDialog } from './SendToClientDialog'
import { UploadDialog } from './UploadDialog'
import { DOC_CATEGORIES, categoryLabel, dayOf, documentsApi, errorText, saveFile, type DocumentRow } from '@/shared/api/documents'
import { DocEmpty, DocPrimaryTabs, DocSearch, DocSelect, StatusPill } from './docsUi'
import { usePermission } from '@/shared/hooks/usePermission'
import { ClientDocumentsPage } from '@/features/clients/ClientDetailPage'

type MainTab = 'received' | 'sent' | 'checklists' | 'templates'
type FilePreview = {
  title: string
  body?: string
  demo?: boolean
  file?: string
  kind?: 'pdf' | 'xlsx' | 'text'
}

/** Templates are static files of the app. A missing one comes back as the app's own page, so check before sending. */
async function templateFile(name: string, url: string): Promise<File> {
  const res = await fetch(url)
  if (!res.ok || res.headers.get('content-type')?.includes('text/html')) throw new Error(`The template file for “${name}” is missing from this installation.`)
  const ext = url.slice(url.lastIndexOf('.'))
  return new File([await res.blob()], name.endsWith(ext) ? name : `${name}${ext}`)
}

/** Every PDF template has an editable Word copy next to it. */
async function saveWordCopy(name: string, pdfUrl: string) {
  try {
    saveFile(await templateFile(name, pdfUrl.replace(/\.pdf$/, '.docx')))
  } catch (err) {
    toast.error(errorText(err))
  }
}

async function download(id: string) {
  try {
    await documentsApi.download(id)
  } catch (err) {
    toast.error(errorText(err))
  }
}

export function DocumentsPage() {
  const { isClient } = usePermission()
  if (isClient()) return <ClientDocumentsPage />
  return <FirmDocumentsPage />
}

function FirmDocumentsPage() {
  const qc = useQueryClient()
  const { canDo } = usePermission()
  const [tab, setTab] = useState<MainTab>('received')
  const [search, setSearch] = useState('')
  const [client, setClient] = useState('all')
  const [category, setCategory] = useState('all')
  const [fy, setFy] = useState('all')
  const [status, setStatus] = useState('all')
  const [selected, setSelected] = useState<string[]>([])
  const [share, setShare] = useState<DocumentRow[] | null>(null)
  const [uploadOpen, setUploadOpen] = useState(false)
  const [preview, setPreview] = useState<FilePreview | null>(null)
  const [shareTpl, setShareTpl] = useState<{ name: string; file?: string; kind?: string } | null>(null)
  const [templateCategory, setTemplateCategory] = useState('all')
  const iframeRef = useRef<HTMLIFrameElement>(null)

  const { data: docs = [], isLoading, error } = useQuery({ queryKey: ['documents'], queryFn: () => documentsApi.list() })
  const allReceived = useMemo(() => docs.filter(d => d.owner_scope === 'client' && !(d.module === 'communication' && d.uploaded_by_role !== 'client')), [docs])
  const allSent = useMemo(() => docs.filter(d => d.shared_at).sort((a, b) => b.shared_at!.localeCompare(a.shared_at!)), [docs])
  const clients = useMemo(() => [...new Set(docs.map(d => d.client_name).filter(Boolean) as string[])].sort(), [docs])
  const years = useMemo(() => [...new Set(docs.map(d => d.financial_year).filter(Boolean) as string[])].sort().reverse(), [docs])
  const categories = useMemo(() => [...new Set([...DOC_CATEGORIES, ...docs.map(categoryLabel)])], [docs])

  const matches = (d: DocumentRow) =>
    (!search || `${d.file_name} ${d.original_file_name} ${d.client_name ?? ''}`.toLowerCase().includes(search.toLowerCase()))
    && (client === 'all' || d.client_name === client)
    && (category === 'all' || categoryLabel(d) === category)

  const received = allReceived.filter(d => matches(d)
    && (fy === 'all' || d.financial_year === fy)
    && (status === 'all' || d.is_verified === (status === 'verified')))
  const sent = allSent.filter(d => matches(d) && (status === 'all' || d.shared_seen === (status === 'seen')))

  const templateCategories = useMemo(
    () => ['all', ...Array.from(new Set(DOC_TEMPLATES.map(t => t.category))).sort()],
    [],
  )
  const filteredTemplates = useMemo(
    () => DOC_TEMPLATES.filter(t => templateCategory === 'all' || t.category === templateCategory),
    [templateCategory],
  )

  function toggleSelect(id: string) {
    setSelected(s => s.includes(id) ? s.filter(x => x !== id) : [...s, id])
  }

  function openShare() {
    const picked = docs.filter(d => selected.includes(d.id))
    if (new Set(picked.map(d => d.client_id)).size !== 1) {
      toast.error('Select documents of one client at a time. A client’s files can only be sent to that client.')
      return
    }
    setShare(picked)
  }

  async function remove(d: DocumentRow) {
    if (!window.confirm(`Delete “${d.original_file_name}”? It is taken off the lists; the stored file is kept for the records.`)) return
    try {
      await documentsApi.remove(d.id)
      setSelected(s => s.filter(x => x !== d.id))
      qc.invalidateQueries({ queryKey: ['documents'] })
      toast.success('Document deleted')
    } catch (err) {
      toast.error(errorText(err))
    }
  }

  async function toggleVerified(d: DocumentRow) {
    if (!canDo('documents', 'edit')) { toast.error('You do not have the right to change documents.'); return }
    try {
      await documentsApi.setVerified(d.id, !d.is_verified)
      qc.invalidateQueries({ queryKey: ['documents'] })
    } catch (err) {
      toast.error(errorText(err))
    }
  }

  function printPreview() {
    if (preview?.file && preview.kind === 'pdf') {
      const frame = iframeRef.current
      if (frame?.contentWindow) {
        frame.contentWindow.focus()
        frame.contentWindow.print()
        return
      }
      window.open(preview.file, '_blank')?.print()
      return
    }
    if (preview?.file && preview.kind === 'xlsx') {
      window.open(preview.file, '_blank')
      toast.info('Excel opened — use Print from the spreadsheet app.')
      return
    }
    window.print()
  }

  const th = 'text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2.5 whitespace-nowrap'
  const td = 'px-4 py-3 text-[13px] align-middle'

  return (
    <div className="h-full min-h-0 flex flex-col p-3 md:p-4" style={{ background: G.canvas }}>
      <div className="flex-1 min-h-0 flex flex-col rounded-2xl overflow-hidden"
        style={{ background: G.white, border: `1px solid ${G.border}`, boxShadow: '0 1px 2px rgba(43,47,51,0.04)' }}>
        <div className="flex items-center justify-between gap-3 px-4 pt-3.5 pb-1 shrink-0">
          <div className="min-w-0">
            <h1 className="text-lg font-bold leading-tight" style={{ color: G.primary }}>Documents</h1>
            <p className="text-[11px] mt-0.5" style={{ color: G.secondary }}>Inbox, outbound, checklists, and templates</p>
          </div>
          {canDo('documents', 'create') && <DarkBtn className="!text-xs !py-1.5 shrink-0" onClick={() => setUploadOpen(true)}>
            <Upload className="h-3.5 w-3.5" />Upload
          </DarkBtn>}
        </div>
        <DocPrimaryTabs
          active={tab}
          onChange={id => { setTab(id); setSearch(''); setSelected([]); setStatus('all') }}
          tabs={[
            { id: 'received', label: 'Received', icon: Inbox, count: allReceived.length },
            { id: 'sent', label: 'Sent', icon: Send, count: allSent.length },
            { id: 'checklists', label: 'Checklists', icon: ClipboardList },
            { id: 'templates', label: 'Templates', icon: LayoutTemplate, count: DOC_TEMPLATES.length },
          ]}
        />

        {(tab === 'received' || tab === 'sent') && (
          <div className="flex items-center gap-2 px-4 py-2.5 flex-wrap shrink-0"
            style={{ borderBottom: `1px solid ${G.border}`, background: G.canvas }}>
            <DocSearch value={search} onChange={setSearch} placeholder={tab === 'received' ? 'Search received…' : 'Search sent…'} />
            <DocSelect value={client} onChange={e => setClient(e.target.value)}>
              <option value="all">All clients</option>
              {clients.map(c => <option key={c}>{c}</option>)}
            </DocSelect>
            <DocSelect value={category} onChange={e => setCategory(e.target.value)}>
              <option value="all">All categories</option>
              {categories.map(c => <option key={c}>{c}</option>)}
            </DocSelect>
            {tab === 'received' && (
              <>
                <DocSelect value={fy} onChange={e => setFy(e.target.value)}>
                  <option value="all">All FY</option>
                  {years.map(y => <option key={y} value={y}>FY {y}</option>)}
                </DocSelect>
                <DocSelect value={status} onChange={e => setStatus(e.target.value)}>
                  <option value="all">Verification</option>
                  <option value="verified">Verified</option>
                  <option value="pending">Pending review</option>
                </DocSelect>
              </>
            )}
            {tab === 'sent' && (
              <DocSelect value={status} onChange={e => setStatus(e.target.value)}>
                <option value="all">Delivery status</option>
                <option value="sent">Sent</option>
                <option value="seen">Seen</option>
              </DocSelect>
            )}
            <div className="flex-1" />
            {tab === 'received' && selected.length > 0 && (
              <DarkBtn className="!text-xs !py-1.5" onClick={openShare}>
                <Share2 className="h-3.5 w-3.5" />Share ({selected.length})
              </DarkBtn>
            )}
          </div>
        )}

        {tab === 'received' && (
          <div className="flex-1 overflow-auto">
            {received.length === 0 ? (
              <DocEmpty title={isLoading ? 'Loading documents…' : error ? 'Documents could not be loaded' : 'No received documents'}
                hint={error ? errorText(error) : allReceived.length ? 'Try a different client, category, or year.' : 'Files uploaded by you or your clients appear here.'} />
            ) : (
              <table className="w-full">
                <thead className="sticky top-0" style={{ background: G.white }}>
                  <tr style={{ borderBottom: `1px solid ${G.border}`, color: G.secondary }}>
                    <th className={th} /><th className={th}>Document</th><th className={th}>Client</th><th className={th}>Category</th>
                    <th className={th}>Uploaded</th><th className={th}>FY</th><th className={th}>Related task</th>
                    <th className={th}>Verification</th><th className={th}> </th>
                  </tr>
                </thead>
                <tbody>
                  {received.map(d => (
                    <tr key={d.id} className="group hover:bg-[var(--color-bg)]" style={{ borderBottom: `1px solid ${G.border}` }}>
                      <td className={td}><input type="checkbox" checked={selected.includes(d.id)} onChange={() => toggleSelect(d.id)} aria-label={`Select ${d.original_file_name}`} /></td>
                      <td className={td}>
                        <div className="flex items-center gap-2 min-w-[180px]">
                          <span className="flex h-8 w-8 items-center justify-center rounded-lg shrink-0" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                            <FileText className="h-3.5 w-3.5" style={{ color: G.icon }} />
                          </span>
                          <span className="min-w-0">
                            <span className="block font-semibold" style={{ color: G.primary }}>{d.file_name}</span>
                            <span className="block text-[11px]" style={{ color: G.secondary }}>{d.original_file_name}{d.uploaded_by_name ? ` · by ${d.uploaded_by_name}` : ''}</span>
                          </span>
                        </div>
                      </td>
                      <td className={td} style={{ color: G.secondary }}>{d.client_name}</td>
                      <td className={td}><StatusPill label={categoryLabel(d)} tone="muted" /></td>
                      <td className={td} style={{ color: G.secondary }}>{dayOf(d.uploaded_at)}</td>
                      <td className={td} style={{ color: G.secondary }}>{d.financial_year ? `FY ${d.financial_year}` : '—'}</td>
                      <td className={td} style={{ color: G.secondary }}>{d.related ?? '—'}</td>
                      <td className={td}>
                        <button type="button" onClick={() => toggleVerified(d)} title={d.is_verified ? 'Mark as pending review' : 'Mark as verified'}>
                          <StatusPill label={d.is_verified ? 'Verified' : 'Pending review'} tone={d.is_verified ? 'ok' : 'warn'} />
                        </button>
                      </td>
                      <td className={td}>
                        <div className="flex items-center gap-3">
                          <button type="button" className="text-xs font-semibold" style={{ color: G.brand }}
                            onClick={() => download(d.id)}>
                            Download
                          </button>
                          {canDo('documents', 'delete') && (
                            <button type="button" className="text-xs font-semibold" style={{ color: '#B91C1C' }}
                              onClick={() => remove(d)} aria-label={`Delete ${d.original_file_name}`}>
                              Delete
                            </button>
                          )}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        )}

        {tab === 'sent' && (
          <div className="flex-1 overflow-auto">
            {sent.length === 0 ? (
              <DocEmpty title="No sent documents" hint={error ? errorText(error) : 'Share from Received or Templates to see them here.'} />
            ) : (
              <table className="w-full">
                <thead className="sticky top-0" style={{ background: G.white }}>
                  <tr style={{ borderBottom: `1px solid ${G.border}`, color: G.secondary }}>
                    <th className={th}>Document</th><th className={th}>Client</th><th className={th}>Category</th>
                    <th className={th}>Sent</th><th className={th}>Related task</th><th className={th}>Delivery</th><th className={th}> </th>
                  </tr>
                </thead>
                <tbody>
                  {sent.map(d => (
                    <tr key={d.id} className="hover:bg-[var(--color-bg)]" style={{ borderBottom: `1px solid ${G.border}` }}>
                      <td className={td}>
                        <div className="flex items-center gap-2 min-w-[180px]">
                          <span className="flex h-8 w-8 items-center justify-center rounded-lg shrink-0" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                            <FileText className="h-3.5 w-3.5" style={{ color: G.icon }} />
                          </span>
                          <span className="min-w-0">
                            <span className="block font-semibold" style={{ color: G.primary }}>{d.file_name}</span>
                            <span className="block text-[11px]" style={{ color: G.secondary }}>{d.original_file_name}{d.uploaded_by_name ? ` · by ${d.uploaded_by_name}` : ''}</span>
                          </span>
                        </div>
                      </td>
                      <td className={td} style={{ color: G.secondary }}>{d.client_name}</td>
                      <td className={td}><StatusPill label={categoryLabel(d)} tone="muted" /></td>
                      <td className={td} style={{ color: G.secondary }}>{dayOf(d.shared_at!)}</td>
                      <td className={td} style={{ color: G.secondary }}>{d.related ?? '—'}</td>
                      <td className={td}><StatusPill label={d.shared_seen ? 'Seen' : 'Sent'} tone={d.shared_seen ? 'ok' : 'muted'} /></td>
                      <td className={td}>
                        <button type="button" className="text-xs font-semibold" style={{ color: G.brand }}
                          onClick={() => download(d.id)}>
                          Download
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        )}

        {tab === 'checklists' && <ChecklistsPanel />}

        {tab === 'templates' && (
          <div className="flex-1 min-h-0 overflow-auto p-4">
            <div className="flex flex-wrap items-end gap-3 mb-4">
              <div className="min-w-[200px]">
                <label className="block text-[10px] font-bold uppercase tracking-wider mb-1" style={{ color: G.secondary }}>Category</label>
                <select value={templateCategory} onChange={e => setTemplateCategory(e.target.value)}
                  className="w-full rounded-xl px-3 py-2 text-sm" style={{ border: `1px solid ${G.border}` }}>
                  {templateCategories.map(c => (
                    <option key={c} value={c}>{c === 'all' ? 'All categories' : c}</option>
                  ))}
                </select>
              </div>
              <p className="text-xs pb-2" style={{ color: G.secondary }}>{filteredTemplates.length} template(s)</p>
            </div>
            <div className="grid sm:grid-cols-2 xl:grid-cols-3 gap-3">
              {filteredTemplates.map(t => (
                <div key={t.id} className="flex flex-col rounded-xl p-4"
                  style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                  <div className="flex items-start gap-3">
                    <span className="flex h-10 w-10 items-center justify-center rounded-xl shrink-0"
                      style={{ background: G.white, border: `1px solid ${G.border}` }}>
                      <FileText className="h-4 w-4" style={{ color: G.brand }} />
                    </span>
                    <div className="min-w-0">
                      <p className="text-sm font-bold leading-snug" style={{ color: G.primary }}>{t.name}</p>
                      <p className="text-[10px] font-semibold mt-1 uppercase tracking-wide" style={{ color: G.icon }}>
                        {t.category}{t.kind ? ` · ${t.kind}` : ''}{t.file?.endsWith('.pdf') ? ' · word' : ''}
                      </p>
                    </div>
                  </div>
                  <p className="text-xs mt-3 flex-1" style={{ color: G.secondary }}>{t.description}</p>
                  <div className="flex gap-2 mt-4 flex-wrap">
                    <OutlineBtn onClick={() => setPreview(t.file
                      ? { title: t.name, file: t.file, kind: t.kind }
                      : { title: t.name, demo: true, kind: 'text', body: `Preview — ${t.name}\n\n${t.description}\n\n[Sample body for internal use. Not a filed statutory form.]` })}>
                      <Eye className="h-3.5 w-3.5" />Preview
                    </OutlineBtn>
                    {t.file?.endsWith('.pdf') && (
                      <OutlineBtn onClick={() => saveWordCopy(t.name, t.file!)}>
                        <Download className="h-3.5 w-3.5" />Word
                      </OutlineBtn>
                    )}
                    {t.file && (
                      <OutlineBtn onClick={() => setShareTpl({ name: t.name, file: t.file, kind: t.kind })}>
                        <Share2 className="h-3.5 w-3.5" />Share
                      </OutlineBtn>
                    )}
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}
      </div>

      {uploadOpen && <UploadDialog onClose={() => setUploadOpen(false)} />}

      {share && (
        <SendToClientDialog
          title="Share with client"
          note={`Sends ${share.length} document(s) to ${share[0].client_name} in Communication.`}
          clientId={share[0].client_id}
          prepare={async () => ({ content: '', documentIds: share.map(d => d.id) })}
          onSent={() => qc.invalidateQueries({ queryKey: ['documents'] })}
          onClose={() => setShare(null)}
        />
      )}

      {shareTpl?.file && (
        <SendToClientDialog
          title="Share via Communication"
          note={`Sends “${shareTpl.name}” to the customer’s Communication thread.`}
          prepare={async to => {
            const file = await templateFile(shareTpl.name, shareTpl.file!)
            const doc = await documentsApi.upload(file, { client_id: to.client_id, module: 'communication', category: 'attachment' })
            return { content: `Please find “${shareTpl.name}”.`, documentIds: [doc.id] }
          }}
          onSent={() => qc.invalidateQueries({ queryKey: ['documents'] })}
          onClose={() => setShareTpl(null)}
        />
      )}

      {preview && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4" style={{ background: 'rgba(43,47,51,0.45)' }}
          onClick={e => { if (e.target === e.currentTarget) setPreview(null) }}>
          <div className="w-full max-w-5xl h-[86dvh] flex flex-col rounded-2xl bg-white overflow-hidden" style={{ border: `1px solid ${G.border}` }}>
            <div className="flex items-center justify-between gap-3 px-5 py-3 shrink-0" style={{ borderBottom: `1px solid ${G.border}` }}>
              <div className="min-w-0">
                <h3 className="text-sm font-bold truncate" style={{ color: G.primary }}>{preview.title}</h3>
                {preview.demo && <p className="text-[10px] font-bold" style={{ color: '#B45309' }}>FRONTEND DEMO — not stored</p>}
              </div>
              <div className="flex items-center gap-2 shrink-0">
                {preview.file && (
                  <a href={preview.file} target="_blank" rel="noreferrer" className="text-xs font-semibold px-3 py-2 rounded-xl"
                    style={{ border: `1px solid ${G.border}`, color: G.secondary }}>Open</a>
                )}
                <OutlineBtn onClick={printPreview}><Printer className="h-3.5 w-3.5" />Print</OutlineBtn>
                {preview.file && (
                  <DarkBtn onClick={() => { setShareTpl({ name: preview.title, file: preview.file, kind: preview.kind }); setPreview(null) }}>
                    <Share2 className="h-3.5 w-3.5" />Share
                  </DarkBtn>
                )}
                <button type="button" onClick={() => setPreview(null)} className="p-2 rounded-xl" style={{ background: G.canvas }} aria-label="Close preview">
                  <X className="h-4 w-4" style={{ color: G.secondary }} />
                </button>
              </div>
            </div>
            <div className="flex-1 min-h-0 bg-neutral-100">
              {preview.kind === 'pdf' && preview.file && (
                <iframe ref={iframeRef} title={preview.title} src={preview.file} className="w-full h-full border-0" />
              )}
              {preview.kind === 'xlsx' && preview.file && (
                <div className="h-full flex flex-col items-center justify-center gap-3 p-6 text-center">
                  <FileText className="h-10 w-10" style={{ color: G.icon }} />
                  <p className="text-sm font-semibold" style={{ color: G.primary }}>{preview.title}</p>
                  <p className="text-xs max-w-md" style={{ color: G.secondary }}>
                    Excel workbooks preview in a spreadsheet app. Open the file to review, then print or share from this dialog.
                  </p>
                  <a href={preview.file} className="text-sm font-semibold" style={{ color: G.brand }} download>
                    Download / open workbook
                  </a>
                </div>
              )}
              {(preview.kind === 'text' || !preview.file) && (
                <pre className="text-xs whitespace-pre-wrap p-5 h-full overflow-auto" style={{ color: G.secondary }}>{preview.body}</pre>
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
