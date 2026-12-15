import { useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Modal } from '@/shared/components/Modal'
import { Button } from '@/shared/components/Button'
import { G } from '@/shared/components/GrayKpi'
import { clientsApi } from '@/shared/api/clients'
import { errorText } from '@/shared/api/documents'

/** The columns of the two CSV templates on the Clients page (see CLIENT_TEMPLATES). */
const COLUMNS: Record<string, string> = {
  'legal name': 'legal_name', 'trade name': 'trade_name', pan: 'pan', gstin: 'gstin', 'contact name': 'contact_name',
  'contact email': 'contact_email', 'contact phone': 'contact_phone', address: 'address', state: 'state',
  'gst enabled': 'gst_enabled', 'tds enabled': 'tds_enabled', 'audit enabled': 'audit_enabled',
}
const FLAGS = new Set(['gst_enabled', 'tds_enabled', 'audit_enabled'])

/** Reads CSV text: commas, quotes ("a, b" and "" inside quotes) and Windows or Unix line ends. */
export function readCsv(text: string): string[][] {
  const rows: string[][] = []
  let row: string[] = [], cell = '', quoted = false
  for (let i = 0; i < text.length; i++) {
    const c = text[i]
    if (quoted) {
      if (c === '"' && text[i + 1] === '"') { cell += '"'; i++ } else if (c === '"') quoted = false; else cell += c
    } else if (c === '"') quoted = true
    else if (c === ',') { row.push(cell); cell = '' }
    else if (c === '\n' || c === '\r') { if (c === '\r' && text[i + 1] === '\n') i++; row.push(cell); rows.push(row); row = []; cell = '' }
    else cell += c
  }
  if (cell || row.length) { row.push(cell); rows.push(row) }
  return rows.filter(r => r.some(v => v.trim()))
}

type Line = { n: number; data: Record<string, string | boolean>; problem?: string; result?: string; ok?: boolean }

function toLines(rows: string[][]): Line[] {
  const [head = [], ...body] = rows
  const keys = head.map(h => COLUMNS[h.replace(/^﻿/, '').trim().toLowerCase()])
  return body.map((cells, i) => {
    const data: Record<string, string | boolean> = {}
    keys.forEach((k, j) => {
      const v = (cells[j] ?? '').trim()
      if (!k || !v) return
      data[k] = FLAGS.has(k) ? /^(yes|y|true|1)$/i.test(v) : k === 'pan' || k === 'gstin' ? v.toUpperCase() : v
    })
    if (!data.contact_name && data.legal_name) data.contact_name = String(data.legal_name)  // the bulk template has no contact name
    const missing = ['legal_name', 'pan', 'contact_email', 'contact_phone'].filter(k => !data[k])  // PAN is required: the subscription counts clients by PAN
    const problem = missing.length ? `Missing: ${missing.map(m => m.replace('_', ' ')).join(', ')}`
      : !/^[A-Z]{5}[0-9]{4}[A-Z]$/.test(String(data.pan)) ? 'PAN must look like AAAAA9999A' : undefined
    return { n: i + 2, data, problem }
  })
}

/** Adds clients from a filled CSV template, one by one through the normal onboarding API, so the same checks apply
 *  (PAN, GSTIN and name already in use are refused; a second import of the same file adds nothing). */
export function ImportClientsDialog({ onClose }: { onClose: () => void }) {
  const qc = useQueryClient()
  const { data: pans } = useQuery({ queryKey: ['clients', 'pan-limit'], queryFn: clientsApi.panLimit })
  const [lines, setLines] = useState<Line[]>([])
  const [fileName, setFileName] = useState('')
  const [busy, setBusy] = useState(false)
  const [done, setDone] = useState(false)

  async function read(file?: File) {
    if (!file) return
    setFileName(file.name); setDone(false)
    setLines(/\.csv$/i.test(file.name) ? toLines(readCsv(await file.text())) : [{ n: 0, data: {}, problem: 'Save the sheet as CSV (File > Save As > CSV) and choose that file.' }])
  }

  async function run() {
    setBusy(true)
    const out = [...lines]
    for (const line of out) {
      if (line.problem || line.ok) continue
      try {
        const { data } = await clientsApi.create(line.data as never)
        line.ok = true; line.result = `Added as client ${data.id}`
      } catch (e) {
        line.result = errorText(e)
      }
      setLines([...out])
    }
    setBusy(false); setDone(true); qc.invalidateQueries({ queryKey: ['clients', 'pan-limit'] })
    qc.invalidateQueries({ queryKey: ['clients'] })
  }

  const ready = lines.filter(l => !l.problem && !l.ok).length
  return (
    <Modal open onOpenChange={o => { if (!o && !busy) onClose() }} title="Import clients" size="lg">
      {pans && <p className="text-xs mb-2 font-semibold" style={{ color: pans.can_add ? G.secondary : '#B42318' }}>
        {pans.can_add ? `PAN limit: ${pans.used} of ${pans.capacity} used, ${pans.free} free. Rows beyond the free places are refused.` : pans.reason}</p>}
      <p className="text-sm mb-3" style={{ color: G.secondary }}>
        Fill in a template from “Download Templates”, save it as CSV and choose it here. Each line is added like a normal onboarding; lines with a PAN, GSTIN or name that is already used are refused.
      </p>
      <input type="file" accept=".csv" aria-label="Choose CSV file" onChange={e => read(e.target.files?.[0])} className="text-sm" />
      {lines.length > 0 && (
        <div className="mt-4 max-h-[45vh] overflow-auto rounded-lg" style={{ border: `1px solid ${G.border}` }}>
          <table className="w-full text-sm">
            <thead><tr style={{ color: G.secondary }}><th className="text-left px-3 py-2">Line</th><th className="text-left px-3 py-2">Client</th><th className="text-left px-3 py-2">PAN</th><th className="text-left px-3 py-2">Result</th></tr></thead>
            <tbody>
              {lines.map(l => (
                <tr key={l.n} style={{ borderTop: `1px solid ${G.border}` }}>
                  <td className="px-3 py-2">{l.n || '—'}</td>
                  <td className="px-3 py-2">{String(l.data.legal_name ?? '')}</td>
                  <td className="px-3 py-2">{String(l.data.pan ?? '')}</td>
                  <td className="px-3 py-2" style={{ color: l.ok ? '#166534' : l.problem || l.result ? '#B91C1C' : G.secondary }}>{l.problem ?? l.result ?? 'Ready'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <div className="flex justify-between items-center gap-2 mt-4">
        <span className="text-xs" style={{ color: G.secondary }}>{fileName && `${fileName}: ${lines.filter(l => l.ok).length} added, ${ready} ready`}</span>
        <div className="flex gap-2">
          <Button variant="secondary" type="button" disabled={busy} onClick={onClose}>{done ? 'Close' : 'Cancel'}</Button>
          <Button type="button" loading={busy} disabled={!ready} onClick={run}>Import {ready || ''} client{ready === 1 ? '' : 's'}</Button>
        </div>
      </div>
    </Modal>
  )
}
