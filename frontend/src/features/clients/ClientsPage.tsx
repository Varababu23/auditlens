import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useNavigate } from 'react-router-dom'
import { Briefcase, Search, Plus, ChevronRight, CheckCircle2, AlertTriangle, Download, ChevronDown, FileSpreadsheet } from 'lucide-react'
import { toast } from 'sonner'
import { clientsApi } from '@/shared/api/clients'
import { complianceApi } from '@/shared/api/compliance'
import type { Client } from '@/shared/types'
import { Can } from '@/shared/components/Can'
import { usePermission } from '@/shared/hooks/usePermission'
import { ImportClientsDialog } from './ImportClientsDialog'
import { G, GrayKpi, PageHeader, DarkBtn, TabBar } from '@/shared/components/GrayKpi'

const CLIENT_TEMPLATES = [
  {
    label: 'Client Onboarding Template',
    desc: 'Full onboarding workbook (Excel)',
    filename: 'Client_Onboarding_Template.csv',
    headers: [
      'Legal Name', 'Trade Name', 'PAN', 'GSTIN', 'Contact Name', 'Contact Email',
      'Contact Phone', 'Address', 'State', 'GST Enabled', 'TDS Enabled', 'Audit Enabled',
    ],
  },
  {
    label: 'Bulk Import Template',
    desc: 'Import multiple clients at once',
    filename: 'Client_Bulk_Import_Template.csv',
    headers: [
      'Legal Name', 'Trade Name', 'PAN', 'GSTIN', 'Contact Name', 'Contact Email', 'Contact Phone',
      'State', 'GST Enabled', 'TDS Enabled', 'Audit Enabled',
    ],
  },
] as const

function downloadClientTemplate(filename: string, headers: readonly string[]) {
  const csv = `${headers.join(',')}\n`
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' })
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = filename
  link.click()
  URL.revokeObjectURL(url)
}

function ClientCard({ client, score }: { client: Client; score?: number }) {
  const navigate = useNavigate()
  const modules = [client.gst_enabled && 'GST', client.tds_enabled && 'TDS', client.audit_enabled && 'Audit'].filter(Boolean) as string[]
  return (
    <div
      className="rounded-2xl p-5 cursor-pointer transition-all group"
      style={{ background: G.white, border: `1px solid ${G.border}`, boxShadow: '0 1px 3px 0 rgba(43,47,51,0.06)' }}
      onMouseEnter={e => { (e.currentTarget as HTMLElement).style.borderColor = '#D5CFC4'; (e.currentTarget as HTMLElement).style.boxShadow = '0 4px 12px 0 rgba(43,47,51,0.10)' }}
      onMouseLeave={e => { (e.currentTarget as HTMLElement).style.borderColor = G.border; (e.currentTarget as HTMLElement).style.boxShadow = '0 1px 3px 0 rgba(43,47,51,0.06)' }}
      onClick={() => navigate(`/clients/${client.id}`)}
      role="button" tabIndex={0}
      onKeyDown={e => e.key === 'Enter' && navigate(`/clients/${client.id}`)}
      aria-label={`View ${client.legal_name}`}
    >
      <div className="flex items-start gap-3 mb-4">
        {/* Initials avatar — gray */}
        <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl text-sm font-bold"
          style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.primary }}>
          {client.legal_name.charAt(0)}
        </div>
        <div className="min-w-0 flex-1">
          <p className="font-semibold truncate" style={{ color: G.primary }}>{client.legal_name}</p>
          {client.trade_name && <p className="text-xs truncate" style={{ color: G.secondary }}>{client.trade_name}</p>}
          <p className="text-[10px] font-mono mt-0.5" style={{ color: G.icon }}>{client.pan}</p>
        </div>
        {/* Compliance score — number only, no color block */}
        {score !== undefined && (
          <p className="text-sm font-bold shrink-0 tabular-nums"
            style={{ color: score >= 85 ? '#166534' : score >= 70 ? '#92400E' : '#991B1B' }}>
            {score}
          </p>
        )}
      </div>

      <div className="flex flex-wrap gap-1.5 mb-4">
        {modules.map(m => (
          <span key={m} className="rounded-full text-[10px] font-semibold uppercase tracking-wide"
            style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.secondary, padding: '2px 8px' }}>
            {m}
          </span>
        ))}
        {!client.is_active && (
          <span className="rounded-full text-[10px] font-semibold uppercase"
            style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.icon, padding: '2px 8px' }}>
            Inactive
          </span>
        )}
      </div>

      <div className="grid grid-cols-2 gap-2 text-xs mb-4">
        {[
          { label: 'Assigned CA', value: client.assigned_admin?.full_name ?? '—' },
          { label: 'Article', value: client.assigned_article?.full_name ?? '—' },
          { label: 'Contact', value: client.contact_name },
          { label: 'State', value: client.state ?? '—' },
        ].map(item => (
          <div key={item.label}>
            <p style={{ color: G.icon }}>{item.label}</p>
            <p className="font-medium truncate" style={{ color: G.primary }}>{item.value}</p>
          </div>
        ))}
      </div>

      <div className="flex items-center justify-between">
        <span className="text-[10px] font-semibold" style={{ color: client.is_active ? '#166534' : G.icon }}>
          ● {client.is_active ? 'Active' : 'Inactive'}
        </span>
        <span className="text-xs font-semibold flex items-center gap-1" style={{ color: '#3D6B5E' }}>
          View Details <ChevronRight className="h-3.5 w-3.5" />
        </span>
      </div>
    </div>
  )
}

export function ClientsPage() {
  const navigate = useNavigate()
  const [search, setSearch] = useState('')
  const [filter, setFilter] = useState<'all' | 'active' | 'inactive'>('active')
  const [templateMenuOpen, setTemplateMenuOpen] = useState(false)
  const [importing, setImporting] = useState(false)
  const { canDo } = usePermission()

  const { data: clients = [], isLoading } = useQuery({ queryKey: ['clients'], queryFn: () => clientsApi.list().then(r => r.data) })
  const { data: health } = useQuery({ queryKey: ['compliance-health'], queryFn: complianceApi.health })

  const scoreMap = Object.fromEntries((health?.client_scores ?? []).map(s => [s.client_id, s.score]))

  const filtered = (clients as Client[]).filter(c => {
    const matchSearch = c.legal_name.toLowerCase().includes(search.toLowerCase()) || c.pan?.toLowerCase().includes(search.toLowerCase())
    const matchFilter = filter === 'all' || (filter === 'active' && c.is_active) || (filter === 'inactive' && !c.is_active)
    return matchSearch && matchFilter
  })

  return (
    <div className="p-4 md:p-6 w-full min-h-full" style={{ background: G.canvas }}>
      <PageHeader title="Client Management" sub={`${(clients as Client[]).filter(c => c.is_active).length} active clients`}>
        <Can roles={['super_admin', 'admin']}>
        {canDo('clients', 'create') && <>
        <DarkBtn onClick={() => navigate('/clients/new')}><Plus className="h-3.5 w-3.5" />Onboard Client</DarkBtn>
        <DarkBtn onClick={() => setImporting(true)}><Plus className="h-3.5 w-3.5" />Import Client Template</DarkBtn>
        </>}
        </Can>
        {importing && <ImportClientsDialog onClose={() => setImporting(false)} />}
        <div className="relative">
          <button
            onClick={() => setTemplateMenuOpen(o => !o)}
            className="flex items-center gap-1.5 rounded-xl px-4 py-2 text-sm font-semibold transition-all active:scale-[0.98]"
            style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }}
          >
            <Download className="h-3.5 w-3.5" />
            Download Templates
            <ChevronDown className={`h-3 w-3 transition-transform ${templateMenuOpen ? 'rotate-180' : ''}`} />
          </button>
          {templateMenuOpen && (
            <>
              <div className="fixed inset-0 z-40" onClick={() => setTemplateMenuOpen(false)} />
              <div className="absolute right-0 top-full mt-2 z-50 w-72 rounded-2xl overflow-hidden"
                style={{ background: G.white, border: `1px solid ${G.border}`, boxShadow: '0 8px 20px -2px rgba(43,47,51,0.12)' }}>
                <div className="px-4 py-3" style={{ borderBottom: `1px solid ${G.border}` }}>
                  <p className="text-xs font-bold" style={{ color: G.primary }}>Download Templates</p>
                  <p className="text-[10px] mt-0.5" style={{ color: G.icon }}>Blank sheets to collect client details</p>
                </div>
                <div className="py-1">
                  {CLIENT_TEMPLATES.map(tmpl => (
                    <button key={tmpl.filename}
                      className="flex w-full items-center gap-3 px-4 py-2.5 transition-colors hover:bg-neutral-50"
                      onClick={() => {
                        downloadClientTemplate(tmpl.filename, tmpl.headers)
                        toast.success(`Downloaded ${tmpl.label}`)
                        setTemplateMenuOpen(false)
                      }}>
                      <div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-lg" style={{ background: G.canvas }}>
                        <FileSpreadsheet className="h-3.5 w-3.5" style={{ color: G.secondary }} />
                      </div>
                      <div className="text-left">
                        <p className="text-xs font-semibold" style={{ color: G.primary }}>{tmpl.label}</p>
                        <p className="text-[10px]" style={{ color: G.icon }}>{tmpl.desc}</p>
                      </div>
                    </button>
                  ))}
                </div>
              </div>
            </>
          )}
        </div>
      </PageHeader>

      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4 mb-6">
        <GrayKpi label="Total Clients" value={(clients as Client[]).length} icon={Briefcase} sub="All firms" />
        <GrayKpi label="Active" value={(clients as Client[]).filter(c => c.is_active).length} icon={CheckCircle2} sub="Currently engaged" />
        <GrayKpi label="Inactive" value={(clients as Client[]).filter(c => !c.is_active).length} icon={AlertTriangle} sub="On hold" />
      </div>

      {/* Search + Filter */}
      <div className="flex flex-col sm:flex-row gap-3 mb-6">
        <div className="relative flex-1">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 pointer-events-none" style={{ color: G.icon }} />
          <input
            type="search" placeholder="Search by name or PAN..."
            value={search} onChange={e => setSearch(e.target.value)}
            className="w-full rounded-xl pl-9 pr-4 py-2 text-sm"
            style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }}
          />
        </div>
        <TabBar tabs={['all', 'active', 'inactive']} active={filter} onChange={setFilter} />
      </div>

      {isLoading ? (
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {[1,2,3].map(i => <div key={i} className="shimmer rounded-2xl h-52" />)}
        </div>
      ) : filtered.length === 0 ? (
        <div className="flex flex-col items-center gap-3 py-20">
          <Briefcase className="h-12 w-12" style={{ color: G.icon }} />
          <p className="text-sm" style={{ color: G.secondary }}>No clients found</p>
        </div>
      ) : (
        <div className="rounded-2xl overflow-hidden" style={{ background: G.white, border: `1px solid ${G.border}` }}>
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr style={{ background: G.canvas }}>
                  {['Client Name', 'PAN', 'Contact Details', 'Assigned To', 'View'].map(h => (
                    <th key={h} className="text-left px-4 py-2.5 text-[10px] font-semibold uppercase tracking-wider" style={{ color: G.secondary }}>{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {filtered.map(client => {
                  const assigned = [client.assigned_article?.full_name, client.assigned_admin?.full_name].filter(Boolean).join(', ') || '—'
                  return (
                    <tr key={client.id} style={{ borderTop: `1px solid ${G.border}` }}>
                      <td className="px-4 py-3">
                        <p className="text-sm font-semibold" style={{ color: G.primary }}>{client.legal_name}</p>
                        {client.trade_name && <p className="text-[11px]" style={{ color: G.secondary }}>{client.trade_name}</p>}
                      </td>
                      <td className="px-4 py-3 font-mono text-xs" style={{ color: G.secondary }}>{client.pan ?? '—'}</td>
                      <td className="px-4 py-3 text-xs" style={{ color: G.secondary }}>
                        <p>{client.contact_phone || '—'}</p>
                        <p>{client.contact_email || '—'}</p>
                      </td>
                      <td className="px-4 py-3 text-xs" style={{ color: G.primary }}>{assigned}</td>
                      <td className="px-4 py-3">
                        <button type="button" className="text-xs font-bold" style={{ color: '#3D6B5E' }}
                          onClick={() => navigate(`/clients/${client.id}`)}>View</button>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </div>
  )
}
