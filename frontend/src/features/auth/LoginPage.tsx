import { useForm } from 'react-hook-form'
import { errorText } from '@/shared/api/documents'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { useNavigate } from 'react-router-dom'
import { useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { Shield, UserCog, GraduationCap, LogIn, Copy, Building2 } from 'lucide-react'
import { Input } from '@/shared/components/Input'
import { Button } from '@/shared/components/Button'
import { Card } from '@/shared/components/Card'
import { authApi, type LoginAnswer, type SetupKey } from '@/shared/api/auth'
import { CodeInput, codeReady, RecoveryCodes, SetupKeyPanel } from './TwoStep'
import { useAuthStore } from '@/shared/hooks/useAuthStore'
import { useState } from 'react'

const schema = z.object({
  email: z.string().email('Enter a valid email'),
  password: z.string().min(1, 'Password is required'),
})
type FormData = z.infer<typeof schema>

interface DemoUser {
  role: string
  name: string
  email: string
  password: string
  icon: React.ElementType
  color: string
  description: string
}

/** Sample logins. They are left out of the version you publish. */
const DEMO_USERS: DemoUser[] = !import.meta.env.DEV ? [] : [
  {
    role: 'Super Admin',
    name: 'Arjun Mehta',
    email: 'superadmin@auditlens.demo',
    password: 'super@123',
    icon: Shield,
    color: 'bg-neutral-50 text-neutral-800 border-neutral-200',
    description: 'Full access — clients, users, settings',
  },
  {
    role: 'Admin (CA)',
    name: 'Priya Sharma',
    email: 'admin@auditlens.demo',
    password: 'admin@123',
    icon: UserCog,
    color: 'bg-primary-50 text-primary-700 border-primary-100',
    description: 'Manage tasks, filings, team',
  },
  {
    role: 'Article',
    name: 'Rohan Verma',
    email: 'article@auditlens.demo',
    password: 'article@123',
    icon: GraduationCap,
    color: 'bg-neutral-50 text-neutral-700 border-neutral-200',
    description: 'Assigned tasks & client filings',
  },
  {
    role: 'Client',
    name: 'Rahul Desai',
    email: 'client@auditlens.demo',
    password: 'client@123',
    icon: Building2,
    color: 'bg-emerald-50 text-emerald-800 border-emerald-100',
    description: 'Sunrise Textiles — filings, messages, documents',
  },
]

export function LoginPage() {
  const navigate = useNavigate()
  const qc = useQueryClient()
  const setAuth = useAuthStore((s) => s.setAuth)
  const [copiedEmail, setCopiedEmail] = useState<string | null>(null)

  const { register, handleSubmit, setValue, formState: { errors, isSubmitting } } = useForm<FormData>({
    resolver: zodResolver(schema),
  })

  // two-step login (A3): after the password, either the code or (first time, for roles that need it) the set-up
  const [step, setStep] = useState<{ kind: 'verify' | 'setup'; token: string; setup?: SetupKey } | null>(null)
  const [code, setCode] = useState('')
  const [busy, setBusy] = useState(false)
  const [saved, setSaved] = useState<{ token: string; codes: string[] } | null>(null)

  const answer = async (a: LoginAnswer) => {
    if ('mfa' in a) {
      setCode('')
      if (a.mfa === 'setup') {
        const setup = (await authApi.loginSetup(a.mfa_token)).data
        setStep({ kind: 'setup', token: a.mfa_token, setup })
      } else setStep({ kind: 'verify', token: a.mfa_token })
      return
    }
    if (a.recovery_codes) { setSaved({ token: a.access_token, codes: a.recovery_codes }); setStep(null); return }  // shown once, before going on
    if (a.notice) toast.warning(a.notice)
    await finish(a.access_token)
  }

  const sendCode = async () => {
    if (!step || !codeReady(code, step.kind === 'verify')) return
    setBusy(true)
    try {
      await answer((step.kind === 'verify' ? await authApi.loginCode(step.token, code.trim()) : await authApi.loginSetupConfirm(step.token, code.trim())).data)
    } catch (err) {
      toast.error(errorText(err))
      if ((err as { response?: { status?: number; data?: { detail?: string } } })?.response?.data?.detail?.includes('took too long')) setStep(null)
    } finally { setBusy(false) }
  }

  const onSubmit = async (data: FormData) => {
    try {
      await answer((await authApi.login(data.email, data.password)).data)
    } catch (err) {
      toast.error(errorText(err))
    }
  }

  const finish = async (token: string) => {
    try {
      localStorage.setItem('access_token', token)
      const userRes = await authApi.me()
      qc.clear() // nothing loaded for the previous person may be shown to this one
      setAuth(userRes.data, token)
      const home = userRes.data.role === 'client' && userRes.data.client_id
        ? `/clients/${userRes.data.client_id}`
        : '/'
      navigate(home, { replace: true })
      toast.success(`Welcome, ${userRes.data.full_name}!`)
    } catch (err) {
      toast.error(errorText(err))
    }
  }

  const fillCredentials = (user: DemoUser) => {
    setValue('email', user.email, { shouldValidate: true })
    setValue('password', user.password, { shouldValidate: true })
    toast.info(`Filled credentials for ${user.name}`)
  }

  const copyToClipboard = async (text: string, label: string) => {
    await navigator.clipboard.writeText(text)
    setCopiedEmail(label)
    setTimeout(() => setCopiedEmail(null), 2000)
  }

  if (saved) return (
    <Card>
      <h2 className="mb-3 text-xl font-semibold text-neutral-900">Two-step login is on</h2>
      <RecoveryCodes codes={saved.codes} />
      <Button className="mt-4 w-full" onClick={() => finish(saved.token)}>I have saved them — continue</Button>
    </Card>
  )

  if (step) return (
    <Card>
      <h2 className="mb-1 text-xl font-semibold text-neutral-900">{step.kind === 'setup' ? 'Set up two-step login' : 'Enter your code'}</h2>
      <p className="mb-4 text-sm text-neutral-500">
        {step.kind === 'setup'
          ? 'Your role needs a second step at every sign-in: a 6-digit code from an app on your phone. This takes one minute.'
          : 'Open your authenticator app and enter the 6-digit code for AuditLens.'}
      </p>
      <form onSubmit={e => { e.preventDefault(); void sendCode() }} noValidate className="space-y-4">
        {step.setup && <SetupKeyPanel setup={step.setup} />}
        <CodeInput value={code} onChange={setCode} recovery={step.kind === 'verify'} />
        <Button type="submit" className="w-full" loading={busy} disabled={!codeReady(code, step.kind === 'verify')}>
          {step.kind === 'setup' ? 'Confirm and sign in' : 'Sign in'}
        </Button>
        <button type="button" className="w-full text-center text-xs text-neutral-500 underline" onClick={() => { setStep(null); setCode('') }}>Back to password</button>
      </form>
    </Card>
  )

  return (
    <div className="space-y-4">
      {/* Login card */}
      <Card>
        <h2 className="mb-5 text-xl font-semibold text-neutral-900">Sign in to AuditLens</h2>
        <form onSubmit={handleSubmit(onSubmit)} noValidate className="space-y-4">
          <Input
            label="Email"
            type="email"
            autoComplete="email"
            placeholder="you@firm.com"
            error={errors.email?.message}
            {...register('email')}
          />
          <Input
            label="Password"
            type="password"
            autoComplete="current-password"
            placeholder="••••••••"
            error={errors.password?.message}
            {...register('password')}
          />
          <Button type="submit" className="w-full" loading={isSubmitting}>
            <LogIn className="h-4 w-4" aria-hidden />
            Sign in
          </Button>
        </form>
      </Card>

      {DEMO_USERS.length > 0 && <Card padding="sm">
        <div className="flex items-center justify-between mb-3">
          <div>
            <p className="text-sm font-semibold text-neutral-800">Sample accounts</p>
            <p className="text-xs text-neutral-500">One click to fill credentials</p>
          </div>
        </div>

          <div className="space-y-2">
            {DEMO_USERS.map((user) => {
              const Icon = user.icon
              return (
                <div
                  key={user.email}
                  className={`flex items-center gap-3 rounded-lg border p-3 ${user.color} cursor-pointer hover:opacity-90 transition-opacity`}
                  onClick={() => fillCredentials(user)}
                  role="button"
                  tabIndex={0}
                  onKeyDown={(e) => e.key === 'Enter' && fillCredentials(user)}
                  aria-label={`Fill credentials for ${user.name} (${user.role})`}
                >
                  <div className="flex h-9 w-9 items-center justify-center rounded-lg bg-white shrink-0">
                    <Icon className="h-4 w-4" aria-hidden />
                  </div>
                  <div className="min-w-0 flex-1">
                    <div className="flex items-center gap-1.5">
                      <p className="text-xs font-semibold">{user.role}</p>
                      <span className="text-xs opacity-60">·</span>
                      <p className="text-xs opacity-75">{user.name}</p>
                    </div>
                    <p className="text-xs opacity-60 font-financial truncate">{user.email}</p>
                    <p className="text-xs opacity-50 mt-0.5">{user.description}</p>
                  </div>
                  <button
                    type="button"
                    onClick={(e) => { e.stopPropagation(); copyToClipboard(user.password, user.email) }}
                    className="ml-auto shrink-0 rounded p-1 hover:bg-white/40 transition-colors"
                    aria-label={`Copy password for ${user.name}`}
                    title="Copy password"
                  >
                    {copiedEmail === user.email ? (
                      <span className="text-[10px] font-medium">Copied!</span>
                    ) : (
                      <Copy className="h-3.5 w-3.5 opacity-50" aria-hidden />
                    )}
                  </button>
                </div>
              )
            })}

            <p className="text-center text-xs text-neutral-400 pt-1">
              Click a card to auto-fill ↑ then press Sign in
            </p>
          </div>
      </Card>}
    </div>
  )
}
