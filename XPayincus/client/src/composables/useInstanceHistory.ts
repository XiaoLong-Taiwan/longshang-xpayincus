import { ref } from 'vue'

// Store identifiers only. Names and links always come from the current authorized list.
function readIds(account: number | undefined, kind: 'pins' | 'recent'): number[] {
  if (!account) return []
  try {
    const ids: unknown = JSON.parse(localStorage.getItem(`console:${account}:${kind}`) ?? '[]')
    return Array.isArray(ids) ? [...new Set<number>(ids.filter(Number.isSafeInteger))].slice(0, 10) : []
  } catch { return [] }
}

function saveIds(account: number | undefined, kind: 'pins' | 'recent', ids: number[]) {
  if (!account) return
  try { localStorage.setItem(`console:${account}:${kind}`, JSON.stringify(ids.slice(0, 10))) }
  catch { /* Private browsing may disable local preferences. */ }
}

export function rememberInstance(account: number | undefined, id: number) {
  if (!Number.isSafeInteger(id) || id < 1) return
  saveIds(account, 'recent', [id, ...readIds(account, 'recent').filter(value => value !== id)])
}

export function useInstanceHistory(account: () => number | undefined) {
  const pins = ref<number[]>([])
  const recent = ref<number[]>([])
  function reload() {
    pins.value = readIds(account(), 'pins')
    recent.value = readIds(account(), 'recent')
  }
  function pin(id: number) {
    const remaining = pins.value.filter(value => value !== id)
    pins.value = pins.value.includes(id) ? remaining : [id, ...remaining].slice(0, 10)
    saveIds(account(), 'pins', pins.value)
  }
  return { pins, recent, pin, reload }
}
