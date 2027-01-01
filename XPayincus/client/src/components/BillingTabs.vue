<script setup lang="ts" generic="T extends string">
import { nextTick, onMounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'

const props = defineProps<{ prefix: string; label: string; tabs: { key: T; label: string }[]; active: T }>()
const emit = defineEmits<{ select: [key: T] }>()
const { t } = useI18n()
const list = ref<HTMLElement>()

function reveal(focus = false) {
  const tab = list.value?.querySelector<HTMLElement>('[aria-selected="true"]')
  if (!tab || !list.value) return
  if (focus) tab.focus({ preventScroll: true })
  const box = list.value.getBoundingClientRect()
  const item = tab.getBoundingClientRect()
  if (item.left < box.left) list.value.scrollLeft += item.left - box.left
  if (item.right > box.right) list.value.scrollLeft += item.right - box.right
}

function navigate(event: KeyboardEvent) {
  const count = props.tabs.length
  const index = props.tabs.findIndex(tab => tab.key === props.active)
  const targets: Record<string, number> = { Home: 0, End: count - 1, ArrowLeft: (index + count - 1) % count, ArrowRight: (index + 1) % count }
  if (!Object.hasOwn(targets, event.key)) return
  event.preventDefault()
  emit('select', props.tabs[targets[event.key]].key)
  void nextTick(() => reveal(true))
}

onMounted(() => reveal())
watch(() => props.active, () => reveal(), { flush: 'post' })
</script>

<template>
  <div class="min-w-0 space-y-2">
    <label class="flex min-w-0 items-center gap-2 text-sm lg:hidden">
      <span class="shrink-0">{{ t('billingUX.allTabs') }}</span>
      <select class="input min-w-0 flex-1" :value="active" @change="emit('select', ($event.target as HTMLSelectElement).value as T)">
        <option v-for="tab in tabs" :key="tab.key" :value="tab.key">{{ tab.label }}</option>
      </select>
    </label>
    <div ref="list" class="flex max-w-full gap-1 overflow-x-auto rounded-md bg-themed-secondary p-1" role="tablist" :aria-label="label" @keydown="navigate">
      <button v-for="tab in tabs" :id="`${prefix}-tab-${tab.key}`" :key="tab.key" type="button" role="tab"
        :aria-controls="`${prefix}-panel-${tab.key}`" :aria-selected="active === tab.key" :tabindex="active === tab.key ? 0 : -1"
        class="min-h-8 shrink-0 whitespace-nowrap rounded-md px-2.5 py-1 text-sm font-medium transition-colors focus-visible:outline-offset-[-3px]"
        :class="active === tab.key ? 'bg-themed-surface text-themed shadow-sm' : 'text-themed-muted hover:bg-themed-hover hover:text-themed'"
        @click="emit('select', tab.key)">
        {{ tab.label }}
      </button>
    </div>
  </div>
</template>
