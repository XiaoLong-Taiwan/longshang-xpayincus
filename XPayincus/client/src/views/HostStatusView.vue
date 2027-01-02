<script setup lang="ts">
import { computed, onActivated, onDeactivated, onMounted, onUnmounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api'
import { monitoringValue } from '@/utils/monitoringReadings'
import { getLocalizedCountryName } from '@/utils/countryDisplay'
import FlagIcon from '@/components/FlagIcon.vue'

interface HostStatusPackage {
  id: number
  name: string
}

interface HostStatus {
  id: number
  displayName: string | null
  category: string | null
  source: 'realtime' | 'heartbeat' | null
  countryCode: string | null
  packages: HostStatusPackage[]
  sampledAt: string | null
  cpuPercent: number | null
  ramPercent: number | null
  diskPercent: number | null
  swapPercent: number | null
  rxBytesPerSecond: number | null
  txBytesPerSecond: number | null
}

const { t, locale } = useI18n()
const hosts = ref<HostStatus[]>([])
const loading = ref(true)
const error = ref(false)
const now = ref(Date.now())
const realtimeFreshnessMs = 15000
const checkedAt = ref<Date>()
const countryFilter = ref('')
const countrySearch = ref('')
const packageFilter = ref('')
const categoryFilter = ref('')
let refreshTimer: ReturnType<typeof setTimeout> | undefined
let ageTimer: ReturnType<typeof setInterval> | undefined
const requestPending = ref(false)
let refreshRequested = false
let active = false

const sampleDotClass = {
  realtime: 'bg-green-500',
  heartbeat: 'bg-amber-500',
  stale: 'bg-amber-500',
  error: 'bg-rose-500',
  noSample: 'bg-gray-500'
}

const categories = computed(() => [...new Set(hosts.value.map(host => host.category).filter((category): category is string => Boolean(category)))].sort((a, b) => a.localeCompare(b, locale.value)))
const countries = computed(() => [...new Set(hosts.value
  .map(host => host.countryCode?.trim().toLowerCase())
  .filter((code): code is string => Boolean(code)))]
  .map(code => ({ code, name: getCountryName(code) }))
  .sort((a, b) => a.name.localeCompare(b.name, locale.value)))
const visibleCountries = computed(() => {
  const query = countrySearch.value.trim().toLocaleLowerCase(locale.value)
  const matches = !query
    ? countries.value
    : countries.value.filter(country => `${country.name} ${country.code}`.toLocaleLowerCase(locale.value).includes(query))
  if (countryFilter.value && !matches.some(country => country.code === countryFilter.value)) {
    const selected = countries.value.find(country => country.code === countryFilter.value)
    return selected ? [selected, ...matches] : matches
  }
  return matches
})
const packages = computed(() => {
  const entries = new Map<number, string>()
  for (const host of hosts.value) {
    for (const item of host.packages || []) entries.set(item.id, item.name)
  }
  return [...entries].map(([id, name]) => ({ id, name })).sort((a, b) => a.name.localeCompare(b.name, locale.value))
})
const filteredHosts = computed(() => hosts.value.filter(host =>
  (!countryFilter.value || host.countryCode?.trim().toLowerCase() === countryFilter.value) &&
  (!countrySearch.value || (() => {
    const code = host.countryCode?.trim().toLowerCase() || ''
    const name = code ? getCountryName(code) : ''
    const query = countrySearch.value.trim().toLocaleLowerCase(locale.value)
    return `${name} ${code}`.toLocaleLowerCase(locale.value).includes(query)
  })()) &&
  (!packageFilter.value || host.packages?.some(item => String(item.id) === packageFilter.value)) &&
  (!categoryFilter.value || host.category === categoryFilter.value)
))
const hasFilters = computed(() => Boolean(countryFilter.value || countrySearch.value || packageFilter.value || categoryFilter.value))
const relativeTime = computed(() => new Intl.RelativeTimeFormat(locale.value))
const hostCards = computed(() => filteredHosts.value.map(host => {
  const timestamp = host.sampledAt ? Date.parse(host.sampledAt) : NaN
  const hasSample = Number.isFinite(timestamp)
  const ageMs = hasSample ? Math.max(0, now.value - timestamp) : 0
  const seconds = Math.floor(ageMs / 1000)
  const status: keyof typeof sampleDotClass = error.value ? 'error' : getSampleStatus(host.source, hasSample, ageMs)
  return {
    host,
    countryName: host.countryCode ? getCountryName(host.countryCode) : null,
    status,
    sampledAt: hasSample ? new Date(timestamp).toLocaleString(locale.value) : t('hostStatus.noValue'),
    age: hasSample ? formatSampleAge(seconds) : null
  }
}))

function getCountryName(code: string): string {
  return getLocalizedCountryName(code, locale.value, (key, fallback) => String(t(key, fallback)))
}

function clearFilters() {
  countryFilter.value = ''
  countrySearch.value = ''
  packageFilter.value = ''
  categoryFilter.value = ''
}

function getSampleStatus(source: HostStatus['source'], hasSample: boolean, ageMs: number) {
  if (!hasSample || !source) return 'noSample'
  if (source === 'heartbeat') return 'heartbeat'
  return ageMs > realtimeFreshnessMs ? 'stale' : 'realtime'
}

function formatSampleAge(seconds: number): string {
  const formatter = relativeTime.value
  if (seconds >= 86400) return formatter.format(-Math.floor(seconds / 86400), 'day')
  if (seconds >= 3600) return formatter.format(-Math.floor(seconds / 3600), 'hour')
  if (seconds >= 60) return formatter.format(-Math.floor(seconds / 60), 'minute')
  return formatter.format(-seconds, 'second')
}

function scheduleRefresh() {
  clearTimeout(refreshTimer)
  if (active && document.visibilityState === 'visible') {
    refreshTimer = setTimeout(() => void loadHosts(false), 3000)
  }
}

async function loadHosts(showLoading = false) {
  if (!active || document.visibilityState !== 'visible') return
  if (requestPending.value) {
    refreshRequested = true
    return
  }
  clearTimeout(refreshTimer)
  requestPending.value = true
  if (showLoading) loading.value = true
  try {
    const result = await api.hostStatus.list()
    if (!active) return
    hosts.value = (result.hosts || []).map(host => ({
      ...host,
      countryCode: host.countryCode?.trim().toLowerCase() || null,
      packages: Array.isArray(host.packages) ? host.packages : []
    }))
    checkedAt.value = new Date()
    error.value = false
  } catch {
    if (active) error.value = true
  } finally {
    const refreshAgain = refreshRequested
    refreshRequested = false
    requestPending.value = false
    if (active) {
      now.value = Date.now()
      loading.value = false
      if (refreshAgain && document.visibilityState === 'visible') void loadHosts(false)
      else scheduleRefresh()
    }
  }
}

function formatPercent(value: number | null) {
  return monitoringValue(value, 'usagePercent', locale.value)
}

function formatRate(value: number | null) {
  return monitoringValue(value, 'bytesPerSecond', locale.value)
}

function startSampleClock() {
  now.value = Date.now()
  ageTimer = setInterval(() => { now.value = Date.now() }, 1000)
}

function handleVisibilityChange() {
  clearTimeout(refreshTimer)
  clearInterval(ageTimer)
  if (document.visibilityState === 'visible') {
    startSampleClock()
    void loadHosts(false)
  }
}

function activate() {
  if (active) return
  active = true
  document.addEventListener('visibilitychange', handleVisibilityChange)
  handleVisibilityChange()
}

function deactivate() {
  active = false
  refreshRequested = false
  clearTimeout(refreshTimer)
  clearInterval(ageTimer)
  document.removeEventListener('visibilitychange', handleVisibilityChange)
}

onMounted(activate)
onActivated(activate)
onDeactivated(deactivate)
onUnmounted(deactivate)
</script>

<template>
  <div class="mx-auto max-w-7xl space-y-5 p-4 sm:p-6 lg:p-8">
    <header class="rounded-xl border border-themed bg-themed-surface/80 p-5 shadow-sm sm:p-6">
      <div class="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
        <div class="min-w-0">
          <h1 class="text-2xl font-semibold tracking-tight text-themed sm:text-3xl">{{ t('hostStatus.title') }}</h1>
          <p class="mt-2 max-w-2xl text-sm leading-6 text-themed-muted">{{ t('hostStatus.description') }}</p>
        </div>
        <button type="button" class="btn btn-secondary inline-flex shrink-0 items-center justify-center gap-2 self-start" :disabled="requestPending" @click="loadHosts()">
          {{ t('common.refresh') }}
        </button>
      </div>
    </header>

    <section class="rounded-xl border border-themed bg-themed-surface/60 p-4 shadow-sm sm:p-5" :aria-label="t('hostStatus.title')">
      <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <label class="grid min-w-0 gap-1.5 text-xs font-medium text-themed-muted">
          {{ t('hostStatus.country') }}
          <select v-model="countryFilter" class="w-full min-w-0 rounded-lg border-themed bg-themed-surface px-3 py-2.5 text-sm text-themed">
            <option value="">{{ t('hostStatus.allCountries') }}</option>
            <option v-for="country in visibleCountries" :key="country.code" :value="country.code">{{ country.name }} ({{ country.code.toUpperCase() }})</option>
          </select>
        </label>
        <label class="grid min-w-0 gap-1.5 text-xs font-medium text-themed-muted">
          {{ t('hostStatus.countrySearch') }}
          <input v-model="countrySearch" type="search" autocomplete="off" :placeholder="t('common.searchPlaceholder')" class="w-full min-w-0 rounded-lg border-themed bg-themed-surface px-3 py-2.5 text-sm text-themed placeholder:text-themed-muted" />
        </label>
        <label class="grid min-w-0 gap-1.5 text-xs font-medium text-themed-muted">
          {{ t('hostStatus.package') }}
          <select v-model="packageFilter" class="w-full min-w-0 rounded-lg border-themed bg-themed-surface px-3 py-2.5 text-sm text-themed">
            <option value="">{{ t('hostStatus.allPackages') }}</option>
            <option v-for="item in packages" :key="item.id" :value="String(item.id)">{{ item.name }}</option>
          </select>
        </label>
        <label class="grid min-w-0 gap-1.5 text-xs font-medium text-themed-muted">
          {{ t('hostStatus.category') }}
          <select v-model="categoryFilter" class="w-full min-w-0 rounded-lg border-themed bg-themed-surface px-3 py-2.5 text-sm text-themed">
            <option value="">{{ t('hostStatus.allCategories') }}</option>
            <option v-for="category in categories" :key="category" :value="category">{{ category }}</option>
          </select>
        </label>
      </div>
      <div class="mt-4 flex flex-col gap-3 border-t border-themed pt-4 text-sm sm:flex-row sm:items-center sm:justify-between">
        <div class="flex flex-wrap items-center gap-2 text-themed-muted" role="status" aria-live="polite">
          <span class="rounded-full bg-themed-secondary/70 px-2.5 py-1 text-xs font-medium text-themed">{{ t('hostStatus.results', { count: filteredHosts.length }) }}</span>
          <span v-if="filteredHosts.length !== hosts.length">{{ t('hostStatus.resultsTotal', { count: hosts.length }) }}</span>
        </div>
        <div class="flex flex-wrap items-center gap-3 text-xs leading-5 text-themed-muted">
          <span class="max-w-full break-words">{{ t('instanceUX.statusRefresh') }}</span>
          <time v-if="checkedAt" class="max-w-full break-words" :datetime="checkedAt.toISOString()">{{ t('instanceUX.lastChecked') }} · {{ checkedAt.toLocaleString(locale) }}</time>
          <button v-if="hasFilters" type="button" class="text-themed underline decoration-themed/50 underline-offset-4 hover:text-themed" @click="clearFilters">{{ t('hostStatus.clearFilters') }}</button>
        </div>
      </div>
    </section>

    <p v-if="error && !loading && hosts.length" role="status" class="rounded-xl border border-amber-500/40 bg-amber-500/5 px-4 py-3 text-sm leading-6 text-amber-700 dark:text-amber-300">{{ t('hostStatus.refreshFailed') }} <button class="ml-1 underline underline-offset-4" @click="loadHosts(false)">{{ t('hostStatus.retry') }}</button></p>
    <div v-if="loading" class="rounded-xl border border-themed bg-themed-surface/60 py-16 text-center text-sm text-themed-muted">{{ t('hostStatus.loading') }}</div>
    <div v-else-if="error && !hosts.length" class="rounded-xl border border-themed bg-themed-surface/60 px-4 py-16 text-center">
      <p class="text-sm text-themed-muted">{{ t('hostStatus.loadFailed') }}</p>
      <button class="mt-4 rounded-lg border border-themed px-4 py-2 text-sm text-themed transition-colors hover:bg-themed-surface" @click="loadHosts(true)">{{ t('hostStatus.retry') }}</button>
    </div>
    <div v-else-if="!hostCards.length" class="rounded-xl border border-dashed border-themed bg-themed-surface/60 px-4 py-16 text-center text-sm text-themed-muted">{{ t('hostStatus.empty') }}</div>
    <section v-else class="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
      <article v-for="{ host, countryName, status, sampledAt, age } in hostCards" :key="host.id" class="min-w-0 overflow-hidden rounded-xl border border-themed bg-themed-surface shadow-sm [overflow-wrap:anywhere]">
        <div class="flex items-start justify-between gap-3 border-b border-themed bg-themed-secondary/20 px-5 py-4">
          <div class="flex min-w-0 items-center gap-2.5">
            <FlagIcon v-if="host.countryCode" :code="host.countryCode" class="shrink-0" />
            <div class="min-w-0">
              <h2 class="truncate text-base font-semibold text-themed">{{ host.displayName || t('hostStatus.hostId', { id: host.id }) }}</h2>
              <p v-if="host.displayName" class="mt-0.5 text-xs text-themed-muted">{{ t('hostStatus.hostId', { id: host.id }) }}</p>
              <p v-if="countryName" class="mt-1 text-xs text-themed-muted">{{ countryName }} <span v-if="host.countryCode">({{ host.countryCode.toUpperCase() }})</span></p>
            </div>
          </div>
          <span class="inline-flex shrink-0 items-center gap-1.5 rounded-full border border-themed bg-themed-surface px-2.5 py-1 text-xs text-themed-muted">
            <span aria-hidden="true" class="h-2 w-2 shrink-0 rounded-full" :class="sampleDotClass[status]" />
            {{ t(`hostStatus.${status}`) }}
          </span>
        </div>
        <div class="px-5 py-4">
          <p class="text-xs leading-5 text-themed-muted">
            {{ t('hostStatus.sampledAt', { time: sampledAt }) }}<span v-if="age"> · {{ age }}</span>
          </p>
          <div class="mt-3 flex flex-wrap gap-1.5">
            <span v-if="host.category" class="rounded-full border border-themed px-2.5 py-1 text-xs text-themed">{{ host.category }}</span>
            <span v-for="item in host.packages" :key="item.id" class="rounded-full border border-themed px-2.5 py-1 text-xs text-themed-muted">{{ item.name }}</span>
          </div>
          <dl class="mt-4 grid grid-cols-2 gap-3 text-sm">
            <div class="rounded-lg border border-themed bg-themed-secondary/30 p-3">
              <dt class="text-xs text-themed-muted">{{ t('hostStatus.cpu') }}</dt>
              <dd class="mt-1 font-medium tabular-nums text-themed">{{ formatPercent(host.cpuPercent) }}</dd>
            </div>
            <div class="rounded-lg border border-themed bg-themed-secondary/30 p-3">
              <dt class="text-xs text-themed-muted">{{ t('hostStatus.ram') }}</dt>
              <dd class="mt-1 font-medium tabular-nums text-themed">{{ formatPercent(host.ramPercent) }}</dd>
            </div>
            <div class="rounded-lg border border-themed bg-themed-secondary/30 p-3">
              <dt class="text-xs text-themed-muted">{{ t('hostStatus.disk') }}</dt>
              <dd class="mt-1 font-medium tabular-nums text-themed">{{ formatPercent(host.diskPercent) }}</dd>
            </div>
            <div class="rounded-lg border border-themed bg-themed-secondary/30 p-3">
              <dt class="text-xs text-themed-muted">{{ t('hostStatus.swap') }}</dt>
              <dd class="mt-1 font-medium tabular-nums text-themed">{{ formatPercent(host.swapPercent) }}</dd>
            </div>
          </dl>
          <div class="mt-4 rounded-lg border border-themed bg-themed-secondary/20 p-3">
            <h3 class="text-xs font-medium text-themed-muted">{{ t('hostStatus.network') }}</h3>
            <dl class="mt-2 grid grid-cols-2 gap-3 text-sm">
              <div>
                <dt class="text-xs text-themed-muted">{{ t('hostStatus.receive') }}</dt>
                <dd class="mt-1 font-medium tabular-nums text-themed">{{ formatRate(host.rxBytesPerSecond) }}</dd>
              </div>
              <div>
                <dt class="text-xs text-themed-muted">{{ t('hostStatus.transmit') }}</dt>
                <dd class="mt-1 font-medium tabular-nums text-themed">{{ formatRate(host.txBytesPerSecond) }}</dd>
              </div>
            </dl>
          </div>
        </div>
      </article>
    </section>
  </div>
</template>
