<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { AvailableHost, Package } from '@/types/api'
import FlagIcon from '@/components/FlagIcon.vue'
import { Check, Server } from 'lucide-vue-next'

const { t } = useI18n()

interface Props {
  availableHosts: AvailableHost[]
  selectedHostId: number | null
  hostsLoading: boolean
  hostsInsufficient: boolean
  cpu: number
  memory: number
  selectedPackage: Package | null
  showDeduction?: boolean  // 是否显示资源扣减部分，默认 true
  title?: string
  autoSelectedLabel?: string
}

const props = withDefaults(defineProps<Props>(), {
  showDeduction: true,
  title: undefined,
  autoSelectedLabel: undefined
})
const emit = defineEmits<{
  'update:selectedHostId': [value: number | null]
}>()


// 格式化资源显示（可选显示扣减部分）
function formatResourceDisplay(available: number, selected: number, unit: string): string {
  if (props.showDeduction) {
    return `${available}${unit}（-${selected}${unit}）`
  }
  return `${available}${unit}`
}

function formatMemoryDisplay(availableMB: number, selectedMB: number): string {
  const formatMB = (mb: number) => {
    if (mb >= 1024) return (mb / 1024).toFixed(1) + 'GB'
    return mb + 'MB'
  }
  
  if (props.showDeduction) {
    return `${formatMB(availableMB)}（-${formatMB(selectedMB)}）`
  }
  return formatMB(availableMB)
}

function formatTraffic(bytes: string | null | undefined): string {
  if (!bytes) return t('common.unlimited')
  const b = BigInt(bytes || '0')
  if (b === BigInt(0)) return t('common.unlimited')
  if (b >= BigInt(1024 * 1024 * 1024 * 1024)) {
    return (Number(b) / (1024 * 1024 * 1024 * 1024)).toFixed(1) + ' TB'
  }
  if (b >= BigInt(1024 * 1024 * 1024)) {
    return (Number(b) / (1024 * 1024 * 1024)).toFixed(0) + ' GB'
  }
  return (Number(b) / (1024 * 1024)).toFixed(0) + ' MB'
}
</script>

<template>
  <div class="card min-w-0 p-3 [overflow-wrap:anywhere] sm:p-5">
    <div class="mb-4 flex flex-wrap items-center gap-2">
      <span class="inline-flex h-6 w-6 shrink-0 items-center justify-center rounded-md bg-accent/10 text-xs font-semibold text-primary" aria-hidden="true"><Server :size="14" /></span>
      <h2 class="text-sm font-semibold text-themed">
        {{ props.title || t('instance.selector.selectHost') }}
      </h2>
      <span class="text-xs text-themed-muted sm:ms-auto">{{ props.autoSelectedLabel || t('instance.selector.hostAutoSelected') }}</span>
    </div>
    
    <div v-if="hostsLoading" class="flex items-center justify-center py-4">
      <svg class="h-5 w-5 animate-spin text-themed-muted" fill="none" viewBox="0 0 24 24">
        <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
        <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
      </svg>
    </div>
    
    <!-- 资源不足提示 -->
    <div v-else-if="hostsInsufficient" class="p-4 rounded-lg border border-yellow-400/50 bg-yellow-50 dark:bg-yellow-900/20">
      <div class="flex items-start gap-3">
        <svg class="w-5 h-5 text-yellow-600 dark:text-yellow-400 flex-shrink-0 mt-0.5" fill="none" viewBox="0 0 24 24" stroke="currentColor">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-3L13.732 4c-.77-1.333-2.694-1.333-3.464 0L3.34 16c-.77 1.333.192 3 1.732 3z" />
        </svg>
        <div>
          <p class="text-sm font-medium text-yellow-800 dark:text-yellow-300">{{ t('instance.selector.hostInsufficient') }}</p>
          <p v-if="selectedPackage" class="text-xs text-yellow-700 dark:text-yellow-400 mt-1">
            {{ t('instance.selector.hostInsufficientDesc', { cpu: props.cpu, memory: (props.memory / 1024).toFixed(1) }) }}
          </p>
          <p class="text-xs text-yellow-700 dark:text-yellow-400 mt-1">
            {{ t('instance.selector.hostInsufficientSuggest') }}
          </p>
        </div>
      </div>
    </div>
    
    <div v-else class="grid grid-cols-1 sm:grid-cols-2 gap-3">
      <div
        v-for="host in availableHosts"
        :key="host.id"
        class="min-w-0 cursor-pointer rounded-md border border-themed p-3 transition-colors hover:bg-themed-secondary aria-pressed:border-primary aria-pressed:bg-accent/10"
        role="button" tabindex="0" :aria-pressed="selectedHostId === host.id"
        @keydown.enter.self.prevent="emit('update:selectedHostId', host.id)"
        @keydown.space.self.prevent="emit('update:selectedHostId', host.id)"
        @click="emit('update:selectedHostId', host.id)"
      >
        <div class="mb-2 flex items-start justify-between gap-2">
          <div class="flex min-w-0 flex-wrap items-center gap-2">
            <FlagIcon :code="host.countryCode || 'us'" size="sm" />
            <span class="min-w-0 text-sm font-medium text-themed">{{ host.name?.toUpperCase() || host.name }}</span>
            <span
              v-if="host.architecture"
              class="badge badge-default"
            >
              {{ host.architecture }}
            </span>
          </div>
          <Check v-if="selectedHostId === host.id" :size="16" class="shrink-0 text-primary" aria-hidden="true" />
        </div>
        <p v-if="host.effectiveTrafficLimit !== undefined" class="text-xs text-themed-muted">
          {{ t('instance.selector.hostTraffic') }} {{ formatTraffic(host.effectiveTrafficLimit) }}
          <span v-if="host.effectiveTrafficLimit && host.trafficMultiplier && host.trafficMultiplier !== 1" class="font-medium">({{ host.trafficMultiplier }}x)</span>
        </p>
        <p v-else class="text-xs text-themed-muted">{{ host.location }}</p>
        <div class="mt-2 flex items-center justify-between">
          <span
            class="text-xs text-themed-muted"
          >
            {{ t('instance.selector.available') }}: {{ formatResourceDisplay(host.resources?.cpuAvailable, props.cpu, '%') }} / {{ formatMemoryDisplay(host.resources?.memoryAvailable, props.memory) }}
          </span>
          <!-- 探針圖示 -->
          <a
            v-if="host.probeUrl"
            :href="host.probeUrl"
            target="_blank"
            rel="noopener noreferrer"
            class="btn-ghost touch-target ms-2 shrink-0 text-primary"
            :aria-label="t('instance.selector.viewProbe')"
            :title="t('instance.selector.viewProbe')"
            @click.stop
          >
            <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 19v-6a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2h2a2 2 0 002-2zm0 0V9a2 2 0 012-2h2a2 2 0 012 2v10m-6 0a2 2 0 002 2h2a2 2 0 002-2m0 0V5a2 2 0 012-2h2a2 2 0 012 2v14a2 2 0 01-2 2h-2a2 2 0 01-2-2z" />
            </svg>
          </a>
        </div>
      </div>
    </div>
  </div>
</template>
