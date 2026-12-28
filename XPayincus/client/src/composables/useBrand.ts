import { useI18n } from 'vue-i18n'
import { useConfigStore } from '@/stores/config'

export function useBrand() {
  const configStore = useConfigStore()
  const { t } = useI18n()

  return {
    get brandName() {
      return configStore.brandName?.trim() || 'Incudal'
    },
    get brandSubtitle() {
      const subtitle = configStore.brandSubtitle?.trim()
      return !subtitle || subtitle === '基于 Incus 的低价 NAT VPS' ? t('common.defaultBrandSubtitle') : subtitle
    },
    get brandLogoUrl() {
      return configStore.brandLogoUrl?.trim() || '/incudal_logo.webp'
    }
  }
}
