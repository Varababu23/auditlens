import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { CreditCard, Database, Users, Calendar, AlertTriangle } from 'lucide-react'
import { format, parseISO, differenceInDays } from 'date-fns'
import { complianceApi } from '@/shared/api/compliance'
import { clientsApi } from '@/shared/api/clients'
import { day, rupees, words } from '@/shared/format'
import { G, PageHeader, DarkBtn, OutlineBtn, ContentCard } from '@/shared/components/GrayKpi'
import { FontPreferencePanel } from './FontPreferencePanel'
import { ColorPickerPanel } from './ColorPickerPanel'
import { usePermission } from '@/shared/hooks/usePermission'

function UsageBar({ used, max, label }: { used: number; max: number; label: string }) {
  const pct = max ? Math.min(100, Math.round((used / max) * 100)) : 0
  const isHigh = pct > 85
  return (
    <div>
      <div className="flex justify-between text-xs mb-1.5">
        <span style={{ color: G.secondary }}>{label}</span>
        <span className="font-semibold" style={{ color: G.primary }}>
          {used} / {max} <span style={{ color: G.icon, fontWeight: 400 }}>({pct}%)</span>
        </span>
      </div>
      <div className="relative h-2 rounded-full overflow-hidden" style={{ background: G.border }}>
        <div className="absolute inset-y-0 left-0 rounded-full transition-all"
          style={{ width: `${pct}%`, background: isHigh ? '#B42318' : G.primary }} />
      </div>
    </div>
  )
}

export function SettingsPage() {
  // the firm and subscription part follows the "Settings" tick (screen 'subscription'); personal preferences are for everybody
  const { canAccess } = usePermission()
  const personalOnly = !canAccess('subscription')
  const { data: firm } = useQuery({ queryKey: ['firm'], queryFn: complianceApi.firm, enabled: !personalOnly })

  const { data: pans } = useQuery({ queryKey: ['clients', 'pan-limit'], queryFn: clientsApi.panLimit, enabled: !personalOnly })
  const { data: invoices = [] } = useQuery({ queryKey: ['invoices'], queryFn: complianceApi.invoices, enabled: !personalOnly })
  const [showBills, setShowBills] = useState(false)

  const renewalDate = firm?.renewal_date ? parseISO(firm.renewal_date) : null
  const daysToRenewal = renewalDate ? differenceInDays(renewalDate, new Date()) : null

  return (
    <div className="p-4 md:p-6 w-full min-h-full flex flex-col" style={{ background: G.canvas }}>
      <PageHeader title="Settings" sub={personalOnly ? 'Personal preferences' : 'Firm settings, subscription, and preferences'} />

      {personalOnly && (
        <div className="flex-1 flex flex-col gap-5">
          <ColorPickerPanel />
          <FontPreferencePanel />
        </div>
      )}

      {!personalOnly && (
      <div className="flex-1 flex flex-col gap-5">
          <ColorPickerPanel />
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-5 shrink-0">
        {/* LEFT: Subscription + Firm settings */}
        <div className="lg:col-span-2 space-y-5">

          {/* Plan card */}
          <ContentCard>
            <div className="p-6">
              <div className="flex items-start justify-between mb-5">
                <div>
                  <div className="flex items-center gap-2 mb-1">
                    <div className="flex h-8 w-8 items-center justify-center rounded-xl"
                      style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                      <CreditCard className="h-4 w-4" style={{ color: G.icon }} />
                    </div>
                    <h2 className="text-base font-bold" style={{ color: G.primary }}>Subscription</h2>
                  </div>
                  <p className="text-sm" style={{ color: G.secondary }}>Manage your plan and billing</p>
                </div>
                {/* Plan badge — dark slate pill */}
                <span className="rounded-xl px-3 py-1.5 text-xs font-bold"
                  style={{ background: G.primary, color: '#FFFFFF' }}>
                  {firm?.plan ?? '—'}
                </span>
              </div>

              {/* Plan info mini cards */}
              <div className="grid sm:grid-cols-3 gap-4 mb-6">
                {[
                  { label: 'Plan', value: firm?.plan ?? '—', icon: CreditCard },
                  { label: 'Active Users', value: firm?.active_users ?? 0, icon: Users },
                  { label: 'Renewal', value: renewalDate ? format(renewalDate, 'd MMM yyyy') : '—', icon: Calendar },
                ].map(item => (
                  <div key={item.label} className="rounded-xl p-4"
                    style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                    <item.icon className="h-5 w-5 mb-2" style={{ color: G.icon }} />
                    <p className="text-lg font-bold" style={{ color: G.primary }}>{item.value}</p>
                    <p className="text-xs" style={{ color: G.secondary }}>{item.label}</p>
                  </div>
                ))}
              </div>

              {/* Renewal notice — gray border, text color only */}
              {daysToRenewal !== null && daysToRenewal < 60 && (
                <div className="flex items-center gap-3 rounded-xl p-3 mb-5"
                  style={{ background: G.canvas, border: `1px solid ${daysToRenewal < 30 ? '#FDE68A' : G.border}` }}>
                  <AlertTriangle className="h-4 w-4 shrink-0"
                    style={{ color: daysToRenewal < 30 ? '#D97706' : G.secondary }} />
                  <p className="text-xs" style={{ color: G.primary }}>
                    Subscription renews in <strong>{daysToRenewal} days</strong> — {format(renewalDate!, 'd MMMM yyyy')}
                  </p>
                </div>
              )}

              <div className="space-y-4">
                <UsageBar used={pans?.used ?? 0} max={pans?.capacity ?? 0} label="PANs (active clients)" />
                {pans && !pans.can_add && pans.reason && <p className="text-xs" style={{ color: '#B42318' }}>{pans.reason}</p>}
                <UsageBar used={Number(firm?.used_storage_gb ?? 0)} max={firm?.max_storage_gb ?? 0} label="Storage (GB)" />
                <UsageBar used={firm?.active_users ?? 0} max={firm?.max_users ?? 0} label="User Seats" />
              </div>

              <div className="mt-6 flex flex-col sm:flex-row gap-3">
                <OutlineBtn className="flex-1 justify-center" onClick={() => setShowBills(v => !v)}>{showBills ? 'Hide bills' : 'Billing History'}</OutlineBtn>
              </div>
              {showBills && (invoices.length === 0 ? <p className="mt-4 text-sm" style={{ color: G.secondary }}>No bills yet.</p> : (
                <div className="mt-4 overflow-x-auto">
                  <table className="w-full text-sm">
                    <tbody>
                      {invoices.map(b => (
                        <tr key={b.id} style={{ borderTop: `1px solid ${G.border}`, color: G.secondary }}>
                          <td className="py-2 font-semibold" style={{ color: G.primary }}>{b.invoice_no}</td><td>{rupees(b.amount)}</td><td>{words(b.status)}</td><td>{b.paid_at ? `Paid ${day(b.paid_at)}` : `Due ${day(b.due_date)}`}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ))}
            </div>
          </ContentCard>

          {/* Firm settings */}
          <ContentCard>
            <div className="p-6">
              <h2 className="text-base font-bold mb-5" style={{ color: G.primary }}>Firm Settings</h2>
              <div className="space-y-1">
                {[
                  { label: 'Firm name', value: firm?.name ?? '—' },
                  { label: 'Email', value: firm?.email ?? '—' },
                  { label: 'Plan status', value: words(firm?.plan_status) },
                  { label: 'Plan ends on', value: day(firm?.expiry_date) },
                  { label: 'Billing', value: `${words(firm?.billing_frequency)} · ${rupees(firm?.amount_paid)}` },
                ].map(item => (
                  <div key={item.label} className="flex items-center justify-between py-3"
                    style={{ borderBottom: `1px solid ${G.border}` }}>
                    <span className="text-sm" style={{ color: G.primary }}>{item.label}</span>
                    <span className="text-sm" style={{ color: G.secondary }}>{item.value}</span>
                  </div>
                ))}
              </div>
            </div>
          </ContentCard>
        </div>

        {/* RIGHT panel */}
        <div className="space-y-5">
          {/* AI add-ons */}
          <ContentCard>
            <div className="p-5">
              <div className="flex items-center gap-2 mb-3">
                <div className="flex h-7 w-7 items-center justify-center rounded-xl"
                  style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                  <Database className="h-3.5 w-3.5" style={{ color: G.icon }} />
                </div>
                <h3 className="text-sm font-semibold" style={{ color: G.primary }}>AI Add-ons (Coming Soon)</h3>
              </div>
              <ul className="space-y-2">
                {[
                  'OCR Document Extraction', 'AI Compliance Copilot', 'GST Mismatch Explanation',
                  'Audit Observation Suggestions', 'Risk Prediction Engine', 'AI Chat Assistant',
                ].map(feature => (
                  <li key={feature} className="flex items-center gap-2 text-xs">
                    <div className="h-1.5 w-1.5 rounded-full shrink-0" style={{ background: G.icon }} />
                    <span style={{ color: G.secondary }}>{feature}</span>
                  </li>
                ))}
              </ul>
            </div>
          </ContentCard>
        </div>
      </div>
          <FontPreferencePanel />
      </div>
      )}
    </div>
  )
}
