<script setup lang="ts">
import { computed, defineAsyncComponent, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { ArrowRight, ArrowUpRight, Check, ChevronsDown, CircleAlert, Globe2, LogIn, Server } from 'lucide-vue-next'
import api from '@/api'
import { usePageSeo } from '@/composables/usePageSeo'
import { useAuthStore } from '@/stores/auth'
import { useBrand } from '@/composables/useBrand'
import { useConfigStore } from '@/stores/config'
import { useCatalogDisplay } from '@/composables/useCatalogDisplay'
import { useCatalogComparison } from '@/stores/catalogComparison'
import FlagIcon from '@/components/FlagIcon.vue'
import CatalogComparison from '@/components/public/CatalogComparison.vue'
import {
  availablePublicRegions, catalogCandidates, catalogFilterQuery, parseCatalogFilters, publicPlanKey,
  type PublicPackage, type PublicRegion
} from '@/utils/publicCatalog'
import { dashboardPath, loginPath, marketPath } from '@/utils/app-paths'
import { helpPath } from '@/utils/app-paths'

defineOptions({ name: 'PortalView' })

type HomeTemplate = 'showcase' | 'catalog' | 'minimal'
const homeTemplateStorageKey = 'xpayincus.home-template'

function readHomeTemplate(): HomeTemplate {
  try {
    const value = window.localStorage.getItem(homeTemplateStorageKey)
    return value === 'showcase' || value === 'catalog' || value === 'minimal' ? value : 'catalog'
  } catch {
    return 'catalog'
  }
}

const TermsOfServiceModal = defineAsyncComponent(() => import('@/components/TermsOfServiceModal.vue'))
const router = useRouter()
const { t, locale } = useI18n()
const authStore = useAuthStore()
const config = useConfigStore()
const comparison = useCatalogComparison()
const brand = useBrand()
const heading = computed(() => [t('catalogUX.title'), t('catalogUX.titleAccent')])
const offers = ref<HTMLElement | null>(null)

function focusSection(target: HTMLElement | null) {
  target?.focus({ preventScroll: true })
  target?.scrollIntoView({ block: 'start' })
}

function focusComparison() {
  focusSection(document.getElementById('catalog-comparison'))
}
const { capacity, cpu, network, traffic, regionLabel, startingPrice, periodPrice, monthlyPrice, cycle } = useCatalogDisplay()

const packages = ref<PublicPackage[]>([])
const regions = ref<PublicRegion[]>([])
const loading = ref(true)
const loadError = ref(false)
const regionError = ref(false)
const updatedAt = ref<Date>()
const termsOpen = ref(false)
const homeTemplate = ref<HomeTemplate>(readHomeTemplate())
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
function packageRegionCode(pkg: PublicPackage): string {
  const code = regions.value.find(item => item.packageIds.includes(pkg.id))?.code.trim().toLowerCase()
  return code && /^[a-z]{2}$/.test(code) ? code : 'xx'
}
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
const templateOptions = computed(() => [
  { id: 'catalog' as const, label: t('catalogUX.templateOptions.catalog'), description: t('catalogUX.templateDescriptions.catalog') },
  { id: 'showcase' as const, label: t('catalogUX.templateOptions.showcase'), description: t('catalogUX.templateDescriptions.showcase') },
  { id: 'minimal' as const, label: t('catalogUX.templateOptions.minimal'), description: t('catalogUX.templateDescriptions.minimal') }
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

function selectHomeTemplate(template: HomeTemplate): void {
  homeTemplate.value = template
  try {
    window.localStorage.setItem(homeTemplateStorageKey, template)
  } catch {
    // Private browsing or a disabled storage API should not block the homepage.
  }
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
  <div :class="['kawaii-page', 'kawaii-home-page', 'portal', `home-template-${homeTemplate}`, 'text-themed']">
    <section class="hero" aria-labelledby="store-heading">
      <div class="hero-landscape" aria-hidden="true"></div>
      <div class="public-frame hero-content">
        <div class="home-template-picker" role="group" :aria-label="t('catalogUX.templateLabel')">
          <span class="home-template-picker-label">{{ t('catalogUX.templateLabel') }}</span>
          <div class="home-template-options">
            <button
              v-for="option in templateOptions"
              :key="option.id"
              type="button"
              class="home-template-option"
              :class="homeTemplate === option.id ? 'active' : ''"
              :aria-pressed="homeTemplate === option.id"
              :title="option.description"
              @click="selectHomeTemplate(option.id)"
            >
              {{ option.label }}
            </button>
          </div>
        </div>
        <div class="hero-copy">
          <h1 id="store-heading" :key="locale" class="hero-title" :aria-label="heading.join(locale === 'en' ? ' ' : '')">
            <span v-for="(line, row) in heading" :key="row" aria-hidden="true" class="block">
              <span
                v-for="(char, index) in line" :key="index" class="character"
                :style="{ animationDelay: ((row ? heading[0].length : 0) + index) * 80 + 'ms' }"
              >{{ char }}</span>
            </span>
          </h1>
          <p class="hero-intro">{{ t('catalogUX.intro') }}</p>
          <div class="hero-actions">
            <RouterLink class="hero-button" :to="marketLink()">
              {{ t('catalogUX.viewStock') }} <ArrowRight :size="16" aria-hidden="true" />
            </RouterLink>
            <button type="button" class="hero-button outline-button" @click="goToConsole">
              <Server v-if="authStore.isAuthenticated" class="hidden md:block" :size="16" aria-hidden="true" />
              <LogIn v-else class="hidden md:block" :size="16" aria-hidden="true" />
              {{ authStore.isAuthenticated ? t('catalogUX.console') : t('publicSite.actions.signIn') }}
            </button>
          </div>
          <div v-if="!loading && !loadError && packages.length" class="hero-inventory" aria-live="polite">
            <span><span class="hero-inventory-dot" aria-hidden="true"></span>{{ t('catalogUX.inventoryAvailable', { count: inStock.length }) }}</span>
            <span><Globe2 :size="15" aria-hidden="true" />{{ t('catalogUX.inventoryRegions', { count: availableRegions.length }) }}</span>
            <RouterLink v-if="firstOffer" :to="marketLink(firstOffer)">{{ firstOffer.name }} · {{ startingPrice(firstOffer) }} <ArrowRight :size="14" aria-hidden="true" /></RouterLink>
          </div>
          <div v-if="homeTemplate === 'catalog' && !loading && !loadError && spotlight.length" class="hero-machine-rail" :aria-label="t('catalogUX.inventoryTitle')">
            <RouterLink v-for="pkg in spotlight.slice(0, 3)" :key="pkg.id" class="hero-machine-card" :to="marketLink(pkg)">
              <span class="hero-machine-card-status">{{ t('catalogUX.inStock') }}</span>
              <strong>{{ pkg.name }}</strong>
              <span>{{ pkg.plans[0]?.name || t('catalogUX.packageLimits') }}</span>
            </RouterLink>
          </div>
          <div v-if="!loading && !loadError && comparison.plans.length" class="mt-4 flex flex-wrap items-center justify-center gap-x-4 text-sm md:justify-start">
            <a class="store-link" href="#catalog-comparison" @click.prevent="focusComparison">{{ t('catalogUX.resume', { count: comparison.plans.length }) }}</a>
            <button type="button" class="store-link" @click="comparison.clear">{{ t('catalogUX.clearAll') }}</button>
          </div>
        </div>
      </div>
      <a href="#store-offers" class="scroll-hint" @click.prevent="focusSection(offers)">
        {{ t('catalogUX.scrollDown') }} <ChevronsDown :size="20" aria-hidden="true" />
      </a>
    </section>

    <div id="store-offers" ref="offers" tabindex="-1" class="public-frame public-content pb-14 pt-4">
      <p class="mb-3 text-sm font-medium text-[color:var(--primary)]">
        {{ brand.brandName }} · {{ t('publicSite.portal.heroTitlePrimary') }}
      </p>
      <div class="offer-overview">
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
            <button type="button" class="btn btn-secondary mt-5" @click="loadCatalog">{{ t('common.retry') }}</button>
          </template>
          <template v-else-if="!packages.length">
            <p class="font-semibold">{{ t('publicSite.market.noPackages') }}</p>
            <RouterLink class="store-link" :to="helpPath()">{{ t('publicSite.nav.help') }}</RouterLink>
          </template>
          <template v-else-if="firstOffer">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <span class="flex items-center gap-2 text-sm font-semibold">
                <span class="h-2 w-2 shrink-0 rounded-full bg-[var(--success)]"></span>{{ t('catalogUX.available', { count: inStock.length }) }}
              </span>
              <span class="text-sm text-themed-muted">{{ firstOffer.instance_type === 'vm' ? 'KVM' : 'LXC' }} · {{ network(firstOffer) }}</span>
            </div>
            <h2 class="mt-3 text-xl font-semibold tracking-tight">{{ firstOffer.name }}</h2>
            <p class="mt-1 text-sm text-themed-muted">{{ firstOffer.plans[0]?.name || t('catalogUX.packageLimits') }}</p>
            <dl class="mt-4 grid grid-cols-3 gap-2">
              <div><dt>CPU</dt><dd>{{ cpu(firstOffer.plans[0] ? firstOffer.plans[0].cpu : firstOffer.cpu_max) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.memory') }}</dt><dd>{{ capacity(firstOffer.plans[0] ? firstOffer.plans[0].memory : firstOffer.memory_max) }}</dd></div>
              <div><dt>{{ t('publicSite.market.labels.disk') }}</dt><dd>{{ capacity(firstOffer.plans[0] ? firstOffer.plans[0].disk : firstOffer.disk_max) }}</dd></div>
            </dl>
            <div class="mt-4 flex flex-wrap items-center justify-between gap-2 border-t border-themed pt-2">
              <strong>{{ startingPrice(firstOffer) }}</strong>
              <RouterLink class="store-link" :to="marketLink(firstOffer)">{{ t('catalogUX.viewSpecs') }} <ArrowRight :size="15" aria-hidden="true" /></RouterLink>
            </div>
          </template>
          <template v-else>
            <p class="font-semibold">{{ soldOut ? t('publicSite.market.soldOut') : t('publicSite.market.noResults') }}</p>
            <p v-if="soldOut" class="mt-2 text-sm">{{ soldOut.name }} · {{ soldOut.plans[0].name }}</p>
            <RouterLink v-if="soldOut" class="btn btn-secondary mt-4" :to="marketLink(soldOut, true)">{{ t('publicSite.market.stockSubscribe') }}</RouterLink>
            <button v-if="available.length" type="button" class="store-link mt-3 block" @click="resetFilters">{{ t('catalogUX.relax') }}</button>
            <RouterLink v-else class="store-link mt-3 block" :to="{ path: marketPath(), query: { source: 'all' } }">{{ t('catalogUX.browseAll') }}</RouterLink>
          </template>
        </div>

        <section v-if="loading || (!loadError && packages.length)" class="stock-overview">
          <div v-if="loading" class="grid grid-cols-3 gap-5" aria-hidden="true">
            <div v-for="i in 3" :key="i" class="kawaii-skeleton h-7 rounded-lg"></div>
          </div>
          <template v-else>
            <div class="stock-counts">
              <RouterLink v-for="item in sources" :key="item.source" :to="{ path: marketPath(), query: { source: item.source, stock: '1' } }">
                <strong>{{ item.count }}</strong> {{ item.label }}
              </RouterLink>
              <RouterLink v-if="availableRegions.length" :to="{ path: marketPath(), query: { source: 'all', stock: '1' } }">
                <strong><Globe2 :size="18" aria-hidden="true" /> {{ availableRegions.length }}</strong> {{ t('catalogUX.regions') }}
              </RouterLink>
            </div>
            <button v-if="regionError" class="store-link" type="button" @click="loadRegions">{{ t('catalogUX.regionRetry') }}</button>
            <div class="flex flex-wrap justify-between gap-x-3 gap-y-1 border-t border-themed pt-3 text-xs leading-5 text-themed-muted">
              <p>{{ t('catalogUX.scope') }}</p>
              <time v-if="updatedAt" :datetime="updatedAt.toISOString()">{{ t('catalogUX.updated', { time: updatedAt.toLocaleTimeString(locale) }) }}</time>
            </div>
          </template>
        </section>
      </div>

      <section v-if="!loading && !loadError && packages.length" class="mt-10">
        <header class="mb-5 flex flex-wrap items-center justify-between gap-2">
          <h2 class="section-title">{{ t('catalogUX.find') }}</h2>
          <RouterLink class="btn btn-secondary btn-lg" :to="{ path: marketPath(), query: { source: 'all' } }">{{ t('catalogUX.browseAll') }} <ArrowUpRight :size="16" aria-hidden="true" /></RouterLink>
        </header>
        <div class="grid items-start gap-5 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
          <div>
            <fieldset class="flex flex-wrap gap-2">
              <legend class="sr-only">{{ t('catalogUX.purpose') }}</legend>
              <button v-for="entry in purposes" :key="entry.id" type="button" class="purpose" :aria-pressed="purpose === entry.id" @click="purpose = purpose === entry.id ? '' : entry.id">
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
          <div class="rounded-md border border-themed bg-themed-surface p-4 text-sm leading-6" aria-live="polite">
            <strong class="text-base">{{ t('catalogUX.available', { count: inStock.length }) }}</strong>
            <p class="mt-1 text-themed-muted">{{ inStock.length ? reason : t('catalogUX.changeFilters') }}</p>
            <RouterLink v-if="inStock.length" class="store-link mr-4" :to="marketLink()">{{ t('catalogUX.viewStock') }}</RouterLink>
            <button type="button" class="store-link" @click="resetFilters">{{ t('common.reset') }}</button>
          </div>
        </div>
        <p v-if="config.freeSiteMode" class="mt-4 text-sm text-themed-muted">{{ t('catalogUX.freeSite') }}</p>
        <div v-if="spotlight.length" class="mt-6 grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
          <article v-for="pkg in spotlight" :key="pkg.id" class="plan">
            <div class="flex items-center gap-3">
              <span class="plan-icon"><FlagIcon :code="packageRegionCode(pkg)" size="lg" /></span>
              <div class="min-w-0">
                <h3 class="font-mono text-[15px] font-semibold">{{ pkg.name }}</h3>
                <p class="mt-1 text-xs text-themed-muted">{{ pkg.sourceType === 'official' ? t('publicSite.market.official') : t('publicSite.market.market') }} · {{ pkg.instance_type === 'vm' ? 'KVM' : 'LXC' }}</p>
              </div>
            </div>
            <p class="mt-3 text-sm text-themed-muted">{{ pkg.plans[0]?.name || t('catalogUX.packageLimits') }}</p>
            <div class="plan-price">
              <p class="font-semibold">{{ pkg.plans[0] ? periodPrice(pkg.plans[0]) + ' / ' + cycle(pkg.plans[0]) : startingPrice(pkg) }}</p>
              <p v-if="pkg.plans[0]" class="mt-1 text-xs text-themed-muted">{{ monthlyPrice(pkg.plans[0]) }}</p>
            </div>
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
            <RouterLink class="btn btn-primary mt-auto" :to="marketLink(pkg)">{{ t('catalogUX.viewSpecs') }}</RouterLink>
            <button v-if="pkg.plans[0]" type="button" class="btn btn-secondary mt-2" :disabled="comparison.keys.length >= 4 || comparison.keys.includes(publicPlanKey(pkg, pkg.plans[0]))" @click="comparison.add(pkg, pkg.plans[0])">
              {{ comparison.keys.includes(publicPlanKey(pkg, pkg.plans[0])) ? t('catalogUX.added') : t('operations.addCompare') }} ({{ comparison.keys.length }}/4)
            </button>
          </article>
        </div>
        <div v-else class="mt-6 grid gap-4 sm:grid-cols-2">
          <div v-if="soldOut" class="plan">
            <strong>{{ t('publicSite.market.soldOut') }} · {{ soldOut.name }} / {{ soldOut.plans[0].name }}</strong>
            <p class="mt-2 text-sm">{{ cpu(soldOut.plans[0].cpu) }} CPU · {{ capacity(soldOut.plans[0].memory) }} RAM · {{ capacity(soldOut.plans[0].disk) }} · {{ network(soldOut) }}</p>
            <RouterLink class="store-link mt-2" :to="marketLink(soldOut, true)">{{ t('publicSite.market.stockSubscribe') }}</RouterLink>
          </div>
          <div v-if="available.length" class="plan">
            <strong>{{ t('catalogUX.alternative') }} · {{ available[0].name }}</strong>
            <p class="mt-2 text-sm text-themed-muted">{{ t('catalogUX.relax') }}</p>
            <button type="button" class="store-link mt-2" @click="resetFilters">{{ t('catalogUX.viewStock') }}</button>
          </div>
          <p v-else-if="!soldOut">{{ t('publicSite.market.soldOut') }}</p>
        </div>
        <CatalogComparison class="mt-6" />
      </section>

      <section class="mt-12 grid gap-5 border-t border-themed pt-9 lg:grid-cols-3">
        <div>
          <h2 class="section-title">{{ t('catalogUX.guide') }}</h2>
          <RouterLink class="store-link" :to="helpPath()">{{ t('publicSite.nav.help') }} <ArrowRight :size="15" aria-hidden="true" /></RouterLink>
        </div>
        <div class="lg:col-span-2">
          <details v-for="item in questions" :key="item.q" class="border-b border-themed">
            <summary class="cursor-pointer py-4 font-semibold">{{ item.q }}</summary>
            <p class="pb-5 text-sm leading-7 text-themed-muted">{{ item.a }}</p>
          </details>
        </div>
      </section>
      <div class="mt-8 flex flex-wrap items-center gap-x-5 text-sm">
        <button type="button" class="store-link" @click="termsOpen = true">{{ t('auth.tos.title') }}<span v-if="locale === 'zh-TW'">({{ t('catalogUX.termsLang') }})</span></button>
        <a v-if="email" class="store-link" :href="'mailto:' + email">{{ email }}</a>
        <a v-if="telegram" class="store-link" :href="telegram" target="_blank" rel="noopener noreferrer">Telegram</a>
      </div>
      <TermsOfServiceModal v-if="termsOpen" :show="termsOpen" @close="termsOpen = false" />
    </div>
  </div>
</template>

<style scoped>
.portal { overflow-wrap: anywhere; }
.hero {
  position: relative;
  isolation: isolate;
  display: flex;
  flex-direction: column;
  min-height: 100vh;
  min-height: 100dvh;
  overflow: clip;
}
.hero-landscape {
  position: absolute;
  z-index: -1;
  inset: 0;
  max-height: 100dvh;
  background: url('../assets/home/blue-ridges.webp') no-repeat;
  background-position: max(100%, calc(73.16% - 23.16vw)) 24%;
  background-size: cover;
  mask-image: linear-gradient(#000 38%, #0003 55%, transparent);
  pointer-events: none;
}
.dark .hero-landscape { background-image: url('../assets/home/blue-ridges-night.webp'); }
.hero-content {
  flex: 1 0 auto;
  display: flex;
  flex-direction: column;
  justify-content: center;
  padding-block: max(calc(var(--site-header-height) + 1.5rem), 42dvh) 1.5rem;
}
.hero-copy { padding-inline: 1.25rem; text-align: center; }
.hero-title {
  font-family: 'Public Sans Variable', 'Public Sans', var(--font-body);
  font-weight: 700;
  font-size: clamp(2rem, min(9.2vw, 8dvh), 4rem);
  line-height: 1.22;
  letter-spacing: -.025em;
  text-wrap: balance;
}
.hero-title > span:last-child { color: var(--primary); }
.hero-intro {
  max-width: 36rem;
  margin: 1.25rem auto 0;
  line-height: 1.625;
  color: color-mix(in srgb, var(--foreground) 80%, transparent);
  text-wrap: balance;
}
.hero-actions {
  display: flex;
  flex-wrap: wrap;
  gap: .75rem;
  margin-top: 1.5rem;
  justify-content: center;
}
.hero-button {
  max-width: 100%;
  min-height: 2.75rem;
  padding: .5rem 1.25rem;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: .5rem;
  font-size: .875rem;
  font-weight: 600;
  line-height: 1.4;
  background: var(--primary);
  color: var(--primary-foreground);
  border: 1px solid transparent;
  border-radius: var(--radius);
  box-shadow: 0 4px 8px color-mix(in srgb, var(--primary) 20%, transparent);
  transition: background-color .2s, box-shadow .2s;
}
.hero-button svg { flex-shrink: 0; transition: transform .2s; }
.hero-button:not(.outline-button):hover { box-shadow: 0 6px 12px color-mix(in srgb, var(--primary) 30%, transparent); }
.outline-button {
  background: color-mix(in srgb, var(--card) 80%, transparent);
  color: var(--foreground);
  box-shadow: none;
  border-color: var(--border);
  font-weight: 500;
  backdrop-filter: blur(4px);
}
.outline-button:hover { background: var(--muted); }
.scroll-hint {
  display: flex;
  flex-direction: column;
  align-self: center;
  align-items: center;
  gap: .125rem;
  padding: .25rem .75rem;
  min-height: 2.75rem;
  margin-bottom: max(1rem, env(safe-area-inset-bottom));
  font-size: .875rem;
  font-weight: 500;
  letter-spacing: .05em;
  color: color-mix(in srgb, var(--foreground) 85%, transparent);
}
.scroll-hint svg, .scroll-hint:hover { color: var(--primary); }
@media (prefers-reduced-motion: no-preference) {
  .character { animation: type-letter 80ms steps(1, end) backwards; }
  .hero-button:not(.outline-button):is(:hover, :focus-visible) svg { transform: translateX(.25rem); }
  .scroll-hint svg { animation: scroll-cue 1.8s ease-in-out infinite; }
}
@keyframes type-letter { from { opacity: 0; } to { opacity: 1; } }
@keyframes scroll-cue { 50% { transform: translateY(.3rem); } }
@media (min-width: 48rem), (min-width: 32rem) and (max-height: 30rem) {
  .hero-landscape {
    background-position: 72% 20%;
    mask-image: linear-gradient(90deg, #0007, #0008 46%, #000 68%), linear-gradient(#000 79%, transparent);
    mask-composite: intersect;
  }
  .hero-content { padding-top: calc(var(--site-header-height) + 1.5rem); }
  .hero-copy { width: 56%; padding-inline: clamp(2rem, 4.5vw, 6rem) 0; text-align: left; }
  .hero-title { font-size: clamp(2.25rem, min(4.8vw, 9dvh), 5rem); }
  .hero-intro { margin: 1.5rem 0 0; font-size: clamp(1.125rem, 1.6vw, 1.25rem); }
  .hero-actions { margin-top: 2rem; justify-content: flex-start; }
  .hero-button { min-height: 3rem; padding-inline: 1.5rem; font-size: 1rem; }
}
@media (max-width: 32rem), (max-width: 64rem) and (max-height: 30rem) {
  .hero-actions { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: .5rem; }
  .hero-button { padding-inline: .5rem; text-align: center; }
}
@media (max-height: 30rem), (max-width: 32rem) and (max-height: 40rem) {
  .hero-intro { margin-top: .5rem; font-size: .875rem; }
  .hero-actions { margin-top: .75rem; }
}
@media (min-width: 32rem) and (max-height: 30rem) {
  .hero-content { padding-block: calc(var(--site-header-height) + .75rem) .75rem; }
  .hero-copy { width: 61%; }
  .hero-title { font-size: clamp(1.5rem, min(5vw, 8dvh), 2.5rem); }
  .scroll-hint { position: absolute; bottom: 0; right: 4.5vw; max-width: 31%; }
}
#store-offers { scroll-margin-top: var(--site-header-height); }
.offer-overview { display: grid; gap: 1rem; }
.hero-panel, .stock-overview, .plan {
  min-width: 0;
  padding: 1.25rem;
  background: var(--card);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  box-shadow: var(--surface-shadow);
}
.stock-overview, .plan { display: flex; flex-direction: column; }
.stock-overview { justify-content: space-between; gap: 1rem; }
.stock-counts { display: flex; flex: 1; align-items: center; }
.stock-counts a {
  flex: 1;
  padding-inline: .5rem;
  text-align: center;
  font-size: .875rem;
  color: var(--muted-foreground);
}
.stock-counts a + a { border-left: 1px solid var(--border); }
.stock-counts strong {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: .375rem;
  color: var(--foreground);
  font-size: 1.5rem;
  font-weight: 600;
  font-variant-numeric: tabular-nums;
}
.stock-counts a:hover strong { color: var(--primary); }
.section-title {
  font-size: clamp(1.5rem, 2.4vw, 1.875rem);
  font-weight: 600;
  letter-spacing: -.025em;
}
.plan { padding: 1rem; }
.plan-icon {
  display: grid;
  place-items: center;
  flex: 0 0 2.5rem;
  height: 2.5rem;
  background: var(--muted);
  color: var(--primary);
  border-radius: var(--radius);
}
.plan-price {
  margin-top: .75rem;
  padding: .75rem;
  border-radius: var(--radius);
  background: color-mix(in srgb, var(--muted) 45%, transparent);
  font-size: .875rem;
  text-align: center;
  font-variant-numeric: tabular-nums;
}
.specs { margin-block: .75rem .5rem; }
.specs > div { display: flex; justify-content: space-between; gap: .75rem; padding-block: .35rem; }
.specs dd { text-align: right; }
dt { color: var(--muted-foreground); font-size: .825rem; }
dd { font-weight: 600; font-size: .875rem; font-variant-numeric: tabular-nums; }
.purpose, .store-link {
  display: inline-flex;
  justify-content: center;
  align-items: center;
  max-width: 100%;
  gap: .375rem;
  min-height: 2.25rem;
  font-size: .875rem;
  font-weight: 500;
  color: var(--primary);
}
.store-link:hover { text-decoration: underline; text-underline-offset: .25rem; }
.purpose {
  padding: .25rem .625rem;
  border: 1px solid var(--border);
  border-radius: var(--radius);
  background: var(--card);
  color: var(--foreground);
}
.purpose:hover { background: var(--muted); }
.purpose[aria-pressed=true] {
  background: color-mix(in srgb, var(--primary) 10%, var(--card));
  color: var(--primary);
  border-color: color-mix(in srgb, var(--primary) 35%, transparent);
}
@media (pointer: coarse), (max-width: 767px) {
  .purpose, .store-link { min-height: 2.75rem; }
}
@media (min-width: 56rem) {
  .offer-overview:has(.stock-overview) { grid-template-columns: minmax(0, 1fr) minmax(0, 1.15fr); }
}

.home-template-picker {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: flex-end;
  gap: .5rem .75rem;
  padding-top: 1rem;
}
.home-template-picker-label {
  color: color-mix(in srgb, var(--foreground) 66%, transparent);
  font-size: .75rem;
  font-weight: 600;
  letter-spacing: .08em;
  text-transform: uppercase;
}
.home-template-options {
  display: inline-flex;
  flex-wrap: wrap;
  gap: .25rem;
  padding: .25rem;
  border: 1px solid color-mix(in srgb, var(--border) 70%, transparent);
  border-radius: 999px;
  background: color-mix(in srgb, var(--card) 72%, transparent);
  box-shadow: 0 8px 20px color-mix(in srgb, var(--foreground) 8%, transparent);
  backdrop-filter: blur(10px);
}
.home-template-option {
  min-height: 2rem;
  padding: .25rem .75rem;
  border-radius: 999px;
  color: var(--muted-foreground);
  font-size: .75rem;
  font-weight: 600;
  transition: color .18s ease, background-color .18s ease, box-shadow .18s ease;
}
.home-template-option:hover { color: var(--foreground); background: color-mix(in srgb, var(--muted) 72%, transparent); }
.home-template-option.active {
  color: var(--primary-foreground);
  background: var(--primary);
  box-shadow: 0 4px 10px color-mix(in srgb, var(--primary) 24%, transparent);
}
.hero-inventory {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: center;
  gap: .5rem .75rem;
  margin-top: 1rem;
  color: color-mix(in srgb, var(--foreground) 80%, transparent);
  font-size: .75rem;
}
.hero-inventory > span,
.hero-inventory > a {
  display: inline-flex;
  align-items: center;
  gap: .35rem;
  min-height: 2rem;
  padding: .25rem .65rem;
  border: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
  border-radius: 999px;
  background: color-mix(in srgb, var(--card) 55%, transparent);
  backdrop-filter: blur(8px);
}
.hero-inventory > a { color: var(--primary); font-weight: 600; }
.hero-inventory-dot { width: .45rem; height: .45rem; border-radius: 999px; background: var(--success); box-shadow: 0 0 0 .2rem color-mix(in srgb, var(--success) 18%, transparent); }
.hero-machine-rail {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: .625rem;
  max-width: 48rem;
  margin-top: 1.25rem;
}
.hero-machine-card {
  display: flex;
  min-width: 0;
  flex-direction: column;
  gap: .25rem;
  padding: .75rem .875rem;
  border: 1px solid color-mix(in srgb, var(--border) 75%, transparent);
  border-radius: calc(var(--radius) + .125rem);
  color: var(--foreground);
  background: color-mix(in srgb, var(--card) 70%, transparent);
  box-shadow: 0 10px 24px color-mix(in srgb, var(--foreground) 8%, transparent);
  backdrop-filter: blur(12px);
  transition: transform .18s ease, border-color .18s ease, background-color .18s ease;
}
.hero-machine-card:hover { transform: translateY(-2px); border-color: color-mix(in srgb, var(--primary) 50%, var(--border)); background: color-mix(in srgb, var(--card) 88%, transparent); }
.hero-machine-card strong { overflow: hidden; font-size: .875rem; text-overflow: ellipsis; white-space: nowrap; }
.hero-machine-card > span:last-child { overflow: hidden; color: var(--muted-foreground); font-size: .6875rem; text-overflow: ellipsis; white-space: nowrap; }
.hero-machine-card-status { color: var(--success); font-size: .625rem; font-weight: 700; letter-spacing: .08em; text-transform: uppercase; }

.home-template-catalog .hero { min-height: min(88dvh, 58rem); }
.home-template-catalog .hero-content { padding-block: max(calc(var(--site-header-height) + 1.5rem), 22dvh) 2rem; }
.home-template-catalog .hero-copy { text-align: left; }
.home-template-catalog .hero-actions { justify-content: flex-start; }
.home-template-catalog .hero-inventory { justify-content: flex-start; }
.home-template-minimal .hero { min-height: 76dvh; }
.home-template-minimal .hero-landscape { opacity: .18; filter: saturate(.35) grayscale(.2); }
.home-template-minimal .hero-content { padding-block: max(calc(var(--site-header-height) + 1.5rem), 30dvh) 1.5rem; }
.home-template-minimal .character { animation: none; }
.home-template-minimal .home-template-options { box-shadow: none; }

@media (max-width: 47.99rem) {
  .home-template-picker { justify-content: center; }
  .home-template-catalog .hero-copy { text-align: center; }
  .home-template-catalog .hero-actions,
  .home-template-catalog .hero-inventory { justify-content: center; }
  .hero-machine-rail { grid-template-columns: 1fr; }
}
</style>
