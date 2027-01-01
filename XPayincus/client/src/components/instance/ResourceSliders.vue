<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import ResourceSlider from './ResourceSlider.vue'
import type { Package, UserQuota } from '@/types/api'

const { t } = useI18n()

interface Props {
  selectedPackage: Package | null
  userQuota: UserQuota | null
  cpu: number
  memory: number
  disk: number
  stepNumber?: number  // 步骤编号，默认 2
}

const props = withDefaults(defineProps<Props>(), {
  stepNumber: 2
})
const emit = defineEmits<{
  'update:cpu': [value: number]
  'update:memory': [value: number]
  'update:disk': [value: number]
}>()


// CPU 配置
const cpuMin = 15
const cpuStep = 5
const cpuMax = computed(() => Math.max(15, props.selectedPackage?.cpu_max || 15))

// 内存配置
const memoryMin = 128
const memoryStep = 64
const memoryMax = computed(() => Math.max(128, props.selectedPackage?.memory_max || 128))

// 硬盘配置
const diskMin = 512
const diskStep = 102  // 约 0.1GB
const diskMax = computed(() => Math.max(512, props.selectedPackage?.disk_max || 512))

// CPU 额配转换为核心数
function allowanceToCores(allowance: number): number {
  if (allowance <= 0) return 1
  return Math.ceil(allowance / 100)
}

// 格式化 CPU 显示
function formatCpu(value: number): string {
  return `${value}%`
}

// 格式化内存显示
function formatMemory(mb: number): string {
  if (mb >= 1024) {
    const gb = mb / 1024
    return gb >= 10 ? `${Math.round(gb)} GB` : `${gb.toFixed(1)} GB`
  }
  return `${mb} MB`
}

// 格式化硬盘显示（1024进制）
function formatDisk(mb: number): string {
  if (mb >= 1024) {
    const gb = mb / 1024
    return gb % 1 === 0 ? `${gb} GB` : `${gb.toFixed(1)} GB`
  }
  return `${mb} MB`
}

// CPU 图标
const cpuIcon = `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="16" height="16" x="4" y="4" rx="2"/><rect width="6" height="6" x="9" y="9" rx="1"/><path d="M15 2v2"/><path d="M15 20v2"/><path d="M2 15h2"/><path d="M2 9h2"/><path d="M20 15h2"/><path d="M20 9h2"/><path d="M9 2v2"/><path d="M9 20v2"/></svg>`

// 内存图标
const memoryIcon = `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 19v-3"/><path d="M10 19v-3"/><path d="M14 19v-3"/><path d="M18 19v-3"/><path d="M8 11V9"/><path d="M16 11V9"/><path d="M12 11V9"/><path d="M2 15h20"/><path d="M2 7a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v1.1a2 2 0 0 0 0 3.8V17a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2v-5.1a2 2 0 0 0 0-3.8Z"/></svg>`

// 硬盘图标
const diskIcon = `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5V19A9 3 0 0 0 21 19V5"/><path d="M3 12A9 3 0 0 0 21 12"/></svg>`
</script>

<template>
  <div v-if="selectedPackage" class="card min-w-0 p-3 [overflow-wrap:anywhere] sm:p-5">
    <div class="mb-4 flex flex-wrap items-center gap-2">
      <span 
        class="inline-flex h-6 w-6 shrink-0 items-center justify-center rounded-md bg-accent/10 text-xs font-semibold text-primary"
      >{{ props.stepNumber }}</span>
      <h2 class="text-sm font-semibold text-themed">
        {{ t('instance.selector.configureResources') }}
      </h2>
      <span class="text-xs text-themed-muted sm:ms-auto">{{ t('instance.selector.adjustBasedOnPackage') }}</span>
    </div>
    
    <!-- 剩余配额信息 -->
    <div 
      v-if="selectedPackage?.quotaInfo"
      class="mb-4 rounded-md bg-themed-secondary p-3"
    >
      <div class="text-xs text-themed-muted mb-2">{{ t('instance.createPage.quotaInfo.remaining') }}</div>
      <div 
        class="text-sm font-mono flex items-center flex-wrap gap-x-4 gap-y-1"
      >
        <span class="flex items-center gap-1.5">
          <span class="text-themed-muted">{{ t('instance.createPage.quotaInfo.count') }}</span>
          <span 
            class="font-medium text-themed"
          >
            {{ selectedPackage.quotaInfo.remainingInstances === null ? '∞' : selectedPackage.quotaInfo.remainingInstances }}
          </span>
        </span>
        <span v-if="selectedPackage.quotaInfo.remainingCpu !== null" class="text-themed-muted">|</span>
        <span v-if="selectedPackage.quotaInfo.remainingCpu !== null" class="flex items-center gap-1.5">
          <span class="text-themed-muted">CPU</span>
          <span 
            class="font-medium text-themed"
          >
            {{ `${selectedPackage.quotaInfo.remainingCpu}%` }}
          </span>
        </span>
        <span v-if="selectedPackage.quotaInfo.remainingMemory !== null" class="text-themed-muted">|</span>
        <span v-if="selectedPackage.quotaInfo.remainingMemory !== null" class="flex items-center gap-1.5">
          <span class="text-themed-muted">{{ t('instance.createPage.quotaInfo.memory') }}</span>
          <span 
            class="font-medium text-themed"
          >
            {{ formatMemory(selectedPackage.quotaInfo.remainingMemory) }}
          </span>
        </span>
      </div>
    </div>
    
    <!-- 资源配置滑块 -->
    <div class="space-y-6">
      <!-- CPU -->
      <ResourceSlider
        :model-value="cpu"
        :min="cpuMin"
        :max="cpuMax"
        :step="cpuStep"
        :label="t('instance.selector.cpu')"
        :subtitle="`~${allowanceToCores(cpu)} ${t('instance.selector.cores')}`"
        :format-value="formatCpu"
        :icon="cpuIcon"
        @update:model-value="emit('update:cpu', $event)"
      />
      
      <!-- 内存 -->
      <ResourceSlider
        :model-value="memory"
        :min="memoryMin"
        :max="memoryMax"
        :step="memoryStep"
        :label="t('instance.selector.memory')"
        :format-value="formatMemory"
        :icon="memoryIcon"
        @update:model-value="emit('update:memory', $event)"
      />
      
      <!-- 硬盘 -->
      <ResourceSlider
        :model-value="disk"
        :min="diskMin"
        :max="diskMax"
        :step="diskStep"
        :label="t('instance.selector.disk')"
        :format-value="formatDisk"
        :icon="diskIcon"
        @update:model-value="emit('update:disk', $event)"
      />
    </div>
  </div>
</template>

<style scoped>
:deep(.resource-slider > div:first-child) {
  flex-wrap: wrap;
  gap: 0.5rem;
}
:deep(.resource-slider :is(.text-gray-400, .text-gray-500, .text-gray-600)) {
  color: var(--muted-foreground);
}
:deep(.resource-slider > div:last-child button) {
  min-height: var(--control-height);
  border-radius: var(--radius);
  font-size: 0.75rem;
}
:deep(.resource-slider > div:last-child button:is(.text-blue-400, .text-blue-600, :hover)) {
  background: var(--muted);
  color: var(--primary);
}
:deep(.resource-slider .slider-track-container:has(:focus-visible)) {
  outline: 2px solid var(--ring);
  outline-offset: 4px;
}

@media (max-width: 639px) {
  :deep(.resource-slider > div:last-child) {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
  :deep(.resource-slider > div:last-child > div:nth-child(2)) {
    grid-column: 1 / -1;
    grid-row: 2;
    display: grid;
    grid-template-columns: repeat(5, minmax(0, 1fr));
  }
  :deep(.resource-slider > div:last-child > div:last-child) {
    text-align: end;
  }
  :deep(.resource-slider > div:last-child button) {
    min-height: var(--tap-target);
    padding-inline: 0.125rem;
  }
}
</style>
