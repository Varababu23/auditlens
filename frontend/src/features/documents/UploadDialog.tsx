import { useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Upload } from 'lucide-react'
import { toast } from 'sonner'
import { G, DarkBtn, OutlineBtn } from '@/shared/components/GrayKpi'
import { clientsApi } from '@/shared/api/clients'
import { ACCEPTED_FILES, DOC_CATEGORIES, documentsApi, errorText } from '@/shared/api/documents'

/** Adds files to a client's documents. */
export function UploadDialog({ onClose }: { onClose: () => void }) {
  const qc = useQueryClient()
  const { data: clients = [] } = useQuery({ queryKey: ['clients'], queryFn: () => clientsApi.list().then(r => r.data) })
  const [clientId, setClientId] = useState('')
  const [category, setCategory] = useState('')
  const { data: years = [], error: yearsError } = useQuery({ queryKey: ['financial-years'], queryFn: documentsApi.years })
  // A year starts on 1 April. Years that have not started yet are not offered, so no file lands in a future year by mistake.
  const openYears = years.filter(y => y.status === 'open' && (y.is_current || new Date() >= new Date(Number(y.year.slice(0, 4)), 3, 1)))
  const [pickedFy, setFy] = useState('')
  const fy = pickedFy || openYears.find(y => y.is_current)?.year || ''
  const [files, setFiles] = useState<File[]>([])
  const [busy, setBusy] = useState(false)
  const ready = Boolean(clientId && category && fy && files.length) && !busy

  async function submit() {
    if (!ready) return
    setBusy(true)
    const failed: File[] = []
    for (const file of files) {
      try {
        const doc = await documentsApi.upload(file, { client_id: clientId, document_type: category, financial_year: fy })
        if (doc.duplicate_of) toast.info(`“${file.name}” is the same file as “${doc.duplicate_of.name}”. Both were kept.`)
        else toast.success(`“${file.name}” uploaded.`)
      } catch (err) {
        failed.push(file)
        toast.error(`${file.name}: ${errorText(err)}`)
      }
    }
    qc.invalidateQueries({ queryKey: ['documents'] })
    setBusy(false)
    if (failed.length) setFiles(failed)
    else onClose()
  }

  const field = 'w-full rounded-xl px-3 py-2 text-sm mb-3'
  const border = { border: `1px solid ${G.border}` }
  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4" style={{ background: 'rgba(43,47,51,0.4)' }}
      onClick={e => { if (e.target === e.currentTarget && !busy) onClose() }}>
      <div role="dialog" aria-label="Upload documents" className="w-full max-w-md rounded-2xl bg-white p-5" style={border}>
        <h3 className="text-sm font-bold mb-1" style={{ color: G.primary }}>Upload documents</h3>
        <p className="text-xs mb-3" style={{ color: G.secondary }}>PDF, image, Excel, CSV or Word, up to 50 MB each. The client can also see these files.</p>
        <select aria-label="Client" value={clientId} onChange={e => setClientId(e.target.value)} className={field} style={border}>
          <option value="">Select client…</option>
          {clients.map(c => <option key={c.id} value={c.id}>{c.trade_name || c.legal_name}</option>)}
        </select>
        <div className="grid grid-cols-2 gap-3">
          <select aria-label="Category" value={category} onChange={e => setCategory(e.target.value)} className={field} style={border}>
            <option value="">Category…</option>
            {DOC_CATEGORIES.map(c => <option key={c}>{c}</option>)}
          </select>
          <select aria-label="Financial year" value={fy} onChange={e => setFy(e.target.value)} className={field} style={border}>
            {!fy && <option value="">{yearsError ? 'Years could not be loaded' : 'Year…'}</option>}
            {openYears.map(y => <option key={y.year} value={y.year}>FY {y.year}</option>)}
          </select>
        </div>
        <input aria-label="Files" type="file" multiple accept={ACCEPTED_FILES} disabled={busy} className="text-xs mb-1 w-full"
          onChange={e => setFiles(Array.from(e.target.files ?? []))} />
        {files.length > 0 && <p className="text-xs mb-3 truncate" style={{ color: G.secondary }}>{files.map(f => f.name).join(', ')}</p>}
        <div className="flex gap-2 mt-3">
          <OutlineBtn onClick={() => { if (!busy) onClose() }}>Cancel</OutlineBtn>
          <DarkBtn className={ready ? '' : 'opacity-50'} onClick={submit}><Upload className="h-3.5 w-3.5" />{busy ? 'Uploading…' : 'Upload'}</DarkBtn>
        </div>
      </div>
    </div>
  )
}
