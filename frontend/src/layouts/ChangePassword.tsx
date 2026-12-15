import { useState } from 'react'
import { toast } from 'sonner'
import { authApi } from '@/shared/api/auth'
import { G, DarkBtn, OutlineBtn } from '@/shared/components/GrayKpi'
import { problem } from '@/shared/format'

export function ChangePassword({ onClose }: { onClose: () => void }) {
  const [v, setV] = useState({ current: '', next: '', again: '' })
  const [busy, setBusy] = useState(false)
  const error = v.next && v.next.length < 8 ? 'Use at least 8 characters.' : v.again && v.again !== v.next ? 'The two new passwords are not the same.' : ''
  async function save() {
    setBusy(true)
    try { await authApi.changePassword(v.current, v.next); toast.success('Password changed. Other devices are signed out.'); onClose() }
    catch (e) { toast.error(problem(e)) } finally { setBusy(false) }
  }
  return (
    <div className="fixed inset-0 z-[100] flex items-center justify-center p-4" style={{ background: 'rgba(43,47,51,0.45)' }} role="dialog" aria-modal="true" aria-label="Change password">
      <form className="w-full max-w-sm rounded-2xl p-5 space-y-3" style={{ background: G.white, border: `1px solid ${G.border}` }} onSubmit={e => { e.preventDefault(); void save() }}>
        <h2 className="text-base font-bold" style={{ color: G.primary }}>Change password</h2>
        {([['current', 'Current password', 'current-password'], ['next', 'New password', 'new-password'], ['again', 'New password again', 'new-password']] as const).map(([k, label, auto]) => (
          <label key={k} className="block text-xs font-semibold" style={{ color: G.secondary }}>{label}
            <input type="password" autoComplete={auto} value={v[k]} maxLength={72} onChange={e => setV(o => ({ ...o, [k]: e.target.value }))} className="mt-1 w-full rounded-xl border px-3 py-2 text-sm font-normal outline-none" style={{ borderColor: G.border, color: G.primary, background: G.white }} />
          </label>
        ))}
        {error && <p className="text-xs" style={{ color: '#B42318' }}>{error}</p>}
        <div className="flex justify-end gap-2 pt-1">
          <OutlineBtn onClick={onClose}>Cancel</OutlineBtn>
          <DarkBtn onClick={save} disabled={busy || !!error || !v.current || v.next.length < 8 || v.again !== v.next}>{busy ? 'Saving…' : 'Save'}</DarkBtn>
        </div>
      </form>
    </div>
  )
}
