<script setup lang="ts">
/**
 * 地区选择器组件
 * 用于创建实例时选择国家/地区
 */
import { computed } from 'vue'
import { Check, Globe } from 'lucide-vue-next'
import { useI18n } from 'vue-i18n'
import FlagIcon from '@/components/FlagIcon.vue'
import { getLocalizedCountryName } from '@/utils/countryDisplay'

export interface Region {
  code: string      // 国家代码，如 'hk', 'de'
  name: string      // 国家名称
  packageCount: number  // 套餐数量
  packageIds: number[]  // 该地区包含的套餐 ID 列表
}

interface Props {
  regions: Region[]
  selectedRegion: string | null  // null 表示"全部"
  loading?: boolean
  title?: string
  packageCountLabel?: string
  packageCountLabelKey?: string
}

const props = withDefaults(defineProps<Props>(), {
  loading: false,
  title: undefined,
  packageCountLabel: undefined,
  packageCountLabelKey: undefined
})

const emit = defineEmits<{
  select: [region: string | null]
}>()

const { t, locale } = useI18n()

function countPackages(region: Region): number {
  return Number.isSafeInteger(region.packageCount) && region.packageCount >= 0
    ? region.packageCount
    : region.packageIds?.length ?? 0
}

const totalPackageCount = computed(() => props.regions.reduce((sum, region) => sum + countPackages(region), 0))

// 是否选中"全部"
const isAllSelected = computed(() => props.selectedRegion === null)

// 选择地区
function selectRegion(code: string | null) {
  emit('select', code)
}

function getRegionLabel(code: string): string {
  return getLocalizedCountryName(code, locale.value, (key, fallback) => t(key, fallback))
}

function getPackageCountLabel(count: number): string {
  if (props.packageCountLabelKey) {
    return t(props.packageCountLabelKey, { count })
  }

  if (props.packageCountLabel) {
    return props.packageCountLabel.replace('{count}', String(count))
  }

  return t('instance.selector.packageCount', { count })
}
</script>

<template>
  <div class="card min-w-0 p-3 [overflow-wrap:anywhere] sm:p-5">
    <!-- 标题栏 -->
    <div class="mb-4 flex flex-wrap items-center gap-2">
      <span
        class="inline-flex h-6 w-6 shrink-0 items-center justify-center rounded-md bg-accent/10 text-xs font-semibold text-primary"
      >1</span>
      <h2 class="text-sm font-semibold text-themed">
        {{ props.title || t('instance.selector.selectRegion') }}
      </h2>
    </div>

    <!-- 加载状态 -->
    <div v-if="loading" class="flex items-center justify-center py-8">
      <svg class="h-5 w-5 animate-spin text-themed-muted" fill="none" viewBox="0 0 24 24">
        <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
        <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
      </svg>
    </div>

    <!-- 无数据 -->
    <div v-else-if="regions.length === 0" class="text-center py-8 text-themed-muted text-sm">
      {{ t('instance.selector.noRegions') }}
    </div>

    <div v-else class="region-options grid gap-2">
      <button type="button" class="region-option" :aria-pressed="isAllSelected" @click="selectRegion(null)">
        <Globe :size="16" class="shrink-0" aria-hidden="true" />
        <span class="min-w-0 flex-1">
          <span class="block text-sm font-medium">{{ t('instance.selector.allRegions') }}</span>
          <span class="block text-xs text-themed-muted">{{ getPackageCountLabel(totalPackageCount) }}</span>
        </span>
        <Check v-if="isAllSelected" :size="16" class="shrink-0 text-primary" aria-hidden="true" />
      </button>
      <button
        v-for="region in regions" :key="region.code"
        type="button" class="region-option"
        :aria-pressed="selectedRegion === region.code"
        @click="selectRegion(region.code)"
      >
        <FlagIcon :code="region.code" size="sm" class="shrink-0" />
        <span class="min-w-0 flex-1">
          <span class="block text-sm font-medium">{{ getRegionLabel(region.code) }}</span>
          <span class="block text-xs text-themed-muted">{{ getPackageCountLabel(countPackages(region)) }}</span>
        </span>
        <Check v-if="selectedRegion === region.code" :size="16" class="shrink-0 text-primary" aria-hidden="true" />
      </button>
    </div>
  </div>
</template>

<style scoped>
.region-options {
  grid-template-columns: repeat(auto-fill, minmax(min(100%, 9.5rem), 1fr));
}
.region-option {
  display: flex;
  min-width: 0;
  align-items: center;
  gap: 0.5rem;
  padding: 0.5rem 0.625rem;
  border: 1px solid var(--border);
  border-radius: var(--radius);
  text-align: start;
  transition: background-color 150ms, border-color 150ms;
}
.region-option:hover { background-color: var(--muted); }
.region-option[aria-pressed="true"] {
  border-color: var(--primary);
  background: color-mix(in srgb, var(--primary) 8%, transparent);
}
@media (max-width: 639px) {
  .region-options { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .region-option { gap: 0.375rem; padding-inline: 0.5rem; }
}
</style>
