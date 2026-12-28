import { useI18n } from 'vue-i18n'
import { useConfigStore } from '@/stores/config'
import { getLocalizedCountryName } from '@/utils/countryDisplay'
import {
  formatPublicPrice, formatPublicTraffic, getStartingMonthlyPrice, publicAmount, publicMonthlyPrice,
  type PublicPackage, type PublicPackagePlan
} from '@/utils/publicCatalog'

export function useCatalogDisplay() {
  const { t, locale, te } = useI18n()
  const config = useConfigStore()

  function regionLabel(code: string) {
    return getLocalizedCountryName(code, locale.value, (key, fallback) => t(key, fallback))
  }

  function capacity(mb: number) {
    if (!Number.isFinite(mb)) return '—'
    return mb >= 1024 && mb % 1024 === 0 ? `${mb / 1024} GB` : `${mb} MB`
  }

  function cpu(value: number) {
    return Number.isFinite(value) ? `${value}%` : '—'
  }

  function network(pkg: PublicPackage) {
    const key = `common.networkMode.${pkg.network_mode}`
    return te(key) ? t(key) : '—'
  }

  function traffic(bytes: string | null) {
    if (bytes !== null && !/^\d+$/.test(bytes)) return '—'
    return formatPublicTraffic(bytes, t('common.unlimited'))
  }

  // freeSiteMode disables top-ups. Priced plans still consume site balance.
  function amount(cents: number | null) {
    if (!config.loaded || cents === null) return t('catalogUX.priceUnknown')
    if (cents === 0) return t('publicSite.market.free')
    const price = formatPublicPrice(cents)
    return config.freeSiteMode ? t('catalogUX.siteCredit', { price }) : `¥${price}`
  }

  function startingPrice(pkg: PublicPackage) {
    if (!pkg.isPaid) return t('publicSite.market.free')
    const price = getStartingMonthlyPrice(pkg)
    if (!price || !config.loaded) return amount(price)
    return t('catalogUX.fromMonthly', { price: amount(price) })
  }

  function periodPrice(plan: PublicPackagePlan) {
    return amount(publicAmount(plan.price))
  }

  function monthlyPrice(plan: PublicPackagePlan) {
    const price = publicMonthlyPrice(plan)
    if (!price || !config.loaded) return amount(price)
    return t('catalogUX.monthly', { price: amount(price) })
  }

  function cycle(plan: PublicPackagePlan) {
    return plan.billingCycle > 0 ? t('publicSite.market.planCycle', { months: plan.billingCycle }) : '—'
  }

  return { regionLabel, capacity, cpu, network, traffic, startingPrice, periodPrice, monthlyPrice, cycle }
}
