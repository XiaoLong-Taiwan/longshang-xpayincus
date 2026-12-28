import { nextTick, type ObjectDirective } from 'vue'

const dialogs: HTMLElement[] = []
const openers = new WeakMap<HTMLElement, HTMLElement>()
const selector = 'a[href],button,input:not([type="hidden"]),select,textarea,[tabindex],[contenteditable="true"]'

function controls(dialog: HTMLElement) {
  return Array.from(dialog.querySelectorAll<HTMLElement>(selector))
    .filter(el => el.tabIndex >= 0 && !el.matches(':disabled') && !el.closest('[inert]') &&
      el.getClientRects().length > 0 && getComputedStyle(el).visibility !== 'hidden')
}

function topDialog() {
  for (let index = dialogs.length - 1; index >= 0; index--) {
    if (dialogs[index].isConnected) return dialogs[index]
  }
}

function containTab(event: KeyboardEvent) {
  if (event.key !== 'Tab' || event.defaultPrevented) return
  const dialog = topDialog()
  if (!dialog) return
  const elements = controls(dialog)
  const focused = document.activeElement
  if (!elements.length || !elements.includes(focused as HTMLElement) ||
      focused === (event.shiftKey ? elements[0] : elements.at(-1))) {
    event.preventDefault()
    const target = event.shiftKey ? elements.at(-1) : elements[0]
    ;(target ?? dialog).focus()
  }
}

const isolated = new Set<HTMLElement>()
let headingNumber = 0

// Track only nodes we disabled. A nested dialog may live in a different Teleport.
function syncBackground() {
  for (const sibling of isolated) sibling.inert = false
  isolated.clear()
  const top = topDialog()
  if (!top || top.id === 'console-side-nav') return
  const layer = top.closest<HTMLElement>('.modal-overlay, .fixed.inset-0') ?? top
  if (layer.parentElement !== document.body) return
  for (const element of document.body.children) {
    if (!(element instanceof HTMLElement) || element === layer || element.inert ||
        element.matches('script,style,link,[role="status"],[role="alert"],dialog')) continue
    element.inert = true
    isolated.add(element)
  }
}

// Some legacy forms have separate close, backdrop and cancel handlers. Keep
// dismissal and repeated submission disabled for the lifetime of a write.
function blockPending(event: Event) {
  const top = topDialog()
  if (!top || top.getAttribute('aria-busy') !== 'true') return
  if (event instanceof KeyboardEvent && event.key !== 'Escape') return
  if (event instanceof MouseEvent && event.target instanceof Element && top.contains(event.target)
      && !event.target.closest('button, a, [role="button"]')) return
  event.preventDefault()
  event.stopImmediatePropagation()
}

function nameDialog(el: HTMLElement) {
  if (el.hasAttribute('aria-labelledby') || el.hasAttribute('aria-label')) return
  const heading = el.querySelector<HTMLElement>('h1,h2,h3,h4,[role="heading"]')
  if (!heading) return
  if (!heading.id) heading.id = 'dialog-heading-' + ++headingNumber
  el.setAttribute('aria-labelledby', heading.id)
}

function open(el: HTMLElement) {
  if (dialogs.includes(el)) return
  if (document.activeElement instanceof HTMLElement) openers.set(el, document.activeElement)
  if (!el.hasAttribute('role')) el.setAttribute('role', 'dialog')
  el.setAttribute('aria-modal', 'true')
  if (!el.hasAttribute('tabindex')) el.tabIndex = -1
  dialogs.push(el)
  nameDialog(el)
  syncBackground()
  for (const event of ['click', 'submit', 'keydown']) document.addEventListener(event, blockPending, true)
  document.addEventListener('keydown', containTab)
  void nextTick(() => {
    if (topDialog() !== el || el.contains(document.activeElement)) return
    const fields = controls(el)
    const initial = fields.find(field => field.hasAttribute('autofocus')) ?? fields[0] ?? el
    initial.focus({ preventScroll: true })
  })
}

function close(el: HTMLElement) {
  if (!dialogs.includes(el)) return
  const top = topDialog() === el
  const index = dialogs.indexOf(el)
  if (index >= 0) dialogs.splice(index, 1)
  syncBackground()
  if (!dialogs.length) {
    document.removeEventListener('keydown', containTab)
    for (const event of ['click', 'submit', 'keydown']) document.removeEventListener(event, blockPending, true)
  }
  const opener = openers.get(el)
  if (top && opener?.isConnected && (!topDialog() || topDialog()?.contains(opener))) {
    opener.focus({ preventScroll: true })
  }
  openers.delete(el)
}

export const dialogFocus: ObjectDirective<HTMLElement, boolean | undefined> = {
  mounted(el, binding) {
    if (binding.value !== false) open(el)
  },
  updated(el, { value, oldValue }) {
    if (value === oldValue) return
    if (value === false) {
      close(el)
      // A responsive drawer reverts to a normal complementary landmark.
      el.removeAttribute('role')
      el.removeAttribute('aria-modal')
      el.removeAttribute('tabindex')
    } else open(el)
  },
  beforeUnmount: close
}
