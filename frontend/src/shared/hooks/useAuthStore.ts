import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import type { User } from '@/shared/types'

// The API shows ids as plain numbers ("5"). A user saved in this browser before that change still has the long form
// 00000000-0000-0000-0000-000000000005; it is turned into the number when the page loads, so comparisons match at once.
const plainIds = (v: unknown): unknown =>
  typeof v === 'string' ? (/^0{8}-0{4}-0{4}-0{4}-(\d{12})$/.exec(v)?.[1].replace(/^0+(?=\d)/, '') ?? v)
    : Array.isArray(v) ? v.map(plainIds)
    : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, plainIds(x)]))
    : v

interface AuthState {
  user: User | null
  accessToken: string | null
  setAuth: (user: User, token: string) => void
  clearAuth: () => void
}

export const useAuthStore = create<AuthState>()(
  persist(
    (set) => ({
      user: null,
      accessToken: null,
      setAuth: (user, accessToken) => {
        localStorage.setItem('access_token', accessToken)
        set({ user, accessToken })
      },
      clearAuth: () => {
        localStorage.removeItem('access_token')
        set({ user: null, accessToken: null })
      },
    }),
    {
      name: 'auditlens-auth',
      partialize: (s) => ({ user: s.user }),
      merge: (saved, current) => ({ ...current, user: (plainIds((saved as Partial<AuthState> | undefined)?.user ?? null) as User | null) }),
    }
  )
)
