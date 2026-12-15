import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { toast } from 'sonner'
import { KeyRound } from 'lucide-react'
import { authApi } from '@/shared/api/auth'
import { errorText } from '@/shared/api/documents'
import { Input } from '@/shared/components/Input'
import { Button } from '@/shared/components/Button'
import { Card } from '@/shared/components/Card'

/** /activate#<token>: a one-time link to set one's own password (activation or reset, A3). The token stays after "#",
 *  so it is never sent to a server log; it is read here and sent only in the request body. */
export function ActivatePage() {
  const navigate = useNavigate()
  const [token] = useState(() => window.location.hash.slice(1))
  const [who, setWho] = useState<{ purpose: string; full_name: string; email: string } | null>(null)
  const [bad, setBad] = useState('')
  const [pw, setPw] = useState({ a: '', b: '' })
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    window.history.replaceState(null, '', '/activate')  // the token leaves the address bar and the browser history
    if (!token) { setBad('This page needs the full link you received.'); return }
    authApi.linkCheck(token).then(setWho).catch(e => setBad(errorText(e)))
  }, [token])

  const error = pw.a && pw.a.length < 8 ? 'Use at least 8 characters.' : pw.b && pw.b !== pw.a ? 'The two passwords are not the same.' : ''
  const save = async () => {
    setBusy(true)
    try {
      await authApi.linkUse(token, pw.a)
      toast.success('Your password is set. Please sign in.')
      navigate('/login', { replace: true })
    } catch (e) { toast.error(errorText(e)) } finally { setBusy(false) }
  }

  return (
    <Card>
      <h2 className="mb-1 flex items-center gap-2 text-xl font-semibold text-neutral-900"><KeyRound className="h-5 w-5" />
        {who?.purpose === 'password_reset' ? 'Choose a new password' : 'Activate your account'}</h2>
      {bad && <><p className="mt-3 text-sm text-red-700">{bad}</p><Button className="mt-4 w-full" variant="secondary" onClick={() => navigate('/login')}>Go to sign in</Button></>}
      {!bad && !who && <p className="mt-3 text-sm text-neutral-500">Checking the link…</p>}
      {who && (
        <form className="mt-3 space-y-4" noValidate onSubmit={e => { e.preventDefault(); if (!error && pw.a.length >= 8 && pw.a === pw.b) void save() }}>
          <p className="text-sm text-neutral-600">For <b>{who.full_name}</b> ({who.email}). Nobody else knows this password.</p>
          <Input label="New password" type="password" autoComplete="new-password" maxLength={72} value={pw.a} onChange={e => setPw(p => ({ ...p, a: e.target.value }))} />
          <Input label="New password again" type="password" autoComplete="new-password" maxLength={72} value={pw.b} onChange={e => setPw(p => ({ ...p, b: e.target.value }))} error={error || undefined} />
          <Button type="submit" className="w-full" loading={busy} disabled={!!error || pw.a.length < 8 || pw.a !== pw.b}>Save password</Button>
        </form>
      )}
    </Card>
  )
}
