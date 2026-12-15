import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { Copy, ShieldCheck, Smartphone } from 'lucide-react'
import { authApi, type OneTimeLink, type SetupKey } from '@/shared/api/auth'
import { G, DarkBtn, OutlineBtn } from '@/shared/components/GrayKpi'
import { problem } from '@/shared/format'

const copy = async (text: string, what: string) => { await navigator.clipboard.writeText(text); toast.success(`${what} copied`) }
const field = 'mt-1 w-full rounded-xl border px-3 py-2 text-sm font-normal outline-none'

/** A box for the 6-digit code (or a recovery code when allowed). */
export function CodeInput({ value, onChange, recovery = false, autoFocus = true }: { value: string; onChange: (v: string) => void; recovery?: boolean; autoFocus?: boolean }) {
  return (
    <label className="block text-xs font-semibold" style={{ color: G.secondary }}>
      {recovery ? '6-digit code from your app, or a recovery code' : '6-digit code from your app'}
      <input value={value} onChange={e => onChange(e.target.value)} autoFocus={autoFocus} autoComplete="one-time-code" inputMode={recovery ? 'text' : 'numeric'}
        maxLength={recovery ? 12 : 7} placeholder={recovery ? '123456 or ABCD-EFGH' : '123456'}
        className={`${field} font-mono tracking-widest text-center text-lg`} style={{ borderColor: G.border, color: G.primary, background: G.white }} />
    </label>
  )
}

export const codeReady = (v: string, recovery = false) => /^\d{6}$/.test(v.replace(/\s/g, '')) || (recovery && v.replace(/[^A-Za-z0-9]/g, '').length === 8)

/** The setup key to type into the authenticator app (no QR image: no extra library is used). */
export function SetupKeyPanel({ setup }: { setup: SetupKey }) {
  return (
    <div className="space-y-2 rounded-xl p-3 text-sm" style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.primary }}>
      <p className="flex items-center gap-2 font-semibold"><Smartphone className="h-4 w-4" /> In your authenticator app</p>
      <ol className="list-decimal space-y-1 pl-5 text-xs" style={{ color: G.secondary }}>
        <li>Open Google Authenticator, Microsoft Authenticator or a similar app.</li>
        <li>Choose <b>Add account</b> → <b>Enter a setup key</b> (type: time based).</li>
        <li>Account name: AuditLens. Key: the letters below.</li>
      </ol>
      <div className="flex items-center gap-2">
        <code className="flex-1 select-all break-all rounded-lg px-2 py-1.5 font-mono text-sm tracking-wider" style={{ background: G.white, border: `1px solid ${G.border}` }}>{setup.secret}</code>
        <button type="button" className="rounded-lg p-2" style={{ border: `1px solid ${G.border}` }} onClick={() => copy(setup.secret.replace(/ /g, ''), 'Setup key')} aria-label="Copy setup key"><Copy className="h-4 w-4" /></button>
      </div>
      <a href={setup.uri} className="inline-block text-xs font-semibold underline" style={{ color: G.primary }}>On this phone? Open in the authenticator app</a>
    </div>
  )
}

/** Recovery codes, shown once. */
export function RecoveryCodes({ codes }: { codes: string[] }) {
  return (
    <div className="space-y-2 rounded-xl p-3" style={{ background: '#FFFBEB', border: '1px solid #FDE68A' }}>
      <p className="text-sm font-semibold" style={{ color: '#92400E' }}>Save these recovery codes now</p>
      <p className="text-xs" style={{ color: '#92400E' }}>Each one works once, if you lose your phone. They are not shown again.</p>
      <div className="grid grid-cols-2 gap-1 font-mono text-sm" style={{ color: '#78350F' }}>{codes.map(c => <span key={c}>{c}</span>)}</div>
      <button type="button" className="text-xs font-semibold underline" style={{ color: '#92400E' }} onClick={() => copy(codes.join('\n'), 'Recovery codes')}>Copy all</button>
    </div>
  )
}

/** A one-time link to set a password, shown once to whoever made it. */
export function OneTimeLinkBox({ link, name, onClose }: { link: OneTimeLink; name: string; onClose?: () => void }) {
  const full = window.location.origin + link.link
  const until = new Date(link.expires_at).toLocaleString('en-IN', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' })
  return (
    <div className="space-y-2 rounded-xl p-3 text-sm" style={{ background: G.canvas, border: `1px solid ${G.border}`, color: G.primary }}>
      <p className="font-semibold">{link.purpose === 'activation' ? 'Activation link' : 'Password reset link'} for {name}</p>
      <p className="text-xs" style={{ color: G.secondary }}>Send it to {name} only. It works once, until {until}. It is not shown again; you can make a new one at any time.</p>
      <div className="flex items-center gap-2">
        <code className="flex-1 select-all break-all rounded-lg px-2 py-1.5 text-xs" style={{ background: G.white, border: `1px solid ${G.border}` }}>{full}</code>
        <button type="button" className="rounded-lg p-2" style={{ border: `1px solid ${G.border}` }} onClick={() => copy(full, 'Link')} aria-label="Copy link"><Copy className="h-4 w-4" /></button>
      </div>
      {onClose && <div className="text-right"><OutlineBtn onClick={onClose}>Done</OutlineBtn></div>}
    </div>
  )
}

/** "Two-step login" in the profile menu: switch on, new recovery codes, switch off (only where the role allows). */
export function TwoStepDialog({ onClose }: { onClose: () => void }) {
  const qc = useQueryClient()
  const { data: st } = useQuery({ queryKey: ['two-step'], queryFn: authApi.twoStep })
  const [setup, setSetup] = useState<SetupKey | null>(null)
  const [codes, setCodes] = useState<string[] | null>(null)
  const [code, setCode] = useState('')
  const [pw, setPw] = useState('')
  const [mode, setMode] = useState<'view' | 'off' | 'codes'>('view')
  const done = () => { qc.invalidateQueries({ queryKey: ['two-step'] }); setCode(''); setPw('') }
  const start = useMutation({ mutationFn: authApi.twoStepStart, onSuccess: setSetup, onError: e => toast.error(problem(e)) })
  const confirm = useMutation({
    mutationFn: () => authApi.twoStepConfirm(code),
    onSuccess: r => { localStorage.setItem('access_token', r.access_token); setCodes(r.recovery_codes); setSetup(null); done(); toast.success('Two-step login is on. Other devices are signed out.') },
    onError: e => toast.error(problem(e)),
  })
  const off = useMutation({ mutationFn: () => authApi.twoStepOff(pw, code), onSuccess: () => { done(); setMode('view'); toast.success('Two-step login is off. You are signed out everywhere.'); onClose(); window.location.href = '/login' }, onError: e => toast.error(problem(e)) })
  const renew = useMutation({ mutationFn: () => authApi.newRecoveryCodes(code), onSuccess: r => { setCodes(r.recovery_codes); setMode('view'); done() }, onError: e => toast.error(problem(e)) })
  return (
    <div className="fixed inset-0 z-[100] flex items-center justify-center p-4" style={{ background: 'rgba(43,47,51,0.45)' }} role="dialog" aria-modal="true" aria-label="Two-step login">
      <div className="w-full max-w-md space-y-3 rounded-2xl p-5" style={{ background: G.white, border: `1px solid ${G.border}` }}>
        <h2 className="flex items-center gap-2 text-base font-bold" style={{ color: G.primary }}><ShieldCheck className="h-5 w-5" /> Two-step login</h2>
        {!st ? <p className="text-sm" style={{ color: G.secondary }}>Loading…</p> : !st.switched_on ? (
          <>
            <p className="text-sm" style={{ color: G.secondary }}>Two-step login is switched off on this server for now. Signing in needs your password only.</p>
            <div className="flex justify-end"><OutlineBtn onClick={onClose}>Close</OutlineBtn></div>
          </>
        ) : (
          <>
            <p className="text-sm" style={{ color: G.secondary }}>
              {st.enabled ? `On since ${new Date(st.enabled_at!).toLocaleDateString('en-IN')}. ${st.recovery_codes_left} recovery code(s) left.`
                : 'Off. When it is on, signing in needs your password and a 6-digit code from an app on your phone.'}
              {st.required && ' It is required for your role.'}
            </p>
            {codes && <RecoveryCodes codes={codes} />}
            {!st.enabled && !setup && !codes && <DarkBtn onClick={() => start.mutate()} disabled={start.isPending}>Switch on</DarkBtn>}
            {setup && (
              <form className="space-y-3" onSubmit={e => e.preventDefault()}>{/* Enter "clicks" the first button below */}
                <SetupKeyPanel setup={setup} />
                <CodeInput value={code} onChange={setCode} />
                <DarkBtn onClick={() => confirm.mutate()} disabled={!codeReady(code) || confirm.isPending}>Confirm</DarkBtn>
              </form>
            )}
            {st.enabled && mode === 'view' && (
              <div className="flex flex-wrap gap-2">
                <OutlineBtn onClick={() => { setMode('codes'); setCodes(null) }}>New recovery codes</OutlineBtn>
                {!st.required && <OutlineBtn onClick={() => { setMode('off'); setCodes(null) }}>Switch off</OutlineBtn>}
              </div>
            )}
            {st.enabled && mode !== 'view' && (
              <form className="space-y-3" onSubmit={e => e.preventDefault()}>
                {mode === 'off' && (
                  <label className="block text-xs font-semibold" style={{ color: G.secondary }}>Your password
                    <input type="password" autoComplete="current-password" value={pw} onChange={e => setPw(e.target.value)} className={field} style={{ borderColor: G.border, color: G.primary, background: G.white }} />
                  </label>
                )}
                <CodeInput value={code} onChange={setCode} />
                <div className="flex gap-2">
                  {mode === 'off'
                    ? <DarkBtn onClick={() => off.mutate()} disabled={!pw || !codeReady(code) || off.isPending}>Switch off</DarkBtn>
                    : <DarkBtn onClick={() => renew.mutate()} disabled={!codeReady(code) || renew.isPending}>Make new codes</DarkBtn>}
                  <OutlineBtn onClick={() => { setMode('view'); setCode('') }}>Back</OutlineBtn>
                </div>
              </form>
            )}
          </>
        )}
        <div className="text-right"><OutlineBtn onClick={onClose}>Close</OutlineBtn></div>
      </div>
    </div>
  )
}
