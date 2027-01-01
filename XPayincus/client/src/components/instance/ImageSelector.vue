<script setup lang="ts">
import { ref, computed, onMounted, onUnmounted, nextTick, useId, type CSSProperties } from 'vue'
import { useI18n } from 'vue-i18n'
import { Check, ChevronDown, Disc3 } from 'lucide-vue-next'
import DistroIcon from '@/components/icons/DistroIcon.vue'

const { t } = useI18n()

interface ImageOption {
  value: string
  label: string
  icon: string | null
}

interface Props {
  availableImages: ImageOption[]
  selectedImage: string
  imagesLoading: boolean
  stepNumber?: number  // 步骤编号，默认 3
  title?: string
  emptyMessage?: string
}

const props = withDefaults(defineProps<Props>(), {
  stepNumber: 3,
  title: undefined,
  emptyMessage: undefined
})
const emit = defineEmits<{
  'update:selectedImage': [value: string]
}>()

const isOpen = ref(false)
const searchQuery = ref('')
const buttonRef = ref<HTMLElement | null>(null)
const searchInput = ref<HTMLInputElement>()
const dropdownId = useId()
const dropdownStyle = ref<CSSProperties>()

const selectedImageData = computed(() => {
  return props.availableImages.find(img => img.value === props.selectedImage)
})

const filteredImages = computed(() => {
  if (!searchQuery.value) return props.availableImages
  const query = searchQuery.value.toLowerCase()
  return props.availableImages.filter(img =>
    img.label.toLowerCase().includes(query)
  )
})

// 按发行版分组
const groupedImages = computed(() => {
  const groups: Record<string, ImageOption[]> = {}
  for (const img of filteredImages.value) {
    const distro = img.icon || 'other'
    if (!groups[distro]) groups[distro] = []
    groups[distro].push(img)
  }
  return groups
})

function selectImage(value: string) {
  emit('update:selectedImage', value)
  closeDropdown()
}

function closeDropdown() {
  buttonRef.value?.focus({ preventScroll: true })
  isOpen.value = false
  searchQuery.value = ''
}

function toggleDropdown() {
  isOpen.value = !isOpen.value
  if (!isOpen.value) {
    searchQuery.value = ''
  } else {
    // 打开时计算下拉框位置
    updateDropdownPosition()
    void nextTick(() => {
      if (isOpen.value) searchInput.value?.focus({ preventScroll: true })
    })
  }
}

// The list is teleported. Use the visible viewport so the keyboard and
// the independently scrolling purchase form cannot hide the options.
function updateDropdownPosition() {
  if (!isOpen.value || !buttonRef.value) return
  const rect = buttonRef.value.getBoundingClientRect()
  const viewport = window.visualViewport
  const top = (viewport?.offsetTop ?? 0) + 8
  const bottom = top + (viewport?.height ?? window.innerHeight) - 16
  const below = Math.max(top, rect.bottom + 8)
  const above = Math.min(bottom, rect.top - 8)
  const openAbove = bottom - below < 340 && above - top > bottom - below
  dropdownStyle.value = {
    top: (openAbove ? above : below) + 'px',
    transform: openAbove ? 'translateY(-100%)' : undefined,
    left: rect.left + 'px',
    width: rect.width + 'px',
    maxHeight: Math.max(0, openAbove ? above - top : bottom - below) + 'px'
  }
}

// 点击外部关闭
function handleClickOutside(event: MouseEvent) {
  const target = event.target as HTMLElement
  if (!target.closest('.image-selector-container')) {
    isOpen.value = false
    searchQuery.value = ''
  }
}

// 在组件挂载时添加事件监听器
onMounted(() => {
  document.addEventListener('click', handleClickOutside)
  window.addEventListener('scroll', updateDropdownPosition, true)
  window.addEventListener('resize', updateDropdownPosition)
  window.visualViewport?.addEventListener('resize', updateDropdownPosition)
  window.visualViewport?.addEventListener('scroll', updateDropdownPosition)
})

// 在组件卸载时移除事件监听器，防止内存泄漏
onUnmounted(() => {
  document.removeEventListener('click', handleClickOutside)
  window.removeEventListener('scroll', updateDropdownPosition, true)
  window.removeEventListener('resize', updateDropdownPosition)
  window.visualViewport?.removeEventListener('resize', updateDropdownPosition)
  window.visualViewport?.removeEventListener('scroll', updateDropdownPosition)
})
</script>

<template>
  <div class="card min-w-0 p-3 [overflow-wrap:anywhere] sm:p-5">
    <div class="mb-4 flex items-center gap-2">
      <span class="inline-flex h-6 w-6 shrink-0 items-center justify-center rounded-md bg-accent/10 text-xs font-semibold text-primary">
        {{ props.stepNumber }}
      </span>
      <h2 class="text-sm font-semibold text-themed">{{ props.title || t('instance.selector.selectSystem') }}</h2>
    </div>

    <div v-if="imagesLoading" class="flex items-center justify-center py-8">
      <svg class="h-5 w-5 animate-spin text-themed-muted" fill="none" viewBox="0 0 24 24">
        <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4" />
        <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z" />
      </svg>
    </div>
    <div v-else-if="availableImages.length === 0" class="py-6 text-center text-sm text-themed-muted">
      <Disc3 :size="28" class="mx-auto mb-3" aria-hidden="true" />
      {{ props.emptyMessage || t('instance.selector.noImages') }}
    </div>

    <div v-else class="image-selector-container relative">
      <button
        ref="buttonRef" type="button"
        class="btn-secondary touch-target w-full gap-2 text-start aria-expanded:border-primary"
        :aria-expanded="isOpen" :aria-controls="dropdownId"
        @click.stop="toggleDropdown"
      >
        <DistroIcon
          v-if="selectedImageData"
          :distro="selectedImageData.icon || selectedImageData.label"
          :size="20" class="shrink-0"
        />
        <span class="min-w-0 flex-1">{{ selectedImageData?.label || props.title || t('instance.selector.selectSystem') }}</span>
        <ChevronDown :size="16" class="text-themed-muted transition-transform" :class="{ 'rotate-180': isOpen }" aria-hidden="true" />
      </button>

      <Teleport to="body">
        <div
          v-show="isOpen"
          :id="dropdownId"
          class="image-options fixed z-[9999] flex flex-col overflow-hidden rounded-md border border-themed shadow-lg"
          :style="dropdownStyle"
          @keydown.esc.stop.prevent="closeDropdown"
          @click.stop
        >
          <div class="shrink-0 border-b border-themed p-2">
            <input
              ref="searchInput" v-model="searchQuery" type="search" class="input touch-target"
              :placeholder="t('common.search')" :aria-label="t('common.search')"
            />
          </div>
          <div class="min-h-0 max-h-72 overflow-y-auto overscroll-contain px-1 pb-1">
            <template v-for="(images, distro) in groupedImages" :key="distro">
              <div class="sticky top-0 bg-[var(--popover)] px-2 py-1.5 text-xs font-medium uppercase tracking-wide text-themed-muted">
                {{ distro }}
              </div>
              <button
                v-for="img in images" :key="img.value" type="button"
                class="btn-ghost touch-target w-full gap-2 px-2 text-start aria-pressed:bg-themed-secondary"
                :aria-pressed="selectedImage === img.value" @click.stop="selectImage(img.value)"
              >
                <DistroIcon :distro="img.icon || img.label" :size="18" class="shrink-0" />
                <span class="min-w-0 flex-1">{{ img.label }}</span>
                <Check v-if="selectedImage === img.value" :size="16" class="shrink-0 text-primary" aria-hidden="true" />
              </button>
            </template>
            <div v-if="Object.keys(groupedImages).length === 0" class="px-3 py-6 text-center text-sm text-themed-muted">
              {{ t('common.noResults') }}
            </div>
          </div>
        </div>
      </Teleport>
    </div>
  </div>
</template>

<style scoped>
.image-options {
  background-color: var(--popover);
  color: var(--foreground);
  overflow-wrap: anywhere;
}
</style>
