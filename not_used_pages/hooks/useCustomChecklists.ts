import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import type { UserRole } from '@/shared/types'

export interface CustomCheckItem {
  id: string
  label: string
  done: boolean
}

export interface CustomSubHead {
  id: string
  title: string
  items: CustomCheckItem[]
}

export interface ChecklistAssignee {
  id: number
  name: string
  role: UserRole
}

export interface CustomChecklist {
  id: string
  title: string
  subHeads: CustomSubHead[]
  created_at: string
  createdById: number
  createdByName: string
  createdByRole: UserRole
  assignees: ChecklistAssignee[]
}

interface CustomChecklistStore {
  lists: CustomChecklist[]
  addList: (list: Omit<CustomChecklist, 'id' | 'created_at'>) => void
  toggleItem: (listId: string, subId: string, itemId: string) => void
  removeList: (listId: string) => void
}

function uid() {
  return `${Date.now()}-${Math.random().toString(36).slice(2, 7)}`
}

const SEED: CustomChecklist[] = [
  {
    id: 'cc-admin-1',
    title: 'GST monthly working pack',
    created_at: '2026-06-10T09:00:00Z',
    createdById: 2,
    createdByName: 'Priya Sharma',
    createdByRole: 'admin',
    assignees: [{ id: 3, name: 'Rohan Verma', role: 'article' }],
    subHeads: [
      {
        id: 'cc-admin-1-s1',
        title: 'Books',
        items: [
          { id: 'a1', label: 'Sales register signed', done: true },
          { id: 'a2', label: 'Purchase register signed', done: false },
        ],
      },
      {
        id: 'cc-admin-1-s2',
        title: 'Portal',
        items: [
          { id: 'a3', label: 'OTP access confirmed', done: false },
        ],
      },
    ],
  },
  {
    id: 'cc-art-1',
    title: 'Client query follow-up',
    created_at: '2026-06-12T11:00:00Z',
    createdById: 3,
    createdByName: 'Rohan Verma',
    createdByRole: 'article',
    assignees: [{ id: 2, name: 'Priya Sharma', role: 'admin' }],
    subHeads: [
      {
        id: 'cc-art-1-s1',
        title: 'Queries',
        items: [
          { id: 'b1', label: 'Pending ITC invoices from client', done: false },
          { id: 'b2', label: 'Partner review note', done: false },
        ],
      },
    ],
  },
]

export function eligibleAssignees(creatorRole: UserRole, users: { id: number; full_name: string; role: UserRole; is_active: boolean }[], creatorId: number) {
  const pool = users.filter(u => u.is_active && u.id !== creatorId)
  if (creatorRole === 'article') {
    return pool.filter(u => u.role === 'admin' || u.role === 'super_admin')
  }
  return pool.filter(u => u.role === 'article')
}

export const useCustomChecklists = create<CustomChecklistStore>()(
  persist(
    (set, get) => ({
      lists: SEED,
      addList: (list) => {
        set({
          lists: [
            {
              ...list,
              id: uid(),
              created_at: new Date().toISOString(),
            },
            ...get().lists,
          ],
        })
      },
      toggleItem: (listId, subId, itemId) => {
        set({
          lists: get().lists.map(l => l.id !== listId ? l : {
            ...l,
            subHeads: l.subHeads.map(s => s.id !== subId ? s : {
              ...s,
              items: s.items.map(i => i.id !== itemId ? i : { ...i, done: !i.done }),
            }),
          }),
        })
      },
      removeList: (listId) => set({ lists: get().lists.filter(l => l.id !== listId) }),
    }),
    {
      name: 'auditlens-custom-checklists-v2',
      partialize: s => ({ lists: s.lists }),
      merge: (persisted, current) => {
        const p = persisted as { lists?: CustomChecklist[] } | undefined
        if (!p?.lists?.length) return current
        const lists = p.lists.map(l => ({
          ...l,
          createdById: l.createdById ?? 0,
          createdByName: l.createdByName ?? 'Unknown',
          createdByRole: l.createdByRole ?? 'admin',
          assignees: l.assignees ?? [],
        }))
        return { ...current, lists }
      },
    },
  ),
)
