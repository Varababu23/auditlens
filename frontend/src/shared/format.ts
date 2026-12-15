/** Shared ways to show numbers, dates and errors. */
export const money = (v: number | string | null | undefined) => v == null || v === '' ? '—' : Number(v).toLocaleString('en-IN', { maximumFractionDigits: 2 })
export const rupees = (v: number | string | null | undefined) => v == null || v === '' ? '—' : `₹${money(v)}`
export const day = (v: string | null | undefined) => {
  if (!v) return '—'
  const d = new Date(v.length === 10 ? `${v}T00:00` : v)
  return isNaN(d.getTime()) ? v : d.toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric' })
}
export const dayTime = (v: string | null | undefined) => v ? new Date(v).toLocaleString('en-IN', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' }) : '—'
export const words = (v: string | null | undefined) => v ? (v.charAt(0).toUpperCase() + v.slice(1)).replace(/_/g, ' ') : '—'
export const initials = (n: string | null | undefined) => (n ?? '').split(' ').map(x => x[0]).join('').slice(0, 2).toUpperCase()
export const problem = (e: any): string => {
  const d = e?.response?.data?.detail
  if (typeof d === 'string') return d
  if (Array.isArray(d) && d[0]?.msg) return `${d[0].loc?.slice(1).join(' ') ?? ''}: ${d[0].msg}`
  return 'Something went wrong. Please try again.'
}

/** Saves rows as a CSV file. Text that a spreadsheet would run as a formula is made safe first. */
export function saveCsv(name: string, head: string[], rows: (string | number | null | undefined)[][]) {
  const cell = (v: unknown) => { const t = String(v ?? ''); return `"${(/^[=+\-@\t\r]/.test(t) && isNaN(Number(t)) ? `'${t}` : t).replace(/"/g, '""')}"` }
  const url = URL.createObjectURL(new Blob(['\ufeff' + [head, ...rows].map(r => r.map(cell).join(',')).join('\r\n')], { type: 'text/csv' }))
  Object.assign(document.createElement('a'), { href: url, download: `${name}.csv` }).click()
  setTimeout(() => URL.revokeObjectURL(url), 10_000)
}
