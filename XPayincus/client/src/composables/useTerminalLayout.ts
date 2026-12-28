import { computed, ref, type Ref } from 'vue'
import { useElementSize, useMediaQuery, useWindowSize } from '@vueuse/core'

export function useTerminalLayout(area: Ref<HTMLElement | null>) {
  const { width, height } = useWindowSize({ type: 'visual' })
  const { width: available } = useElementSize(area)
  const coarse = useMediaQuery('(any-pointer: coarse)')
  const touch = computed(() => coarse.value || navigator.maxTouchPoints > 0)
  const compact = computed(() => (available.value || width.value) < 800 || height.value < 530)
  const override = ref<boolean>()
  const showAccessory = computed(() => override.value ?? (touch.value || compact.value))
  function toggleAccessory() { override.value = !showAccessory.value }
  return { compact, touch, showAccessory, toggleAccessory }
}
