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

// Mount on a v-if dialog. The caller handles Escape so pending actions can block closing.
function open(el: HTMLElement) {
  if (dialogs.includes(el)) return
  if (document.activeElement instanceof HTMLElement) openers.set(el, document.activeElement)
  if (!el.hasAttribute('role')) el.setAttribute('role', 'dialog')
  el.setAttribute('aria-modal', 'true')
  if (!el.hasAttribute('tabindex')) el.tabIndex = -1
  dialogs.push(el)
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
  if (!dialogs.length) document.removeEventListener('keydown', containTab)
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
