import { useRef } from 'react'

/** A fast double click must save only once. `isPending` is too late for that: it changes after the next drawing of the screen.
 *  `done` runs only after a successful save, so typed text stays when saving fails. */
export function useOnce() {
  const busy = useRef(false)
  return async (save: () => Promise<unknown>, done?: () => void) => {
    if (busy.current) return
    busy.current = true
    try {
      await save()
      done?.()
    } catch {
      // the mutation itself shows the message
    } finally {
      busy.current = false
    }
  }
}
