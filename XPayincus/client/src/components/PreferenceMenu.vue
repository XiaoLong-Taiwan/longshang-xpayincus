<script setup lang="ts">
import { nextTick, ref, useId, type CSSProperties } from 'vue'
import { onClickOutside, useEventListener } from '@vueuse/core'
import { Check } from 'lucide-vue-next'

const props = defineProps<{
  label: string
  value: string
  options: { value: string; label: string; lang?: string; select: () => void }[]
  compact?: boolean
  align?: 'start' | 'end'
}>()
const emit = defineEmits<{ opening: [] }>()
const menuId = useId()
const root = ref<HTMLElement>()
const trigger = ref<HTMLButtonElement>()
const menu = ref<HTMLElement>()
const open = ref(false)
const placement = ref<CSSProperties>()

// Keep the menu inside narrow viewports, including landscape phones and zoom.
function positionMenu() {
  if (!root.value || !menu.value) return
  const box = root.value.getBoundingClientRect()
  const width = menu.value.offsetWidth
  const left = props.align === 'start' ? box.left : box.right - width
  const above = box.top - 16
  const below = window.innerHeight - box.bottom - 16
  const upwards = below < menu.value.scrollHeight && above > below
  placement.value = {
    left: Math.max(8, Math.min(left, window.innerWidth - width - 8)) - box.left + 'px',
    [upwards ? 'bottom' : 'top']: 'calc(100% + .375rem)',
    maxHeight: Math.max(0, upwards ? above : below) + 'px'
  }
}

function focusItem(index: number) {
  const items = menu.value?.querySelectorAll('button')
  if (items?.length) items[(index + items.length) % items.length].focus()
}

async function openPanel(index = props.options.findIndex(item => item.value === props.value)) {
  emit('opening')
  open.value = true
  await nextTick()
  positionMenu()
  await nextTick()
  if (open.value) focusItem(Math.max(index, 0))
}

function closePanel(restore = false) {
  if (!open.value) return
  open.value = false
  if (restore) trigger.value?.focus({ preventScroll: true })
}

function onFocusOut(event: FocusEvent) {
  if (event.relatedTarget instanceof Node && !root.value?.contains(event.relatedTarget)) closePanel()
}

function onEscape(event: KeyboardEvent) {
  if (!open.value) return
  event.preventDefault()
  event.stopPropagation()
  closePanel(true)
}

onClickOutside(root, () => closePanel())
useEventListener('resize', positionMenu)
defineExpose({ closePanel })
</script>

<template>
  <div ref="root" class="preference-menu" @focusout="onFocusOut" @keydown.esc="onEscape">
    <button
      ref="trigger" type="button" class="preference-trigger" :class="compact ? 'compact' : undefined"
      :aria-label="label" :title="options.find(item => item.value === value)?.label"
      :aria-expanded="open" :aria-controls="open ? menuId : undefined" aria-haspopup="menu"
      @click="open ? closePanel() : openPanel()"
      @keydown.down.prevent="openPanel(0)"
      @keydown.up.prevent="openPanel(options.length - 1)"
    >
      <slot />
    </button>
    <div
      v-if="open" :id="menuId" ref="menu" role="menu" :aria-label="label"
      class="preference-options" :style="placement"
      @keydown.home.prevent="focusItem(0)"
      @keydown.end.prevent="focusItem(-1)"
    >
      <button
        v-for="(option, index) in options" :key="option.value"
        type="button" role="menuitemradio" tabindex="-1" :aria-checked="value === option.value"
        :lang="option.lang"
        @keydown.down.prevent="focusItem(index + 1)"
        @keydown.up.prevent="focusItem(index - 1)"
        @click="closePanel(true); option.select()"
      >
        {{ option.label }}
        <Check v-if="value === option.value" :size="16" aria-hidden="true" />
      </button>
    </div>
  </div>
</template>

<style scoped>
.preference-menu { position: relative; display: inline-flex; flex-shrink: 0; color: var(--foreground); }
.preference-trigger,
.preference-options button {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  border-radius: var(--radius);
  transition: background-color .15s;
}
.preference-trigger { width: 2.25rem; height: 2.25rem; }
.preference-trigger.compact { width: 2rem; height: 2rem; }
.preference-trigger:hover,
.preference-trigger[aria-expanded=true],
.preference-options button:is(:hover, :focus) { background: var(--muted); }
.preference-options {
  position: absolute;
  z-index: 60;
  width: min(10rem, calc(100vw - 1rem));
  overflow: auto;
  overscroll-behavior: contain;
  padding: .25rem;
  background: var(--popover);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  box-shadow: 0 4px 12px rgb(0 0 0 / .12);
}
.preference-options button {
  width: 100%;
  min-height: 2rem;
  padding: .25rem .5rem;
  gap: .5rem;
  justify-content: space-between;
  font-size: .875rem;
  text-align: left;
}
@media (pointer: coarse), (max-width: 767px) {
  .preference-options button { min-height: 2.75rem; }
}
</style>
