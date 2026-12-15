import { useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Plus, Trash2, Send, CheckSquare, ClipboardList, Briefcase, Share2, Download } from 'lucide-react'
import { toast } from 'sonner'
import { useOnce } from '@/shared/hooks/useOnce'
import { G, DarkBtn, OutlineBtn } from '@/shared/components/GrayKpi'
import { DocEmpty, DocNavItem, DocSplit, DocSubTabs, StatusPill } from './docsUi'
import { STANDARD_CHECKLISTS } from '@/shared/library'
import { plannerApi, type CustomChecklist } from '@/shared/api/planner'
import { workApi, type WorkDetail } from '@/shared/api/workcenter'
import { errorText, requestsApi } from '@/shared/api/documents'
import { SendToClientDialog } from './SendToClientDialog'
import { usePermission } from '@/shared/hooks/usePermission'
import { useAuthStore } from '@/shared/hooks/useAuthStore'

type CheckCat = 'default' | 'custom' | 'workitem'

interface SubHead { id: string; title: string; items: { id: string; label: string }[] }

function uid() {
  return `${Date.now()}-${Math.random().toString(36).slice(2, 7)}`
}

function emptySub(): SubHead {
  return { id: uid(), title: '', items: [{ id: uid(), label: '' }] }
}

function progress(cl: CustomChecklist) {
  const total = cl.sub_heads.reduce((n, s) => n + s.items.length, 0)
  const done = cl.sub_heads.reduce((n, s) => n + s.items.filter(i => i.done).length, 0)
  return { total, done }
}

export function ChecklistsPanel() {
  const { isAdmin, isArticle } = usePermission()
  const user = useAuthStore(s => s.user)
  const canDefault = isAdmin() || isArticle()
  const navigate = useNavigate()
  const qc = useQueryClient()
  const { data: board } = useQuery({ queryKey: ['workcenter'], queryFn: workApi.board })
  const { data: lists = [] } = useQuery({ queryKey: ['checklists'], queryFn: plannerApi.checklists })
  const refresh = () => qc.invalidateQueries({ queryKey: ['checklists'] })
  const fail = (e: unknown) => toast.error(errorText(e))
  const tick = useMutation({ mutationFn: (v: { list: string; item: string }) => plannerApi.toggleChecklistItem(v.list, v.item), onSuccess: refresh, onError: fail })
  const remove = useMutation({ mutationFn: plannerApi.deleteChecklist, onSuccess: () => { refresh(); toast.success('Checklist removed') }, onError: fail })
  const add = useMutation({ mutationFn: plannerApi.addChecklist, onSuccess: () => { refresh(); resetForm(); setCat('custom'); toast.success('Checklist saved') }, onError: fail })

  const [cat, setCat] = useState<CheckCat>(canDefault ? 'default' : 'custom')
  const [defaultCategoryId, setDefaultCategoryId] = useState(STANDARD_CHECKLISTS[0]?.id ?? '')
  const [shareChecklistOpen, setShareChecklistOpen] = useState(false)
  const [openCustom, setOpenCustom] = useState<string | null>(null)
  const [openWork, setOpenWork] = useState<string | null>(null)
  const [formOpen, setFormOpen] = useState(false)
  const [title, setTitle] = useState('')
  const [subs, setSubs] = useState<SubHead[]>([emptySub()])
  const [assigneeIds, setAssigneeIds] = useState<string[]>([])

  const assignable = useMemo(() => {
    if (!user) return []
    return (board?.team ?? []).filter(u => u.id !== user.id && (user.role === 'article' ? u.is_ca : !u.is_ca))
  }, [user, board])

  const customLists = lists
  const activeCustom = customLists.find(c => c.id === openCustom) ?? customLists[0]
  const activeDefault = STANDARD_CHECKLISTS.find(c => c.id === defaultCategoryId) ?? STANDARD_CHECKLISTS[0]
  const workItems = (board?.items ?? []).filter(i => i.pending_docs > 0 || i.type === 'doc_request' || i.id === openWork)
  const activeWorkId = openWork ?? workItems[0]?.id
  const { data: activeWork } = useQuery({ queryKey: ['work-item', activeWorkId], queryFn: () => workApi.detail(activeWorkId!), enabled: cat === 'workitem' && !!activeWorkId })

  function resetForm() {
    setFormOpen(false)
    setTitle('')
    setSubs([emptySub()])
    setAssigneeIds([])
  }

  function toggleAssignee(id: string) {
    setAssigneeIds(ids => ids.includes(id) ? ids.filter(x => x !== id) : [...ids, id])
  }

  function saveCustom() {
    if (!user) return
    const cleanSubs = subs
      .map(s => ({
        ...s,
        title: s.title.trim(),
        items: s.items.filter(i => i.label.trim()).map(i => ({ ...i, label: i.label.trim() })),
      }))
      .filter(s => s.title && s.items.length)
    if (!title.trim() || !cleanSubs.length) {
      toast.error('Add a title, at least one sub-head, and checklist options.')
      return
    }
    add.mutate({ title: title.trim(), sub_heads: cleanSubs.map(h => ({ title: h.title, items: h.items.map(i => i.label) })), assignee_ids: assigneeIds })
  }

  const once = useOnce()
  async function requestMissing(work: WorkDetail) {
    const items = work.documents.filter(d => !d.received).map(d => ({ name: d.name }))
    if (!items.length || !work.client_id) return
    try {
      await requestsApi.create({ client_id: work.client_id, title: work.title, items })
      qc.invalidateQueries({ queryKey: ['document-requests'] })
      toast.success(`${items.length} document(s) requested from ${work.client}.`)
      navigate(`/clients/${work.client_id}?tab=documents`)
    } catch (err) {
      toast.error(errorText(err))
    }
  }

  const cats: { id: CheckCat; label: string; icon: typeof CheckSquare; hide?: boolean }[] = [
    { id: 'default', label: 'Default checklist', icon: ClipboardList, hide: !canDefault },
    { id: 'custom', label: 'Customized checklist', icon: CheckSquare },
    { id: 'workitem', label: 'Workitem checklist', icon: Briefcase },
  ]

  return (
    <div className="flex-1 min-h-0 flex flex-col">
      <DocSubTabs
        active={cat}
        onChange={setCat}
        tabs={cats.filter(c => !c.hide)}
      />

      {cat === 'default' && canDefault && (
        <div className="flex-1 min-h-0 overflow-auto p-4">
          {!activeDefault ? <DocEmpty title="No default checklists loaded" /> : (
            <>
              <div className="flex flex-wrap items-end justify-between gap-3 mb-4">
                <div className="min-w-[220px] flex-1 max-w-md">
                  <label className="block text-[10px] font-bold uppercase tracking-wider mb-1" style={{ color: G.secondary }}>
                    Registration / category
                  </label>
                  <select
                    value={defaultCategoryId}
                    onChange={e => setDefaultCategoryId(e.target.value)}
                    className="w-full rounded-xl px-3 py-2 text-sm"
                    style={{ border: `1px solid ${G.border}`, color: G.primary }}
                  >
                    {STANDARD_CHECKLISTS.map(cl => (
                      <option key={cl.id} value={cl.id}>{cl.category}</option>
                    ))}
                  </select>
                </div>
                <div className="flex flex-wrap gap-2">
                  <a href="/checklists/Statutory_Registration_Master_Checklist.xlsx" download
                    className="inline-flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-semibold bg-white"
                    style={{ border: `1px solid ${G.border}`, color: G.primary }}>
                    <Download className="h-3.5 w-3.5" />Excel (all categories)
                  </a>
                  <OutlineBtn onClick={() => setShareChecklistOpen(true)}>
                    <Share2 className="h-3.5 w-3.5" />Share via Communication
                  </OutlineBtn>
                </div>
              </div>
              <h3 className="text-base font-bold mb-1" style={{ color: G.primary }}>{activeDefault.filing}</h3>
              <p className="text-xs mb-4" style={{ color: G.secondary }}>
                Master statutory registration checklist — mandatory documents for this category.
              </p>
              <div className="rounded-xl overflow-hidden" style={{ border: `1px solid ${G.border}` }}>
                <table className="w-full text-sm">
                  <thead>
                    <tr style={{ background: G.canvas, color: G.secondary }}>
                      <th className="text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2">Document</th>
                      <th className="text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2">Required</th>
                    </tr>
                  </thead>
                  <tbody>
                    {activeDefault.items.map(it => (
                      <tr key={it.name} style={{ borderTop: `1px solid ${G.border}` }}>
                        <td className="px-4 py-2.5">{it.name}</td>
                        <td className="px-4 py-2.5"><StatusPill label="Mandatory" tone="muted" /></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </>
          )}
        </div>
      )}

      {shareChecklistOpen && activeDefault && (
        <SendToClientDialog
          title="Share checklist via Communication"
          note={`Sends the “${activeDefault.filing}” document list (${activeDefault.items.length} items) to the customer thread.`}
          prepare={async () => ({
            subject: `Document checklist — ${activeDefault.filing}`,
            content: `Please provide the following documents for ${activeDefault.filing} registration / compliance:\n\n${activeDefault.items.map(it => `• ${it.name}`).join('\n')}`,
          })}
          onClose={() => setShareChecklistOpen(false)}
        />
      )}

      {cat === 'custom' && (
        <div className="flex-1 min-h-0 flex flex-col">
          <div className="flex items-center justify-end gap-3 px-4 py-2 flex-wrap shrink-0"
            style={{ borderBottom: `1px solid ${G.border}` }}>
            <DarkBtn className="!text-xs !py-1.5" onClick={() => setFormOpen(true)}><Plus className="h-3.5 w-3.5" />Add a checklist</DarkBtn>
          </div>
          {customLists.length === 0 ? (
            <DocEmpty
              title="No customized checklists"
              hint="Use Add a checklist to create title, sub-heads, options, and assignees."
            />
          ) : (
            <DocSplit
              sidebar={customLists.map(cl => {
                const { total, done } = progress(cl)
                return (
                  <DocNavItem
                    key={cl.id}
                    active={(openCustom ?? customLists[0]?.id) === cl.id}
                    title={cl.title}
                    sub={cl.assignees.length
                      ? `From ${cl.created_by_name} · To ${cl.assignees.map(a => a.name).join(', ')}`
                      : `From ${cl.created_by_name}`}
                    meta={`${done}/${total} done`}
                    onClick={() => setOpenCustom(cl.id)}
                  />
                )
              })}
            >
              {!activeCustom ? null : (
                <>
                  <div className="flex items-start justify-between mb-4 gap-3">
                    <div>
                      <h3 className="text-base font-bold" style={{ color: G.primary }}>{activeCustom.title}</h3>
                      <p className="text-xs mt-1" style={{ color: G.secondary }}>
                        Created by {activeCustom.created_by_name}
                        {activeCustom.assignees.length ? ` · Assigned to ${activeCustom.assignees.map(a => a.name).join(', ')}` : ''}
                      </p>
                    </div>
                    {user && activeCustom.created_by_id === user.id && (
                      <button type="button" className="text-xs font-semibold" style={{ color: '#B42318' }}
                        onClick={() => { if (confirm('Remove this checklist?')) remove.mutate(activeCustom.id) }}>
                        <Trash2 className="h-3.5 w-3.5 inline mr-1" />Remove
                      </button>
                    )}
                  </div>
                  {activeCustom.sub_heads.map(sub => (
                    <div key={sub.id} className="mb-5 rounded-xl p-4" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                      <p className="text-[11px] font-bold uppercase tracking-wide mb-2" style={{ color: G.secondary }}>{sub.title}</p>
                      <ul className="space-y-2">
                        {sub.items.map(it => (
                          <li key={it.id}>
                            <label className="flex items-center gap-2.5 text-sm cursor-pointer">
                              <input type="checkbox" checked={it.done}
                                onChange={() => tick.mutate({ list: activeCustom.id, item: it.id })} />
                              <span style={{ color: G.primary, textDecoration: it.done ? 'line-through' : undefined }}>{it.label}</span>
                            </label>
                          </li>
                        ))}
                      </ul>
                    </div>
                  ))}
                </>
              )}
            </DocSplit>
          )}
        </div>
      )}

      {cat === 'workitem' && (
        <DocSplit
          sidebar={workItems.map(w => (
            <DocNavItem
              key={w.id}
              active={activeWorkId === w.id}
              title={w.title}
              sub={w.client}
              meta={w.pending_docs ? `${w.pending_docs} pending from client` : 'All items received'}
              onClick={() => setOpenWork(w.id)}
            />
          ))}
        >
          {!activeWork ? <DocEmpty title="No work is waiting for papers" /> : (
            <>
              <div className="flex items-start justify-between gap-3 mb-4">
                <div>
                  <h3 className="text-base font-bold" style={{ color: G.primary }}>{activeWork.title}</h3>
                  <p className="text-xs mt-0.5" style={{ color: G.secondary }}>{activeWork.client}</p>
                </div>
                {activeWork.client_id && activeWork.documents.some(d => !d.received) && (
                  <DarkBtn className="!text-xs !py-1.5" onClick={() => once(() => requestMissing(activeWork))}>
                    <Send className="h-3.5 w-3.5" />Request
                  </DarkBtn>
                )}
              </div>
              <div className="rounded-xl overflow-hidden" style={{ border: `1px solid ${G.border}` }}>
                <table className="w-full text-sm">
                  <thead>
                    <tr style={{ background: G.canvas, color: G.secondary }}>
                      <th className="text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2">Work item document</th>
                      <th className="text-left text-[10px] font-bold uppercase tracking-wider px-4 py-2">Status</th>
                    </tr>
                  </thead>
                  <tbody>
                    {activeWork.documents.map(it => (
                      <tr key={it.id} style={{ borderTop: `1px solid ${G.border}` }}>
                        <td className="px-4 py-2.5">{it.name}</td>
                        <td className="px-4 py-2.5">
                          <StatusPill label={it.received ? 'Received' : 'Not received'} tone={it.received ? 'ok' : 'warn'} />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              {activeWork.documents.every(d => d.received) && (
                <p className="text-xs mt-3" style={{ color: G.secondary }}>Nothing to request — all work-item papers are in.</p>
              )}
            </>
          )}
        </DocSplit>
      )}

      {formOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4" style={{ background: 'rgba(43,47,51,0.4)' }}
          onClick={e => { if (e.target === e.currentTarget) resetForm() }}>
          <div className="w-full max-w-2xl max-h-[90dvh] overflow-y-auto rounded-2xl bg-white p-5" style={{ border: `1px solid ${G.border}` }}>
            <h3 className="text-sm font-bold mb-1" style={{ color: G.primary }}>New custom checklist</h3>
            <p className="text-xs mb-4" style={{ color: G.secondary }}>
              {user?.role === 'article'
                ? 'You can assign this to a CA Admin. Article-to-article assignment is not allowed.'
                : 'Assign to Article students. They will see it under Customized checklists.'}
            </p>
            <label className="block text-xs font-semibold mb-1" style={{ color: G.secondary }}>Title</label>
            <input value={title} onChange={e => setTitle(e.target.value)} placeholder="e.g. Client onboarding pack"
              className="w-full rounded-xl px-3 py-2 text-sm mb-4 outline-none" style={{ border: `1px solid ${G.border}` }} />

            <p className="text-xs font-semibold mb-2" style={{ color: G.secondary }}>Assign to</p>
            {assignable.length === 0 ? (
              <p className="text-xs mb-4" style={{ color: G.secondary }}>No eligible assignees for your role.</p>
            ) : (
              <div className="rounded-xl p-3 mb-4 space-y-2" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                {assignable.map(u => (
                  <label key={u.id} className="flex items-center gap-2 text-sm cursor-pointer">
                    <input type="checkbox" checked={assigneeIds.includes(u.id)} onChange={() => toggleAssignee(u.id)} />
                    <span style={{ color: G.primary }}>{u.name}</span>
                    <span className="text-[10px] font-semibold uppercase" style={{ color: G.secondary }}>
                      {u.role}
                    </span>
                  </label>
                ))}
              </div>
            )}

            {subs.map((sub, si) => (
              <div key={sub.id} className="rounded-xl p-3 mb-3" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
                <div className="flex items-center justify-between mb-2">
                  <label className="text-xs font-semibold" style={{ color: G.secondary }}>Sub-head {si + 1}</label>
                  {subs.length > 1 && (
                    <button type="button" className="text-[11px] font-semibold" style={{ color: '#B42318' }}
                      onClick={() => setSubs(s => s.filter(x => x.id !== sub.id))}>Remove sub-head</button>
                  )}
                </div>
                <input value={sub.title} placeholder="e.g. KYC"
                  onChange={e => setSubs(s => s.map(x => x.id === sub.id ? { ...x, title: e.target.value } : x))}
                  className="w-full rounded-xl px-3 py-2 text-sm mb-2 outline-none" style={{ border: `1px solid ${G.border}`, background: G.white }} />
                {sub.items.map(it => (
                  <input key={it.id} value={it.label} placeholder="Checklist option"
                    onChange={e => setSubs(s => s.map(x => x.id !== sub.id ? x : {
                      ...x, items: x.items.map(i => i.id === it.id ? { ...i, label: e.target.value } : i),
                    }))}
                    className="w-full rounded-xl px-3 py-2 text-sm mb-1.5 outline-none" style={{ border: `1px solid ${G.border}`, background: G.white }} />
                ))}
                <button type="button" className="text-xs font-semibold mt-1" style={{ color: G.brand }}
                  onClick={() => setSubs(s => s.map(x => x.id !== sub.id ? x : {
                    ...x, items: [...x.items, { id: uid(), label: '' }],
                  }))}>+ Add option</button>
              </div>
            ))}
            <button type="button" className="text-xs font-semibold mb-4" style={{ color: G.brand }}
              onClick={() => setSubs(s => [...s, emptySub()])}>+ Add sub-head</button>
            <div className="flex gap-2">
              <OutlineBtn onClick={resetForm}>Cancel</OutlineBtn>
              <DarkBtn onClick={saveCustom} disabled={add.isPending}>Save checklist</DarkBtn>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
