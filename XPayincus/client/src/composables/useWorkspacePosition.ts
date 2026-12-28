import { nextTick, onUnmounted, useTemplateRef, watch } from 'vue'
import { useRouter } from 'vue-router'

// The workspace, not the document, scrolls. Index by history entry so no
// account data or search terms have to be persisted in browser storage.
export function useWorkspacePosition(account: () => number | undefined) {
  const workspace = useTemplateRef<HTMLElement>('workspace')
  const router = useRouter()
  const entries = new Map<number, { top: number; link?: string }>()
  let position = history.state?.position as number
  let cancel = () => {}
  watch(account, () => { entries.clear(); cancel() })
  const remove = router.afterEach((to, from, failure) => {
    if (failure) return
    const scroller = workspace.value
    const previous = position
    position = history.state?.position
    if (!scroller || to.path === from.path || !Number.isFinite(position)) return
    cancel()
    const focused = document.activeElement
    const link = focused instanceof HTMLAnchorElement && scroller.contains(focused)
      ? focused.getAttribute('href') || undefined : undefined
    entries.set(previous, { top: scroller.scrollTop, link })
    if (entries.size > 40) entries.delete(entries.keys().next().value!)
    const target = entries.get(position)
    // A push replaces any forward entries, including their old scroll offsets.
    if (history.state?.back === from.fullPath && position > previous && !history.state?.scroll) {
      entries.delete(position)
    }
    const saved = entries.has(position) ? target : undefined
    let observer: ResizeObserver | undefined
    let timer: number | undefined
    let cancelled = false
    const stop = () => {
      cancelled = true
      observer?.disconnect()
      window.clearTimeout(timer)
      scroller.removeEventListener('wheel', stop)
      scroller.removeEventListener('touchstart', stop)
      scroller.removeEventListener('keydown', stop)
    }
    cancel = stop
    void nextTick(() => {
      if (cancelled) return
      scroller.scrollTop = 0
      if (!saved) return
      const restore = () => {
        if (cancelled) return
        scroller.scrollTop = saved.top
        const anchor = saved.link && [...scroller.querySelectorAll('a[href]')].find(
          a => a.getAttribute('href') === saved.link && a.getClientRects().length
        )
        if (anchor instanceof HTMLElement) anchor.focus({ preventScroll: true })
        if (scroller.scrollTop >= saved.top - 1 && (!saved.link || anchor)) stop()
      }
      scroller.addEventListener('wheel', stop, { passive: true })
      scroller.addEventListener('touchstart', stop, { passive: true })
      scroller.addEventListener('keydown', stop)
      timer = window.setTimeout(stop, 5000)
      if (scroller.firstElementChild) {
        observer = new ResizeObserver(restore)
        observer.observe(scroller.firstElementChild)
      }
      restore()
    })
  })
  onUnmounted(() => { remove(); cancel() })
}
