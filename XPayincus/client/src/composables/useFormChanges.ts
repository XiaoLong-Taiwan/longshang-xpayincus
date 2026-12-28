import { computed, shallowRef, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router'

type FieldValue = string | number | boolean | null | undefined
type Fields = Record<string, FieldValue>
export interface FieldChange {
  key: string
  label: string
  before: FieldValue
  after: FieldValue
  hidden: boolean
}

// Each form selects its editable fields. Snapshots never leave the mounted component.
export function useFormChanges(read: () => Fields, label: (key: string) => string, hidden: string[] = []) {
  const original = shallowRef(read())
  function markSaved(values = read()) {
    original.value = values
  }

  const changes = computed<FieldChange[]>(() => {
    const current = read()
    const result: FieldChange[] = []
    for (const key of Object.keys(current)) {
      const before = original.value[key]
      const after = current[key]
      if (Object.is(before, after)) continue
      const masked = hidden.includes(key)
      result.push({ key, label: label(key), before: masked ? null : before, after: masked ? null : after, hidden: masked })
    }
    return result
  })
  return { changes, markSaved }
}

export function useConfirmDiscard(isDirty: () => boolean) {
  const { t } = useI18n()
  const confirm = () => !isDirty() || window.confirm(t('opsUX.discard'))
  onBeforeRouteLeave(confirm)
  onBeforeRouteUpdate((to, from) => {
    if (to.params.id !== from.params.id || to.query.tab !== from.query.tab) return confirm()
  })
  watch(isDirty, (dirty, _, onCleanup) => {
    if (!dirty) return
    const warn = (event: BeforeUnloadEvent) => {
      event.preventDefault()
      event.returnValue = true
    }
    window.addEventListener('beforeunload', warn)
    onCleanup(() => window.removeEventListener('beforeunload', warn))
  }, { immediate: true })
}
