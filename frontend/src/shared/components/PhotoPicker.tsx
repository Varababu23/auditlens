import { useRef, useState } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { documentsApi, errorText } from '@/shared/api/documents'
import { usePhoto } from '@/shared/hooks/usePhoto'
import { G } from '@/shared/components/GrayKpi'

/** Shows and changes a person's photo or a client's logo (PNG or JPG, at most 2 MB). The old photo is kept; the newest is shown. */
export function PhotoPicker({ kind, id, name, canChange }: { kind: 'user' | 'client'; id: string; name: string; canChange: boolean }) {
  const qc = useQueryClient()
  const photo = usePhoto(kind, id)
  const input = useRef<HTMLInputElement>(null)
  const [busy, setBusy] = useState(false)
  const initials = name.split(' ').map(n => n[0]).join('').slice(0, 2).toUpperCase()

  async function pick(file?: File) {
    if (!file) return
    if (!/\.(png|jpe?g)$/i.test(file.name)) { toast.error('Choose a PNG or JPG picture.'); return }
    if (file.size > 2 * 1024 * 1024) { toast.error('The picture may be at most 2 MB.'); return }
    setBusy(true)
    try {
      await documentsApi.upload(file, kind === 'user'
        ? { owner_scope: 'staff', module: 'profile', category: 'image' }
        : { owner_scope: 'client', client_id: id, module: 'profile', category: 'image' })
      await qc.invalidateQueries({ queryKey: ['documents', 'profile'] })
      toast.success(kind === 'user' ? 'Photo saved' : 'Logo saved')
    } catch (e) {
      toast.error(errorText(e))
    } finally {
      setBusy(false)
      if (input.current) input.current.value = ''
    }
  }

  return (
    <div className="flex items-center gap-3">
      <span className="flex h-12 w-12 items-center justify-center rounded-xl overflow-hidden text-sm font-black text-white shrink-0" style={{ background: 'var(--color-sidebar)' }}>
        {photo ? <img src={photo} alt={kind === 'user' ? 'Photo' : 'Logo'} className="h-12 w-12 object-cover" /> : initials}
      </span>
      {canChange && (
        <>
          <input ref={input} type="file" accept=".png,.jpg,.jpeg" className="hidden" onChange={e => pick(e.target.files?.[0])} aria-label={kind === 'user' ? 'Choose a photo' : 'Choose a logo'} />
          <button type="button" disabled={busy} onClick={() => input.current?.click()} className="text-xs font-semibold" style={{ color: G.brand }}>
            {busy ? 'Saving…' : photo ? (kind === 'user' ? 'Change photo' : 'Change logo') : (kind === 'user' ? 'Add photo' : 'Add logo')}
          </button>
        </>
      )}
    </div>
  )
}
