import api from './client'
import type { User } from '@/shared/types'

/** The answer to a password: either a finished login, or the next step of the two-step login (A3). */
export type LoginAnswer = { access_token: string; notice?: string; recovery_codes?: string[] } | { mfa: 'verify' | 'setup'; mfa_token: string }
export interface TwoStepState { switched_on: boolean; enabled: boolean; required: boolean; recovery_codes_left: number; enabled_at: string | null }
export interface SetupKey { secret: string; uri: string }
export interface OneTimeLink { link: string; purpose: 'activation' | 'password_reset'; expires_at: string }

export const authApi = {
  login: (email: string, password: string) => api.post<LoginAnswer>('/auth/login', { email, password }),
  loginCode: (mfa_token: string, code: string) => api.post<LoginAnswer>('/auth/login/mfa', { mfa_token, code }),
  loginSetup: (mfa_token: string) => api.post<SetupKey>('/auth/login/mfa-setup', { mfa_token }),
  loginSetupConfirm: (mfa_token: string, code: string) => api.post<LoginAnswer>('/auth/login/mfa-setup/confirm', { mfa_token, code }),
  logout: () => api.post('/auth/logout'),
  me: () => api.get<User>('/auth/me'),
  changePassword: (current_password: string, new_password: string) => api.post('/auth/change-password', { current_password, new_password }),
  // my own two-step login
  twoStep: () => api.get<TwoStepState>('/auth/mfa').then(r => r.data),
  twoStepStart: () => api.post<SetupKey>('/auth/mfa/setup').then(r => r.data),
  twoStepConfirm: (code: string) => api.post<{ recovery_codes: string[]; access_token: string }>('/auth/mfa/confirm', { code }).then(r => r.data),
  twoStepOff: (password: string, code: string) => api.post('/auth/mfa/off', { password, code }),
  newRecoveryCodes: (code: string) => api.post<{ recovery_codes: string[] }>('/auth/mfa/recovery-codes', { code }).then(r => r.data),
  // one-time links
  linkCheck: (token: string) => api.post<{ purpose: string; full_name: string; email: string; expires_at: string }>('/auth/link/check', { token }).then(r => r.data),
  linkUse: (token: string, new_password: string) => api.post('/auth/link/use', { token, new_password }),
}
