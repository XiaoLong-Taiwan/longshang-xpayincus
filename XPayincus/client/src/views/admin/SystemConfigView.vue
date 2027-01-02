<script setup lang="ts">
import { ref, onMounted, onBeforeUnmount, computed, watch, nextTick } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, onBeforeRouteLeave } from 'vue-router'
import api from '@/api/admin'
import { useConfigStore } from '@/stores/config'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/stores/toast'
import type { Package } from '@/types/api'
import { translateError } from '@/utils/errorHandler'
import {
  systemSettingsSections,
  type SystemSettingsSectionKey
} from '@/constants/adminSettings'

const { t } = useI18n()
const toast = useToast()
const route = useRoute()
const auth = useAuthStore()
const canSetPermissions = computed(() => auth.user?.username === 'admin')
const heading = ref<HTMLElement>()

const configStore = useConfigStore()

const loading = ref(true)
// 每个卡片独立的 saving 状态
const savingRegistration = ref(false)
const savingInvitePricing = ref(false)
const savingAffRates = ref(false)
const savingVipBenefits = ref(false)
const savingPopupAnnouncement = ref(false)
const savingPopupPromo = ref(false)
const savingHostingFeature = ref(false)
const savingQuota = ref(false)
const savingTurnstile = ref(false)
const savingAvatar = ref(false)
const savingSmtp = ref(false)
const savingMailTemplates = ref(false)
const savingEmailDomain = ref(false)
const savingTransfer = ref(false)
const savingFooterLinks = ref(false)
const savingBrand = ref(false)
const savingTicket = ref(false)
const savingFreeSite = ref(false)
const savingTicketImages = ref(false)
const savingPlatformPermissions = ref(false)
const testingSmtp = ref(false)
const sendingTestEmail = ref(false)
const testEmailTo = ref('')
const mailTemplateTestRecipient = ref('')
const mailTemplateCatalog = ref<MailTemplateCatalog | null>(null)
const mailTemplateKind = ref<MailTemplateKind>('verification')
const mailTemplatePreviewSubject = ref('')
const mailTemplatePreviewHtml = ref('')
const mailTemplatePreviewLoading = ref(false)
const mailTemplateSending = ref(false)
const popupPromoPackages = ref<Package[]>([])
const popupPromoPackagesLoading = ref(false)
const popupPromoPackagesLoaded = ref(false)
const MAX_TRANSFER_FEE = 100
const MAX_AFF_COMMISSION_RATE = 0.5
const MAX_AFF_DISCOUNT_RATE = 0.95

interface ConfigItem {
  id: number
  key: string
  value: string
  type: string
  label: string | null
  description: string | null
  updated_at?: string
}

type MailTemplateKind = 'verification' | 'password_reset' | 'email_binding' | 'operation_verification' | 'security_notice' | 'general_notice'
interface MailTemplateDraft {
  subject: string
  body: string
}
interface MailBrandingConfig {
  logo_url: string
  company_name: string
  support_email: string
  business_statement: string
}
interface MailTemplateCatalog {
  presets: Record<MailTemplateKind, { label: string; subject: string; body: string; variables: string[] }>
  branding: MailBrandingConfig
}

function formatMailTemplateVariable(variable: string): string {
  return `{{.${variable}}}`
}

interface VipBenefitLevelConfig {
  orderDiscountPercent: number
  extraTrafficPercent: number
  resourcePoolBonusPercent: number
}

interface VipBenefitsConfig {
  levels: Record<string, VipBenefitLevelConfig>
}

function defaultVipBenefitsConfig(): VipBenefitsConfig {
  return {
    levels: Object.fromEntries(Array.from({ length: 5 }, (_, index) => {
      const level = index + 1
      return [String(level), {
        orderDiscountPercent: level,
        extraTrafficPercent: level * 2,
        resourcePoolBonusPercent: level * 2
      }]
    }))
  }
}

// This snapshot stays in the current component only. Never cache secrets across sections.
const baseline = ref<Record<string, string>>({})
const lastSave = ref<number>()
const readFailed = ref(false)
const writes = ref(0)
const writeError = ref('')
const initialized = ref(false)
const dirtyKeys = computed(() => initialized.value
  ? Object.entries(form.value).filter(([key, value]) => baseline.value[key] !== JSON.stringify(value)).map(([key]) => key)
  : [])
const hasChanges = (keys: string[]) => keys.some(key => dirtyKeys.value.includes(key))

function beforeUnload(event: BeforeUnloadEvent) {
  if (!dirtyCount.value && !writes.value) return
  event.preventDefault()
  event.returnValue = ''
}
onBeforeRouteLeave(() => {
  if (!auth.isAuthenticated) return true
  if (writes.value) { toast.warning(t('admin.system.saving')); return false }
  return !dirtyCount.value || window.confirm(t('workspaceUX.leave'))
})
onBeforeUnmount(() => window.removeEventListener('beforeunload', beforeUnload))

// 表单数据
const form = ref({
  default_quota_host: 0,
  default_quota_friend: 0,
  default_quota_package: 0,
  registration_enabled: true,
  require_invite_code: true,
  invite_generation_costs: [
    { resource: 'balance', amount: 0, enabled: false },
    { resource: 'points', amount: 0, enabled: false }
  ],
  invite_default_expire_days: 0,
  aff_commission_rate: 0.05,
  aff_discount_rate: 0.05,
  vip_benefits_config: defaultVipBenefitsConfig(),
  popup_announcement: '',
  popup_promo_image_url: '',
  popup_promo_package_id: '',
  hosting_feature_enabled: true,
  hosting_market_entry_enabled: true,
  hosting_notice: '',
  ticket_enabled: true,
  ticket_auto_close_enabled: true,
  ticket_auto_close_hours: 24,
  free_site_mode: false,
  free_site_register_gift_enabled: false,
  free_site_register_gift_balance: 0,
  free_site_register_gift_points: 0,
  // Turnstile 配置
  turnstile_enabled: false,
  turnstile_site_key: '',
  turnstile_secret_key: '',
  // 头像 API 配置
  avatar_api_base: 'https://api.dicebear.com/9.x',
  // SMTP 邮件配置
  smtp_enabled: false,
  smtp_host: '',
  smtp_port: 587,
  smtp_secure: false,
  smtp_username: '',
  smtp_password: '',
  smtp_from_email: '',
  smtp_from_name: 'Incudal',
  mail_templates: '{}',
  mail_branding: '{}',
  brand_name: 'Incudal',
  brand_subtitle: '基于 Incus 的低价 NAT VPS',
  brand_logo_url: '/incudal_logo.webp',
  // 邮箱域名白名单配置
  email_domain_whitelist_enabled: false,
  email_allowed_domains: '',
  // 转移手续费配置
  transfer_fee: 0,
  // 侧边栏底部联系方式
  footer_contact_email: 'incudal@sent.com',
  // 工单图片 Lsky 配置
  ticket_image_lsky_base_url: '',
  ticket_image_lsky_token: '',
  ticket_image_lsky_api_version: 'v1',
  ticket_image_lsky_target_id: '',
  // 平台运营配置
  system_update_allowed_admin_ids: '',
  xpayincus_gift_card_admin_ids: '',
  network_probe_targets: [] as import('@/types/network-probe').NetworkProbeTarget[]
})

// Config metadata - computed to support i18n
// 注意：好友配额已禁用，不再显示 default_quota_friend
const configMeta = computed(() => {
  try {
    return {
      default_quota_host: {
        label: t('admin.system.quotaHost') || '默认宿主机配额',
        unit: t('admin.system.unitCount') || '个',
        description: t('admin.system.quotaHostDesc') || '新用户默认可创建宿主机数量'
      },
      default_quota_package: {
        label: t('admin.system.quotaPackage') || '默认套餐配额',
        unit: t('admin.system.unitCount') || '个',
        description: t('admin.system.quotaPackageDesc') || '新用户默认可创建套餐数量（0 = 未授权）'
      }
    }
  } catch (err) {
    console.error('Config metadata computation failed:', err)
    // 返回默认值，确保组件能正常渲染
    return {
      default_quota_host: { label: '默认宿主机配额', unit: '个', description: '新用户默认可创建宿主机数量（0 = 未授权）' },
      default_quota_package: { label: '默认套餐配额', unit: '个', description: '新用户默认可创建套餐数量（0 = 未授权）' }
    }
  }
})

// 数字类型的配置键
// 注意：不再限制实例配额，已删除 default_quota_instance
const numericConfigKeys = ['default_quota_host', 'default_quota_friend', 'default_quota_package', 'smtp_port', 'free_site_register_gift_points', 'invite_default_expire_days', 'ticket_auto_close_hours']

// 浮点数类型的配置键
const floatConfigKeys = ['transfer_fee', 'free_site_register_gift_balance', 'aff_commission_rate', 'aff_discount_rate']

// 布尔类型的配置键
const booleanConfigKeys = ['registration_enabled', 'require_invite_code', 'hosting_feature_enabled', 'hosting_market_entry_enabled', 'ticket_enabled', 'ticket_auto_close_enabled', 'free_site_mode', 'free_site_register_gift_enabled', 'turnstile_enabled', 'smtp_enabled', 'smtp_secure', 'email_domain_whitelist_enabled']

// 字符串类型的配置键
const stringConfigKeys = ['turnstile_site_key', 'turnstile_secret_key', 'avatar_api_base', 'smtp_host', 'smtp_username', 'smtp_password', 'smtp_from_email', 'smtp_from_name', 'mail_templates', 'mail_branding', 'email_allowed_domains', 'footer_contact_email', 'brand_name', 'brand_subtitle', 'brand_logo_url', 'hosting_notice']
stringConfigKeys.push('popup_announcement', 'popup_promo_image_url', 'popup_promo_package_id', 'ticket_image_lsky_base_url', 'ticket_image_lsky_token', 'ticket_image_lsky_api_version', 'ticket_image_lsky_target_id')
stringConfigKeys.push('system_update_allowed_admin_ids', 'xpayincus_gift_card_admin_ids')

const jsonConfigKeys = ['invite_generation_costs', 'vip_benefits_config', 'network_probe_targets']

const currentSectionKey = computed<SystemSettingsSectionKey>(() => {
  return systemSettingsSections.find(section => section.path === route.path)?.key || 'access'
})

const currentSection = computed(() =>
  systemSettingsSections.find(section => section.key === currentSectionKey.value) || systemSettingsSections[0]
)

const isAccessSection = computed(() => currentSectionKey.value === 'access')
const isHostingSection = computed(() => currentSectionKey.value === 'hosting')
const isBrandSection = computed(() => currentSectionKey.value === 'brand')
const isSecuritySection = computed(() => currentSectionKey.value === 'security')
const isMailSection = computed(() => currentSectionKey.value === 'mail')
const isTicketSection = computed(() => currentSectionKey.value === 'tickets')
const isPopupAnnouncementTab = computed(() => currentSectionKey.value === 'popup')
const isOperationsSection = computed(() => currentSectionKey.value === 'operations')
const isNetworkProbeSection = computed(() => currentSectionKey.value === 'networkProbe')
const savingProbeTargets = ref(false)
const probeTargetDraft = ref({ id: '', label: '', host: '', ports: '443', icmp: true, https: false, packageId: 0, hostId: 0 })

const originalDraft = JSON.stringify(probeTargetDraft.value)
const dirtyCount = computed(() => dirtyKeys.value.length + Number(JSON.stringify(probeTargetDraft.value) !== originalDraft))

function addProbeTarget() {
  const ports = probeTargetDraft.value.ports.trim() ? probeTargetDraft.value.ports.split(',').map(value => Number(value.trim())) : []
  if (!probeTargetDraft.value.label.trim() || !probeTargetDraft.value.host.trim() || ![probeTargetDraft.value.packageId, probeTargetDraft.value.hostId].every(id => Number.isInteger(id) && id > 0) || ports.some(port => !Number.isInteger(port) || port < 1 || port > 65535)) {
    toast.error('請輸入名稱、公開 DNS、商品 ID、host ID 與有效連接埠')
    return
  }
  const id = probeTargetDraft.value.id.trim() || probeTargetDraft.value.host.trim().toLowerCase().replace(/[^a-z0-9_-]/g, '-').slice(0, 40)
  if (form.value.network_probe_targets.some(target => target.id === id)) {
    toast.error('目標識別碼重複')
    return
  }
  form.value.network_probe_targets.push({ id, label: probeTargetDraft.value.label.trim(), host: probeTargetDraft.value.host.trim().toLowerCase(), tcpPorts: [...new Set(ports)], icmp: probeTargetDraft.value.icmp, https: probeTargetDraft.value.https, packageId: probeTargetDraft.value.packageId, hostId: probeTargetDraft.value.hostId })
  probeTargetDraft.value = { id: '', label: '', host: '', ports: '443', icmp: true, https: false, packageId: 0, hostId: 0 }
}

async function saveProbeTargets() {
  if (savingProbeTargets.value || !initialized.value) return
  const sent = JSON.stringify(form.value.network_probe_targets)
  writes.value++
  writeError.value = ''
  savingProbeTargets.value = true
  try {
    const response = await api.systemConfig.updateNetworkProbeTargets(form.value.network_probe_targets)
    if (sent === JSON.stringify(form.value.network_probe_targets)) form.value.network_probe_targets = response.targets
    baseline.value.network_probe_targets = JSON.stringify(response.targets)
    lastSave.value = Date.now()
    toast.success('公開測試目標已儲存')
  } catch (error) {
    writeError.value = translateError(error)
  } finally {
    writes.value--
    savingProbeTargets.value = false
  }
}

function hasAtMostTwoDecimalPlaces(value: number): boolean {
  const cents = value * 100
  return Math.abs(cents - Math.round(cents)) < 1e-8
}

function getConfigSaveErrorMessage(err: any): string {
  const details = typeof err?.details === 'string' ? err.details : ''
  if (details && !Object.prototype.hasOwnProperty.call(form.value, details)) {
    return details
  }
  return translateError({ ...err, details: null })
}

onMounted(async () => {
  try {
    window.addEventListener('beforeunload', beforeUnload)
    void nextTick(() => heading.value?.focus({ preventScroll: true }))
    const tasks: Promise<void>[] = [loadConfigs()]
    if (isPopupAnnouncementTab.value) {
      tasks.push(loadPopupPromoPackages())
    }
    if (isMailSection.value) {
      tasks.push(loadMailTemplateCatalog())
    }
    await Promise.all(tasks)
  } catch (err: unknown) {
    console.error('[SystemConfigView] Failed to load configs:', err)
    const errorMessage = (err && typeof err === 'object' && 'message' in err)
      ? String(err.message)
      : String(err)
    try {
      toast.error((t('admin.system.loadFailed') || '加载配置失败') + ': ' + errorMessage)
    } catch (toastErr) {
      console.error('[SystemConfigView] Failed to show toast:', toastErr)
    }
    // 即使加载失败，也要确保页面能够显示
    loading.value = false
  }
})

watch(isPopupAnnouncementTab, (active) => {
  if (active) {
    void loadPopupPromoPackages()
  }
})

watch(isMailSection, (active) => {
  if (active) {
    void loadMailTemplateCatalog()
  }
})

async function loadConfigs() {
  loading.value = true
  readFailed.value = false
  try {
    const response = await api.systemConfig.list()

    if (!Array.isArray(response?.configs)) throw new Error('Invalid configuration response')
    const groups: Record<SystemSettingsSectionKey, string[]> = {
      access: [...registrationKeys, ...affRateKeys, ...vipBenefitsKeys, ...invitePricingKeys, ...transferKeys, ...quotaKeys],
      brand: [...brandKeys, ...avatarKeys, ...footerLinkKeys], security: [...turnstileKeys, ...emailDomainKeys],
      hosting: [...hostingFeatureKeys, ...freeSiteKeys], tickets: [...ticketKeys, ...ticketImageKeys],
      mail: [...smtpKeys, ...mailTemplateKeys], popup: [...popupAnnouncementKeys, ...popupPromoKeys],
      operations: platformPermissionKeys, networkProbe: ['network_probe_targets']
    }
    const times = (response.configs as ConfigItem[]).filter(item => groups[currentSectionKey.value].includes(item.key))
      .map(item => Date.parse(item.updated_at || '')).filter(Number.isFinite)
    lastSave.value = times.length ? Math.max(...times) : undefined

    // 填充表单
    if (Array.isArray(response.configs)) {
      for (const config of response.configs) {
        if (config && typeof config === 'object' && config.key && config.key in form.value) {
          try {
            if (numericConfigKeys.includes(config.key)) {
              (form.value as any)[config.key] = parseInt(config.value, 10) || 0
            } else if (floatConfigKeys.includes(config.key)) {
              (form.value as any)[config.key] = parseFloat(config.value) || 0
            } else if (booleanConfigKeys.includes(config.key)) {
              (form.value as any)[config.key] = config.value === 'true'
            } else if (stringConfigKeys.includes(config.key)) {
              (form.value as any)[config.key] = config.value || ''
            } else if (jsonConfigKeys.includes(config.key)) {
              try {
                (form.value as any)[config.key] = JSON.parse(config.value || '[]')
              } catch {
                (form.value as any)[config.key] = []
              }
            }
          } catch (configErr) {
            console.error(`[SystemConfigView] Failed to process config key "${config.key}":`, configErr)
          }
        }
      }
    }
    baseline.value = Object.fromEntries(Object.entries(form.value).map(([key, value]) => [key, JSON.stringify(value)]))
    initialized.value = true
  } catch {
    readFailed.value = true
  } finally {
    loading.value = false
  }
}

async function loadPopupPromoPackages() {
  if (popupPromoPackagesLoading.value || popupPromoPackagesLoaded.value) {
    return
  }
  popupPromoPackagesLoading.value = true
  try {
    const [officialResponse, marketResponse] = await Promise.all([
      api.packages.list({ source: 'official' }),
      api.packages.list({ source: 'market' })
    ])
    popupPromoPackages.value = [
      ...(officialResponse.packages || []),
      ...(marketResponse.packages || [])
    ].filter(pkg => pkg.active === 1)
    popupPromoPackagesLoaded.value = true
  } catch (err) {
    console.error('[SystemConfigView] Failed to load promo packages:', err)
    popupPromoPackages.value = []
  } finally {
    popupPromoPackagesLoading.value = false
  }
}

async function loadMailTemplateCatalog(): Promise<void> {
  if (mailTemplateCatalog.value) return
  try {
    mailTemplateCatalog.value = await api.systemConfig.getMailTemplateCatalog() as MailTemplateCatalog
  } catch (error) {
    console.error('[SystemConfigView] Failed to load mail template catalog:', error)
    toast.error(t('admin.system.mailTemplates.loadFailed'))
  }
}

// 通用保存函数
async function saveConfigGroup(keys: string[], savingRef: { value: boolean }) {
  if (savingRef.value || !initialized.value) return
  const submitted = Object.fromEntries(keys.map(key => [key, JSON.stringify(form.value[key as keyof typeof form.value])]))
  savingRef.value = true
  writes.value++
  writeError.value = ''
  try {
    const configsToUpdate = keys.map(key => ({
      key,
      value: jsonConfigKeys.includes(key)
        ? JSON.stringify((form.value as any)[key] || [])
        : typeof (form.value as any)[key] === 'boolean'
          ? ((form.value as any)[key] ? 'true' : 'false')
          : String((form.value as any)[key])
    }))

    await api.systemConfig.update(configsToUpdate)
    toast.success(t('admin.system.saveSuccess'))
    // A different card (or even the submitted card) may have changed in flight.
    Object.assign(baseline.value, submitted)
    lastSave.value = Date.now()
  } catch (err: any) {
    writeError.value = t('admin.system.saveFailed') + ' · ' + getConfigSaveErrorMessage(err)
  } finally {
    writes.value--
    savingRef.value = false
  }
}

// 注册设置保存
const registrationKeys = ['registration_enabled', 'require_invite_code']
async function saveRegistration() {
  await saveConfigGroup(registrationKeys, savingRegistration)
}
const hasRegistrationChanges = computed(() => hasChanges(registrationKeys))

function normalizeInviteCostOptions() {
  const options = Array.isArray(form.value.invite_generation_costs)
    ? form.value.invite_generation_costs
    : []
  const optionMap = new Map(options.map((option: any) => [option.resource, option]))
  for (const resource of ['balance', 'points']) {
    if (!optionMap.has(resource)) {
      optionMap.set(resource, { resource, amount: 0, enabled: false })
    }
  }
  form.value.invite_generation_costs = Array.from(optionMap.values()).map((option: any) => ({
    resource: option.resource,
    amount: option.resource === 'points'
      ? Math.max(0, Math.floor(Number(option.amount) || 0))
      : Math.max(0, Math.round((Number(option.amount) || 0) * 100) / 100),
    enabled: option.enabled === true
  }))
}

const invitePricingKeys = ['invite_generation_costs', 'invite_default_expire_days']
async function saveInvitePricing() {
  normalizeInviteCostOptions()
  await saveConfigGroup(invitePricingKeys, savingInvitePricing)
}
const hasInvitePricingChanges = computed(() => hasChanges(invitePricingKeys))

const affRateKeys = ['aff_commission_rate', 'aff_discount_rate']
async function saveAffRates() {
  const commissionRate = Number(form.value.aff_commission_rate)
  const discountRate = Number(form.value.aff_discount_rate)
  if (
    !Number.isFinite(commissionRate) || commissionRate < 0 || commissionRate > MAX_AFF_COMMISSION_RATE ||
    !Number.isFinite(discountRate) || discountRate < 0 || discountRate > MAX_AFF_DISCOUNT_RATE
  ) {
    toast.error(t('admin.system.affRates.rangeError'))
    return
  }
  await saveConfigGroup(affRateKeys, savingAffRates)
}
const hasAffRateChanges = computed(() => hasChanges(affRateKeys))

const vipBenefitsKeys = ['vip_benefits_config']
function normalizeVipBenefitsForm(): boolean {
  const levels = form.value.vip_benefits_config?.levels
  if (!levels || typeof levels !== 'object') return false
  for (let level = 1; level <= 5; level++) {
    const item = levels[String(level)]
    if (!item) return false
    for (const key of ['orderDiscountPercent', 'extraTrafficPercent', 'resourcePoolBonusPercent'] as const) {
      const value = Number(item[key])
      if (!Number.isFinite(value) || value < 0 || value > 100) return false
      item[key] = Math.round(value * 100) / 100
    }
  }
  return true
}
async function saveVipBenefits() {
  if (!normalizeVipBenefitsForm()) {
    toast.error(t('admin.system.vipBenefits.rangeError'))
    return
  }
  await saveConfigGroup(vipBenefitsKeys, savingVipBenefits)
}
const hasVipBenefitsChanges = computed(() => hasChanges(vipBenefitsKeys))

const popupAnnouncementKeys = ['popup_announcement']
async function savePopupAnnouncement() {
  await saveConfigGroup(popupAnnouncementKeys, savingPopupAnnouncement)
  await configStore.loadPublicConfig(true)
}
const hasPopupAnnouncementChanges = computed(() => hasChanges(popupAnnouncementKeys))

const popupPromoKeys = ['popup_promo_image_url', 'popup_promo_package_id']
async function savePopupPromo() {
  await saveConfigGroup(popupPromoKeys, savingPopupPromo)
  await configStore.loadPublicConfig(true)
}
const hasPopupPromoChanges = computed(() => hasChanges(popupPromoKeys))
const selectedPopupPromoPackage = computed(() => {
  const packageId = Number(form.value.popup_promo_package_id)
  if (!Number.isInteger(packageId) || packageId <= 0) return null
  return popupPromoPackages.value.find(pkg => pkg.id === packageId) || null
})

// 转移设置保存
const transferKeys = ['transfer_fee']
async function saveTransfer() {
  const fee = Number(form.value.transfer_fee)
  if (!Number.isFinite(fee) || fee < 0 || fee > MAX_TRANSFER_FEE || !hasAtMostTwoDecimalPlaces(fee)) {
    toast.error(t('admin.system.transfer.feeRangeError', { max: MAX_TRANSFER_FEE.toFixed(2) }))
    return
  }
  form.value.transfer_fee = Math.round(fee * 100) / 100
  await saveConfigGroup(transferKeys, savingTransfer)
  await configStore.loadPublicConfig(true)
}
const hasTransferChanges = computed(() => hasChanges(transferKeys))

const hostingFeatureKeys = ['hosting_feature_enabled', 'hosting_market_entry_enabled', 'hosting_notice']
async function saveHostingFeature() {
  await saveConfigGroup(hostingFeatureKeys, savingHostingFeature)
  await configStore.loadPublicConfig(true)
}
const hasHostingFeatureChanges = computed(() => hasChanges(hostingFeatureKeys))

const footerLinkKeys = ['footer_contact_email']
async function saveFooterLinks() {
  await saveConfigGroup(footerLinkKeys, savingFooterLinks)
}
const hasFooterLinkChanges = computed(() => hasChanges(footerLinkKeys))

const brandKeys = ['brand_name', 'brand_subtitle', 'brand_logo_url']
async function saveBrand() {
  await saveConfigGroup(brandKeys, savingBrand)
  await configStore.loadPublicConfig(true)
}
const hasBrandChanges = computed(() => hasChanges(brandKeys))

const ticketKeys = ['ticket_enabled', 'ticket_auto_close_enabled', 'ticket_auto_close_hours']
async function saveTicket() {
  await saveConfigGroup(ticketKeys, savingTicket)
  await configStore.loadPublicConfig(true)
}
const hasTicketChanges = computed(() => hasChanges(ticketKeys))

const freeSiteKeys = ['free_site_mode', 'free_site_register_gift_enabled', 'free_site_register_gift_balance', 'free_site_register_gift_points']
async function saveFreeSite() {
  await saveConfigGroup(freeSiteKeys, savingFreeSite)
  await configStore.loadPublicConfig(true)
}
function toggleFreeSiteMode() {
  form.value.free_site_mode = !form.value.free_site_mode
  if (!form.value.free_site_mode) {
    form.value.free_site_register_gift_enabled = false
    form.value.free_site_register_gift_balance = 0
    form.value.free_site_register_gift_points = 0
  }
}
function toggleFreeSiteRegisterGift() {
  if (!form.value.free_site_mode) return
  form.value.free_site_register_gift_enabled = !form.value.free_site_register_gift_enabled
  if (!form.value.free_site_register_gift_enabled) {
    form.value.free_site_register_gift_balance = 0
    form.value.free_site_register_gift_points = 0
  }
}
const hasFreeSiteChanges = computed(() => hasChanges(freeSiteKeys))

const ticketImageKeys = ['ticket_image_lsky_base_url', 'ticket_image_lsky_token', 'ticket_image_lsky_api_version', 'ticket_image_lsky_target_id']
async function saveTicketImages() {
  await saveConfigGroup(ticketImageKeys, savingTicketImages)
}
const hasTicketImageChanges = computed(() => hasChanges(ticketImageKeys))

const platformPermissionKeys = [
  'system_update_allowed_admin_ids',
  'xpayincus_gift_card_admin_ids'
]
async function savePlatformPermissions() {
  await saveConfigGroup(platformPermissionKeys, savingPlatformPermissions)
}
const hasPlatformPermissionChanges = computed(() => hasChanges(platformPermissionKeys))

// 用户默认配额保存
// 注意：不再限制实例配额，已删除 default_quota_instance
// 注意：好友配额已禁用，保留 default_quota_friend 以确保旧数据兼容
const quotaKeys = ['default_quota_host', 'default_quota_friend', 'default_quota_package']
async function saveQuota() {
  await saveConfigGroup(quotaKeys, savingQuota)
}
const hasQuotaChanges = computed(() => hasChanges(quotaKeys))

// Turnstile 保存
const turnstileKeys = ['turnstile_enabled', 'turnstile_site_key', 'turnstile_secret_key']
async function saveTurnstile() {
  await saveConfigGroup(turnstileKeys, savingTurnstile)
}
const hasTurnstileChanges = computed(() => hasChanges(turnstileKeys))

// 头像 API 保存
const avatarKeys = ['avatar_api_base']
async function saveAvatar() {
  await saveConfigGroup(avatarKeys, savingAvatar)
}
const hasAvatarChanges = computed(() => hasChanges(avatarKeys))

// SMTP 保存
const smtpKeys = ['smtp_enabled', 'smtp_host', 'smtp_port', 'smtp_secure', 'smtp_username', 'smtp_password', 'smtp_from_email', 'smtp_from_name']
async function saveSmtp() {
  await saveConfigGroup(smtpKeys, savingSmtp)
}
const hasSmtpChanges = computed(() => hasChanges(smtpKeys))

const mailTemplateKeys = ['mail_templates', 'mail_branding']
function parseMailTemplateDrafts(): Record<string, MailTemplateDraft> {
  try {
    const parsed = JSON.parse(form.value.mail_templates) as Record<string, unknown>
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return {}
    return Object.fromEntries(Object.entries(parsed).filter(([, value]) => {
      return Boolean(value && typeof value === 'object' && typeof (value as MailTemplateDraft).subject === 'string' && typeof (value as MailTemplateDraft).body === 'string')
    })) as Record<string, MailTemplateDraft>
  } catch {
    return {}
  }
}

function getMailBrandingDraft(): MailBrandingConfig {
  const defaults = mailTemplateCatalog.value?.branding || {
    logo_url: '',
    company_name: form.value.brand_name || 'Incudal',
    support_email: form.value.footer_contact_email || '',
    business_statement: ''
  }
  try {
    const parsed = JSON.parse(form.value.mail_branding) as Partial<MailBrandingConfig>
    return {
      logo_url: typeof parsed.logo_url === 'string' ? parsed.logo_url : defaults.logo_url,
      company_name: typeof parsed.company_name === 'string' ? parsed.company_name : defaults.company_name,
      support_email: typeof parsed.support_email === 'string' ? parsed.support_email : defaults.support_email,
      business_statement: typeof parsed.business_statement === 'string' ? parsed.business_statement : defaults.business_statement
    }
  } catch {
    return { ...defaults }
  }
}

const selectedMailTemplate = computed<MailTemplateDraft>(() => {
  const drafts = parseMailTemplateDrafts()
  const preset = mailTemplateCatalog.value?.presets[mailTemplateKind.value]
  return drafts[mailTemplateKind.value] || {
    subject: preset?.subject || '',
    body: preset?.body || ''
  }
})

function updateMailTemplateDraft(patch: Partial<MailTemplateDraft>): void {
  const drafts = parseMailTemplateDrafts()
  drafts[mailTemplateKind.value] = { ...selectedMailTemplate.value, ...patch }
  form.value.mail_templates = JSON.stringify(drafts)
}

function updateMailBranding(patch: Partial<MailBrandingConfig>): void {
  form.value.mail_branding = JSON.stringify({ ...getMailBrandingDraft(), ...patch })
}

function updateMailTemplateSubject(event: Event): void {
  updateMailTemplateDraft({ subject: (event.target as HTMLInputElement).value })
}

function updateMailTemplateBody(event: Event): void {
  updateMailTemplateDraft({ body: (event.target as HTMLTextAreaElement).value })
}

function updateMailBrandingField(field: keyof MailBrandingConfig, event: Event): void {
  updateMailBranding({ [field]: (event.target as HTMLInputElement | HTMLTextAreaElement).value })
}

function applyMailTemplateDefaults(): void {
  if (!mailTemplateCatalog.value) return
  const drafts = Object.fromEntries(Object.entries(mailTemplateCatalog.value.presets).map(([kind, preset]) => [kind, { subject: preset.subject, body: preset.body }]))
  form.value.mail_templates = JSON.stringify(drafts)
}

function resetSelectedMailTemplate(): void {
  const drafts = parseMailTemplateDrafts()
  delete drafts[mailTemplateKind.value]
  form.value.mail_templates = JSON.stringify(drafts)
}

async function saveMailTemplates(): Promise<void> {
  await saveConfigGroup(mailTemplateKeys, savingMailTemplates)
}
const hasMailTemplateChanges = computed(() => hasChanges(mailTemplateKeys))

function sandboxMailPreview(html: string): string {
  const policy = `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src https: http: data:; base-uri 'none'; form-action 'none'"><meta name="referrer" content="no-referrer">`
  return /<head\b[^>]*>/i.test(html) ? html.replace(/<head\b[^>]*>/i, opening => `${opening}${policy}`) : `${policy}${html}`
}

async function previewMailTemplate(): Promise<void> {
  if (!mailTemplateCatalog.value) return
  mailTemplatePreviewLoading.value = true
  try {
    const result = await api.systemConfig.previewMailTemplate({
      kind: mailTemplateKind.value,
      template: selectedMailTemplate.value,
      branding: getMailBrandingDraft()
    })
    mailTemplatePreviewSubject.value = result.subject
    mailTemplatePreviewHtml.value = sandboxMailPreview(result.html)
  } catch (err: any) {
    toast.error(t('admin.system.mailTemplates.previewFailed') + ': ' + (err?.message || String(err)))
  } finally {
    mailTemplatePreviewLoading.value = false
  }
}

async function sendMailTemplateTest(): Promise<void> {
  const recipient = mailTemplateTestRecipient.value.trim()
  if (!recipient || !recipient.includes('@')) {
    toast.error(t('admin.system.mailTemplates.invalidRecipient'))
    return
  }
  mailTemplateSending.value = true
  try {
    const result = await api.systemConfig.sendMailTemplateTest({
      to: recipient,
      kind: mailTemplateKind.value,
      template: selectedMailTemplate.value,
      branding: getMailBrandingDraft()
    })
    if (!result.success) throw new Error(result.error || t('admin.system.mailTemplates.sendFailed'))
    toast.success(t('admin.system.mailTemplates.sent', { email: recipient }))
  } catch (err: any) {
    toast.error(t('admin.system.mailTemplates.sendFailed') + ': ' + (err?.message || String(err)))
  } finally {
    mailTemplateSending.value = false
  }
}

// 邮箱域名白名单保存
const emailDomainKeys = ['email_domain_whitelist_enabled', 'email_allowed_domains']
async function saveEmailDomain() {
  await saveConfigGroup(emailDomainKeys, savingEmailDomain)
}
const hasEmailDomainChanges = computed(() => hasChanges(emailDomainKeys))

async function testSmtpConnection() {
  testingSmtp.value = true
  try {
    const result = await api.systemConfig.testSmtp()
    if (result.success) {
      toast.success(t('admin.system.smtp.testSuccess'))
    } else {
      toast.error(t('admin.system.smtp.testFailed') + ': ' + (result.error || 'Unknown error'))
    }
  } catch (err: any) {
    toast.error(t('admin.system.smtp.testFailed') + ': ' + (err?.message || String(err)))
  } finally {
    testingSmtp.value = false
  }
}

async function sendTestEmail() {
  if (!testEmailTo.value || !testEmailTo.value.includes('@')) {
    toast.error(t('admin.system.smtp.invalidEmail'))
    return
  }

  sendingTestEmail.value = true
  try {
    const result = await api.systemConfig.sendTestEmail(testEmailTo.value)
    if (result.success) {
      toast.success(t('admin.system.smtp.testEmailSent', { email: testEmailTo.value }))
      testEmailTo.value = ''
    } else {
      toast.error(t('admin.system.smtp.testEmailFailed') + ': ' + (result.error || 'Unknown error'))
    }
  } catch (err: any) {
    toast.error(t('admin.system.smtp.testEmailFailed') + ': ' + (err?.message || String(err)))
  } finally {
    sendingTestEmail.value = false
  }
}
</script>

<template>
  <div class="kawaii-page settings-page space-y-6 animate-fade-in">
    <div class="page-header">
      <div>
        <h1 ref="heading" tabindex="-1" class="page-title">{{ t('admin.system.title') || '系统设置' }}</h1>
        <p class="page-description">{{ t(currentSection.descriptionKey) || t('admin.system.description') }}</p>
      </div>
    </div>

    <div v-if="initialized" class="flex flex-wrap items-center gap-3 text-sm text-themed-muted" role="status">
      <strong>{{ t(currentSection.labelKey) }}</strong>
      <span>{{ t('workspaceUX.unsaved', { count: dirtyCount }) }}</span>
      <span v-if="lastSave">{{ t('workspaceUX.saved', { time: new Date(lastSave).toLocaleString() }) }}</span>
      <span v-if="writes">{{ t('admin.system.saving') }}</span>
    </div>
    <p v-if="writeError" role="alert" class="card p-4 text-sm text-rose-600">{{ writeError }}</p>
    <div v-if="readFailed" role="alert" class="card p-4">
      {{ t('admin.system.loadFailed') }}
      <button type="button" class="btn-secondary" @click="loadConfigs">{{ t('common.retry') }}</button>
    </div>
    <!-- Loading -->
    <div v-else-if="loading" class="card p-6 animate-pulse">
      <div class="h-6 bg-themed-secondary rounded w-1/4 mb-6"></div>
      <div class="space-y-4">
        <div v-for="i in 7" :key="i" class="h-12 bg-themed-secondary rounded"></div>
      </div>
    </div>

    <!-- Config Form -->
    <div v-else class="space-y-6">
      <div v-if="isPopupAnnouncementTab" class="card p-6">
        <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-2">
          <div>
            <h3 class="text-themed font-semibold">{{ t('admin.system.popupAnnouncement.title') }}</h3>
            <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.popupAnnouncement.description') }}</p>
          </div>
          <button
            type="button"
            class="btn-primary text-sm px-4 py-1.5 shrink-0"
            :disabled="!hasPopupAnnouncementChanges || savingPopupAnnouncement || form.popup_announcement.length > 5000"
            @click="savePopupAnnouncement"
          >
            {{ savingPopupAnnouncement ? t('admin.system.saving') : t('admin.system.save') }}
          </button>
        </div>

        <div class="mt-6 space-y-2">
          <label for="system-config-popup-announcement" class="block text-sm text-themed-secondary">
            {{ t('admin.system.popupAnnouncement.content') }}
          </label>
          <textarea id="system-config-popup-announcement"
            v-model="form.popup_announcement"
            rows="8"
            maxlength="5000"
            class="input min-h-[180px] resize-y"
            :placeholder="t('admin.system.popupAnnouncement.placeholder')"
          />
          <div class="flex flex-col gap-1 sm:flex-row sm:items-center sm:justify-between">
            <p class="text-xs text-themed-muted">{{ t('admin.system.popupAnnouncement.hint') }}</p>
            <p class="text-xs tabular-nums" :class="form.popup_announcement.length > 5000 ? 'text-rose-600 dark:text-rose-400' : 'text-themed-muted'">
              {{ form.popup_announcement.length }}/5000
            </p>
          </div>
        </div>
      </div>

      <div v-if="isPopupAnnouncementTab" class="card p-6">
        <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-2">
          <div>
            <h3 class="text-themed font-semibold">{{ t('admin.system.popupAnnouncement.promoTitle') }}</h3>
            <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.popupAnnouncement.promoDescription') }}</p>
          </div>
          <button
            type="button"
            class="btn-primary text-sm px-4 py-1.5 shrink-0"
            :disabled="!hasPopupPromoChanges || savingPopupPromo || form.popup_promo_image_url.length > 1000"
            @click="savePopupPromo"
          >
            {{ savingPopupPromo ? t('admin.system.saving') : t('admin.system.save') }}
          </button>
        </div>

        <div class="mt-6 grid gap-5 lg:grid-cols-[minmax(0,1fr)_360px]">
          <div class="space-y-4">
            <div>
              <label for="system-config-popup-promo-image-url" class="block text-sm text-themed-secondary mb-1.5">
                {{ t('admin.system.popupAnnouncement.promoImageUrl') }}
              </label>
              <input id="system-config-popup-promo-image-url"
                v-model="form.popup_promo_image_url"
                type="url"
                maxlength="1000"
                class="input w-full font-mono text-xs"
                :placeholder="t('admin.system.popupAnnouncement.promoImagePlaceholder')"
              />
              <div class="mt-1 flex flex-col gap-1 sm:flex-row sm:items-center sm:justify-between">
                <p class="text-xs text-themed-muted">{{ t('admin.system.popupAnnouncement.promoImageHint') }}</p>
                <p class="text-xs tabular-nums" :class="form.popup_promo_image_url.length > 1000 ? 'text-rose-600 dark:text-rose-400' : 'text-themed-muted'">
                  {{ form.popup_promo_image_url.length }}/1000
                </p>
              </div>
            </div>

            <div>
              <label for="system-config-popup-promo-package-id" class="block text-sm text-themed-secondary mb-1.5">
                {{ t('admin.system.popupAnnouncement.promoPackage') }}
              </label>
              <select id="system-config-popup-promo-package-id"
                v-model="form.popup_promo_package_id"
                class="input w-full"
                :disabled="popupPromoPackagesLoading"
              >
                <option value="">
                  {{ popupPromoPackagesLoading ? t('admin.system.popupAnnouncement.promoPackageLoading') : t('admin.system.popupAnnouncement.promoPackagePlaceholder') }}
                </option>
                <option v-if="!popupPromoPackagesLoading && popupPromoPackages.length === 0" value="" disabled>
                  {{ t('admin.system.popupAnnouncement.promoPackageEmpty') }}
                </option>
                <option v-for="pkg in popupPromoPackages" :key="pkg.id" :value="String(pkg.id)">
                  #{{ pkg.id }} · {{ pkg.name }}
                </option>
              </select>
              <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.popupAnnouncement.promoPackageHint') }}</p>
            </div>
          </div>

          <div class="overflow-hidden rounded-xl border border-themed bg-themed-surface shadow-sm">
            <div class="max-h-[360px] min-h-[160px] flex items-center justify-center overflow-hidden bg-themed-secondary/60">
              <img
                v-if="form.popup_promo_image_url"
                :src="form.popup_promo_image_url"
                :alt="selectedPopupPromoPackage?.name || t('admin.system.popupAnnouncement.promoPreview')"
                class="max-h-[360px] max-w-full object-contain"
              />
              <div v-else class="px-6 text-center text-sm text-themed-muted">
                {{ t('admin.system.popupAnnouncement.promoPreviewEmpty') }}
              </div>
            </div>
            <div class="border-t border-themed p-4">
              <p class="text-2xs font-semibold uppercase tracking-wide text-primary-600 dark:text-primary-400">{{ t('admin.system.popupAnnouncement.promoPreview') }}</p>
              <p class="mt-1.5 text-sm font-semibold text-themed truncate">
                {{ selectedPopupPromoPackage?.name || t('admin.system.popupAnnouncement.promoNoPackage') }}
              </p>
              <button type="button" class="btn-primary w-full mt-3 text-sm" disabled>
                {{ t('popupAnnouncement.buyNow', { name: selectedPopupPromoPackage?.name || t('admin.system.popupAnnouncement.promoPackageFallback') }) }}
              </button>
            </div>
          </div>
        </div>
      </div>

      <template v-else>
        <div v-if="isNetworkProbeSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
            <div>
              <h3 class="text-themed font-semibold">商品節點核准測試目標</h3>
              <p class="text-sm text-themed-muted mt-1">只在商品購買畫面顯示綁定 host 的目標。請確認 DNS 確實指向該節點；HTTPS 須在該節點提供有效憑證及 /.well-known/network-probe，回傳小型 2xx 回應、Cache-Control: no-store 與允許前端來源的 CORS。不可使用 CDN 代理。舊目標須補齊商品與 host 綁定後重新儲存。</p>
            </div>
            <button type="button" class="btn-primary text-sm px-4 py-1.5" :disabled="savingProbeTargets" @click="saveProbeTargets">{{ savingProbeTargets ? '儲存中...' : '儲存目標' }}</button>
          </div>
          <div class="mt-5 grid grid-cols-1 md:grid-cols-2 gap-3">
            <input v-model="probeTargetDraft.label" class="input" placeholder="顯示名稱" />
            <input v-model="probeTargetDraft.host" class="input" placeholder="公開 DNS hostname" />
            <input v-model="probeTargetDraft.id" class="input" placeholder="識別碼（可留空自動產生）" />
            <input v-model="probeTargetDraft.ports" class="input" placeholder="TCP ports，例如 443,80" />
            <label class="text-sm text-themed">商品 ID<input v-model.number="probeTargetDraft.packageId" type="number" min="1" class="input" /></label>
            <label class="text-sm text-themed">host ID<input v-model.number="probeTargetDraft.hostId" type="number" min="1" class="input" /></label>
            <label class="flex items-center gap-2 text-sm text-themed"><input v-model="probeTargetDraft.https" type="checkbox" />核准瀏覽器 HTTPS 測試</label>
            <label class="flex items-center gap-2 text-sm text-themed"><input v-model="probeTargetDraft.icmp" type="checkbox" />允許 ICMP</label>
            <button type="button" class="btn-secondary" @click="addProbeTarget">新增固定目標</button>
          </div>
          <ul class="mt-5 divide-y divide-themed">
            <li v-for="(target, index) in form.network_probe_targets" :key="target.id" class="flex items-center justify-between gap-3 py-3 text-sm">
              <span class="min-w-0"><strong>{{ target.label }}</strong> · {{ target.host }} · 商品 {{ target.packageId }} / host {{ target.hostId }} · HTTPS {{ target.https ? '開啟' : '關閉' }} · TCP {{ target.tcpPorts.join(', ') }} · ICMP {{ target.icmp ? '開啟' : '關閉' }}</span>
              <button type="button" class="btn-secondary shrink-0" @click="form.network_probe_targets.splice(index, 1)">移除</button>
            </li>
          </ul>
        </div>

        <div v-if="isOperationsSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-2">
            <div>
              <h3 class="text-themed font-semibold">平台权限白名单</h3>
              <p class="text-sm text-themed-muted mt-1">配置高风险后台能力允许操作的管理员 UID。多个 UID 用英文逗号分隔，环境变量会作为兜底白名单合并生效。</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!canSetPermissions || !hasPlatformPermissionChanges || savingPlatformPermissions"
              @click="savePlatformPermissions"
            >
              {{ savingPlatformPermissions ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="mt-6 grid grid-cols-1 lg:grid-cols-2 gap-5">
            <div class="space-y-2">
              <label for="system-config-system-update-allowed-admin-ids" class="block text-sm text-themed-secondary">OTA 更新管理员 UID</label>
              <input id="system-config-system-update-allowed-admin-ids" :disabled="!canSetPermissions" v-model="form.system_update_allowed_admin_ids" type="text" class="input font-mono" placeholder="1,2,3" />
              <p class="text-xs text-themed-muted">控制版本检查后的在线更新、回滚等高风险操作。留空时仅 admin 用户名可操作。</p>
            </div>
            <div class="space-y-2">
              <label for="system-config-xpayincus-gift-card-admin-ids" class="block text-sm text-themed-secondary">礼品卡管理员 UID</label>
              <input id="system-config-xpayincus-gift-card-admin-ids" :disabled="!canSetPermissions" v-model="form.xpayincus_gift_card_admin_ids" type="text" class="input font-mono" placeholder="1,2,3" />
              <p class="text-xs text-themed-muted">留空时允许所有管理员管理礼品卡，无须设置 2FA。配置后仅允许指定 UID 的管理员操作。</p>
            </div>
          </div>
        </div>



        <!-- Registration settings -->
        <div v-if="isAccessSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.registration') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.registrationDesc') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasRegistrationChanges || savingRegistration"
              @click="saveRegistration"
            >
              {{ savingRegistration ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50 mb-4">
            <div class="flex-1">
              <label class="text-sm font-medium text-themed">{{ t('admin.system.registrationEnabled') }}</label>
              <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.registrationEnabledDesc') }}</p>
            </div>
            <div class="flex items-center gap-3 ml-4">
              <span class="text-xs" :class="form.registration_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                {{ t('admin.system.registrationClosed') }}
              </span>
              <button
                type="button"
                role="switch"
                :aria-checked="form.registration_enabled"
                class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                :class="[
                  form.registration_enabled
                    ? 'bg-accent focus:ring-accent'
                    : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                ]"
                @click="form.registration_enabled = !form.registration_enabled"
              >
                <span
                  class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                  :class="form.registration_enabled ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
              <span class="text-xs" :class="form.registration_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                {{ t('admin.system.registrationOpen') }}
              </span>
            </div>
          </div>

          <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50">
            <div class="flex-1">
              <label class="text-sm font-medium text-themed">{{ t('admin.system.requireInviteCode') }}</label>
              <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.requireInviteCodeDesc') }}</p>
            </div>
            <div class="flex items-center gap-3 ml-4">
              <span class="text-xs" :class="form.require_invite_code ? 'text-themed-muted' : 'text-themed font-medium'">
                {{ t('admin.system.openRegistration') }}
              </span>
              <button
                type="button"
                role="switch"
                :aria-checked="form.require_invite_code"
                class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                :class="[
                  form.require_invite_code
                    ? 'bg-accent focus:ring-accent'
                    : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                ]"
                @click="form.require_invite_code = !form.require_invite_code"
              >
                <span
                  class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                  :class="form.require_invite_code ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
              <span class="text-xs" :class="form.require_invite_code ? 'text-themed font-medium' : 'text-themed-muted'">
                {{ t('admin.system.inviteOnly') }}
              </span>
            </div>
          </div>

        </div>

        <div v-if="isAccessSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.affRates.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.affRates.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasAffRateChanges || savingAffRates"
              @click="saveAffRates"
            >
              {{ savingAffRates ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div class="space-y-2">
              <label for="system-config-aff-commission-rate" class="block text-sm text-themed-secondary">{{ t('admin.system.affRates.commissionRate') }}</label>
              <input id="system-config-aff-commission-rate"
                v-model.number="form.aff_commission_rate"
                type="number"
                min="0"
                :max="MAX_AFF_COMMISSION_RATE"
                step="0.01"
                class="input tabular-nums"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.affRates.commissionRateHint') }}</p>
            </div>
            <div class="space-y-2">
              <label for="system-config-aff-discount-rate" class="block text-sm text-themed-secondary">{{ t('admin.system.affRates.discountRate') }}</label>
              <input id="system-config-aff-discount-rate"
                v-model.number="form.aff_discount_rate"
                type="number"
                min="0"
                :max="MAX_AFF_DISCOUNT_RATE"
                step="0.01"
                class="input tabular-nums"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.affRates.discountRateHint') }}</p>
            </div>
          </div>
        </div>

        <div v-if="isAccessSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.vipBenefits.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.vipBenefits.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasVipBenefitsChanges || savingVipBenefits"
              @click="saveVipBenefits"
            >
              {{ savingVipBenefits ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="space-y-3">
            <div
              v-for="level in 5"
              :key="level"
              class="grid grid-cols-1 gap-3 rounded-lg bg-themed-secondary/50 p-4 md:grid-cols-4 md:items-end"
            >
              <div class="inline-flex w-fit items-center rounded-md bg-primary-500/10 px-2 py-1 text-xs font-semibold font-mono tabular-nums text-primary-600 dark:text-primary-400">VIP {{ level }}</div>
              <label class="space-y-1 text-sm text-themed-secondary">
                <span>{{ t('admin.system.vipBenefits.orderDiscount') }}</span>
                <input
                  v-model.number="form.vip_benefits_config.levels[String(level)].orderDiscountPercent"
                  type="number"
                  min="0"
                  max="100"
                  step="0.01"
                  class="input tabular-nums"
                />
              </label>
              <label class="space-y-1 text-sm text-themed-secondary">
                <span>{{ t('admin.system.vipBenefits.extraTraffic') }}</span>
                <input
                  v-model.number="form.vip_benefits_config.levels[String(level)].extraTrafficPercent"
                  type="number"
                  min="0"
                  max="100"
                  step="0.01"
                  class="input tabular-nums"
                />
              </label>
              <label class="space-y-1 text-sm text-themed-secondary">
                <span>{{ t('admin.system.vipBenefits.resourcePoolBonus') }}</span>
                <input
                  v-model.number="form.vip_benefits_config.levels[String(level)].resourcePoolBonusPercent"
                  type="number"
                  min="0"
                  max="100"
                  step="0.01"
                  class="input tabular-nums"
                />
              </label>
            </div>
          </div>
          <p class="mt-4 text-xs text-themed-muted">{{ t('admin.system.vipBenefits.arbitrationHint') }}</p>
        </div>

        <div v-if="isAccessSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">邀请码生成定价</h3>
              <p class="text-sm text-themed-muted mt-1">配置普通用户生成一个邀请码需要消耗的资源。当前支持余额和积分，价格保存为可扩展的成本项列表。</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasInvitePricingChanges || savingInvitePricing"
              @click="saveInvitePricing"
            >
              {{ savingInvitePricing ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="grid gap-4 lg:grid-cols-2">
            <div
              v-for="option in form.invite_generation_costs"
              :key="option.resource"
              class="rounded-lg bg-themed-secondary/50 p-4"
            >
              <div class="flex items-center justify-between gap-4">
                <div>
                  <label class="text-sm font-medium text-themed">
                    {{ option.resource === 'balance' ? '余额生成' : option.resource === 'points' ? '积分生成' : option.resource }}
                  </label>
                  <p class="mt-1 text-xs text-themed-muted">
                    {{ option.resource === 'balance' ? '用户每生成 1 个邀请码扣除账户余额' : '用户每生成 1 个邀请码扣除积分' }}
                  </p>
                </div>
                <button
                  type="button"
                  role="switch"
                  :aria-checked="option.enabled"
                  class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                  :class="option.enabled ? 'bg-accent focus:ring-accent' : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'"
                  @click="option.enabled = !option.enabled"
                >
                  <span
                    class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                    :class="option.enabled ? 'translate-x-5' : 'translate-x-0'"
                  />
                </button>
              </div>

              <div class="mt-4">
                <label class="block text-xs text-themed-muted mb-1.5">
                  {{ option.resource === 'balance' ? '单个价格（元）' : '单个价格（积分）' }}
                </label>
                <div class="relative max-w-xs">
                  <span v-if="option.resource === 'balance'" class="absolute left-3 top-1/2 -translate-y-1/2 text-sm text-themed-muted">¥</span>
                  <input
                    v-model.number="option.amount"
                    type="number"
                    min="0"
                    :step="option.resource === 'balance' ? '0.01' : '1'"
                    class="input tabular-nums"
                    :class="option.resource === 'balance' ? 'pl-8' : ''"
                  />
                </div>
              </div>
            </div>
          </div>

          <div class="mt-5 space-y-2">
            <label for="system-config-invite-default-expire-days" class="block text-sm text-themed-secondary">默认有效期</label>
            <div class="relative max-w-xs">
              <input id="system-config-invite-default-expire-days"
                v-model.number="form.invite_default_expire_days"
                type="number"
                min="0"
                max="3650"
                step="1"
                class="input pr-12 tabular-nums"
              />
              <span class="absolute right-3 top-1/2 -translate-y-1/2 text-sm text-themed-muted">天</span>
            </div>
            <p class="text-xs text-themed-muted">0 表示用户生成的邀请码永不过期。</p>
          </div>
        </div>

        <div v-if="isHostingSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.hostingFeature.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.hostingFeature.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasHostingFeatureChanges || savingHostingFeature"
              @click="saveHostingFeature"
            >
              {{ savingHostingFeature ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="space-y-4">
            <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50">
              <div class="flex-1">
                <label class="text-sm font-medium text-themed">{{ t('admin.system.hostingFeature.enable') }}</label>
                <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.hostingFeature.enableDesc') }}</p>
              </div>
              <div class="flex items-center gap-3 ml-4">
                <span class="text-xs" :class="form.hosting_feature_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                  {{ t('admin.system.hostingFeature.hiddenForNewUsers') }}
                </span>
                <button
                  type="button"
                  role="switch"
                  :aria-checked="form.hosting_feature_enabled"
                  class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                  :class="[
                    form.hosting_feature_enabled
                      ? 'bg-accent focus:ring-accent'
                      : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                  ]"
                  @click="form.hosting_feature_enabled = !form.hosting_feature_enabled"
                >
                  <span
                    class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                    :class="form.hosting_feature_enabled ? 'translate-x-5' : 'translate-x-0'"
                  />
                </button>
                <span class="text-xs" :class="form.hosting_feature_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                  {{ t('admin.system.hostingFeature.visibleToAll') }}
                </span>
              </div>
            </div>

            <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50">
              <div class="flex-1">
                <label class="text-sm font-medium text-themed">{{ t('admin.system.hostingFeature.marketEntry') }}</label>
                <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.hostingFeature.marketEntryDesc') }}</p>
              </div>
              <div class="flex items-center gap-3 ml-4">
                <span class="text-xs" :class="form.hosting_market_entry_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                  {{ t('admin.system.hostingFeature.marketEntryHidden') }}
                </span>
                <button
                  type="button"
                  role="switch"
                  :aria-checked="form.hosting_market_entry_enabled"
                  class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                  :class="[
                    form.hosting_market_entry_enabled
                      ? 'bg-accent focus:ring-accent'
                      : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                  ]"
                  @click="form.hosting_market_entry_enabled = !form.hosting_market_entry_enabled"
                >
                  <span
                    class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                    :class="form.hosting_market_entry_enabled ? 'translate-x-5' : 'translate-x-0'"
                  />
                </button>
                <span class="text-xs" :class="form.hosting_market_entry_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                  {{ t('admin.system.hostingFeature.marketEntryVisible') }}
                </span>
              </div>
            </div>

            <div class="space-y-2">
              <label for="system-config-hosting-notice" class="block text-sm text-themed-secondary">
                {{ t('admin.system.hostingFeature.notice') }}
              </label>
              <textarea id="system-config-hosting-notice"
                v-model="form.hosting_notice"
                rows="5"
                class="input min-h-[120px] resize-y"
                :placeholder="t('admin.system.hostingFeature.noticePlaceholder')"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.hostingFeature.noticeHint') }}</p>
            </div>
          </div>
        </div>

        <!-- Transfer Settings -->
        <div v-if="isAccessSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.transfer.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.transfer.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasTransferChanges || savingTransfer"
              @click="saveTransfer"
            >
              {{ savingTransfer ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="space-y-2">
            <label class="block text-sm text-themed-secondary">
              {{ t('admin.system.transfer.feeLabel') }}
            </label>
            <div class="relative max-w-xs">
              <span class="absolute left-3 top-1/2 -translate-y-1/2 text-sm text-themed-muted">¥</span>
              <input
                v-model.number="form.transfer_fee"
                type="number"
                min="0"
                :max="MAX_TRANSFER_FEE"
                step="0.01"
                class="input pl-8 pr-12 tabular-nums"
                placeholder="0.00"
              />
              <span class="absolute right-3 top-1/2 -translate-y-1/2 text-sm text-themed-muted">
                {{ t('admin.system.transfer.feeUnit') }}
              </span>
            </div>
            <p class="text-xs text-themed-muted">{{ t('admin.system.transfer.feeDesc') }}</p>
          </div>
        </div>

        <!-- Footer Contact Settings -->
        <div v-if="isBrandSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.footerLinks.title') || '底部联系方式' }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.footerLinks.description') || '配置侧边栏底部的邮箱按钮' }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasFooterLinkChanges || savingFooterLinks"
              @click="saveFooterLinks"
            >
              {{ savingFooterLinks ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div class="space-y-2">
              <label for="system-config-footer-contact-email" class="block text-sm text-themed-secondary">
                {{ t('admin.system.footerLinks.email') || '联系邮箱' }}
              </label>
              <input id="system-config-footer-contact-email"
                v-model="form.footer_contact_email"
                type="text"
                class="input font-mono"
                :placeholder="t('admin.system.footerLinks.emailPlaceholder') || 'support@example.com 或 mailto:support@example.com'"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.footerLinks.emailDesc') || '留空则隐藏邮箱按钮；支持填写邮箱地址或完整 mailto: 链接。' }}</p>
            </div>
          </div>
        </div>

        <!-- Brand Settings -->
        <div v-if="isBrandSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.brand.title') || '品牌设置' }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.brand.description') || '配置站点顶部、登录页、SEO 等位置使用的系统名称与 Logo。留空则使用默认值。' }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasBrandChanges || savingBrand"
              @click="saveBrand"
            >
              {{ savingBrand ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div class="space-y-2">
              <label for="system-config-brand-name" class="block text-sm text-themed-secondary">
                {{ t('admin.system.brand.name') || '系统名称' }}
              </label>
              <input id="system-config-brand-name"
                v-model="form.brand_name"
                type="text"
                class="input"
                placeholder="Incudal"
              />
            </div>
            <div class="space-y-2">
              <label for="system-config-brand-subtitle" class="block text-sm text-themed-secondary">
                {{ t('admin.system.brand.subtitle') || '网站副标题' }}
              </label>
              <input id="system-config-brand-subtitle"
                v-model="form.brand_subtitle"
                type="text"
                class="input"
                :placeholder="t('admin.system.brand.subtitlePlaceholder') || '基于 Incus 的低价 NAT VPS'"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.brand.subtitleDesc') || '显示在公开站头部/底部、浏览器默认标题和 SEO 默认描述中。' }}</p>
            </div>
            <div class="space-y-2">
              <label for="system-config-brand-logo-url" class="block text-sm text-themed-secondary">
                {{ t('admin.system.brand.logo') || 'Logo 地址' }}
              </label>
              <input id="system-config-brand-logo-url"
                v-model="form.brand_logo_url"
                type="text"
                class="input font-mono"
                placeholder="/incudal_logo.webp"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.brand.logoDesc') || '支持 http(s) 图片地址或站点内绝对路径。' }}</p>
            </div>
          </div>
        </div>

        <!-- Free Site Settings -->
        <div v-if="isHostingSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.freeSite.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.freeSite.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasFreeSiteChanges || savingFreeSite"
              @click="saveFreeSite"
            >
              {{ savingFreeSite ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="space-y-4">
            <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50">
              <div class="flex-1">
                <label class="text-sm font-medium text-themed">{{ t('admin.system.freeSite.enable') }}</label>
                <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.freeSite.enableDesc') }}</p>
              </div>
              <div class="flex items-center gap-3 ml-4">
                <span class="text-xs" :class="form.free_site_mode ? 'text-themed-muted' : 'text-themed font-medium'">
                  {{ t('admin.system.freeSite.disabled') }}
                </span>
                <button
                  type="button"
                  role="switch"
                  :aria-checked="form.free_site_mode"
                  class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                  :class="[
                    form.free_site_mode
                      ? 'bg-accent focus:ring-accent'
                      : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                  ]"
                  @click="toggleFreeSiteMode"
                >
                  <span
                    class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                    :class="form.free_site_mode ? 'translate-x-5' : 'translate-x-0'"
                  />
                </button>
                <span class="text-xs" :class="form.free_site_mode ? 'text-themed font-medium' : 'text-themed-muted'">
                  {{ t('admin.system.freeSite.enabled') }}
                </span>
              </div>
            </div>

            <div
              class="space-y-4 p-4 rounded-lg bg-themed-secondary/50 transition-opacity"
              :class="form.free_site_mode ? 'opacity-100' : 'opacity-60'"
            >
              <div class="flex items-center justify-between">
                <div class="flex-1">
                  <label class="text-sm font-medium text-themed">{{ t('admin.system.freeSite.registerGift') }}</label>
                  <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.freeSite.registerGiftDesc') }}</p>
                </div>
                <div class="flex items-center gap-3 ml-4">
                  <span class="text-xs" :class="form.free_site_register_gift_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                    {{ t('admin.system.freeSite.giftDisabled') }}
                  </span>
                  <button
                    type="button"
                    role="switch"
                    :aria-checked="form.free_site_register_gift_enabled && form.free_site_mode"
                    :disabled="!form.free_site_mode"
                    class="relative inline-flex h-7 w-12 flex-shrink-0 rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2 disabled:cursor-not-allowed"
                    :class="[
                      form.free_site_mode && form.free_site_register_gift_enabled
                        ? 'bg-accent focus:ring-accent cursor-pointer'
                        : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400',
                      form.free_site_mode ? 'cursor-pointer' : 'cursor-not-allowed'
                    ]"
                    @click="toggleFreeSiteRegisterGift"
                  >
                    <span
                      class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                      :class="form.free_site_mode && form.free_site_register_gift_enabled ? 'translate-x-5' : 'translate-x-0'"
                    />
                  </button>
                  <span class="text-xs" :class="form.free_site_mode && form.free_site_register_gift_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                    {{ t('admin.system.freeSite.giftEnabled') }}
                  </span>
                </div>
              </div>

              <div class="grid grid-cols-1 md:grid-cols-2 gap-5">
                <div class="space-y-2">
                  <label class="block text-sm text-themed-secondary">
                    {{ t('admin.system.freeSite.giftBalance') }}
                  </label>
                  <div class="relative">
                    <span class="absolute left-3 top-1/2 -translate-y-1/2 text-sm text-themed-muted">¥</span>
                    <input
                      v-model.number="form.free_site_register_gift_balance"
                      type="number"
                      min="0"
                      step="0.01"
                      class="input pl-8 tabular-nums"
                      placeholder="0.00"
                      :disabled="!form.free_site_mode || !form.free_site_register_gift_enabled"
                    />
                  </div>
                  <p class="text-xs text-themed-muted">{{ t('admin.system.freeSite.giftBalanceDesc') }}</p>
                </div>

                <div class="space-y-2">
                  <label for="system-config-free-site-register-gift-points" class="block text-sm text-themed-secondary">
                    {{ t('admin.system.freeSite.giftPoints') }}
                  </label>
                  <input id="system-config-free-site-register-gift-points"
                    v-model.number="form.free_site_register_gift_points"
                    type="number"
                    min="0"
                    step="1"
                    class="input tabular-nums"
                    placeholder="0"
                    :disabled="!form.free_site_mode || !form.free_site_register_gift_enabled"
                  />
                  <p class="text-xs text-themed-muted">{{ t('admin.system.freeSite.giftPointsDesc') }}</p>
                </div>
              </div>

              <p v-if="!form.free_site_mode" class="text-xs text-themed-muted">
                {{ t('admin.system.freeSite.giftRequiresFreeSite') }}
              </p>
            </div>
          </div>
        </div>

        <!-- Ticket Settings -->
        <div v-if="isTicketSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.ticket.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.ticket.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasTicketChanges || savingTicket"
              @click="saveTicket"
            >
              {{ savingTicket ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50">
            <div class="flex-1">
              <label class="text-sm font-medium text-themed">{{ t('admin.system.ticket.enable') }}</label>
              <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.ticket.enableDesc') }}</p>
            </div>
            <div class="flex items-center gap-3 ml-4">
              <span class="text-xs" :class="form.ticket_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                {{ t('admin.system.ticket.disabled') }}
              </span>
              <button
                type="button"
                role="switch"
                :aria-checked="form.ticket_enabled"
                class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                :class="[
                  form.ticket_enabled
                    ? 'bg-accent focus:ring-accent'
                    : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                ]"
                @click="form.ticket_enabled = !form.ticket_enabled"
              >
                <span
                  class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                  :class="form.ticket_enabled ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
              <span class="text-xs" :class="form.ticket_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                {{ t('admin.system.ticket.enabled') }}
              </span>
            </div>
          </div>

          <div class="mt-4 p-4 rounded-lg bg-themed-secondary/50 space-y-4">
            <div class="flex items-center justify-between">
              <div class="flex-1">
                <label class="text-sm font-medium text-themed">{{ t('admin.system.ticket.autoClose') }}</label>
                <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.ticket.autoCloseDesc') }}</p>
              </div>
              <button
                type="button"
                role="switch"
                :aria-checked="form.ticket_auto_close_enabled"
                class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                :class="form.ticket_auto_close_enabled ? 'bg-accent focus:ring-accent' : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'"
                @click="form.ticket_auto_close_enabled = !form.ticket_auto_close_enabled"
              >
                <span
                  class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                  :class="form.ticket_auto_close_enabled ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
            </div>

            <div class="space-y-2">
              <label for="system-config-ticket-auto-close-hours" class="block text-sm text-themed-secondary">{{ t('admin.system.ticket.autoCloseHours') }}</label>
              <input id="system-config-ticket-auto-close-hours"
                v-model.number="form.ticket_auto_close_hours"
                type="number"
                min="1"
                step="1"
                class="input tabular-nums"
                :disabled="!form.ticket_auto_close_enabled"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.ticket.autoCloseHoursDesc') }}</p>
            </div>
          </div>
        </div>

        <!-- Ticket Image Settings -->
        <div v-if="isTicketSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.ticketImages.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.ticketImages.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasTicketImageChanges || savingTicketImages"
              @click="saveTicketImages"
            >
              {{ savingTicketImages ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div class="space-y-2">
              <label for="system-config-ticket-image-lsky-base-url" class="block text-sm text-themed-secondary">
                {{ t('admin.system.ticketImages.baseUrl') }}
              </label>
              <input id="system-config-ticket-image-lsky-base-url"
                v-model="form.ticket_image_lsky_base_url"
                type="text"
                class="input font-mono"
                :placeholder="t('admin.system.ticketImages.baseUrlPlaceholder')"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.ticketImages.baseUrlDesc') }}</p>
            </div>
            <div class="space-y-2">
              <label for="system-config-ticket-image-lsky-token" class="block text-sm text-themed-secondary">
                {{ t('admin.system.ticketImages.token') }}
              </label>
              <input id="system-config-ticket-image-lsky-token"
                v-model="form.ticket_image_lsky_token"
                type="password"
                class="input font-mono"
                :placeholder="t('admin.system.ticketImages.tokenPlaceholder')"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.ticketImages.tokenDesc') }}</p>
            </div>
            <div class="space-y-2">
              <label for="system-config-ticket-image-lsky-api-version" class="block text-sm text-themed-secondary">
                {{ t('admin.system.ticketImages.apiVersion') }}
              </label>
              <select id="system-config-ticket-image-lsky-api-version" v-model="form.ticket_image_lsky_api_version" class="input">
                <option value="v1">v1</option>
                <option value="v2">v2</option>
              </select>
              <p class="text-xs text-themed-muted">{{ t('admin.system.ticketImages.apiVersionDesc') }}</p>
            </div>
            <div class="space-y-2">
              <label for="system-config-ticket-image-lsky-target-id" class="block text-sm text-themed-secondary">
                {{ t('admin.system.ticketImages.targetId') }}
              </label>
              <input id="system-config-ticket-image-lsky-target-id"
                v-model="form.ticket_image_lsky_target_id"
                type="text"
                class="input font-mono"
                :placeholder="t('admin.system.ticketImages.targetIdPlaceholder')"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.ticketImages.targetIdDesc') }}</p>
            </div>
          </div>
        </div>

        <!-- Default user quota -->
        <div v-if="isAccessSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.defaultQuota') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.defaultQuotaDesc') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasQuotaChanges || savingQuota"
              @click="saveQuota"
            >
              {{ savingQuota ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
            <div v-for="(meta, key) in configMeta" :key="key" class="space-y-2">
              <label :for="'system-config-limit-' + key" class="block text-sm text-themed-secondary">
                {{ meta.label }}
              </label>
              <div class="relative">
                <input :id="'system-config-limit-' + key"
                  v-model.number="(form as any)[key]"
                  type="number"
                  min="0"
                  class="input pr-12 tabular-nums"
                  :placeholder="meta.label"
                />
                <span class="absolute right-3 top-1/2 -translate-y-1/2 text-sm text-themed-muted">
                  {{ meta.unit }}
                </span>
              </div>
              <p class="text-xs text-themed-muted">{{ meta.description }}</p>
            </div>
          </div>
        </div>

        <!-- Turnstile Settings -->
        <div v-if="isSecuritySection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.turnstile.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.turnstile.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasTurnstileChanges || savingTurnstile"
              @click="saveTurnstile"
            >
              {{ savingTurnstile ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <!-- Enable Toggle -->
          <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50 mb-6">
            <div class="flex-1">
              <label class="text-sm font-medium text-themed">{{ t('admin.system.turnstile.enable') }}</label>
              <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.turnstile.enableDesc') }}</p>
            </div>
            <div class="flex items-center gap-3 ml-4">
              <span class="text-xs" :class="form.turnstile_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                {{ t('admin.system.turnstile.disabled') }}
              </span>
              <button
                type="button"
                role="switch"
                :aria-checked="form.turnstile_enabled"
                class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                :class="[
                  form.turnstile_enabled
                    ? 'bg-accent focus:ring-accent'
                    : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                ]"
                @click="form.turnstile_enabled = !form.turnstile_enabled"
              >
                <span
                  class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                  :class="form.turnstile_enabled ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
              <span class="text-xs" :class="form.turnstile_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                {{ t('admin.system.turnstile.enabled') }}
              </span>
            </div>
          </div>

          <!-- Site Key & Secret Key -->
          <div class="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div class="space-y-2">
              <label for="system-config-turnstile-site-key" class="block text-sm text-themed-secondary">
                {{ t('admin.system.turnstile.siteKey') }}
              </label>
              <input id="system-config-turnstile-site-key"
                v-model="form.turnstile_site_key"
                type="text"
                class="input font-mono"
                :placeholder="t('admin.system.turnstile.siteKeyPlaceholder')"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.turnstile.siteKeyDesc') }}</p>
            </div>
            <div class="space-y-2">
              <label for="system-config-turnstile-secret-key" class="block text-sm text-themed-secondary">
                {{ t('admin.system.turnstile.secretKey') }}
              </label>
              <input id="system-config-turnstile-secret-key"
                v-model="form.turnstile_secret_key"
                type="password"
                class="input font-mono"
                :placeholder="t('admin.system.turnstile.secretKeyPlaceholder')"
              />
              <p class="text-xs text-themed-muted">{{ t('admin.system.turnstile.secretKeyDesc') }}</p>
            </div>
          </div>

          <!-- Help Link -->
          <div class="mt-4 p-3 rounded-lg bg-themed-secondary/50 border border-themed">
            <p class="text-sm text-themed-muted">
              {{ t('admin.system.turnstile.helpText') }}
              <a
                href="https://dash.cloudflare.com/?to=/:account/turnstile"
                target="_blank"
                rel="noopener noreferrer"
                class="underline hover:text-themed"
              >
                Cloudflare Turnstile Dashboard
              </a>
            </p>
          </div>
        </div>

        <!-- Avatar API Settings -->
        <div v-if="isBrandSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.avatar.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.avatar.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasAvatarChanges || savingAvatar"
              @click="saveAvatar"
            >
              {{ savingAvatar ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <div class="space-y-2">
            <label for="system-config-avatar-api-base" class="block text-sm text-themed-secondary">
              {{ t('admin.system.avatar.apiBase') }}
            </label>
            <input id="system-config-avatar-api-base"
              v-model="form.avatar_api_base"
              type="text"
              class="input font-mono"
              placeholder="https://api.dicebear.com/9.x"
            />
            <p class="text-xs text-themed-muted">{{ t('admin.system.avatar.apiBaseDesc') }}</p>
          </div>

          <!-- Help Link -->
          <div class="mt-4 p-3 rounded-lg bg-themed-secondary/50 border border-themed">
            <p class="text-sm text-themed-muted">
              {{ t('admin.system.avatar.helpText') }}
              <a
                href="https://www.dicebear.com/how-to-use/http-api"
                target="_blank"
                rel="noopener noreferrer"
                class="underline hover:text-themed"
              >
                DiceBear HTTP API
              </a>
            </p>
          </div>
        </div>

        <!-- SMTP Email Settings -->
        <div v-if="isMailSection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.smtp.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.smtp.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasSmtpChanges || savingSmtp"
              @click="saveSmtp"
            >
              {{ savingSmtp ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <!-- Enable Toggle -->
          <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50 mb-6">
            <div class="flex-1">
              <label class="text-sm font-medium text-themed">{{ t('admin.system.smtp.enable') }}</label>
              <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.smtp.enableDesc') }}</p>
            </div>
            <div class="flex items-center gap-3 ml-4">
              <span class="text-xs" :class="form.smtp_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                {{ t('admin.system.smtp.disabled') }}
              </span>
              <button
                type="button"
                role="switch"
                :aria-checked="form.smtp_enabled"
                class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                :class="[
                  form.smtp_enabled
                    ? 'bg-accent focus:ring-accent'
                    : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                ]"
                @click="form.smtp_enabled = !form.smtp_enabled"
              >
                <span
                  class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                  :class="form.smtp_enabled ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
              <span class="text-xs" :class="form.smtp_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                {{ t('admin.system.smtp.enabled') }}
              </span>
            </div>
          </div>

          <!-- SMTP Server Settings -->
          <div class="grid grid-cols-1 md:grid-cols-2 gap-6 mb-6">
            <div class="space-y-2">
              <label for="system-config-smtp-host" class="block text-sm text-themed-secondary">
                {{ t('admin.system.smtp.host') }}
              </label>
              <input id="system-config-smtp-host"
                v-model="form.smtp_host"
                type="text"
                class="input font-mono"
                :placeholder="t('admin.system.smtp.hostPlaceholder')"
              />
            </div>
            <div class="space-y-2">
              <label for="system-config-smtp-port" class="block text-sm text-themed-secondary">
                {{ t('admin.system.smtp.port') }}
              </label>
              <input id="system-config-smtp-port"
                v-model.number="form.smtp_port"
                type="number"
                class="input tabular-nums"
                placeholder="587"
              />
            </div>
          </div>

          <!-- SSL/TLS Toggle -->
          <div class="flex items-center gap-3 mb-6 p-3 rounded-lg bg-themed-secondary/30">
            <input
              id="smtp_secure"
              v-model="form.smtp_secure"
              type="checkbox"
              class="h-4 w-4 text-accent rounded border-gray-300 focus:ring-accent"
            />
            <label for="smtp_secure" class="text-sm text-themed">
              {{ t('admin.system.smtp.secure') }}
            </label>
            <span class="text-xs text-themed-muted">{{ t('admin.system.smtp.secureHint') }}</span>
          </div>

          <!-- Auth Settings -->
          <div class="grid grid-cols-1 md:grid-cols-2 gap-6 mb-6">
            <div class="space-y-2">
              <label for="system-config-smtp-username" class="block text-sm text-themed-secondary">
                {{ t('admin.system.smtp.username') }}
              </label>
              <input id="system-config-smtp-username"
                v-model="form.smtp_username"
                type="text"
                class="input"
                :placeholder="t('admin.system.smtp.usernamePlaceholder')"
              />
            </div>
            <div class="space-y-2">
              <label for="system-config-smtp-password" class="block text-sm text-themed-secondary">
                {{ t('admin.system.smtp.password') }}
              </label>
              <input id="system-config-smtp-password"
                v-model="form.smtp_password"
                type="password"
                class="input"
                :placeholder="t('admin.system.smtp.passwordPlaceholder')"
              />
            </div>
          </div>

          <!-- From Settings -->
          <div class="grid grid-cols-1 md:grid-cols-2 gap-6 mb-6">
            <div class="space-y-2">
              <label for="system-config-smtp-from-email" class="block text-sm text-themed-secondary">
                {{ t('admin.system.smtp.fromEmail') }}
              </label>
              <input id="system-config-smtp-from-email"
                v-model="form.smtp_from_email"
                type="email"
                class="input"
                :placeholder="t('admin.system.smtp.fromEmailPlaceholder')"
              />
            </div>
            <div class="space-y-2">
              <label for="system-config-smtp-from-name" class="block text-sm text-themed-secondary">
                {{ t('admin.system.smtp.fromName') }}
              </label>
              <input id="system-config-smtp-from-name"
                v-model="form.smtp_from_name"
                type="text"
                class="input"
                placeholder="Incudal"
              />
            </div>
          </div>

          <!-- Test Connection & Send Test Email -->
          <div class="space-y-4">
            <!-- Test Connection Button -->
            <div class="flex justify-end">
              <button
                type="button"
                class="btn-secondary"
                :disabled="testingSmtp || !form.smtp_host || !form.smtp_username"
                @click="testSmtpConnection"
              >
                {{ testingSmtp ? t('admin.system.smtp.testing') : t('admin.system.smtp.testConnection') }}
              </button>
            </div>

            <!-- Send Test Email -->
            <div class="p-4 rounded-lg bg-themed-secondary/30 border border-themed-border">
              <label class="block text-sm font-medium text-themed mb-2">
                {{ t('admin.system.smtp.sendTestEmail') }}
              </label>
              <p class="text-xs text-themed-muted mb-3">
                {{ t('admin.system.smtp.sendTestEmailDesc') }}
              </p>
              <div class="flex gap-2">
                <input
                  v-model="testEmailTo"
                  type="email"
                  class="input flex-1"
                  :placeholder="t('admin.system.smtp.testEmailPlaceholder')"
                  :disabled="sendingTestEmail"
                />
                <button
                  type="button"
                  class="btn-secondary whitespace-nowrap"
                  :disabled="sendingTestEmail || !testEmailTo || !form.smtp_host || !form.smtp_username"
                  @click="sendTestEmail"
                >
                  {{ sendingTestEmail ? t('admin.system.smtp.sending') : t('admin.system.smtp.send') }}
                </button>
              </div>
            </div>
          </div>

          <!-- Help Link -->
          <div class="mt-4 p-3 rounded-lg bg-themed-secondary/50 border border-themed">
            <p class="text-sm text-themed-muted">
              {{ t('admin.system.smtp.helpText') }}
            </p>
          </div>

          <div v-if="mailTemplateCatalog" class="mt-6 space-y-5 rounded-xl border border-themed p-5">
            <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
              <div>
                <h3 class="text-themed font-semibold">{{ t('admin.system.mailTemplates.title') }}</h3>
                <p class="mt-1 text-sm text-themed-muted">{{ t('admin.system.mailTemplates.description') }}</p>
              </div>
              <button
                type="button"
                class="btn-primary shrink-0 text-sm px-4 py-1.5"
                :disabled="!hasMailTemplateChanges || savingMailTemplates"
                @click="saveMailTemplates"
              >
                {{ savingMailTemplates ? t('admin.system.saving') : t('admin.system.save') }}
              </button>
            </div>

            <div class="grid gap-4 lg:grid-cols-[minmax(0,0.85fr)_minmax(0,1.15fr)]">
              <div class="space-y-4">
                <div class="rounded-lg bg-themed-secondary/40 p-4">
                  <h4 class="text-sm font-medium text-themed">{{ t('admin.system.mailTemplates.brandTitle') }}</h4>
                  <p class="mt-1 text-xs text-themed-muted">{{ t('admin.system.mailTemplates.brandDescription') }}</p>
                  <div class="mt-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-1">
                    <label class="space-y-1.5">
                      <span class="block text-sm text-themed-secondary">{{ t('admin.system.mailTemplates.logoUrl') }}</span>
                      <input class="input" type="url" :value="getMailBrandingDraft().logo_url" :placeholder="t('admin.system.mailTemplates.logoPlaceholder')" @input="updateMailBrandingField('logo_url', $event)" />
                    </label>
                    <label class="space-y-1.5">
                      <span class="block text-sm text-themed-secondary">{{ t('admin.system.mailTemplates.companyName') }}</span>
                      <input class="input" type="text" :value="getMailBrandingDraft().company_name" @input="updateMailBrandingField('company_name', $event)" />
                    </label>
                    <label class="space-y-1.5">
                      <span class="block text-sm text-themed-secondary">{{ t('admin.system.mailTemplates.supportEmail') }}</span>
                      <input class="input" type="email" :value="getMailBrandingDraft().support_email" @input="updateMailBrandingField('support_email', $event)" />
                    </label>
                  </div>
                  <label class="mt-3 block space-y-1.5">
                    <span class="block text-sm text-themed-secondary">{{ t('admin.system.mailTemplates.businessStatement') }}</span>
                    <textarea class="input min-h-[96px]" :value="getMailBrandingDraft().business_statement" @input="updateMailBrandingField('business_statement', $event)" />
                  </label>
                </div>

                <div class="space-y-3">
                  <label for="system-config-mail-template-kind" class="block text-sm text-themed-secondary">{{ t('admin.system.mailTemplates.templateType') }}</label>
                  <select id="system-config-mail-template-kind" v-model="mailTemplateKind" class="input">
                    <option v-for="(preset, kind) in mailTemplateCatalog.presets" :key="kind" :value="kind">{{ preset.label }}</option>
                  </select>
                  <p class="text-xs text-themed-muted">
                    {{ t('admin.system.mailTemplates.variables') }}
                    <code v-for="variable in mailTemplateCatalog.presets[mailTemplateKind].variables" :key="variable" class="ml-2 rounded bg-themed-secondary px-1.5 py-0.5 font-mono">{{ formatMailTemplateVariable(variable) }}</code>
                  </p>
                </div>

                <div class="flex flex-wrap gap-2">
                  <button type="button" class="btn-secondary btn-sm" @click="applyMailTemplateDefaults">{{ t('admin.system.mailTemplates.applyDefaults') }}</button>
                  <button type="button" class="btn-ghost btn-sm" :disabled="!parseMailTemplateDrafts()[mailTemplateKind]" @click="resetSelectedMailTemplate">{{ t('admin.system.mailTemplates.reset') }}</button>
                </div>
              </div>

              <div class="space-y-3">
                <label class="block space-y-1.5">
                  <span class="block text-sm text-themed-secondary">{{ t('admin.system.mailTemplates.subject') }}</span>
                  <input class="input" type="text" maxlength="500" :value="selectedMailTemplate.subject" @input="updateMailTemplateSubject" />
                </label>
                <label class="block space-y-1.5">
                  <span class="block text-sm text-themed-secondary">{{ t('admin.system.mailTemplates.body') }}</span>
                  <textarea class="input min-h-[260px] font-mono text-xs" maxlength="20000" :value="selectedMailTemplate.body" @input="updateMailTemplateBody" />
                </label>
                <div class="flex flex-wrap gap-2">
                  <button type="button" class="btn-secondary" :disabled="mailTemplatePreviewLoading" @click="previewMailTemplate">
                    {{ mailTemplatePreviewLoading ? t('admin.system.mailTemplates.previewing') : t('admin.system.mailTemplates.preview') }}
                  </button>
                </div>
              </div>
            </div>

            <div v-if="mailTemplatePreviewHtml" class="space-y-3 rounded-lg border border-themed p-4">
              <div class="text-sm font-medium text-themed">{{ mailTemplatePreviewSubject }}</div>
              <iframe
                :title="t('admin.system.mailTemplates.preview')"
                sandbox=""
                referrerpolicy="no-referrer"
                :srcdoc="mailTemplatePreviewHtml"
                class="h-[420px] max-h-[65vh] w-full rounded-lg border border-themed bg-white"
              />
            </div>

            <div class="space-y-3 rounded-lg bg-themed-secondary/30 p-4">
              <div>
                <h4 class="text-sm font-medium text-themed">{{ t('admin.system.mailTemplates.testTitle') }}</h4>
                <p class="mt-1 text-xs text-themed-muted">{{ t('admin.system.mailTemplates.testDescription') }}</p>
              </div>
              <div class="flex flex-col gap-2 sm:flex-row">
                <input v-model="mailTemplateTestRecipient" class="input flex-1" type="email" :placeholder="t('admin.system.mailTemplates.recipientPlaceholder')" :disabled="mailTemplateSending" />
                <button type="button" class="btn-secondary whitespace-nowrap" :disabled="mailTemplateSending || !mailTemplateTestRecipient || !form.smtp_host || !form.smtp_username" @click="sendMailTemplateTest">
                  {{ mailTemplateSending ? t('admin.system.mailTemplates.sending') : t('admin.system.mailTemplates.send') }}
                </button>
              </div>
            </div>
          </div>
        </div>

        <!-- Email Domain Whitelist Settings -->
        <div v-if="isSecuritySection" class="card p-6">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between mb-6">
            <div>
              <h3 class="text-themed font-semibold">{{ t('admin.system.emailDomain.title') }}</h3>
              <p class="text-sm text-themed-muted mt-1">{{ t('admin.system.emailDomain.description') }}</p>
            </div>
            <button
              type="button"
              class="btn-primary text-sm px-4 py-1.5 shrink-0"
              :disabled="!hasEmailDomainChanges || savingEmailDomain"
              @click="saveEmailDomain"
            >
              {{ savingEmailDomain ? t('admin.system.saving') : t('admin.system.save') }}
            </button>
          </div>

          <!-- Enable Toggle -->
          <div class="flex items-center justify-between p-4 rounded-lg bg-themed-secondary/50 mb-6">
            <div class="flex-1">
              <label class="text-sm font-medium text-themed">{{ t('admin.system.emailDomain.enable') }}</label>
              <p class="text-xs text-themed-muted mt-1">{{ t('admin.system.emailDomain.enableDesc') }}</p>
            </div>
            <div class="flex items-center gap-3 ml-4">
              <span class="text-xs" :class="form.email_domain_whitelist_enabled ? 'text-themed-muted' : 'text-themed font-medium'">
                {{ t('admin.system.emailDomain.disabled') }}
              </span>
              <button
                type="button"
                role="switch"
                :aria-checked="form.email_domain_whitelist_enabled"
                class="relative inline-flex h-7 w-12 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-offset-2"
                :class="[
                  form.email_domain_whitelist_enabled
                    ? 'bg-accent focus:ring-accent'
                    : 'bg-gray-400 dark:bg-gray-500 focus:ring-gray-400'
                ]"
                @click="form.email_domain_whitelist_enabled = !form.email_domain_whitelist_enabled"
              >
                <span
                  class="pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-lg ring-0 transition duration-200 ease-in-out"
                  :class="form.email_domain_whitelist_enabled ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
              <span class="text-xs" :class="form.email_domain_whitelist_enabled ? 'text-themed font-medium' : 'text-themed-muted'">
                {{ t('admin.system.emailDomain.enabled') }}
              </span>
            </div>
          </div>

          <!-- Allowed Domains -->
          <div class="space-y-2">
            <label for="system-config-email-allowed-domains" class="block text-sm text-themed-secondary">
              {{ t('admin.system.emailDomain.allowedDomains') }}
            </label>
            <textarea id="system-config-email-allowed-domains"
              v-model="form.email_allowed_domains"
              class="input min-h-[120px] font-mono text-sm"
              :placeholder="t('admin.system.emailDomain.allowedDomainsPlaceholder')"
              :disabled="!form.email_domain_whitelist_enabled"
            />
            <p class="text-xs text-themed-muted">{{ t('admin.system.emailDomain.allowedDomainsDesc') }}</p>
          </div>

          <!-- Help Link -->
          <div class="mt-4 p-3 rounded-lg bg-themed-secondary/50 border border-themed">
            <p class="text-sm text-themed-muted">
              {{ t('admin.system.emailDomain.helpText') }}
            </p>
          </div>
        </div>
      </template>
    </div>
    <!-- Notes -->
    <div v-if="isAccessSection" class="card p-6">
      <h3 class="text-themed font-semibold mb-4">{{ t('admin.system.notes') }}</h3>
      <div class="space-y-2.5 text-sm text-themed-secondary">
        <p class="flex gap-2"><span class="mt-1.5 h-1 w-1 shrink-0 rounded-full bg-primary-500"></span>{{ t('admin.system.note1') }}</p>
        <p class="flex gap-2"><span class="mt-1.5 h-1 w-1 shrink-0 rounded-full bg-primary-500"></span>{{ t('admin.system.note2') }}</p>
        <p class="flex gap-2"><span class="mt-1.5 h-1 w-1 shrink-0 rounded-full bg-primary-500"></span>{{ t('admin.system.note3') }}</p>
        <p class="flex gap-2"><span class="mt-1.5 h-1 w-1 shrink-0 rounded-full bg-primary-500"></span>{{ t('admin.system.note4') }}</p>
      </div>
    </div>
  </div>
</template>

<style scoped>
/* ============================================================
   Nimbus console · 系统设置页
   卡片仅做极轻的边框/阴影响应，靛蓝信号色随 .light/.dark 主题类切换。
   ============================================================ */
.card {
  transition: border-color 0.18s ease, box-shadow 0.18s ease;
}

.light .card:hover {
  border-color: #d4d8e2;
  box-shadow: 0 6px 20px -14px rgb(15 23 42 / 0.18);
}

.dark .card:hover {
  border-color: #2a303b;
}

@media (prefers-reduced-motion: reduce) {
  .card {
    transition: none;
  }
}
</style>

<style scoped>
.settings-page { max-width: 76rem; margin-inline: 0 auto; }
.settings-page :deep(p) { max-width: 78ch; overflow-wrap: anywhere; }
@media (max-width: 639px) {
  .settings-page :deep(.card) { padding: 1rem; }
}
</style>
