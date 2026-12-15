import type { LucideIcon } from 'lucide-react'
import { Search } from 'lucide-react'
import type { ReactNode, SelectHTMLAttributes } from 'react'
import { G } from '@/shared/components/GrayKpi'
import { cn } from '@/shared/components/cn'

export function DocPrimaryTabs<T extends string>({
  tabs, active, onChange,
}: {
  tabs: { id: T; label: string; icon: LucideIcon; count?: number }[]
  active: T
  onChange: (id: T) => void
}) {
  return (
    <nav className="flex overflow-x-auto no-scrollbar shrink-0 px-2" style={{ borderBottom: `1px solid ${G.border}` }}>
      {tabs.map(t => {
        const on = active === t.id
        return (
          <button
            key={t.id}
            type="button"
            onClick={() => onChange(t.id)}
            className="relative flex items-center gap-2 px-3.5 py-2.5 text-[13px] font-semibold whitespace-nowrap shrink-0"
            style={{ color: on ? G.brand : G.secondary }}
          >
            <t.icon className="h-4 w-4" />
            {t.label}
            {t.count != null && (
              <span className="text-[10px] font-bold px-1.5 py-0.5 rounded-full tabular-nums"
                style={{
                  background: on ? G.brandSoft : G.canvas,
                  color: on ? G.brand : G.secondary,
                }}>{t.count}</span>
            )}
            {on && (
              <span className="absolute left-2 right-2 bottom-0 h-[2.5px] rounded-full" style={{ background: G.brand }} />
            )}
          </button>
        )
      })}
    </nav>
  )
}

export function DocSubTabs<T extends string>({
  tabs, active, onChange,
}: {
  tabs: { id: T; label: string; icon?: LucideIcon }[]
  active: T
  onChange: (id: T) => void
}) {
  return (
    <div className="flex items-center gap-1 px-3 py-2 overflow-x-auto no-scrollbar shrink-0"
      style={{ background: G.canvas, borderBottom: `1px solid ${G.border}` }}>
      {tabs.map(t => {
        const on = active === t.id
        return (
          <button
            key={t.id}
            type="button"
            onClick={() => onChange(t.id)}
            className="inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold whitespace-nowrap"
            style={on
              ? { background: G.white, color: G.primary, border: `1px solid ${G.border}`, boxShadow: '0 1px 2px rgba(43,47,51,0.05)' }
              : { background: 'transparent', color: G.secondary, border: '1px solid transparent' }}
          >
            {t.icon && <t.icon className="h-3.5 w-3.5" />}
            {t.label}
          </button>
        )
      })}
    </div>
  )
}

export function DocSegTabs<T extends string>({
  tabs, active, onChange,
}: {
  tabs: { id: T; label: string }[]
  active: T
  onChange: (id: T) => void
}) {
  return (
    <div className="inline-flex rounded-lg p-0.5" style={{ background: G.canvas, border: `1px solid ${G.border}` }}>
      {tabs.map(t => {
        const on = active === t.id
        return (
          <button key={t.id} type="button" onClick={() => onChange(t.id)}
            className="rounded-md px-3 py-1 text-[11px] font-semibold"
            style={on ? { background: G.white, color: G.primary, boxShadow: '0 1px 2px rgba(43,47,51,0.06)' } : { color: G.secondary }}>
            {t.label}
          </button>
        )
      })}
    </div>
  )
}

export function DocSelect(props: SelectHTMLAttributes<HTMLSelectElement>) {
  return (
    <select
      {...props}
      className={cn('rounded-lg px-2.5 py-1.5 text-xs outline-none', props.className)}
      style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary, ...props.style }}
    />
  )
}

export function DocSearch({ value, onChange, placeholder }: { value: string; onChange: (v: string) => void; placeholder: string }) {
  return (
    <div className="relative min-w-[180px] flex-1 max-w-xs">
      <Search className="absolute left-2.5 top-1/2 -translate-y-1/2 h-3.5 w-3.5 pointer-events-none" style={{ color: G.icon }} />
      <input
        type="search"
        value={value}
        onChange={e => onChange(e.target.value)}
        placeholder={placeholder}
        className="w-full rounded-lg pl-8 pr-3 py-1.5 text-xs outline-none"
        style={{ background: G.white, border: `1px solid ${G.border}`, color: G.primary }}
      />
    </div>
  )
}

export function DocEmpty({ title, hint }: { title: string; hint?: string }) {
  return (
    <div className="flex-1 min-h-0 flex flex-col items-center justify-center py-16 px-6 text-center">
      <p className="text-sm font-semibold" style={{ color: G.primary }}>{title}</p>
      {hint && <p className="text-xs mt-1 max-w-sm" style={{ color: G.secondary }}>{hint}</p>}
    </div>
  )
}

export function DocSplit({
  sidebar, children,
}: { sidebar: ReactNode; children: ReactNode }) {
  return (
    <div className="flex flex-col md:flex-row flex-1 min-h-0">
      <aside className="w-full md:w-[260px] lg:w-[280px] shrink-0 overflow-y-auto max-h-44 md:max-h-none"
        style={{ borderRight: `1px solid ${G.border}`, borderBottom: `1px solid ${G.border}`, background: G.canvas }}>
        {sidebar}
      </aside>
      <section className="flex-1 min-w-0 overflow-y-auto p-5">{children}</section>
    </div>
  )
}

export function DocNavItem({
  active, title, sub, meta, onClick,
}: { active: boolean; title: string; sub?: string; meta?: string; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="w-full text-left px-4 py-3 transition-colors"
      style={{
        background: active ? G.white : 'transparent',
        borderLeft: `3px solid ${active ? G.brand : 'transparent'}`,
        boxShadow: active ? `inset 0 -1px 0 ${G.border}` : undefined,
      }}
      onMouseEnter={e => { if (!active) e.currentTarget.style.background = 'color-mix(in srgb, var(--color-surface) 70%, transparent)' }}
      onMouseLeave={e => { if (!active) e.currentTarget.style.background = 'transparent' }}
    >
      <p className="text-[13px] font-semibold leading-snug" style={{ color: G.primary }}>{title}</p>
      {sub && <p className="text-[11px] mt-0.5 leading-snug" style={{ color: G.secondary }}>{sub}</p>}
      {meta && <p className="text-[11px] mt-1 font-medium" style={{ color: G.icon }}>{meta}</p>}
    </button>
  )
}

export function StatusPill({ label, tone }: { label: string; tone: 'ok' | 'warn' | 'muted' }) {
  const map = {
    ok: { bg: '#EEF6F1', color: '#24553E' },
    warn: { bg: '#F8F1E4', color: '#92400E' },
    muted: { bg: G.canvas, color: G.secondary },
  }[tone]
  return (
    <span className="text-[10px] font-bold px-2 py-0.5 rounded-full whitespace-nowrap"
      style={{ background: map.bg, color: map.color }}>{label}</span>
  )
}
