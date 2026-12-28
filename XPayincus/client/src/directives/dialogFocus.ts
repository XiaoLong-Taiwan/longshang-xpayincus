import { nextTick, type ObjectDirective } from 'vue'

const dialogs: HTMLElement[] = []
const openers = new WeakMap<HTMLElement, HTMLElement>()
const selector = 'a[href],button,input:not([type="hidden"]),select,textarea,[tabindex],[contenteditable="true"]'

function controls(dialog: HTMLElement) {
  return Array.from(dialog.querySelectorAll<HTMLElement>(selector))
    .filter(el => el.tabIndex >= 0 && !el.matches(':disabled') && !el.closest('[inert]') &&
      el.getClientRects().length > 0 && getComputedStyle(el).visibility !== 'hidden')
}

function containTab(event: KeyboardEvent) {
  if (event.key !== 'Tab' || event.defaultPrevented) return
  const dialog = dialogs.at(-1)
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

// Mount on a v-if dialog. The caller handles Escape so pending actions can block closing.
export const dialogFocus: ObjectDirective<HTMLElement> = {
  mounted(el) {
    if (document.activeElement instanceof HTMLElement) openers.set(el, document.activeElement)
    if (!el.hasAttribute('role')) el.setAttribute('role', 'dialog')
    el.setAttribute('aria-modal', 'true')
    if (!el.hasAttribute('tabindex')) el.tabIndex = -1
    dialogs.push(el)
    document.addEventListener('keydown', containTab)
    void nextTick(() => {
      if (dialogs.at(-1) !== el || el.contains(document.activeElement)) return
      const fields = controls(el)
      const initial = fields.find(field => field.hasAttribute('autofocus')) ?? fields[0] ?? el
      initial.focus({ preventScroll: true })
    })
  },
  beforeUnmount(el) {
    const top = dialogs.at(-1) === el
    const index = dialogs.indexOf(el)
    if (index >= 0) dialogs.splice(index, 1)
    if (!dialogs.length) document.removeEventListener('keydown', containTab)
    const opener = openers.get(el)
    if (top && opener?.isConnected && (!dialogs.length || dialogs.at(-1)?.contains(opener))) {
      opener.focus({ preventScroll: true })
    }
    openers.delete(el)
  }
}
