<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import type { Package } from '@/types/api'

const { t } = useI18n()

interface Props {
  packages: Package[]
  selectedPackageId: number | null
  stepNumber?: number  // 步骤编号，默认 1
  title?: string
  emptyMessage?: string
  soldOutLabel?: string
  loading?: boolean
}

const props = withDefaults(defineProps<Props>(), {
  stepNumber: 1,
  title: undefined,
  emptyMessage: undefined,
  soldOutLabel: undefined,
  loading: false
})
const emit = defineEmits<{
  select: [pkg: Package]
  showOwnerInfo: [packageId: number, ownerId: number]
}>()

const authStore = useAuthStore()
const detailPackage = ref<Package | null>(null)
const truncatedPackageIds = ref<number[]>([])
const packageNameRefs = new Map<number, HTMLElement>()
const packageDescriptionRefs = new Map<number, HTMLElement>()

const truncatedPackageIdSet = computed(() => new Set(truncatedPackageIds.value))

function resolvePackageNetworkMode(pkg: Package): string | null {
  return ((pkg as Package & { networkMode?: string }).networkMode || pkg.network_mode || null)
}

// 检查是否是用户自己的套餐
function isOwnPackage(pkg: Package): boolean {
  return pkg.ownerId === authStore.user?.id
}

// 获取网络模式的标签文本
function getNetworkModeLabel(mode: string | undefined | null): string {
  const normalizedMode = String(mode || 'nat').toLowerCase()
  const key = `common.networkMode.${normalizedMode}`
  const translated = t(key)
  return translated === key ? t('common.networkMode.nat') : translated
}

function getInstanceTypeLabel(type: string | undefined | null): string {
  const normalizedType = String(type || 'container').toLowerCase()
  return normalizedType === 'vm' ? t('common.instanceType.vm') : t('common.instanceType.container')
}

function getPackageBadgeClass(kind: 'soldOut' | 'own' | 'market' | 'friends' | 'available' | 'shared'): string {
  if (kind === 'soldOut') return 'badge badge-error'
  if (kind === 'market') return 'btn-ghost btn-sm touch-target bg-themed-secondary'
  return 'badge badge-default'
}

function getPackageBadgeKind(pkg: Package): 'soldOut' | 'own' | 'market' | 'friends' | 'available' | 'shared' | null {
  if (pkg.soldOut) return 'soldOut'
  if (isOwnPackage(pkg)) return 'own'
  if (pkg.sourceType === 'market') return 'market'
  if (pkg.sourceType === 'friends') return 'friends'
  if (pkg.isGlobalShared || pkg.sourceType === 'official' || pkg.sourceType === 'zone') return 'available'
  if (pkg.isShared && !pkg.isOwn) return 'shared'
  return null
}

function getPackageBadgeLabel(pkg: Package): string | null {
  const kind = getPackageBadgeKind(pkg)
  switch (kind) {
    case 'soldOut':
      return props.soldOutLabel || t('package.soldOut')
    case 'own':
      return t('package.myPackage')
    case 'market':
      return `UID:${pkg.ownerId}`
    case 'friends':
      return `${t('package.friendPrefix')}${pkg.ownerUsername}`
    case 'available':
      return t('package.globalShared')
    case 'shared':
      return t('package.shared')
    default:
      return null
  }
}

function setPackageNameRef(packageId: number, el: unknown): void {
  if (el instanceof HTMLElement) {
    packageNameRefs.set(packageId, el)
  } else {
    packageNameRefs.delete(packageId)
  }
}

function setPackageDescriptionRef(packageId: number, el: unknown): void {
  if (el instanceof HTMLElement) {
    packageDescriptionRefs.set(packageId, el)
  } else {
    packageDescriptionRefs.delete(packageId)
  }
}

function isOverflowing(el?: HTMLElement): boolean {
  if (!el) return false
  return el.scrollWidth > el.clientWidth || el.scrollHeight > el.clientHeight
}

function updateTruncatedPackages(): void {
  const nextIds: number[] = []
  for (const pkg of props.packages) {
    if (isOverflowing(packageNameRefs.get(pkg.id)) || isOverflowing(packageDescriptionRefs.get(pkg.id))) {
      nextIds.push(pkg.id)
    }
  }
  truncatedPackageIds.value = nextIds
}

function scheduleTruncationCheck(): void {
  void nextTick(() => {
    updateTruncatedPackages()
  })
}

function shouldShowDetailButton(pkg: Package): boolean {
  return truncatedPackageIdSet.value.has(pkg.id)
}

function openPackageDetail(pkg: Package): void {
  detailPackage.value = pkg
}

function closePackageDetail(): void {
  detailPackage.value = null
}

function handleResize(): void {
  scheduleTruncationCheck()
}

watch(
  () => props.packages.map(pkg => `${pkg.id}:${pkg.name}:${pkg.description || ''}:${pkg.sourceType || ''}:${pkg.ownerId || ''}`),
  () => {
    scheduleTruncationCheck()
  },
  { immediate: true }
)

onMounted(() => {
  window.addEventListener('resize', handleResize)
  scheduleTruncationCheck()
})

onBeforeUnmount(() => {
  window.removeEventListener('resize', handleResize)
})
</script>

<template>
  <div class="card min-w-0 p-3 [overflow-wrap:anywhere] sm:p-5">
    <div class="mb-4 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
      <div class="flex items-center gap-2">
        <span
          class="inline-flex h-6 w-6 shrink-0 items-center justify-center rounded-md bg-accent/10 text-xs font-semibold text-primary"
        >{{ props.stepNumber }}</span>
        <h2 class="text-sm font-semibold text-themed">
          {{ props.title || t('instance.selector.selectPackage') }}
        </h2>
      </div>
      <slot name="header-actions" />
    </div>

    <div v-if="loading" class="flex items-center justify-center gap-2 py-8 text-themed-muted text-sm">
      <svg class="h-4 w-4 animate-spin" fill="none" viewBox="0 0 24 24">
        <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
        <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
      </svg>
      {{ t('common.loading') }}
    </div>
    
    <div v-else-if="packages.length === 0" class="text-center py-8 text-themed-muted text-sm">
      {{ props.emptyMessage || t('instance.selector.noPackages') }}
    </div>
    
    <div v-else class="grid max-h-[24rem] grid-cols-1 gap-2 overflow-y-auto overscroll-contain sm:max-h-none sm:gap-3 sm:overflow-visible md:grid-cols-2 2xl:grid-cols-3">
      <div
        v-for="pkg in packages"
        :key="pkg.id"
        class="relative flex min-w-0 flex-col justify-between rounded-md border p-3 transition-colors sm:p-4"
        :class="pkg.soldOut ? 'border-themed bg-themed-secondary'
          : selectedPackageId === pkg.id ? 'border-primary bg-accent/10'
          : 'border-themed hover:bg-themed-secondary'"
      >
        <button
          type="button"
          class="absolute inset-0 rounded-md focus-visible:ring-2 focus-visible:ring-inset"
          :aria-label="pkg.name"
          :aria-pressed="selectedPackageId === pkg.id"
          @click="emit('select', pkg)"
        ></button>
        <div>
          <div class="mb-1 grid grid-cols-[minmax(0,1fr)_fit-content(55%)] items-center gap-2">
            <div class="min-w-0">
              <div
                :ref="el => setPackageNameRef(pkg.id, el)"
                class="block w-full overflow-hidden text-ellipsis whitespace-nowrap font-medium leading-tight"
                :title="pkg.name"
              >
                {{ pkg.name }}
              </div>
            </div>
            <div class="relative flex min-w-0 flex-wrap items-center justify-end gap-1">
              <button
                v-if="shouldShowDetailButton(pkg)"
                type="button"
                class="btn-ghost btn-sm touch-target text-themed-muted"
                :aria-label="t('common.details') + ' · ' + pkg.name"
                :title="t('common.details')"
                @click.stop="openPackageDetail(pkg)"
              >
                <svg class="h-3.5 w-3.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
                </svg>
              </button>
              <button
                v-if="getPackageBadgeKind(pkg) === 'market'"
                type="button"
                class="text-xs px-2 py-0.5 rounded transition-colors"
                :class="getPackageBadgeClass('market')"
                @click.stop="emit('showOwnerInfo', pkg.id, pkg.ownerId!)"
              >
                {{ getPackageBadgeLabel(pkg) }}
              </button>
              <span
                v-else-if="getPackageBadgeKind(pkg)"
                class="text-xs px-2 py-0.5 rounded"
                :class="getPackageBadgeClass(getPackageBadgeKind(pkg)!)"
              >
                {{ getPackageBadgeLabel(pkg) }}
              </span>
            </div>
          </div>
          <p 
            v-if="pkg.description" 
            :ref="el => setPackageDescriptionRef(pkg.id, el)"
            class="block w-full truncate text-xs leading-5 text-themed-muted"
            :title="pkg.description"
          >
            {{ pkg.description }}
          </p>
        </div>

        <div class="mt-3 border-t border-themed pt-3">
          <div class="flex items-start gap-2">
            <div class="flex min-w-0 flex-1 flex-wrap gap-1.5 content-start">
              <!-- 实例类型标签 -->
              <span class="badge badge-default">
                {{ getInstanceTypeLabel(pkg.instance_type) }}
              </span>
              <span class="badge badge-default">
                {{ getNetworkModeLabel(resolvePackageNetworkMode(pkg)) }}
              </span>
              <span
                v-if="pkg.nested === 1"
                class="badge badge-default"
              >
                {{ t('instance.selector.docker') }}
              </span>
              <span
                v-if="pkg.privileged === 1"
                class="badge badge-default"
              >
                {{ t('instance.selector.privileged') }}
              </span>
            </div>
            <div
              v-if="selectedPackageId === pkg.id"
              class="flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-primary text-[color:var(--primary-foreground)]"
            >
              <svg
                class="w-3 h-3"
                fill="currentColor" viewBox="0 0 20 20"
              >
                <path fill-rule="evenodd" d="M16.707 5.293a1 1 0 010 1.414l-8 8a1 1 0 01-1.414 0l-4-4a1 1 0 011.414-1.414L8 12.586l7.293-7.293a1 1 0 011.414 0z" clip-rule="evenodd" />
              </svg>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>

  <Teleport to="body">
    <Transition name="modal">
      <div v-if="detailPackage" class="modal-overlay">
        <div class="modal-backdrop" @click="closePackageDetail"></div>
        <div v-dialog-focus @keydown.esc.stop="closePackageDetail" class="modal-content max-w-lg">
          <div class="modal-header items-start">
            <div class="min-w-0 flex-1 pr-3">
              <h3 class="modal-title whitespace-normal break-words leading-snug">{{ detailPackage.name }}</h3>
              <p class="mt-1 text-xs text-themed-muted">{{ t('common.details') }}</p>
            </div>
            <button type="button" class="btn-ghost touch-target shrink-0 self-start" :aria-label="$t('common.close')" @click="closePackageDetail">
              <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>
          <div class="modal-body space-y-4">
            <div class="flex flex-wrap gap-2">
              <button
                v-if="getPackageBadgeKind(detailPackage) === 'market'"
                type="button"
                class="text-xs px-2 py-1 rounded transition-colors"
                :class="getPackageBadgeClass('market')"
                @click.stop="emit('showOwnerInfo', detailPackage.id, detailPackage.ownerId!)"
              >
                {{ getPackageBadgeLabel(detailPackage) }}
              </button>
              <span
                v-else-if="getPackageBadgeKind(detailPackage)"
                class="text-xs px-2 py-1 rounded"
                :class="getPackageBadgeClass(getPackageBadgeKind(detailPackage)!)"
              >
                {{ getPackageBadgeLabel(detailPackage) }}
              </span>
              <span class="badge badge-default">
                {{ getInstanceTypeLabel(detailPackage.instance_type) }}
              </span>
              <span class="badge badge-default">
                {{ getNetworkModeLabel(resolvePackageNetworkMode(detailPackage)) }}
              </span>
              <span
                v-if="detailPackage.nested === 1"
                class="badge badge-default"
              >
                {{ t('instance.selector.docker') }}
              </span>
              <span
                v-if="detailPackage.privileged === 1"
                class="badge badge-default"
              >
                {{ t('instance.selector.privileged') }}
              </span>
            </div>

            <div class="rounded-md border border-themed bg-themed-secondary p-4">
              <div class="mb-2 text-xs font-medium uppercase tracking-wide text-themed-muted">
                {{ t('common.description') }}
              </div>
              <div
                class="text-sm leading-6 whitespace-pre-wrap [overflow-wrap:anywhere]"
              >
                {{ detailPackage.description || t('common.none') }}
              </div>
            </div>
          </div>
          <div class="modal-footer">
            <button type="button" class="btn-primary" @click="closePackageDetail">
              {{ t('common.close') }}
            </button>
          </div>
        </div>
      </div>
    </Transition>
  </Teleport>
</template>
