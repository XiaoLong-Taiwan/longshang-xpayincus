<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { ArrowLeft, Check, PackageOpen, SearchX, Server } from 'lucide-vue-next'
import api from '@/api'
import { usePageSeo } from '@/composables/usePageSeo'
import { useBrand } from '@/composables/useBrand'
import { useCatalogDisplay } from '@/composables/useCatalogDisplay'
import FlagIcon from '@/components/FlagIcon.vue'
import CatalogComparison from '@/components/public/CatalogComparison.vue'
import MarketStockAlerts from '@/components/public/MarketStockAlerts.vue'
import { useAuthStore } from '@/stores/auth'
import { useConfigStore } from '@/stores/config'
import { useCatalogComparison } from '@/stores/catalogComparison'
import {
  availablePublicRegions, catalogCandidates, catalogFilterQuery, parseCatalogFilters,
  parsePackageIdQuery, parseTextQuery, publicPlanKey, stockLocation,
  type PublicPackage, type PublicRegion
} from '@/utils/publicCatalog'
import { freeSiteCopy } from '@/utils/freeSiteFun'
import { instanceCreatePath, loginPath } from '@/utils/app-paths'

defineOptions({ name: 'MarketView' })

const route = useRoute()
const router = useRouter()
const { t } = useI18n()
const authStore = useAuthStore()
const configStore = useConfigStore()
const comparison = useCatalogComparison()
const brand = useBrand()
const { regionLabel, cpu, capacity, network, traffic, startingPrice, periodPrice, monthlyPrice, cycle } = useCatalogDisplay()
void configStore.loadPublicConfig()

type Source = PublicPackage['sourceType'] | 'all'
const packageSource = ref<Source>('official')
const selectedRegion = ref<string | null>(null)
const selectedPackageId = ref<number | null>(null)
const selectedPlanId = ref<number | null>(null)
const searchQuery = ref('')
const filters = ref(parseCatalogFilters().filters)
const invalidQuery = ref(false)
const expired = ref(false)
const packages = ref<PublicPackage[]>([])
const regions = ref<PublicRegion[]>([])
const loading = ref(true)
const loadError = ref(false)
const comparisonError = ref(false)
const summaryOpen = ref(false)
const detail = ref<HTMLElement>()
const stockAlerts = ref<InstanceType<typeof MarketStockAlerts>>()
const sources = computed(() => [
  { key: 'all' as const, label: t('operations.all') },
  { key: 'official' as const, label: t('publicSite.market.official') },
  { key: 'market' as const, label: t('publicSite.market.market') }
])
const regionCount = computed(() => availablePublicRegions(regions.value, packages.value).length)
const summaryCards = computed(() => [
  { label: t('publicSite.market.summary.total'), value: packages.value.length },
  { label: t('publicSite.market.summary.available'), value: packages.value.filter(pkg => !pkg.soldOut).length },
  ...(regionCount.value ? [{ label: t('catalogUX.regions'), value: regionCount.value }] : []),
  { label: t('publicSite.market.summary.source'), value: sources.value.find(item => item.key === packageSource.value)?.label }
])

const normalized = computed(() => parseCatalogFilters({ ...filters.value, stock: filters.value.stock ? '1' : '0' }))
const filteredPackages = computed(() => {
  const q = searchQuery.value.trim().toLowerCase()
  const region = regions.value.find(item => item.code === selectedRegion.value)
  const candidates = packages.value.filter(pkg => {
    if (selectedRegion.value && !region?.packageIds.includes(pkg.id)) return false
    if (!q) return true
    return [pkg.name, pkg.description || '', pkg.instance_type === 'vm' ? 'kvm' : 'lxc'].join(' ').toLowerCase().includes(q)
  })
  return catalogCandidates(candidates, normalized.value.filters)
})
const selectedPackage = computed(() => filteredPackages.value.find(pkg => pkg.id === selectedPackageId.value))
const selectedPlan = computed(() => selectedPackage.value?.plans.find(plan => plan.id === selectedPlanId.value))
const selectedSoldOut = computed(() => selectedPackage.value?.soldOut || selectedPlan.value?.isSoldOut)
const selectedCompared = computed(() => selectedPackage.value && selectedPlan.value &&
  comparison.keys.includes(publicPlanKey(selectedPackage.value, selectedPlan.value)))

usePageSeo(() => {
  const selected = selectedPackage.value
  const plan = selectedPlan.value
  const origin = window.location.origin
  const canonical = selected
    ? `${origin}/market?source=${selected.sourceType}&package=${selected.id}${plan ? `&plan=${plan.id}` : ''}`
    : packageSource.value === 'market'
      ? `${origin}/market?source=market`
      : `${origin}/market`

  if (selected) {
    return {
      title: t('publicSite.seo.marketPackageTitle', { name: selected.name }).replace(/Incudal/g, brand.brandName),
      description: t('publicSite.seo.marketPackageDescription', {
        name: selected.name,
        type: selected.instance_type === 'vm' ? 'KVM' : 'LXC',
        traffic: traffic(plan ? plan.trafficLimit : selected.monthly_traffic_limit)
      }),
      canonical,
      keywords: t('publicSite.seo.keywords').replace(/Incudal/g, brand.brandName)
    }
  }

  return {
    title: t('publicSite.seo.marketTitle').replace(/Incudal/g, brand.brandName),
    description: t('publicSite.seo.marketDescription'),
    canonical,
    keywords: t('publicSite.seo.keywords').replace(/Incudal/g, brand.brandName)
  }
})

function getPackageRegions(pkg: PublicPackage) {
  return regions.value.filter(region => region.packageIds.includes(pkg.id)).slice(0, 3)
}

function getMarketCtaText() {
  if (selectedSoldOut.value) return t('publicSite.market.soldOut')
  if (configStore.freeSiteMode) return authStore.isAuthenticated ? freeSiteCopy.marketCreateNow : freeSiteCopy.marketLoginToOrder
  return authStore.isAuthenticated ? t('publicSite.market.createNow') : t('publicSite.market.loginToOrder')
}

function syncRouteQuery() {
  if (route.name !== 'market' || loading.value || loadError.value) return
  const query: Record<string, string> = catalogFilterQuery(normalized.value.filters)
  if (packageSource.value !== 'official') query.source = packageSource.value
  if (selectedRegion.value) query.region = selectedRegion.value
  if (selectedPackageId.value) query.package = String(selectedPackageId.value)
  if (selectedPlanId.value) query.plan = String(selectedPlanId.value)
  if (searchQuery.value.trim()) query.q = searchQuery.value.trim()
  const location = { name: 'market', query }
  const path = router.resolve(location).fullPath
  if (route.fullPath !== path) {
    pendingQuery = path
    void router.replace(location)
  }
}

function ensureSelection(pkgId: number | null = selectedPackageId.value, planId: number | null = selectedPlanId.value) {
  const pkg = filteredPackages.value.find(item => item.id === pkgId) ?? filteredPackages.value[0]
  selectedPackageId.value = pkg?.id ?? null
  const plan = pkg?.id === pkgId ? pkg?.plans.find(item => item.id === planId) : undefined
  selectedPlanId.value = plan?.id ?? pkg?.plans[0]?.id ?? null
}

function filtersChanged() {
  invalidQuery.value = false
  expired.value = false
  summaryOpen.value = false
  ensureSelection(selectedPackageId.value, null)
  syncRouteQuery()
}

function resetFilters() {
  searchQuery.value = ''
  filters.value = parseCatalogFilters().filters
  selectedRegion.value = null
  filtersChanged()
}

function selectRegion(code: string | null) {
  selectedRegion.value = code
  filtersChanged()
}

function switchSource(source: Source) {
  if (source === packageSource.value) return
  void router.replace({ name: 'market', query: { ...catalogFilterQuery(normalized.value.filters), source } })
}

function selectPackage(pkg: PublicPackage) {
  ensureSelection(pkg.id, null)
  expired.value = false
  summaryOpen.value = true
  if (detail.value) detail.value.scrollTop = 0
  syncRouteQuery()
}

function selectPlan(planId: number) {
  ensureSelection(selectedPackageId.value, planId)
  syncRouteQuery()
}

function viewDetails() {
  summaryOpen.value = false
  detail.value?.focus({ preventScroll: true })
  detail.value?.scrollIntoView({ block: 'start' })
}

function returnToList() {
  const card = document.getElementById('market-package-' + selectedPackageId.value)
  card?.focus({ preventScroll: true })
  card?.scrollIntoView({ block: 'center' })
}

function addComparison() {
  if (selectedPackage.value && selectedPlan.value) comparison.add(selectedPackage.value, selectedPlan.value)
}

let generation = 0
let pendingQuery = ''
let loadedSource: Source | undefined

async function loadData() {
  const current = ++generation
  const source = packageSource.value
  const params = source === 'all' ? undefined : { source }
  loading.value = true
  loadError.value = comparisonError.value = false
  loadedSource = undefined
  try {
    const [catalog, locations] = await Promise.all([api.packages.listPublic(params), api.packages.getPublicRegions(params)])
    if (current !== generation) return
    if (!Array.isArray(catalog.packages) || !Array.isArray(locations.regions)) throw new Error()
    packages.value = catalogCandidates(catalog.packages as unknown as PublicPackage[], parseCatalogFilters().filters)
    regions.value = locations.regions
    loadedSource = source
    comparison.refresh(packages.value, source)
    if (source !== 'all' && comparison.keys.some(key => !key.startsWith(source + ':'))) {
      const other = source === 'market' ? 'official' : 'market'
      void api.packages.listPublic({ source: other }).then(response => {
        if (current === generation) comparison.refresh(response.packages as unknown as PublicPackage[], other)
      }).catch(() => { if (current === generation) comparisonError.value = true })
    }
  } catch {
    if (current === generation) {
      packages.value = []
      regions.value = []
      loadError.value = true
    }
  } finally {
    if (current === generation) loading.value = false
  }
}

async function restoreRoute(force = false) {
  if (route.name !== 'market') return
  const query = route.query
  const parsed = parseCatalogFilters(query)
  const pkgId = parsePackageIdQuery(query.package)
  const planId = parsePackageIdQuery(query.plan)
  const code = parseTextQuery(query.region) || null
  const source = query.source === 'market' || query.source === 'all' ? query.source : 'official'
  packageSource.value = source
  filters.value = parsed.filters
  invalidQuery.value = parsed.invalid || (!!query.source && query.source !== source)
  searchQuery.value = parseTextQuery(query.q)
  selectedRegion.value = code
  summaryOpen.value = expired.value = false
  if (force || loadedSource !== source) {
    await loadData()
    if (query !== route.query || loadError.value || loadedSource !== source) return
  }
  if (code && !regions.value.some(item => item.code === code)) {
    selectedRegion.value = null
    invalidQuery.value = true
  }
  ensureSelection(pkgId, planId)
  const pkg = selectedPackage.value
  const plan = selectedPlan.value
  const exact = pkg?.id === pkgId && (!planId || plan?.id === planId) && code === selectedRegion.value
  if ((pkgId && !exact) || (query.notify === '1' && (!exact || !planId))) expired.value = true
  await nextTick()
  if (query !== route.query) return
  if (query.notify === '1' && exact && pkg && plan && planId && !invalidQuery.value && stockLocation(pkg, regions.value, code) !== null) {
    await stockAlerts.value?.open(pkg, plan, true)
  } else if (query.notify === '1') {
    expired.value = true
  } else if (query.details === '1' && exact) {
    viewDetails()
  }
  syncRouteQuery()
}

watch(() => route.fullPath, path => {
  if (pendingQuery === path) {
    pendingQuery = ''
    return
  }
  pendingQuery = ''
  void restoreRoute()
})
onMounted(() => { void restoreRoute() })
onUnmounted(() => { generation++ })

function createInstance(pkg: PublicPackage): void {
  if (pkg.soldOut || (pkg.isPaid && (!selectedPlan.value || selectedPlan.value.isSoldOut))) return
  const source = pkg.sourceType === 'official' ? 'official' : 'market'
  const query: Record<string, string> = {
    source,
    package: String(pkg.id)
  }

  if (selectedPlan.value) {
    query.plan = String(selectedPlan.value.id)
  }

  if (authStore.isAuthenticated) {
    void router.push({
      path: instanceCreatePath(),
      query
    })
    return
  }

  const redirect = `${instanceCreatePath()}?${new URLSearchParams(query).toString()}`
  void router.push({
    path: loginPath(),
    query: { redirect }
  })
}

</script>

<template>
  <div class="kawaii-page kawaii-market-page text-themed">
    <div class="public-frame public-content pb-16 pt-6">
      <header class="mb-5">
        <h1 class="market-title text-2xl font-semibold tracking-tight sm:text-3xl">{{ t('publicSite.market.title') }}</h1>
        <p class="mt-2 text-sm leading-6 text-themed-muted">{{ t('publicSite.market.description') }}</p>
        <template v-if="!loading && !loadError">
          <dl class="summary mt-4 flex flex-wrap gap-x-6 gap-y-2">
            <div v-for="card in summaryCards" :key="card.label" class="inline-flex items-baseline gap-2">
              <dt class="text-sm text-themed-muted">{{ card.label }}</dt>
              <dd class="font-semibold tabular-nums">{{ card.value }}</dd>
            </div>
          </dl>
          <p class="mt-1 text-xs leading-5 text-themed-muted">{{ t('catalogUX.scope') }}</p>
        </template>
      </header>
      <MarketStockAlerts ref="stockAlerts" :regions="regions" :selected-region="selectedRegion" @details="viewDetails" />

      <div class="filters">
        <div class="grid items-end gap-3 md:grid-cols-2 lg:grid-cols-[auto_minmax(0,1fr)_minmax(0,1.3fr)]">
          <div role="group" :aria-label="t('publicSite.market.summary.source')" class="flex min-w-0 flex-wrap gap-1.5 md:col-span-2 lg:col-span-1">
            <button v-for="item in sources" :key="item.key" type="button" class="source-tab" :aria-pressed="item.key === packageSource" @click="switchSource(item.key)">
              {{ item.label }}
            </button>
          </div>
          <label class="min-w-0 text-sm">
            {{ t('publicSite.market.summary.regions') }}
            <select class="input mt-1 w-full" :value="selectedRegion || ''" :disabled="loading || !regions.length" @change="selectRegion(($event.target as HTMLSelectElement).value || null)">
              <option value="">{{ t('publicSite.market.allRegions') }}</option>
              <option v-for="region in regions" :key="region.code" :value="region.code">{{ regionLabel(region.code) }}</option>
            </select>
          </label>
          <label class="min-w-0 text-sm">
            {{ t('catalogUX.search') }}
            <input v-model="searchQuery" type="search" class="input mt-1 w-full" :placeholder="t('publicSite.market.searchPlaceholder')" @input="filtersChanged" />
          </label>
        </div>
        <div class="mt-4 grid gap-3 text-sm sm:grid-cols-2 lg:grid-cols-5">
          <label>{{ t('operations.minCpu') }}<input v-model.number="filters.minCpu" type="number" min="0" max="2147483647" inputmode="numeric" class="input mt-1 w-full" @input="filtersChanged" /></label>
          <label>{{ t('operations.minRam') }}<input v-model.number="filters.minRam" type="number" min="0" max="2147483647" inputmode="numeric" class="input mt-1 w-full" @input="filtersChanged" /></label>
          <label>{{ t('operations.minDisk') }}<input v-model.number="filters.minDisk" type="number" min="0" max="2147483647" inputmode="numeric" class="input mt-1 w-full" @input="filtersChanged" /></label>
          <label>
            {{ t('operations.type') }}
            <select v-model="filters.type" class="input mt-1 w-full" @change="filtersChanged">
              <option value="">{{ t('operations.all') }}</option>
              <option value="container">LXC</option>
              <option value="vm">KVM</option>
            </select>
          </label>
          <label>
            {{ configStore.freeSiteMode ? t('catalogUX.creditBudget') : t('catalogUX.budget') }}
            <input v-model.number="filters.maxPrice" type="number" min="0" max="999999.99" step="0.01" inputmode="decimal" class="input mt-1 w-full" @input="filtersChanged" />
          </label>
        </div>
        <div class="mt-3 flex flex-wrap items-center gap-x-5 gap-y-2 text-sm">
          <label class="inline-flex min-h-11 cursor-pointer items-center gap-2 md:min-h-8">
            <input v-model="filters.stock" type="checkbox" @change="filtersChanged" />{{ t('catalogUX.onlyStock') }}
          </label>
          <button type="button" class="btn btn-secondary" @click="resetFilters">{{ t('common.reset') }}</button>
          <span v-if="!loading && !loadError" class="text-themed-muted sm:ml-auto" role="status">{{ t('catalogUX.matches', { count: filteredPackages.length }) }}</span>
        </div>
        <p v-if="invalidQuery || normalized.invalid" role="alert" class="mt-2 text-sm text-red-600 dark:text-red-400">{{ t('catalogUX.invalidFilters') }}</p>
        <p v-if="expired" role="alert" class="mt-2 text-sm">{{ t('catalogUX.expired') }}</p>
      </div>
      <div v-if="!configStore.loaded" class="mt-4 flex flex-wrap items-center gap-2 text-sm">
        {{ t('catalogUX.priceUnknown') }}
        <button type="button" class="btn btn-secondary" @click="configStore.loadPublicConfig()">{{ t('common.retry') }}</button>
      </div>
      <p v-else-if="configStore.freeSiteMode" class="mt-4 text-sm text-themed-muted">{{ t('catalogUX.freeSite') }}</p>
      <div v-if="comparisonError && comparison.keys.length" role="alert" class="mt-4 flex flex-wrap items-center gap-3 text-sm">
        {{ t('catalogUX.compareError') }}
        <button type="button" class="btn btn-secondary" @click="restoreRoute(true)">{{ t('common.retry') }}</button>
        <button type="button" class="btn btn-secondary" @click="comparison.clear">{{ t('catalogUX.clearAll') }}</button>
      </div>
      <CatalogComparison v-if="!loading && !loadError && !comparisonError" class="mt-5" />

      <div v-if="loadError" role="alert" class="mt-6 flex flex-wrap items-center gap-3 rounded-md border border-themed bg-themed-surface p-4 text-sm">
        <span>{{ t('catalogUX.loadError') }}</span>
        <button class="btn btn-secondary" type="button" @click="restoreRoute(true)">{{ t('common.retry') }}</button>
      </div>
      <div v-else-if="loading" role="status" class="mt-7 grid gap-4 md:grid-cols-2">
        <span class="sr-only">{{ t('common.loading') }}</span>
        <div v-for="index in 4" :key="index" class="kawaii-skeleton h-56 rounded-md motion-safe:animate-pulse"></div>
      </div>
      <div v-else-if="packages.length === 0" class="empty">
        <PackageOpen :size="36" aria-hidden="true" />
        <div>{{ t('publicSite.market.noPackages') }}</div>
      </div>
      <div v-else-if="!filteredPackages.length" class="empty">
        <SearchX :size="36" aria-hidden="true" />
        <div>{{ t('publicSite.market.noResults') }}</div>
        <button type="button" class="btn btn-secondary" @click="resetFilters">{{ t('common.reset') }}</button>
      </div>
      <div v-else class="catalog mt-6 grid items-start gap-5">
        <div class="min-w-0">
          <div class="grid gap-4 sm:grid-cols-2">
            <button
              v-for="pkg in filteredPackages"
              :id="'market-package-' + pkg.id"
              :key="pkg.id"
              type="button"
              class="product"
              :aria-pressed="selectedPackage?.id === pkg.id"
              aria-controls="market-detail"
              @click="selectPackage(pkg)"
            >
              <span class="flex items-center gap-3">
                <span class="product-icon"><Server :size="20" aria-hidden="true" /></span>
                <span class="min-w-0 flex-1">
                  <span class="block font-mono text-[15px] font-semibold leading-snug">{{ pkg.name }}</span>
                  <span class="mt-1 block text-xs text-themed-muted">
                    {{ pkg.sourceType === 'official' ? t('publicSite.market.official') : t('publicSite.market.market') }} · {{ pkg.instance_type === 'vm' ? 'KVM' : 'LXC' }}
                  </span>
                </span>
                <Check v-if="selectedPackage?.id === pkg.id" class="shrink-0 text-[color:var(--primary)]" :size="17" aria-hidden="true" />
              </span>
              <span class="mt-3 flex flex-wrap items-center justify-between gap-2">
                <span class="font-semibold tabular-nums">{{ startingPrice(pkg) }}</span>
                <span class="status" :class="{ 'sold-out': pkg.soldOut }">{{ pkg.soldOut ? t('publicSite.market.soldOut') : t('operations.available') }}</span>
              </span>
              <span class="mt-2 line-clamp-2 text-sm leading-6 text-themed-muted">{{ pkg.description || t('publicSite.portal.packageFallback') }}</span>
              <span class="mt-3 flex flex-wrap gap-2 text-xs">
                <span v-for="region in getPackageRegions(pkg)" :key="region.code" class="region">
                  <FlagIcon :code="region.code" class="h-3 w-4" />
                  {{ regionLabel(region.code) }}
                </span>
              </span>
              <span class="mt-auto block pt-4">
                <span class="flex flex-wrap justify-between gap-2 border-t border-themed pt-3 text-sm">
                  <span>{{ pkg.isPaid ? t('publicSite.market.planCount', { count: pkg.plans.length }) : t('publicSite.market.customConfigTitle') }}</span>
                  <span>{{ network(pkg) }}</span>
                </span>
                <span v-if="pkg.plans[0]" class="specs mt-2 block text-xs leading-5 text-themed-muted">
                  {{ pkg.plans[0].name }} · CPU {{ cpu(pkg.plans[0].cpu) }} · {{ capacity(pkg.plans[0].memory) }} RAM · {{ capacity(pkg.plans[0].disk) }} · {{ traffic(pkg.plans[0].trafficLimit) }}
                </span>
              </span>
            </button>
          </div>
          <div v-if="summaryOpen && selectedPackage" class="selection-strip">
            <p class="min-w-0 flex-1 text-sm" role="status">
              <strong class="block truncate">{{ selectedPackage.name }}</strong>
              {{ selectedSoldOut ? t('publicSite.market.soldOut') : startingPrice(selectedPackage) }}
            </p>
            <button type="button" class="btn btn-primary" @click="viewDetails">{{ t('catalogUX.viewSpecs') }}</button>
            <button type="button" class="btn btn-secondary" @click="summaryOpen = false">{{ t('common.close') }}</button>
          </div>
        </div>

        <aside v-if="selectedPackage" id="market-detail" ref="detail" tabindex="-1" class="detail">
          <button class="btn btn-ghost btn-sm mb-4" type="button" @click="returnToList"><ArrowLeft :size="14" aria-hidden="true" /> {{ t('catalogUX.backList') }}</button>
          <div class="flex flex-wrap items-center gap-2 text-sm text-themed-muted">
            <span>{{ selectedPackage.sourceType === 'official' ? t('publicSite.market.official') : t('publicSite.market.market') }}</span>
            <span>{{ selectedPackage.instance_type === 'vm' ? 'KVM' : 'LXC' }}</span>
            <span>{{ network(selectedPackage) }}</span>
            <span class="status" :class="{ 'sold-out': selectedSoldOut }">{{ selectedSoldOut ? t('publicSite.market.soldOut') : t('operations.available') }}</span>
          </div>
          <h2 class="mt-3 text-xl font-semibold tracking-tight">{{ selectedPackage.name }}</h2>
          <p class="mt-2 text-sm leading-6 text-themed-muted">{{ selectedPackage.description || t('publicSite.portal.packageFallback') }}</p>
          <div v-if="getPackageRegions(selectedPackage).length" class="mt-3 flex flex-wrap gap-3 text-sm">
            <span v-for="region in getPackageRegions(selectedPackage)" :key="region.code" class="region">
              <FlagIcon :code="region.code" class="h-3 w-4" />{{ regionLabel(region.code) }}
            </span>
          </div>
          <template v-if="selectedPackage.isPaid">
            <h3 class="mt-5 font-semibold">{{ t('publicSite.market.plansTitle') }}</h3>
            <div class="mt-3 space-y-2">
              <button v-for="plan in selectedPackage.plans" :key="plan.id" type="button" class="plan" :aria-pressed="selectedPlan?.id === plan.id" @click="selectPlan(plan.id)">
                <span class="flex flex-wrap items-baseline justify-between gap-2 font-semibold">
                  <span>{{ plan.name }}</span>
                  <span class="tabular-nums">{{ periodPrice(plan) }} / {{ cycle(plan) }}</span>
                </span>
                <span class="mt-1 flex flex-wrap justify-between gap-1 text-xs text-themed-muted">
                  <span v-if="plan.isSoldOut || selectedPackage.soldOut" class="status sold-out">{{ t('publicSite.market.soldOut') }}</span>
                  <span class="ml-auto">{{ monthlyPrice(plan) }}</span>
                </span>
                <span class="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-sm">
                  <span>CPU {{ cpu(plan.cpu) }}</span>
                  <span>{{ t('publicSite.market.labels.memory') }} {{ capacity(plan.memory) }}</span>
                  <span>{{ t('publicSite.market.labels.disk') }} {{ capacity(plan.disk) }}</span>
                  <span>{{ t('publicSite.market.labels.traffic') }} {{ traffic(plan.trafficLimit) }}</span>
                </span>
              </button>
            </div>
          </template>
          <div v-else class="mt-5 rounded-lg border border-themed p-4 text-sm leading-6">
            <strong>{{ t('publicSite.market.free') }} · {{ t('publicSite.market.customConfigTitle') }}</strong>
            <p class="mt-2">{{ t('publicSite.market.customConfigDescription') }}</p>
            <p class="mt-2">{{ t('catalogUX.packageLimits') }} · CPU {{ cpu(selectedPackage.cpu_max) }} · {{ capacity(selectedPackage.memory_max) }} RAM · {{ capacity(selectedPackage.disk_max) }} · {{ traffic(selectedPackage.monthly_traffic_limit) }}</p>
          </div>
          <div v-if="selectedPlan" class="mt-5">
            <h3 class="font-semibold">{{ t('publicSite.market.selectedPlanTitle') }} · {{ selectedPlan.name }}</h3>
            <dl class="quote">
              <div><dt>{{ t('catalogUX.periodFee') }} · {{ cycle(selectedPlan) }}</dt><dd>{{ periodPrice(selectedPlan) }}</dd></div>
              <div><dt>{{ t('catalogUX.monthAverage') }}</dt><dd>{{ monthlyPrice(selectedPlan) }}</dd></div>
              <div><dt>{{ t('operations.setup') }}</dt><dd>{{ t('catalogUX.noSetup') }}</dd></div>
              <div><dt>{{ t('catalogUX.due') }}</dt><dd>{{ selectedSoldOut ? t('publicSite.market.soldOut') : t('catalogUX.pendingQuote') }}</dd></div>
            </dl>
            <p class="mt-2 text-xs leading-5 text-themed-muted">{{ configStore.freeSiteMode ? t('catalogUX.freeSite') : t('catalogUX.billingHint') }}</p>
            <p class="mt-2 text-xs leading-5 text-themed-muted">
              {{ t('publicSite.market.labels.hosts') }} {{ selectedPackage.host_ids.length }} · {{ t('publicSite.market.labels.nesting') }} {{ selectedPackage.nested ? t('common.yes') : t('common.no') }}
            </p>
            <button type="button" class="btn btn-secondary mt-4 w-full" :disabled="comparison.keys.length >= 4 || selectedCompared" @click="addComparison">
              {{ selectedCompared ? t('catalogUX.added') : t('operations.addCompare') }} ({{ comparison.keys.length }}/4)
            </button>
            <a v-if="comparison.plans.length && !comparisonError" href="#catalog-comparison" class="flex min-h-11 items-center justify-center text-sm text-[color:var(--primary)] underline underline-offset-4">{{ t('catalogUX.resume', { count: comparison.plans.length }) }}</a>
          </div>
          <button
            v-if="selectedSoldOut && selectedPlan" type="button" class="btn btn-primary btn-lg mt-4 w-full"
            :disabled="stockAlerts?.subscribed(selectedPackage, selectedPlan)"
            @click="stockAlerts?.open(selectedPackage, selectedPlan)"
          >
            {{ stockAlerts?.subscribed(selectedPackage, selectedPlan) ? t('catalogUX.subscribed') : t('publicSite.market.stockSubscribe') }}
          </button>
          <button
            v-else type="button" class="btn btn-primary btn-lg mt-4 w-full"
            :disabled="selectedPackage.soldOut || (selectedPackage.isPaid && !selectedPlan)"
            @click="createInstance(selectedPackage)"
          >
            {{ getMarketCtaText() }}
          </button>
          <p v-if="!authStore.isAuthenticated && !selectedSoldOut" class="mt-3 text-center text-xs leading-5 text-themed-muted">{{ t('publicSite.market.loginHint') }}</p>
        </aside>
      </div>
    </div>
  </div>
</template>

<style scoped>
.kawaii-market-page { overflow-wrap: anywhere; }
.market-title { font-weight: 600; letter-spacing: -.025em; }
.summary dd { color: var(--primary); }
.filters, .product, .plan, .detail, .selection-strip, .empty {
  min-width: 0;
  padding: clamp(1rem, 1.6vw, 1.25rem);
  border-radius: var(--radius);
  border: 1px solid var(--border);
  background: var(--card);
  box-shadow: var(--surface-shadow);
}
.filters label { min-width: 0; }
.source-tab {
  flex: 1 1 auto;
  min-height: 2rem;
  padding: .25rem .625rem;
  border: 1px solid var(--border);
  border-radius: var(--radius);
  font-size: .875rem;
  font-weight: 500;
}
.source-tab:hover { background: var(--muted); }
.source-tab[aria-pressed=true] {
  background: color-mix(in srgb, var(--primary) 10%, var(--card));
  border-color: color-mix(in srgb, var(--primary) 35%, transparent);
  color: var(--primary);
}
@media (pointer: coarse), (max-width: 767px) {
  .source-tab { min-height: 2.75rem; }
}
.empty {
  display: grid;
  justify-items: center;
  gap: 1rem;
  padding: 2rem;
  margin-top: 1.5rem;
  border-style: dashed;
  text-align: center;
  color: var(--muted-foreground);
}
.product, .plan, .detail {
  text-align: left;
  scroll-margin-top: calc(var(--site-header-height) + 1rem);
}
.product, .plan {
  transition: border-color .15s, box-shadow .15s, background-color .15s;
}
.product { display: flex; flex-direction: column; }
.plan { width: 100%; padding: .875rem; box-shadow: none; }
.product:hover, .plan:hover { border-color: var(--input); }
.product[aria-pressed=true], .plan[aria-pressed=true] {
  background: color-mix(in srgb, var(--primary) 4%, var(--card));
  border-color: var(--primary);
  box-shadow: inset 0 0 0 1px var(--primary);
}
.product-icon {
  display: grid;
  place-items: center;
  flex: 0 0 2.5rem;
  height: 2.5rem;
  background: var(--muted);
  border-radius: var(--radius);
  color: var(--muted-foreground);
}
.product[aria-pressed=true] .product-icon { color: var(--primary); background: color-mix(in srgb, var(--primary) 10%, transparent); }
.region {
  display: inline-flex;
  align-items: center;
  gap: .375rem;
  padding: .25rem .5rem;
  border-radius: var(--radius);
  background: var(--muted);
  color: var(--muted-foreground);
}
.specs { padding: .5rem; border-radius: var(--radius); background: color-mix(in srgb, var(--muted) 50%, transparent); }
.status {
  display: inline-flex;
  align-items: center;
  gap: .35rem;
  font-size: .8125rem;
  font-weight: 500;
  color: var(--success);
}
.status::before { content: ''; width: .45rem; height: .45rem; border-radius: 50%; background: currentColor; }
.status.sold-out { color: var(--warning); }
.quote { margin-top: .75rem; font-size: .875rem; }
.quote > div { display: flex; gap: .75rem; justify-content: space-between; padding-block: .5rem; border-bottom: 1px solid var(--border); }
.quote dt { color: var(--muted-foreground); }
.quote dd { font-weight: 600; font-variant-numeric: tabular-nums; text-align: right; }
.selection-strip {
  position: sticky;
  bottom: max(.5rem, env(safe-area-inset-bottom));
  z-index: 10;
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: .5rem;
  padding: .75rem;
  margin-top: 1rem;
  box-shadow: 0 2px 16px rgb(0 0 0 / .12);
}
.selection-strip .btn { padding-inline: .6rem; }
@media (max-width: 30rem) {
  .selection-strip p { flex-basis: 100%; }
  .selection-strip .btn { flex: 1 1 auto; }
}
@media (min-width: 70rem) {
  .catalog { grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr); }
  .selection-strip { display: none; }
  .detail {
    position: sticky;
    top: calc(var(--site-header-height) + 1rem);
    max-height: calc(100dvh - var(--site-header-height) - 2rem);
    overflow-y: auto;
    overscroll-behavior: contain;
  }
}
</style>
