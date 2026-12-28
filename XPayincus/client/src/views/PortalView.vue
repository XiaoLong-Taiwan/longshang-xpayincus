<script setup lang="ts">
import { computed, defineAsyncComponent, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { ArrowRight, Check, CircleAlert, Globe2, Server } from 'lucide-vue-next'
import api from '@/api'
import { usePageSeo } from '@/composables/usePageSeo'
import { useAuthStore } from '@/stores/auth'
import { useBrand } from '@/composables/useBrand'
import { useConfigStore } from '@/stores/config'
import { useCatalogDisplay } from '@/composables/useCatalogDisplay'
import { useCatalogComparison } from '@/stores/catalogComparison'
import CatalogComparison from '@/components/public/CatalogComparison.vue'
import {
  availablePublicRegions, catalogCandidates, catalogFilterQuery, parseCatalogFilters, publicPlanKey,
  type PublicPackage, type PublicRegion
} from '@/utils/publicCatalog'
import { dashboardPath, loginPath, marketPath } from '@/utils/app-paths'
import { helpPath } from '@/utils/app-paths'

defineOptions({ name: 'PortalView' })

const TermsOfServiceModal = defineAsyncComponent(() => import('@/components/TermsOfServiceModal.vue'))
const router = useRouter()
const { t, locale } = useI18n()
const authStore = useAuthStore()
const config = useConfigStore()
const comparison = useCatalogComparison()
const brand = useBrand()
const { capacity, cpu, network, traffic, regionLabel, startingPrice, periodPrice, monthlyPrice, cycle } = useCatalogDisplay()

const packages = ref<PublicPackage[]>([])
const regions = ref<PublicRegion[]>([])
const loading = ref(true)
const loadError = ref(false)
const regionError = ref(false)
const updatedAt = ref<Date>()
const termsOpen = ref(false)
const purpose = ref<'' | 'web' | 'dev' | 'vm'>('')
const region = ref('')
const budget = ref<number | ''>('')
const budgetInvalid = computed(() => parseCatalogFilters({ maxPrice: budget.value }).invalid)
const filters = computed(() => parseCatalogFilters({
  minRam: purpose.value === 'web' ? 1024 : purpose.value === 'dev' ? 2048 : '',
  type: purpose.value === 'vm' ? 'vm' : '',
  maxPrice: budget.value
}).filters)
const available = computed(() => packages.value.filter(pkg => !pkg.soldOut))
const availableRegions = computed(() => availablePublicRegions(regions.value, available.value))
const matches = computed(() => {
  const selected = regions.value.find(item => item.code === region.value)
  const candidates = selected ? packages.value.filter(pkg => selected.packageIds.includes(pkg.id)) : packages.value
  return catalogCandidates(candidates, filters.value)
})
const inStock = computed(() => matches.value.filter(pkg => !pkg.soldOut))
const spotlight = computed(() => inStock.value.slice(0, 4))
const firstOffer = computed(() => inStock.value[0])
const soldOut = computed(() => matches.value.find(pkg => pkg.soldOut && pkg.plans.length))
const purposes = computed(() => [
  { id: 'web' as const, name: t('catalogUX.website'), rule: t('catalogUX.webReason') },
  { id: 'dev' as const, name: t('catalogUX.development'), rule: t('catalogUX.devReason') },
  { id: 'vm' as const, name: t('catalogUX.fullVm'), rule: t('catalogUX.vmReason') }
])
const reason = computed(() => purposes.value.find(item => item.id === purpose.value)?.rule || t('catalogUX.defaultReason'))
const sources = computed(() => (['official', 'market'] as const).map(source => ({
  source,
  label: source === 'official' ? t('publicSite.market.official') : t('publicSite.market.market'),
  count: available.value.filter(pkg => pkg.sourceType === source).length
})))
const questions = computed(() => [
  { q: t('catalogUX.ipQuestion'), a: t('catalogUX.ipAnswer') },
  { q: t('catalogUX.vmQuestion'), a: t('catalogUX.vmAnswer') },
  { q: t('catalogUX.sourceQuestion'), a: t('catalogUX.sourceAnswer') }
])
const email = computed(() => {
  const contact = config.loaded && config.footerContactEmail?.trim()
  return contact && /^[^\s@?&#]+@[^\s@?&#]+\.[^\s@?&#]+$/.test(contact) ? contact : ''
})
const telegram = computed(() => {
  const link = config.loaded && config.footerTelegramLink?.trim()
  return link && /^https:\/\/t\.me\/[a-z\d_+-]+\/?$/i.test(link) ? link : ''
})

usePageSeo(() => ({
  title: `${brand.brandName} - ${brand.brandSubtitle}`,
  description: brand.brandSubtitle,
  canonical: `${window.location.origin}/`,
  keywords: t('publicSite.seo.keywords').replace(/Incudal/g, brand.brandName)
}))

function marketLink(pkg?: PublicPackage, notify = false) {
  const plan = pkg?.plans[0]
  return {
    path: marketPath(),
    query: {
      ...catalogFilterQuery(filters.value),
      source: pkg?.sourceType ?? 'all',
      region: region.value || undefined,
      package: pkg?.id,
      plan: plan?.id,
      stock: pkg ? undefined : '1',
      details: pkg && !notify ? '1' : undefined,
      notify: notify ? '1' : undefined
    }
  }
}

function resetFilters() {
  purpose.value = ''
  region.value = ''
  budget.value = ''
}

function goToConsole() {
  if (authStore.isAuthenticated) {
    void router.push(dashboardPath())
    return
  }
  void router.push(loginPath())
}

async function loadRegions() {
  regionError.value = false
  try {
    const response = await api.packages.getPublicRegions()
    if (!Array.isArray(response.regions)) throw new Error()
    regions.value = response.regions
  } catch {
    regionError.value = true
  }
}

async function loadCatalog() {
  loading.value = true
  loadError.value = false
  void config.loadPublicConfig()
  try {
    const response = await api.packages.listPublic()
    if (!Array.isArray(response.packages)) throw new Error()
    packages.value = catalogCandidates(response.packages as unknown as PublicPackage[], parseCatalogFilters().filters)
    comparison.refresh(packages.value, 'all')
    updatedAt.value = new Date()
  } catch {
    loadError.value = true
  } finally {
    loading.value = false
  }
}

onMounted(() => {
  void loadCatalog()
  void loadRegions()
})
</script>

<template>
  <div class="kawaii-page kawaii-home-page portal text-themed">
    <div class="mx-auto w-full max-w-7xl px-4 pb-14 sm:px-6 lg:px-8">
      <section class="hero">
        <div class="min-w-0">
          <p class="flex items-center gap-2 text-sm font-semibold text-themed-muted">
            <Server :size="17" aria-hidden="true" /> {{ brand.brandName }} · {{ t('publicSite.portal.heroTitlePrimary') }}
          </p>
          <h1 class="hero-title">{{ t('catalogUX.title') }}</h1>
          <p class="mt-4 max-w-lg text-sm leading-7 text-themed-muted sm:text-base">{{ t('catalogUX.intro') }}</p>
          <div class="mt-6 flex flex-wrap gap-3">
            <RouterLink class="action primary" :to="marketLink()">
              {{ t('catalogUX.viewStock') }} <ArrowRight :size="17" aria-hidden="true" />
            </RouterLink>
            <button type="button" class="action" @click="goToConsole">
              {{ authStore.isAuthenticated ? t('catalogUX.console') : t('publicSite.actions.signIn') }}
            </button>
          </div>
          <div v-if="!loading && !loadError && comparison.plans.length" class="mt-4 flex flex-wrap items-center gap-x-4 text-sm">
            <a class="link" href="#catalog-comparison">{{ t('catalogUX.resume', { count: comparison.plans.length }) }}</a>
            <button type="button" class="link" @click="comparison.clear">{{ t('catalogUX.clearAll') }}</button>
          </div>
        </div>

        <div class="hero-panel" role="status" :aria-busy="loading">
          <template v-if="loading">
            <span class="sr-only">{{ t('common.loading') }}</span>
            <div class="kawaii-skeleton h-5 w-2/5 rounded-lg"></div>
            <div class="kawaii-skeleton mt-6 h-9 w-3/4 rounded-lg"></div>
            <div class="kawaii-skeleton mt-6 h-12 rounded-lg"></div>
          </template>
          <template v-else-if="loadError">
            <CircleAlert :size="26" aria-hidden="true" />
            <p class="mt-4 font-semibold">{{ t('catalogUX.loadError') }}</p>
            <button type="button" class="action mt-5" @click="loadCatalog">{{ t('common.retry') }}</button>
          </template>
          <template v-else-if="!packages.length">
            <p class="font-semibold">{{ t('publicSite.market.noPackages') }}</p>
            <RouterLink class="link" :to="helpPath()">{{ t('publicSite.nav.help') }}</RouterLink>
          </template>
          <template v-else-if="firstOffer">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <span class="flex items-center gap-2 text-sm font-semibold">
                <span class="h-2 w-2 rounded-full bg-green-500"></span>{{ t('catalogUX.available', { count: inStock.length }) }}
              </span>
              <span class="text-sm text-themed-muted">{{ firstOffer.instance_type === 'vm' ? 'KVM' : 'LXC' }} · {{ network(firstOffer) }}</span>
            </div>
            <h2 class="mt-5 text-xl font-bold tracking-tight sm:text-2xl">{{ firstOffer.name }}</h2>
            <p class="mt-1 text-sm text-themed-muted">{{ firstOffer.plans[0]?.name || t('catalogUX.packageLimits') }}</p>
            <dl class="mt-5 grid grid-cols-3 gap-2">
              <div><dt>CPU</dt><dd>{{ cpu(firstOffer.plans[0] ? firstOffer.plans[0].cpu : firstOffer.cpu_max) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.memory') }}</dt><dd>{{ capacity(firstOffer.plans[0] ? firstOffer.plans[0].memory : firstOffer.memory_max) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.disk') }}</dt><dd>{{ capacity(firstOffer.plans[0] ? firstOffer.plans[0].disk : firstOffer.disk_max) }}</dd></div>
            </dl>
            <div class="mt-5 flex flex-wrap items-center justify-between gap-2 border-t border-themed pt-3">
              <strong>{{ startingPrice(firstOffer) }}</strong>
              <RouterLink class="link" :to="marketLink(firstOffer)">{{ t('catalogUX.viewSpecs') }} <ArrowRight :size="15" aria-hidden="true" /></RouterLink>
            </div>
          </template>
          <template v-else>
            <p class="font-semibold">{{ soldOut ? t('publicSite.market.soldOut') : t('publicSite.market.noResults') }}</p>
            <p v-if="soldOut" class="mt-2 text-sm">{{ soldOut.name }} · {{ soldOut.plans[0].name }}</p>
            <RouterLink v-if="soldOut" class="action mt-4" :to="marketLink(soldOut, true)">{{ t('publicSite.market.stockSubscribe') }}</RouterLink>
            <button v-if="available.length" type="button" class="link mt-3 block" @click="resetFilters">{{ t('catalogUX.relax') }}</button>
            <RouterLink v-else class="link mt-3 block" :to="{ path: marketPath(), query: { source: 'all' } }">{{ t('catalogUX.browseAll') }}</RouterLink>
          </template>
        </div>
      </section>

      <section v-if="loading || (!loadError && packages.length)" class="border-y border-themed py-4">
        <div v-if="loading" class="grid grid-cols-3 gap-5" aria-hidden="true">
          <div v-for="i in 3" :key="i" class="kawaii-skeleton h-7 rounded-lg"></div>
        </div>
        <template v-else>
          <div class="flex flex-wrap items-center gap-x-6 gap-y-1 text-sm">
            <RouterLink v-for="item in sources" :key="item.source" :to="{ path: marketPath(), query: { source: item.source, stock: '1' } }" class="link">
              {{ item.label }} <strong class="text-base">{{ item.count }}</strong>
            </RouterLink>
            <RouterLink v-if="availableRegions.length" class="link" :to="{ path: marketPath(), query: { source: 'all', stock: '1' } }">
              <Globe2 :size="16" aria-hidden="true" /> {{ t('catalogUX.regions') }} <strong class="text-base">{{ availableRegions.length }}</strong>
            </RouterLink>
            <button v-if="regionError" class="link" type="button" @click="loadRegions">{{ t('catalogUX.regionRetry') }}</button>
            <time v-if="updatedAt" class="text-xs text-themed-muted sm:ml-auto" :datetime="updatedAt.toISOString()">{{ t('catalogUX.updated', { time: updatedAt.toLocaleTimeString(locale) }) }}</time>
          </div>
          <p class="text-xs leading-5 text-themed-muted">{{ t('catalogUX.scope') }}</p>
        </template>
      </section>

      <section v-if="!loading && !loadError && packages.length" class="mt-10">
        <header class="mb-5 flex flex-wrap items-center justify-between gap-2">
          <h2 class="section-title">{{ t('catalogUX.find') }}</h2>
          <RouterLink class="link" :to="{ path: marketPath(), query: { source: 'all' } }">{{ t('catalogUX.browseAll') }} <ArrowRight :size="16" aria-hidden="true" /></RouterLink>
        </header>
        <div class="grid items-start gap-5 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
          <div>
            <fieldset class="flex flex-wrap gap-2">
              <legend class="sr-only">{{ t('catalogUX.purpose') }}</legend>
              <button v-for="entry in purposes" :key="entry.id" type="button" class="action" :aria-pressed="purpose === entry.id" @click="purpose = purpose === entry.id ? '' : entry.id">
                <Check v-if="purpose === entry.id" :size="15" aria-hidden="true" />{{ entry.name }}
              </button>
            </fieldset>
            <div class="mt-4 grid gap-3 text-sm sm:grid-cols-2">
              <label class="min-w-0">
                {{ t('publicSite.market.summary.regions') }}
                <select v-model="region" class="input mt-1 w-full" :disabled="!regions.length">
                  <option value="">{{ t('publicSite.market.allRegions') }}</option>
                  <option v-for="item in regions" :key="item.code" :value="item.code">{{ regionLabel(item.code) }}</option>
                </select>
              </label>
              <label class="min-w-0">
                {{ config.freeSiteMode ? t('catalogUX.creditBudget') : t('catalogUX.budget') }}
                <input v-model.number="budget" class="input mt-1 w-full" type="number" min="0" max="999999.99" step="0.01" inputmode="decimal" :aria-invalid="budgetInvalid" :placeholder="t('common.unlimited')" />
              </label>
            </div>
            <p v-if="budgetInvalid" role="alert" class="mt-2 text-sm text-red-600 dark:text-red-400">{{ t('catalogUX.invalidFilters') }}</p>
          </div>
          <div class="rounded-xl border border-themed p-4 text-sm leading-6" aria-live="polite">
            <strong class="text-base">{{ t('catalogUX.available', { count: inStock.length }) }}</strong>
            <p class="mt-1 text-themed-muted">{{ inStock.length ? reason : t('catalogUX.changeFilters') }}</p>
            <RouterLink v-if="inStock.length" class="link mr-4" :to="marketLink()">{{ t('catalogUX.viewStock') }}</RouterLink>
            <button type="button" class="link" @click="resetFilters">{{ t('common.reset') }}</button>
          </div>
        </div>
        <p v-if="config.freeSiteMode" class="mt-4 text-sm text-themed-muted">{{ t('catalogUX.freeSite') }}</p>
        <div v-if="spotlight.length" class="mt-7 grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
          <article v-for="pkg in spotlight" :key="pkg.id" class="plan">
            <p class="text-xs font-medium text-themed-muted">{{ pkg.sourceType === 'official' ? t('publicSite.market.official') : t('publicSite.market.market') }} · {{ pkg.instance_type === 'vm' ? 'KVM' : 'LXC' }}</p>
            <h3 class="mt-2 text-lg font-bold">{{ pkg.name }}</h3>
            <p class="mt-1 text-sm text-themed-muted">{{ pkg.plans[0]?.name || t('catalogUX.packageLimits') }}</p>
            <p class="mt-4 font-bold">{{ pkg.plans[0] ? periodPrice(pkg.plans[0]) + ' / ' + cycle(pkg.plans[0]) : startingPrice(pkg) }}</p>
            <p v-if="pkg.plans[0]" class="mt-1 text-sm text-themed-muted">{{ monthlyPrice(pkg.plans[0]) }}</p>
            <dl class="specs">
              <div><dt>CPU</dt><dd>{{ cpu(pkg.plans[0] ? pkg.plans[0].cpu : pkg.cpu_max) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.memory') }}</dt><dd>{{ capacity(pkg.plans[0] ? pkg.plans[0].memory : pkg.memory_max) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.disk') }}</dt><dd>{{ capacity(pkg.plans[0] ? pkg.plans[0].disk : pkg.disk_max) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.traffic') }}</dt><dd>{{ traffic(pkg.plans[0] ? pkg.plans[0].trafficLimit : pkg.monthly_traffic_limit) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.network') }}</dt><dd>{{ network(pkg) }}</dd></div>
            </dl>
            <details class="mb-4 text-sm leading-6">
              <summary class="cursor-pointer py-2 font-medium">{{ t('catalogUX.why') }}</summary>
              <p class="text-themed-muted">{{ reason }} {{ t('catalogUX.caveat') }}</p>
            </details>
            <RouterLink class="action primary mt-auto" :to="marketLink(pkg)">{{ t('catalogUX.viewSpecs') }}</RouterLink>
            <button v-if="pkg.plans[0]" type="button" class="action mt-2" :disabled="comparison.keys.length >= 4 || comparison.keys.includes(publicPlanKey(pkg, pkg.plans[0]))" @click="comparison.add(pkg, pkg.plans[0])">
              {{ comparison.keys.includes(publicPlanKey(pkg, pkg.plans[0])) ? t('catalogUX.added') : t('operations.addCompare') }} ({{ comparison.keys.length }}/4)
            </button>
          </article>
        </div>
        <div v-else class="mt-6 grid gap-4 sm:grid-cols-2">
          <div v-if="soldOut" class="plan">
            <strong>{{ t('publicSite.market.soldOut') }} · {{ soldOut.name }} / {{ soldOut.plans[0].name }}</strong>
            <p class="mt-2 text-sm">{{ cpu(soldOut.plans[0].cpu) }} CPU · {{ capacity(soldOut.plans[0].memory) }} RAM · {{ capacity(soldOut.plans[0].disk) }} · {{ network(soldOut) }}</p>
            <RouterLink class="link mt-2" :to="marketLink(soldOut, true)">{{ t('publicSite.market.stockSubscribe') }}</RouterLink>
          </div>
          <div v-if="available.length" class="plan">
            <strong>{{ t('catalogUX.alternative') }} · {{ available[0].name }}</strong>
            <p class="mt-2 text-sm text-themed-muted">{{ t('catalogUX.relax') }}</p>
            <button type="button" class="link mt-2" @click="resetFilters">{{ t('catalogUX.viewStock') }}</button>
          </div>
          <p v-else-if="!soldOut">{{ t('publicSite.market.soldOut') }}</p>
        </div>
        <CatalogComparison class="mt-6" />
      </section>

      <section class="mt-12 grid gap-5 border-t border-themed pt-9 lg:grid-cols-3">
        <div>
          <h2 class="section-title">{{ t('catalogUX.guide') }}</h2>
          <RouterLink class="link" :to="helpPath()">{{ t('publicSite.nav.help') }} <ArrowRight :size="15" aria-hidden="true" /></RouterLink>
        </div>
        <div class="lg:col-span-2">
          <details v-for="item in questions" :key="item.q" class="border-b border-themed">
            <summary class="cursor-pointer py-4 font-semibold">{{ item.q }}</summary>
            <p class="pb-5 text-sm leading-7 text-themed-muted">{{ item.a }}</p>
          </details>
        </div>
      </section>
      <div class="mt-8 flex flex-wrap items-center gap-x-5 text-sm">
        <button type="button" class="link" @click="termsOpen = true">{{ t('auth.tos.title') }}<span v-if="locale === 'zh-TW'">({{ t('catalogUX.termsLang') }})</span></button>
        <a v-if="email" class="link" :href="'mailto:' + email">{{ email }}</a>
        <a v-if="telegram" class="link" :href="telegram" target="_blank" rel="noopener noreferrer">Telegram</a>
      </div>
      <TermsOfServiceModal v-if="termsOpen" :show="termsOpen" @close="termsOpen = false" />
    </div>
  </div>
</template>

<style scoped>
.portal {
  overflow-wrap: anywhere;
  background: var(--kawaii-bg);
}
.portal::before, .portal::after { content: none !important; }
.hero {
  display: grid;
  align-items: center;
  gap: clamp(1.75rem, 5vw, 5rem);
  padding-block: clamp(2rem, 5vw, 4rem);
}
.hero-title {
  margin-top: 1rem;
  max-width: 12em;
  font-weight: 750;
  font-size: clamp(1.875rem, 4.3vw, 3.75rem);
  letter-spacing: -.035em;
  line-height: 1.15;
  text-wrap: balance;
}
.section-title {
  font-size: clamp(1.375rem, 2.4vw, 1.875rem);
  font-weight: 700;
  letter-spacing: -.025em;
}
.hero-panel, .plan {
  min-width: 0;
  padding: clamp(1rem, 2.5vw, 1.5rem);
  border: 1px solid var(--kawaii-line);
  background: var(--kawaii-surface);
  border-radius: 1rem;
}
.hero-panel { box-shadow: 0 .75rem 2rem rgb(0 0 0 / .05); }
.plan { display: flex; flex-direction: column; }
.specs { margin-block: 1.25rem .5rem; }
.specs > div { display: flex; justify-content: space-between; gap: .75rem; padding-block: .35rem; }
.specs dd { text-align: right; }
dt { color: var(--kawaii-muted); font-size: .825rem; }
dd { font-weight: 600; font-size: .875rem; font-variant-numeric: tabular-nums; }
.action, .link {
  display: inline-flex;
  justify-content: center;
  align-items: center;
  gap: .5rem;
  min-height: 44px;
  font-size: .875rem;
  font-weight: 600;
}
.link:hover { text-decoration: underline; text-underline-offset: .25rem; }
.action {
  padding: .625rem 1rem;
  border-radius: .75rem;
  border: 1px solid var(--kawaii-line-strong);
  text-align: center;
}
.action:hover { border-color: currentColor; }
.primary, .action[aria-pressed=true] {
  background: var(--kawaii-text);
  color: var(--kawaii-bg);
  border-color: var(--kawaii-text);
}
.action:disabled { opacity: .65; cursor: default; }
@media (min-width: 56rem) {
  .hero { grid-template-columns: minmax(0, 1.15fr) minmax(0, 1fr); }
}
</style>
