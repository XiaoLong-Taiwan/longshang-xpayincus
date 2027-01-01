<script setup lang="ts">
import { computed, ref } from 'vue'
import { useMediaQuery } from '@vueuse/core'
import { useI18n } from 'vue-i18n'
import { useCatalogComparison } from '@/stores/catalogComparison'
import { useConfigStore } from '@/stores/config'
import { useCatalogDisplay } from '@/composables/useCatalogDisplay'
import { marketPath } from '@/utils/app-paths'
import type { ComparedPlan } from '@/utils/publicCatalog'

const { t } = useI18n()
const store = useCatalogComparison()
const config = useConfigStore()
const { network, capacity, cpu, traffic, periodPrice, monthlyPrice, cycle } = useCatalogDisplay()
const wide = useMediaQuery('(min-width: 1024px)')
const differencesOnly = ref(false)
const baselineKey = ref('')
const otherKey = ref('')
const baseline = computed(() => store.plans.find(item => item.key === baselineKey.value) ?? store.plans[0])
const alternatives = computed(() => store.plans.filter(item => item.key !== baseline.value?.key))
const visible = computed(() => {
  const other = alternatives.value.find(item => item.key === otherKey.value) ?? alternatives.value[0]
  return wide.value ? [baseline.value, ...alternatives.value] : [baseline.value, other]
})

function label(item: ComparedPlan) {
  return `${item.pkg.name} / ${item.plan.name}`
}

const rows = computed(() => {
  const items = visible.value
  const fields: [string, (item: ComparedPlan) => string][] = [
    [t('catalogUX.period'), item => cycle(item.plan)],
    [t('catalogUX.periodFee'), item => periodPrice(item.plan)],
    [t('catalogUX.monthAverage'), item => monthlyPrice(item.plan)],
    [t('operations.setup'), () => t('catalogUX.noSetup')],
    [t('catalogUX.due'), () => t('catalogUX.pendingQuote')],
    [t('operations.stock'), item => item.pkg.soldOut || item.plan.isSoldOut ? t('operations.soldOut') : t('operations.available')],
    [t('publicSite.market.summary.source'), item => item.pkg.sourceType === 'official' ? t('publicSite.market.official') : t('publicSite.market.market')],
    [t('operations.type'), item => item.pkg.instance_type === 'vm' ? 'KVM' : 'LXC'],
    ['CPU', item => cpu(item.plan.cpu)],
    [t('publicSite.market.labels.memory'), item => capacity(item.plan.memory)],
    [t('publicSite.market.labels.disk'), item => capacity(item.plan.disk)],
    [t('publicSite.market.labels.network'), item => network(item.pkg)],
    [t('publicSite.market.labels.traffic'), item => traffic(item.plan.trafficLimit)]
  ]
  return fields.map(([name, read]) => ({ name, values: items.map(read) }))
    .filter(row => !differencesOnly.value || new Set(row.values).size > 1)
})
</script>

<template>
  <section v-if="store.keys.length" id="catalog-comparison" tabindex="-1" class="comparison space-y-3 rounded-md border border-themed p-3 sm:p-5">
    <header class="flex flex-wrap items-center justify-between gap-2">
      <h2 class="text-lg font-semibold">{{ t('operations.compare') }}</h2>
      <button type="button" class="btn btn-secondary" @click="store.clear">{{ t('catalogUX.clearAll') }}</button>
    </header>
    <p class="text-sm text-themed-muted">{{ t('catalogUX.compareHint') }}</p>
    <div class="flex flex-wrap gap-2">
      <button v-for="item in store.plans" :key="item.key" type="button" class="btn btn-secondary max-w-full whitespace-normal text-left" @click="store.remove(item.key)">
        {{ label(item) }} · {{ t('operations.remove') }}
      </button>
    </div>
    <div class="flex flex-wrap gap-x-5 text-sm">
      <label v-if="store.storageAvailable" class="flex min-h-11 cursor-pointer items-center gap-2 md:min-h-8">
        <input v-model="store.remember" type="checkbox" />{{ t('catalogUX.remember') }}
      </label>
      <label v-if="store.plans.length >= 2" class="flex min-h-11 cursor-pointer items-center gap-2 md:min-h-8">
        <input v-model="differencesOnly" type="checkbox" />{{ t('catalogUX.differences') }}
      </label>
    </div>
    <template v-if="store.plans.length >= 2">
      <div class="grid gap-3 text-sm sm:grid-cols-2">
        <label class="min-w-0">
          {{ t('catalogUX.baseline') }}
          <select class="input mt-1 w-full" :value="baseline.key" @change="baselineKey = ($event.target as HTMLSelectElement).value">
            <option v-for="item in store.plans" :key="item.key" :value="item.key">{{ label(item) }}</option>
          </select>
        </label>
        <label v-if="!wide && alternatives.length > 1" class="min-w-0">
          {{ t('catalogUX.other') }}
          <select class="input mt-1 w-full" :value="visible[1].key" @change="otherKey = ($event.target as HTMLSelectElement).value">
            <option v-for="item in alternatives" :key="item.key" :value="item.key">{{ label(item) }}</option>
          </select>
        </label>
      </div>
      <table class="w-full table-fixed text-left text-sm tabular-nums">
        <thead>
          <tr>
            <th scope="col" class="w-[28%] lg:w-1/6">{{ t('operations.name') }}</th>
            <th v-for="item in visible" :key="item.key" scope="col">
              <RouterLink class="text-[color:var(--primary)] underline underline-offset-4" :to="{ path: marketPath(), query: { source: item.pkg.sourceType, package: item.pkg.id, plan: item.plan.id, details: '1' } }">
                {{ label(item) }}
              </RouterLink>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="row in rows" :key="row.name">
            <th class="font-medium text-themed-muted" scope="row">{{ row.name }}</th>
            <td v-for="(value, i) in row.values" :key="i">{{ value }}</td>
          </tr>
        </tbody>
      </table>
      <p v-if="!rows.length" role="status" class="text-sm">{{ t('catalogUX.same') }}</p>
      <p class="text-sm text-themed-muted">{{ config.freeSiteMode ? t('catalogUX.freeSite') : t('catalogUX.billingHint') }}</p>
    </template>
  </section>
</template>

<style scoped>
.comparison {
  scroll-margin-block-start: calc(var(--site-header-height) + 1rem);
  background: var(--card);
  box-shadow: var(--surface-shadow);
  overflow-wrap: anywhere;
}
.comparison :is(th, td) {
  overflow-wrap: anywhere;
  white-space: normal;
  padding: .65rem clamp(.25rem, 1vw, .75rem);
  border-bottom: 1px solid var(--border);
  vertical-align: top;
}
th:nth-child(2), td:nth-child(2) {
  background: color-mix(in srgb, var(--primary) 5%, var(--card));
}
</style>
