import { useQuery } from '@tanstack/react-query'
import { documentsApi } from '@/shared/api/documents'

/** The newest profile photo of a person (`user`) or logo of a client (`client`), as a short-lived link; undefined when there is none.
 *  Photos are kept in S3 under common/…/profile_images/ (module "profile"). */
export function usePhoto(kind: 'user' | 'client', id?: string | null) {
  const photos = useQuery({ queryKey: ['documents', 'profile'], queryFn: () => documentsApi.list({ module: 'profile' }), enabled: Boolean(id), staleTime: 5 * 60_000 })
  const mine = (photos.data ?? [])
    .filter(d => kind === 'user' ? d.owner_scope === 'staff' && d.owner_user_id === id : d.owner_scope === 'client' && d.client_id === id)
    .sort((a, b) => b.uploaded_at.localeCompare(a.uploaded_at))[0]
  const link = useQuery({ queryKey: ['photo-link', mine?.id], queryFn: () => documentsApi.link(mine!.id), enabled: Boolean(mine), staleTime: 4 * 60_000 })
  return link.data
}
