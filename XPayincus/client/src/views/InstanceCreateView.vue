<script setup lang="ts">
/**
 * 实例创建页面
 * 已拆分为以下子组件：
 * - RegionSelector: 地区选择
 * - PackageSelector: 套餐选择
 * - ResourceSliders: 资源配置滑块
 * - HostSelector: 宝主机选择
 * - ImageSelector: 镜像选择
 * - SSHKeySelector: SSH密钥选择
 */

// 为 KeepAlive exclude 匹配定义组件名称
defineOptions({
  name: 'InstanceCreateView'
})

import { ref, onBeforeUnmount, onMounted, computed, watch } from 'vue'
import { useRouter, useRoute, onBeforeRouteLeave } from 'vue-router'
import { useI18n } from 'vue-i18n'
import api from '@/api'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/stores/toast'
import { useThemeStore } from '@/stores/theme'
import { useConfigStore } from '@/stores/config'
import RegionSelector from '@/components/instance/RegionSelector.vue'
import type { Region } from '@/components/instance/RegionSelector.vue'
import PackageSelector from '@/components/instance/PackageSelector.vue'
import PlanSelector from '@/components/instance/PlanSelector.vue'
import ResourceSliders from '@/components/instance/ResourceSliders.vue'
import HostSelector from '@/components/instance/HostSelector.vue'
import PurchaseNetworkProbe from '@/components/instance/PurchaseNetworkProbe.vue'
import ImageSelector from '@/components/instance/ImageSelector.vue'
import SSHKeySelector from '@/components/instance/SSHKeySelector.vue'
import InitCommandSelector from '@/components/extensions/InitCommandSelector.vue'
import TurnstileWidget from '@/components/TurnstileWidget.vue'
import { instancesPath, profilePath, walletPath } from '@/utils/app-paths'
import { readPurchaseDraft, savePurchaseDraft, clearPurchaseDraft } from '@/utils/purchaseDraft'
import UserAvatar from '@/components/UserAvatar.vue'
import type { Package, UserQuota, SshKey, AvailableHost, CreateInstanceRequest } from '@/types/api'
import { normalizePackageSourceQuery, toPackageSourceRequest, type PackageSource } from '@/utils/publicCatalog'
import { validateName as validateInstanceName } from '@/utils/validation'
import { translateError } from '@/utils/errorHandler'
import { freeSiteCopy, getFreeSiteBillingCycleLabel } from '@/utils/freeSiteFun'
import { getVipBadgeInlineStyle, normalizeVipBadgeStyle, type VipBadgeStyle } from '@/utils/vipBadge'
import InstancePurchaseStepper from '@/components/instances/InstancePurchaseStepper.vue'
import { Cpu, HardDrive, Image, MapPin, PackageOpen, ReceiptText, Server, Tag, Wallet } from 'lucide-vue-next'

interface ImageOption {
  value: string
  label: string
  icon: string | null
}

interface PackagePlan {
  id: number
  name: string
  description: string | null
  cpu: number
  memory: number
  disk: number
  portLimit: number
  snapshotLimit: number
  backupLimit: number
  swapSize: number
  trafficLimit: string
  trafficLimitSpeed: string
  price: number
  billingCycle: number
  setupFee: number
  monthlyPrice: number
  isActive: boolean
  isSoldOut: boolean
  sortOrder: number
  slaGuarantee: number | null
}

type HostingZoneTab = Awaited<ReturnType<typeof api.packages.getHostingZones>>['zones'][number]

interface SourceTab {
  key: PackageSource
  type: 'official' | 'market' | 'zone'
  label: string
  logoUrl?: string
}

const router = useRouter()
const route = useRoute()
const { t } = useI18n()
const authStore = useAuthStore()
const toast = useToast()
const themeStore = useThemeStore()
const configStore = useConfigStore()

// 右栏滚动容器 ref（选套餐后滚回顶部）
const rightPanelScrollRef = ref<HTMLElement | null>(null)

// 当前选中的套餐来源
const packageSource = ref<PackageSource>('official')
const sourceLoading = ref<boolean>(false)
const hostingZones = ref<HostingZoneTab[]>([])

// 数据加载状态
// 地区选择
const regions = ref<Region[]>([])
const selectedRegion = ref<string | null>(null)
const regionsLoading = ref<boolean>(false)

const packages = ref<Package[]>([])
const userQuota = ref<UserQuota | null>(null)
const sshKeys = ref<SshKey[]>([])
const availableHosts = ref<AvailableHost[]>([])
const availableImages = ref<ImageOption[]>([])
const packagePlans = ref<PackagePlan[]>([])
const imagesLoading = ref<boolean>(false)
const hostsLoading = ref<boolean>(false)
const plansLoading = ref<boolean>(false)
const plansLoadedPackageId = ref<number | null>(null)
const loading = ref<boolean>(true)
const submitting = ref<boolean>(false)
const error = ref<string>('')
const instanceNameEditedByUser = ref<boolean>(false)
const turnstileToken = ref('')
const rootPassword = ref('')
const rootPasswordConfirmation = ref('')
const showRootPassword = ref(false)
const rootPasswordValid = computed(() => {
  if (!rootPassword.value) return !rootPasswordConfirmation.value
  return rootPassword.value.trim().length > 0
    && /^[\x20-\x7E]{12,128}$/.test(rootPassword.value)
    && !rootPassword.value.includes(':')
    && rootPassword.value === rootPasswordConfirmation.value
})
const rootPasswordError = computed(() => {
  if (!rootPassword.value && !rootPasswordConfirmation.value) return ''
  if (rootPassword.value.trim().length === 0 || !/^[\x20-\x7E]{12,128}$/.test(rootPassword.value) || rootPassword.value.includes(':')) return t('instance.createPage.passwordInvalid')
  if (rootPassword.value !== rootPasswordConfirmation.value) return t('instance.createPage.passwordMismatch')
  return ''
})
const turnstileRef = ref<InstanceType<typeof TurnstileWidget> | null>(null)
const turnstileSectionRef = ref<HTMLElement | null>(null)
const isCreateTurnstileRequired = computed(() => configStore.turnstileEnabled && Boolean(configStore.turnstileSiteKey))
const createTurnstileSiteKey = computed(() => configStore.turnstileSiteKey || '')
const createIntentIdempotencyKey = ref<string | null>(null)
const activeStep = ref(1)
const summaryExpanded = ref(false)
const hostsFailed = ref(false)
const imagesFailed = ref(false)
let disposed = false
onBeforeUnmount(() => { disposed = true })
onBeforeRouteLeave(() => !submitting.value)
watch(activeStep, () => {
  summaryExpanded.value = false
  purchaseReviewed.value = false
  purchaseState.value = 'idle'
  if (rightPanelScrollRef.value) rightPanelScrollRef.value.scrollTop = 0
}, { flush: 'post' })
const purchaseState = ref<'idle' | 'creating' | 'success' | 'failure'>('idle')
const submissionErrorDetails = ref<{ code?: string; requestId?: string; taskId?: string | number; detail?: string; retryable?: boolean }>({})

// 表单数据
interface InstanceForm {
  name: string
  packageId: number | null
  planId: number | null  // 付费方案ID
  hostId: number | null
  image: string
  cpu: number
  memory: number
  disk: number
  sshKeyId: number | null
  customInitCommandIds: number[]  // 用户自定义初始化命令
  promoCode: string  // 优惠码
  autoRemotePort: boolean  // 自动下发远程端口（Linux=22 / Windows=3389），不计入端口配额
}

const form = ref<InstanceForm>({
  name: '',
  packageId: null,
  planId: null,
  hostId: null,
  image: '',
  cpu: 15,
  memory: 128,
  disk: 512,
  sshKeyId: null,
  customInitCommandIds: [],
  promoCode: '',
  autoRemotePort: true
})

const draftReady = ref(false)
const draftRestored = ref(false)
const purchaseReviewed = ref(false)
const purchaseReviewLoading = ref(false)
const purchaseReviewReady = ref(false)
const purchaseBalance = ref<number | null>(null)
const vipOrderDiscountPercent = ref(0)
const hostsLoadedIntent = ref('')
const hostIntent = () => JSON.stringify([form.value.packageId, form.value.planId, form.value.cpu, form.value.memory, form.value.disk])
const purchaseShortfall = computed(() => Math.max(0, (planPriceInfo.value?.finalPrice || 0) - (purchaseBalance.value || 0)))
function persistDraft() {
  if (!draftReady.value || !authStore.user) return
  savePurchaseDraft(authStore.user.id, { source: packageSource.value, savedAt: Date.now(), idempotencyKey: createIntentIdempotencyKey.value, form: form.value })
}
watch([form, packageSource], () => {
  purchaseReviewed.value = false
  if (!submitting.value) createIntentIdempotencyKey.value = null
  persistDraft()
}, { deep: true, flush: 'sync' })
watch(() => [form.value.packageId, form.value.planId, form.value.promoCode, packageSource.value], () => {
  purchaseReviewReady.value = false
}, { flush: 'sync' })
async function reviewPurchase(refresh = true) {
  if (purchaseReviewLoading.value) return
  purchaseReviewed.value = false
  purchaseReviewReady.value = false
  purchaseBalance.value = null
  purchaseReviewLoading.value = true
  const intent = () => JSON.stringify([packageSource.value, form.value.packageId, form.value.planId, form.value.promoCode])
  const requestedIntent = intent()
  try {
    const [catalog, balance, vipBenefits] = await Promise.all([
      !refresh && packages.value.length ? Promise.resolve(null) : api.packages.list(toPackageSourceRequest(packageSource.value)),
      api.billing.getUserBalance(),
      api.vipBenefits.getMyOverview()
    ])
    if (requestedIntent !== intent()) return
    if (catalog) {
      packages.value = ((catalog as { packages?: Package[] }).packages || []).filter(p => p.active === 1)
        .map(pkg => pkg.id === form.value.packageId ? { ...selectedPackage.value, ...pkg } : pkg)
    }
    if (form.value.packageId && (refresh || plansLoadedPackageId.value !== form.value.packageId)) await loadPackagePlans(form.value.packageId, true)
    if (requestedIntent !== intent()) return
    if (selectedPlan.value) {
      form.value.cpu = selectedPlan.value.cpu
      form.value.memory = selectedPlan.value.memory
      form.value.disk = selectedPlan.value.disk
    }
    if (refresh || !hostsLoadedIntent.value || hostsLoadedIntent.value !== hostIntent()) await loadAvailableHosts()
    if (requestedIntent !== intent()) return
    purchaseBalance.value = balance.balance.balance
    vipOrderDiscountPercent.value = vipBenefits.orderDiscountPercent
    promoCodeValid.value = null
    promoCodeDiscount.value = 0
    if (form.value.promoCode.trim()) await verifyPromoCode()
    purchaseReviewReady.value = requestedIntent === intent() && !!selectedPackage.value && !!selectedPlan.value
      && availableHosts.value.some(host => host.id === form.value.hostId)
      && !selectedPackage.value.soldOut && !selectedPlan.value.isSoldOut
      && (!form.value.promoCode.trim() || promoCodeValid.value === true)
  } catch (err) {
    purchaseBalance.value = null
    error.value = translateError(err)
  } finally {
    purchaseReviewLoading.value = false
  }
}
function rechargeForPurchase() {
  persistDraft()
  void router.push({ path: walletPath(), query: { purchase: '1' } })
}

// 优惠码验证状态
const promoCodeVerifying = ref(false)
const promoCodeValid = ref<boolean | null>(null)
const promoCodeDiscount = ref<number>(0)
const promoCodeCommissionRate = ref<number>(0)  // 返利率
const promoCodeError = ref('')

// 托管者信息弹窗
const showHostOwnerModal = ref(false)
const hostOwnerLoading = ref(false)
const hostOwnerInfo = ref<{
  id: number
  username: string
  email: string
  avatarStyle: string
  avatarBadgeId?: string | null
  hostCount: number
  instanceCount: number
  registeredDays: number
  vipLevel: number
  vipBadgeStyle?: VipBadgeStyle | null
} | null>(null)

// 是否为付费套餐（有方案）
const isPaidPackage = computed<boolean>(() => packagePlans.value.length > 0)

// 是否是用户自己的付费套餐（不允许自己开通）
const isOwnPaidPackage = computed<boolean>(() => {
  if (!selectedPackage.value || !isPaidPackage.value) return false
  return selectedPackage.value.ownerId === authStore.user?.id
})

const showDestroyTrafficNotice = computed<boolean>(() => {
  return isPaidPackage.value
    && form.value.planId !== null
    && !isOwnPaidPackage.value
})

// 根据选中地区过滤的套餐列表
const filteredPackages = computed<Package[]>(() => {
  let result: Package[]
  
  if (selectedRegion.value === null) {
    // "全部"选项：返回所有套餐
    result = packages.value
  } else {
    // 根据地区过滤：查找选中地区包含的套餐 ID
    const region = regions.value.find(r => r.code === selectedRegion.value)
    if (!region) {
      result = packages.value
    } else {
      result = packages.value.filter(pkg => region.packageIds.includes(pkg.id))
    }
  }
  
  // 售罄的套餐排在最后
  return [...result].sort((a, b) => {
    if (a.soldOut === b.soldOut) return 0
    return a.soldOut ? 1 : -1
  })
})

// 当前选中的套餐
const selectedPackage = computed<Package | undefined>(() => packages.value.find(p => p.id === form.value.packageId))

// 当前选中的方案
const selectedPlan = computed<PackagePlan | undefined>(() => packagePlans.value.find(p => p.id === form.value.planId))

const selectedHost = computed<AvailableHost | undefined>(() => availableHosts.value.find(host => host.id === form.value.hostId))

const prerequisitePackageName = computed<string | null>(() => {
  if (!selectedPackage.value?.required_package_id) return null
  return selectedPackage.value.required_package_name || `#${selectedPackage.value.required_package_id}`
})

const prerequisiteMissing = computed<boolean>(() => {
  return !!selectedPackage.value?.required_package_id
    && (selectedPackage.value as Package & { has_required_package_instance?: boolean }).has_required_package_instance !== true
})

const prerequisiteMessage = computed<string>(() => {
  return t('instance.createPage.packagePrerequisiteRequired', {
    package: prerequisitePackageName.value || ''
  })
})

// 流量格式化
function formatTraffic(bytes: string): string {
  const b = BigInt(bytes || '0')
  if (b === BigInt(0)) return t('common.unlimited')
  if (b >= BigInt(1024 * 1024 * 1024 * 1024)) {
    return (Number(b) / (1024 * 1024 * 1024 * 1024)).toFixed(1) + ' TB'
  }
  if (b >= BigInt(1024 * 1024 * 1024)) {
    return (Number(b) / (1024 * 1024 * 1024)).toFixed(0) + ' GB'
  }
  return (Number(b) / (1024 * 1024)).toFixed(0) + ' MB'
}

// 计费周期标签
function getBillingCycleLabel(months: number): string {
  if (configStore.freeSiteMode) return getFreeSiteBillingCycleLabel(months)
  switch (months) {
    case 1: return t('billing.cycle.monthly')
    case 3: return t('billing.cycle.quarterly')
    case 6: return t('billing.cycle.semiAnnual')
    case 12: return t('billing.cycle.annual')
    default: return `${months} ${t('billing.cycle.months')}`
  }
}

// 方案价格计算（注意：数据库存储为分，需要转换为元）
const planPriceInfo = computed(() => {
  if (!selectedPlan.value) return null
  const plan = selectedPlan.value
  // 价格单位转换：分 -> 元
  const planPriceYuan = plan.price / 100
  const originalPrice = planPriceYuan
  const affPrice = Number((planPriceYuan * (1 - (promoCodeValid.value ? promoCodeDiscount.value : 0))).toFixed(2))
  const vipPrice = Number((planPriceYuan * (1 - vipOrderDiscountPercent.value / 100)).toFixed(2))
  const finalPrice = Math.min(originalPrice, affPrice, vipPrice)
  const discountAmount = Number((originalPrice - finalPrice).toFixed(2))
  return {
    originalPrice,
    planPrice: planPriceYuan,
    discountAmount,
    finalPrice,
    discountRate: originalPrice > 0 ? discountAmount / originalPrice : 0
  }
})

// 内存格式化（MB -> GB/MB）
function formatMemory(mb: number): string {
  if (mb >= 1024) {
    return (mb / 1024).toFixed(mb % 1024 === 0 ? 0 : 1) + ' GB'
  }
  return mb + ' MB'
}

// 硬盘格式化（MB -> GB，使用1024进制）
function formatDisk(mb: number): string {
  if (mb >= 1024) {
    return (mb / 1024).toFixed(mb % 1024 === 0 ? 0 : 1) + ' GB'
  }
  return mb + ' MB'
}

// 从镜像名称提取发行版标识（用于 DistroIcon 组件）
function getDistroFromName(name: string): string {
  const lowerName = (name || '').toLowerCase()
  const distros = ['almalinux', 'alma', 'alpine', 'arch', 'centos', 'debian', 'fedora', 'gentoo', 'kali', 'mint', 'opensuse', 'suse', 'oracle', 'redhat', 'rhel', 'rockylinux', 'rocky', 'ubuntu', 'void']
  for (const distro of distros) {
    if (lowerName.includes(distro)) return distro
  }
  return 'linux'
}

// 获取当前选中镜像的发行版标识
const selectedImageDistro = computed(() => {
  const img = availableImages.value.find(i => i.value === form.value.image)
  return img?.icon || 'linux'
})

// 配额检查
interface QuotaCheckResult {
  valid: boolean
  errors: string[]
}

const quotaCheck = computed<QuotaCheckResult>(() => {
  if (!userQuota.value) {
    return { valid: true, errors: [] }
  }
  
  // 注意：不再限制实例配额，用户可以创建无限数量的实例
  // CPU/内存/磁盘限制由套餐包控制
  const errors: string[] = []
  
  return { valid: errors.length === 0, errors }
})

// 资源限制检查（基于套餐配额信息）
const resourceLimitCheck = computed<QuotaCheckResult>(() => {
  const errors: string[] = []
  const quotaInfo = selectedPackage.value?.quotaInfo
  
  if (!quotaInfo) {
    // 如果没有配额信息，允许提交（可能是自己的套餐，无限制）
    return { valid: true, errors: [] }
  }
  
  // 检查实例个数限制：实例个数 = 0 时禁止创建
  if (quotaInfo.remainingInstances !== null && quotaInfo.remainingInstances <= 0) {
    errors.push(t('instance.createPage.resourceLimit.noInstances'))
  }
  
  // 检查内存限制：内存 < 128MB 时禁止创建
  if (quotaInfo.remainingMemory !== null && quotaInfo.remainingMemory < 128) {
    errors.push(t('instance.createPage.resourceLimit.insufficientMemory'))
  }
  
  // 检查CPU限制：CPU < 15% 时禁止创建
  if (quotaInfo.remainingCpu !== null && quotaInfo.remainingCpu < 15) {
    errors.push(t('instance.createPage.resourceLimit.insufficientCpu'))
  }
  
  return { valid: errors.length === 0, errors }
})

const canSubmit = computed<boolean>(() => {
  // 售罄套餐不允许创建
  if (disposed || purchaseState.value === 'success' || sourceLoading.value || !selectedPackage.value || !selectedHost.value ||
    hostsLoading.value || imagesLoading.value || hostsLoadedIntent.value !== hostIntent() ||
    !availableImages.value.some(img => img.value === form.value.image)) return false
  if (loading.value || plansLoading.value || plansLoadedPackageId.value !== form.value.packageId || purchaseReviewLoading.value || (form.value.planId !== null && !purchaseReviewReady.value)) return false
  if (selectedPackage.value?.soldOut) {
    return false
  }

  if (prerequisiteMissing.value) {
    return false
  }
  
  const baseChecks = form.value.packageId !== null &&
         form.value.hostId !== null &&
         !!form.value.image &&
         availableImages.value.length > 0 &&
         quotaCheck.value.valid &&
         resourceLimitCheck.value.valid &&
         rootPasswordValid.value &&
         !submitting.value &&
         !isOwnPaidPackage.value  // 不允许使用自己的付费套餐
  
  // 付费套餐需要选择方案
  if (isPaidPackage.value) {
    return baseChecks && form.value.planId !== null && !!selectedPlan.value && !selectedPlan.value.isSoldOut
      && purchaseReviewReady.value && purchaseReviewed.value && purchaseBalance.value !== null && purchaseShortfall.value === 0
  }
  
  return baseChecks
})

const purchaseBlocker = computed(() => {
  if (sourceLoading.value || plansLoading.value || purchaseReviewLoading.value || promoCodeVerifying.value) return t('common.loading')
  if (!selectedPackage.value) return getCreatePageText('selectPackage')
  if (plansLoadedPackageId.value !== form.value.packageId) return t('instanceUX.retryPlan')
  if (selectedPackage.value.soldOut || selectedPlan.value?.isSoldOut) return getCreatePageText('planSoldOut')
  if (prerequisiteMissing.value) return prerequisiteMessage.value
  if (isOwnPaidPackage.value) return t('instance.createPage.ownPaidPackageWarning')
  if (!resourceLimitCheck.value.valid) return resourceLimitCheck.value.errors.join(' · ')
  if (!selectedPackage.value.host_ids?.length) return t('instance.createPage.packageNoHosts')
  if (activeStep.value === 1) return ''
  if (isPaidPackage.value && !selectedPlan.value?.isActive) return getCreatePageText('selectPlan')
  if (hostsLoading.value || imagesLoading.value) return t('common.loading')
  if (hostsFailed.value) return t('instance.createPage.loadHostsFailed')
  if (!selectedHost.value) return getCreatePageText('selectHost')
  if (imagesFailed.value) return t('instance.createPage.loadImagesFailed')
  if (!form.value.image) return getCreatePageText('selectSystem')
  if (rootPasswordError.value) return rootPasswordError.value
  if (activeStep.value > 2 && form.value.name.trim()) {
    const validation = validateInstanceName(form.value.name)
    if (!validation.valid) return validation.message
  }
  if (activeStep.value === 4 && isPaidPackage.value) {
    if (purchaseReviewReady.value && purchaseShortfall.value > 0) return t('instanceUX.balanceLow')
    if (!purchaseReviewReady.value || !purchaseReviewed.value) return promoCodeError.value || t('instanceUX.checkPrice')
  }
  return ''
})
const canContinuePurchase = computed(() => !submitting.value && !purchaseBlocker.value)
const summaryPrice = computed(() => {
  if (!selectedPackage.value || plansLoadedPackageId.value !== form.value.packageId || purchaseReviewLoading.value) return '—'
  if (!isPaidPackage.value && !form.value.planId) return t('instanceUX.noPlanFee')
  if (!planPriceInfo.value || promoCodeVerifying.value) return '—'
  return `¥${planPriceInfo.value.finalPrice.toFixed(2)}`
})
const pricingLabel = computed(() => configStore.freeSiteMode ? freeSiteCopy.finalPrice : t('instanceUX.price'))

function goToNextPurchaseStep(): void {
  if (!canContinuePurchase.value || activeStep.value >= 4) return
  if (activeStep.value === 3 && !form.value.name.trim()) refreshGeneratedInstanceName()
  activeStep.value += 1
  error.value = ''
  if (activeStep.value === 4 && isPaidPackage.value) void reviewPurchase()
}

function goToPreviousPurchaseStep(): void {
  if (submitting.value || activeStep.value <= 1) return
  activeStep.value -= 1
}

function setPurchaseStep(step: number): void {
  if (submitting.value || step > activeStep.value || step < 1) return
  activeStep.value = step
}

// 检测资源不足的情况
const hostsInsufficient = computed<boolean>(() => {
  // 付费套餐未选方案时，不显示资源不足警告（因为还没加载宿主机）
  if (isPaidPackage.value && form.value.planId === null) {
    return false
  }
  // 套餐绑定了宿主机但没有可用的，且不在加载中
  return !hostsLoading.value &&
         selectedPackage.value !== undefined &&
         !!selectedPackage.value.host_ids &&
         selectedPackage.value.host_ids.length > 0 &&
         availableHosts.value.length === 0
})

const createPageTextPrefix = computed(() => configStore.freeSiteMode ? 'instance.createPage.fun' : 'instance.createPage')
const packageCountLabelKey = computed(() => `${createPageTextPrefix.value}.packageCount`)

function getCreatePageText(key: string): string {
  return t(`${createPageTextPrefix.value}.${key}`)
}

function formatInstanceNameTimestamp(date = new Date()): string {
  const pad = (value: number) => String(value).padStart(2, '0')
  return [
    date.getFullYear(),
    pad(date.getMonth() + 1),
    pad(date.getDate()),
    pad(date.getHours()),
    pad(date.getMinutes()),
    pad(date.getSeconds())
  ].join('')
}

function getRandomNameSuffix(length = 4): string {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789'
  const bytes = new Uint8Array(length)
  if (typeof crypto !== 'undefined' && crypto.getRandomValues) {
    crypto.getRandomValues(bytes)
  } else {
    for (let i = 0; i < length; i += 1) {
      bytes[i] = Math.floor(Math.random() * 256)
    }
  }
  return Array.from(bytes, byte => alphabet[byte % alphabet.length]).join('')
}

function getInstanceNameRegionPrefix(): string {
  const code = selectedHost.value?.countryCode || selectedRegion.value || 'incus'
  return String(code).toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 6) || 'incus'
}

function generateInstanceName(): string {
  const uidTail = String(authStore.user?.id || 0).padStart(3, '0').slice(-3)
  return `${getInstanceNameRegionPrefix()}${uidTail}-${formatInstanceNameTimestamp()}-${getRandomNameSuffix()}`
}

function refreshGeneratedInstanceName(force = false): void {
  if (!force && instanceNameEditedByUser.value) return
  form.value.name = generateInstanceName()
}

function handleInstanceNameInput(): void {
  instanceNameEditedByUser.value = true
}

function focusCreateTurnstile(): void {
  const section = turnstileSectionRef.value
  if (!section) return

  section.scrollIntoView({ behavior: 'smooth', block: 'center' })
  window.setTimeout(() => {
    section.focus({ preventScroll: true })
  }, 250)
}

async function getCreateTurnstileToken(): Promise<string | undefined | null> {
  if (!isCreateTurnstileRequired.value) return undefined

  const widgetToken = turnstileRef.value?.getToken?.()
  if (widgetToken) {
    turnstileToken.value = widgetToken
    return widgetToken
  }

  if (turnstileToken.value) return turnstileToken.value

  const domToken = document
    .querySelector<HTMLInputElement>('input[name="cf-turnstile-response"]')
    ?.value
    ?.trim()
  if (domToken) {
    turnstileToken.value = domToken
    return domToken
  }

  focusCreateTurnstile()
  error.value = t('instance.createPage.turnstileRequired')
  toast.warning(t('instance.createPage.turnstileRequired'))
  return null
}

function resetCreateTurnstile(): void {
  turnstileToken.value = ''
  turnstileRef.value?.reset?.()
}

function onTurnstileExpire(): void {
  turnstileToken.value = ''
}

function onTurnstileVerify(token: string): void {
  turnstileToken.value = token
}

function onTurnstileError(): void {
  turnstileToken.value = ''
  toast.error(t('instance.createPage.turnstileFailed'))
}

function getPackageSourceLabel(source: 'official' | 'market'): string {
  if (configStore.freeSiteMode) {
    return t(`instance.createPage.source.${source}`)
  }

  return t(`publicSite.market.${source}`)
}

const sourceTabs = computed<SourceTab[]>(() => {
  const tabs: SourceTab[] = [
    {
      key: 'official',
      type: 'official',
      label: getPackageSourceLabel('official')
    }
  ]

  if (configStore.hostingMarketEntryEnabled) {
    tabs.push(
      ...hostingZones.value.map(zone => ({
        key: `zone:${zone.id}` as PackageSource,
        type: 'zone' as const,
        label: zone.name,
        logoUrl: zone.logoUrl
      })),
      {
        key: 'market',
        type: 'market',
        label: getPackageSourceLabel('market')
      }
    )
  }

  return tabs
})

function isPackageSourceSelectable(source: PackageSource): boolean {
  return source === 'official' || sourceTabs.value.some(tab => tab.key === source)
}

function getSelectablePackageSource(source: PackageSource): PackageSource {
  return isPackageSourceSelectable(source) ? source : 'official'
}

const selectedHostingZone = computed<HostingZoneTab | null>(() => {
  if (!String(packageSource.value).startsWith('zone:')) return null
  const zoneId = Number(String(packageSource.value).slice('zone:'.length))
  if (!Number.isInteger(zoneId) || zoneId <= 0) return null
  return hostingZones.value.find(zone => zone.id === zoneId) || null
})

const turnstileAction = computed(() => 'create_instance')

onMounted(async (): Promise<void> => {
  await configStore.loadPublicConfig()

  // 检查 URL 参数（分享链接）
  const savedDraft = authStore.user ? readPurchaseDraft(authStore.user.id) : null
  const restoreDraft = savedDraft && (!route.query.package || Number(route.query.package) === savedDraft.form.packageId) ? savedDraft : null
  const packageParam = (route.query.package || restoreDraft?.form.packageId) as string | undefined
  const planParam = (route.query.plan || restoreDraft?.form.planId) as string | undefined
  const targetPackageId = packageParam ? Number(packageParam) : null
  const targetPlanId = planParam ? Number(planParam) : null
  
  // 确定初始加载的套餐来源
  const initialSource = normalizePackageSourceQuery(route.query.source || restoreDraft?.source, route.query.zoneId)
  
  try {
    const [zonesRes, userRes, keysRes] = await Promise.all([
      configStore.hostingMarketEntryEnabled ? api.packages.getHostingZones() : Promise.resolve({ zones: [] as HostingZoneTab[] }),
      api.users.get(authStore.user!.id),
      api.sshKeys.list()
    ])
    hostingZones.value = configStore.hostingMarketEntryEnabled ? (zonesRes.zones || []) : []

    const effectiveInitialSource = getSelectablePackageSource(initialSource)
    const initialSourceRequest = toPackageSourceRequest(effectiveInitialSource)

    const [packagesRes, regionsRes] = await Promise.all([
      api.packages.list(initialSourceRequest),
      api.packages.getRegions(initialSourceRequest)
    ])
    
    packages.value = ((packagesRes as { packages?: Package[] }).packages || []).filter(p => p.active === 1)
    const userData = userRes as { user?: { quota?: UserQuota } }
    userQuota.value = userData.user?.quota || null
    sshKeys.value = keysRes.keys || []
    regions.value = regionsRes.regions || []
    
    // 如果有 URL 参数指定的来源，更新状态
    if (effectiveInitialSource !== 'official') {
      packageSource.value = effectiveInitialSource as PackageSource
    }
    
    // 处理分享链接参数：自动选择地区和套餐
    if (targetPackageId) {
      // 查找包含该套餐的地区
      const targetRegion = regions.value.find(r => r.packageIds.includes(targetPackageId))
      if (targetRegion) {
        selectedRegion.value = targetRegion.code
      }
      
      // 选择套餐
      const targetPkg = packages.value.find(p => p.id === targetPackageId)
      if (targetPkg) {
        await selectPackage(targetPkg, targetPlanId)
      } else {
        // 套餐不存在，提示用户并选择第一个
        toast.warning(t('instance.createPage.sharedPackageNotFound'))
        if (filteredPackages.value.length > 0) {
          await selectPackage(filteredPackages.value[0])
        }
      }
    } else {
      // 没有分享链接参数，默认选中第一个套餐
      if (filteredPackages.value.length > 0) {
        await selectPackage(filteredPackages.value[0])
      }
    }

    if (sshKeys.value.length > 0) form.value.sshKeyId = sshKeys.value[0].id
    if (restoreDraft && form.value.packageId === restoreDraft.form.packageId) {
      const saved = restoreDraft.form
      form.value.name = saved.name
      instanceNameEditedByUser.value = true
      if (!isPaidPackage.value) {
        form.value.cpu = saved.cpu
        form.value.memory = saved.memory
        form.value.disk = saved.disk
      }
      await loadAvailableHosts()
      if (availableHosts.value.some(host => host.id === saved.hostId)) form.value.hostId = saved.hostId
      await loadAvailableImages(selectedPackage.value?.instance_type as 'container' | 'vm', form.value.memory, form.value.hostId || undefined)
      if (availableImages.value.some(image => image.value === saved.image)) form.value.image = saved.image
      if (sshKeys.value.some(key => key.id === saved.sshKeyId)) form.value.sshKeyId = saved.sshKeyId
      form.value.customInitCommandIds = saved.customInitCommandIds || []
      form.value.promoCode = saved.promoCode || ''
      form.value.autoRemotePort = saved.autoRemotePort !== false
      draftRestored.value = true
    }
    await reviewPurchase(false)
    if (restoreDraft && packageSource.value === restoreDraft.source &&
      (Object.keys(form.value) as Array<keyof InstanceForm>).every(key =>
        JSON.stringify(form.value[key]) === JSON.stringify(restoreDraft.form[key]))) {
      createIntentIdempotencyKey.value = restoreDraft.idempotencyKey || null
    }
    draftReady.value = true
    persistDraft()
  } catch (err: any) {
    error.value = t('instance.createPage.loadFailed') + ': ' + (err?.message || String(err))
  } finally {
    loading.value = false
  }
})

/**
 * 切换套餐来源
 */
async function switchPackageSource(source: PackageSource): Promise<void> {
  if (!isPackageSourceSelectable(source)) return
  if (submitting.value || source === packageSource.value || sourceLoading.value) return
  
  sourceLoading.value = true
  packageSource.value = source
  
  // 重置选择状态
  form.value.packageId = null
  form.value.planId = null
  form.value.hostId = null
  form.value.image = ''
  packagePlans.value = []
  availableHosts.value = []
  availableImages.value = []
  selectedRegion.value = null
  
  try {
    const sourceRequest = toPackageSourceRequest(source)
    // 并行加载套餐和地区数据
    const [packagesRes, regionsRes] = await Promise.all([
      api.packages.list(sourceRequest),
      api.packages.getRegions(sourceRequest)
    ])
    
    packages.value = ((packagesRes as { packages?: Package[] }).packages || []).filter(p => p.active === 1)
    regions.value = regionsRes.regions || []
    
    // 如果有套餐，默认选中第一个
    if (filteredPackages.value.length > 0) {
      selectPackage(filteredPackages.value[0])
    }
  } catch (err: any) {
    toast.error(t('common.loadFailed'))
    console.error('Failed to load packages:', err)
  } finally {
    sourceLoading.value = false
  }
}

/**
 * 判断当前选中的套餐是否来自托管市场
 */
const isHostedMarketPackage = computed<boolean>(() => {
  if (!selectedPackage.value) return false
  return selectedPackage.value?.sourceType === 'market' || selectedPackage.value?.sourceType === 'zone'
})

// 是否正在切换套餐（用于防止 watch 意外触发 loadAvailableHosts）
const isSwitchingPackage = ref(false)

/**
 * 选择地区
 */
function selectRegion(regionCode: string | null): void {
  if (regionCode === selectedRegion.value || sourceLoading.value) return
  selectedRegion.value = regionCode
  // 重置套餐选择
  form.value.packageId = null
  form.value.planId = null
  form.value.hostId = null
  form.value.image = ''
  packagePlans.value = []
  availableHosts.value = []
  availableImages.value = []
  
  // 如果过滤后有套餐，自动选中第一个
  if (filteredPackages.value.length > 0) {
    selectPackage(filteredPackages.value[0])
  }
}

async function selectPackage(pkg: Package, preferredPlanId?: number | null): Promise<void> {
  if (submitting.value || (pkg.id === form.value.packageId && plansLoadedPackageId.value === pkg.id && !preferredPlanId)) return
  isSwitchingPackage.value = true  // 开始切换套餐
  
  form.value.packageId = pkg.id
  form.value.hostId = null
  form.value.image = ''
  form.value.planId = null  // 重置方案选择
  packagePlans.value = []   // 清空方案列表
  availableHosts.value = [] // 清空宿主机列表，避免显示旧数据
  availableImages.value = []
  resetPromoCode()          // 重置优惠码状态
  
  // 先加载套餐方案（这样才能正确判断是否是付费套餐）
  await loadPackagePlans(pkg.id)
  if (form.value.packageId !== pkg.id || plansLoading.value) return
  if (plansLoadedPackageId.value !== pkg.id) {
    isSwitchingPackage.value = false
    return
  }

  if (packagePlans.value.length > 0 && preferredPlanId) {
    const matchedPlan = packagePlans.value.find(plan => plan.id === preferredPlanId)
    if (matchedPlan && !matchedPlan.isSoldOut) {
      selectPlan(matchedPlan)
    }
  }
  
  // 如果是免费套餐（没有方案），设置默认资源值
  if (packagePlans.value.length === 0) {
    // CPU：最小15%，步长5%，确保不超过套餐最大值
    const cpuMax = Math.max(15, pkg.cpu_max) // 确保套餐最大值至少为15%
    const cpuHalf = Math.ceil(cpuMax / 2)
    form.value.cpu = Math.max(15, Math.min(Math.floor(cpuHalf / 5) * 5, cpuMax))
    
    // 内存：最小128MB，步长64MB，确保不超过套餐最大值
    const memoryMax = Math.max(128, pkg.memory_max) // 确保套餐最大值至少为128MB
    const memoryHalf = Math.ceil(memoryMax / 2)
    form.value.memory = Math.max(128, Math.min(Math.floor(memoryHalf / 64) * 64, memoryMax))
    
    // 硬盘：最小512MB，步长0.1GB (102MB)，确保不超过套餐最大值
    const diskMax = Math.max(512, pkg.disk_max) // 确保套餐最大值至少为512MB
    const diskHalf = Math.ceil(diskMax / 2)
    form.value.disk = Math.max(512, Math.min(Math.floor(diskHalf / 102) * 102, diskMax))
  }
  
  isSwitchingPackage.value = false  // 结束切换套餐

  // 选套餐后右栏滚回顶部
  if (rightPanelScrollRef.value) {
    rightPanelScrollRef.value.scrollTop = 0
  }
  
  // 加载套餐详情以获取quotaInfo（仅在套餐信息中还没有quotaInfo时加载）
  const currentPkg = packages.value.find(p => p.id === pkg.id)
  if (!currentPkg?.quotaInfo) {
    void api.packages.get(pkg.id).then((detailRes: any) => {
      const detailPkg = detailRes.package || detailRes
      const index = packages.value.findIndex(p => p.id === pkg.id)
      if (index !== -1) {
        packages.value[index] = {
          ...packages.value[index],
          quotaInfo: detailPkg.quotaInfo || null,
          required_package_id: detailPkg.required_package_id ?? packages.value[index].required_package_id ?? null,
          required_package_name: detailPkg.required_package_name ?? packages.value[index].required_package_name ?? null,
          has_required_package_instance: detailPkg.has_required_package_instance ?? (packages.value[index] as any).has_required_package_instance ?? true
        }
      }
    }).catch(() => undefined)
  }
  
  // 检查套餐是否绑定了宿主机
  if (!pkg.host_ids || pkg.host_ids.length === 0) {
    availableHosts.value = []
    availableImages.value = []
    form.value.image = ''
    toast.warning(t('instance.createPage.packageNoHosts'))
  } else {
    // 免费套餐需要加载宿主机，付费套餐由方案选择时加载
    if (!isPaidPackage.value) {
      loadAvailableHosts()
    }
  }
  
  previousMemoryIsLow = form.value.memory <= 128
}

/**
 * 加载套餐方案列表
 */
let plansSequence = 0
async function loadPackagePlans(packageId: number, strict = false): Promise<void> {
  const sequence = ++plansSequence
  plansLoading.value = true
  plansLoadedPackageId.value = null
  try {
    const res = await api.packages.getPlans(packageId, { activeOnly: true })
    if (sequence !== plansSequence || form.value.packageId !== packageId) return
    packagePlans.value = res.plans || []
    plansLoadedPackageId.value = packageId
  } catch (err) {
    console.warn('Failed to load package plans:', err)
    if (strict) throw err
    if (sequence === plansSequence && form.value.packageId === packageId) packagePlans.value = []
  } finally {
    if (sequence === plansSequence) plansLoading.value = false
  }
}

/**
 * 选择付费方案
 */
function selectPlan(plan: PackagePlan): void {
  if (plan.isSoldOut || !plan.isActive || form.value.planId === plan.id) {
    return
  }

  form.value.planId = plan.id
  // 使用方案的固定资源配置
  form.value.cpu = plan.cpu
  form.value.memory = plan.memory
  form.value.disk = plan.disk
  // 重置优惠码状态
  resetPromoCode()
  // 加载可用宿主机
  loadAvailableHosts()
}

/**
 * 重置优惠码状态
 */
function resetPromoCode(): void {
  form.value.promoCode = ''
  promoCodeValid.value = null
  promoCodeDiscount.value = 0
  promoCodeCommissionRate.value = 0
  promoCodeError.value = ''
}

/**
 * 验证优惠码
 */
async function verifyPromoCode(): Promise<void> {
  if (!form.value.promoCode.trim() || !form.value.planId) {
    resetPromoCode()
    return
  }
  
  promoCodeVerifying.value = true
  promoCodeError.value = ''
  
  try {
    const res = await api.aff.validateCode(form.value.promoCode.trim(), form.value.planId)
    if ((res as any).valid) {
      promoCodeValid.value = true
      promoCodeDiscount.value = parseFloat((res as any).discountRate) || 0
      // 从验证响应中获取返利率（如果有的话）
      const commissionRate = parseFloat((res as any).commissionRate) || 0
      promoCodeCommissionRate.value = commissionRate
    } else {
      promoCodeValid.value = false
      promoCodeError.value = (res as any).error || t('aff.promoCodeInvalid')
    }
  } catch (err: any) {
    promoCodeValid.value = false
    promoCodeError.value = err.message || t('aff.promoCodeInvalid')
  } finally {
    promoCodeVerifying.value = false
  }
}

/**
 * 加载托管者信息（点击 UID 标签时触发）
 */
async function loadHostOwnerInfo(packageId: number): Promise<void> {
  hostOwnerLoading.value = true
  hostOwnerInfo.value = null
  showHostOwnerModal.value = true
  
  try {
    const res = await api.packages.getOwnerInfo(packageId)
    hostOwnerInfo.value = res
  } catch (err: any) {
    toast.error(err.message || t('common.loadFailed'))
    showHostOwnerModal.value = false
  } finally {
    hostOwnerLoading.value = false
  }
}

let hostsSequence = 0
async function loadAvailableHosts(): Promise<void> {
  const sequence = ++hostsSequence
  hostsFailed.value = false
  hostsLoading.value = false
  if (!form.value.packageId) {
    availableHosts.value = []
    form.value.hostId = null
    availableImages.value = []
    form.value.image = ''
    return
  }
  
  // 如果套餐没有绑定宿主机，不发起 API 请求
  if (!selectedPackage.value?.host_ids || selectedPackage.value.host_ids.length === 0) {
    availableHosts.value = []
    form.value.hostId = null
    availableImages.value = []
    form.value.image = ''
    return
  }
  
  hostsLoading.value = true
  const requestedHostIntent = hostIntent()
  try {
    const res = await api.instances.getAvailableHosts({
      packageId: form.value.packageId,
      planId: form.value.planId || undefined,
      cpu: form.value.cpu,
      memory: form.value.memory,
      disk: form.value.disk
    })
    if (sequence !== hostsSequence || requestedHostIntent !== hostIntent()) return
    availableHosts.value = (res as { hosts?: AvailableHost[] }).hosts || []
    hostsLoadedIntent.value = requestedHostIntent

    if (availableHosts.value.length === 0) {
      form.value.hostId = null
      availableImages.value = []
      form.value.image = ''
      return
    }

    const currentExists = availableHosts.value.some(host => host.id === form.value.hostId)
    if (!currentExists) {
      form.value.hostId = availableHosts.value[0].id
    }
  } catch (err: any) {
    if (sequence !== hostsSequence || requestedHostIntent !== hostIntent()) return
    hostsFailed.value = true
    availableHosts.value = []
    form.value.hostId = null
    availableImages.value = []
    form.value.image = ''

    // 如果是套餐没有绑定宿主机的错误，显示友好提示
    if (err?.response?.data?.code === 'PACKAGE_NO_HOSTS' || err?.message?.includes('bind at least one host')) {
      toast.error(t('instance.createPage.packageNoHosts'))
    }
  } finally {
    if (sequence === hostsSequence) hostsLoading.value = false
  }
}

watch(() => form.value.packageId, () => {
  if (selectedPackage.value) {
    // 确保CPU值符合最小值和步长要求（15%起步，步长5%）
    const cpuMax = Math.max(15, selectedPackage.value.cpu_max)
    const normalizedCpu = Math.max(15, Math.min(Math.floor(form.value.cpu / 5) * 5, cpuMax))
    form.value.cpu = normalizedCpu
    // 确保内存和硬盘值符合最小值和步长要求
    const memoryMax = Math.max(128, selectedPackage.value.memory_max)
    const normalizedMemory = Math.max(128, Math.min(Math.floor(form.value.memory / 64) * 64, memoryMax))
    const diskMax = Math.max(512, selectedPackage.value.disk_max)
    const normalizedDisk = Math.max(512, Math.min(Math.floor(form.value.disk / 102) * 102, diskMax))
    form.value.memory = normalizedMemory
    form.value.disk = normalizedDisk
  }
})

watch([() => form.value.cpu, () => form.value.memory, () => form.value.disk], () => {
  // 付费套餐不需要监听资源变化（配置固定）
  // 切换套餐时也不触发（避免用旧资源值查询）
  if (form.value.packageId && !isPaidPackage.value && !isSwitchingPackage.value) {
    loadAvailableHosts()
  }
}, { immediate: false })

watch(() => form.value.hostId, (newHostId) => {
  if (!selectedPackage.value || isSwitchingPackage.value) return

  if (!newHostId) {
    availableImages.value = []
    form.value.image = ''
    return
  }

  refreshGeneratedInstanceName()
  loadAvailableImages(
    selectedPackage.value.instance_type as 'container' | 'vm' | undefined,
    form.value.memory,
    newHostId
  )
}, { immediate: false })

// 内存变化时重新加载镜像（128MB 限制只能选 Alpine/Debian）
let previousMemoryIsLow = false
watch(() => form.value.memory, (newMemory) => {
  if (!selectedPackage.value || isSwitchingPackage.value) return
  
  const currentIsLow = newMemory <= 128
  // 只有在跨越 128MB 阈值时才重新加载镜像
  if (currentIsLow !== previousMemoryIsLow) {
    previousMemoryIsLow = currentIsLow
    loadAvailableImages(
      selectedPackage.value.instance_type as 'container' | 'vm' | undefined,
      newMemory,
      form.value.hostId || undefined
    )
  }
}, { immediate: false })

function reloadImages() {
  return loadAvailableImages(selectedPackage.value?.instance_type as 'container' | 'vm', form.value.memory, form.value.hostId || undefined)
}
let imagesSequence = 0
async function loadAvailableImages(instanceType?: 'container' | 'vm', memory?: number, hostId?: number): Promise<void> {
  const sequence = ++imagesSequence
  imagesFailed.value = false
  imagesLoading.value = false
  if (!hostId) {
    availableImages.value = []
    form.value.image = ''
    return
  }

  imagesLoading.value = true
  try {
    const res = await api.images.getSystemImages(instanceType, memory, hostId)
    if (sequence !== imagesSequence || form.value.hostId !== hostId) return
    availableImages.value = (res.images || []).map(img => ({
      value: img.remoteAlias,
      label: img.name,
      icon: img.icon || getDistroFromName(img.name)
    }))
    
    if (availableImages.value.length > 0) {
      const currentExists = availableImages.value.some((img) => img.value === form.value.image)
      if (!currentExists) {
        form.value.image = availableImages.value[0].value
      }
    } else {
      form.value.image = ''
    }
  } catch (_err) {
    if (sequence !== imagesSequence || form.value.hostId !== hostId) return
    imagesFailed.value = true
    availableImages.value = []
    form.value.image = ''
  } finally {
    if (sequence === imagesSequence) imagesLoading.value = false
  }
}

async function handleSubmit(): Promise<void> {
  if (activeStep.value !== 4) return
  if (submitting.value || !canSubmit.value || purchaseBlocker.value) return
  if (isPaidPackage.value && (!purchaseReviewed.value || purchaseBalance.value === null || purchaseShortfall.value > 0)) return
  if (selectedPackage.value?.soldOut || selectedPlan.value?.isSoldOut) return
  
  error.value = ''
  submissionErrorDetails.value = {}
  purchaseState.value = 'creating'
  submitting.value = true
  
  try {
    if (form.value.packageId === null) throw new Error(t('instance.createPage.selectPackage'))
    if (form.value.hostId === null) throw new Error(getCreatePageText('selectHost'))
    
    if (!form.value.name.trim()) {
      refreshGeneratedInstanceName(true)
    }

    // 验证实例名称
    const nameValidation = validateInstanceName(form.value.name)
    if (!nameValidation.valid) {
      throw new Error(nameValidation.message)
    }

    const verificationToken = await getCreateTurnstileToken()
    if (verificationToken === null) return
    if (disposed || activeStep.value !== 4 || purchaseBlocker.value) return
    if (isPaidPackage.value && !createIntentIdempotencyKey.value) {
      createIntentIdempotencyKey.value = crypto.randomUUID?.() || `instance-create-${Date.now()}-${Math.random().toString(36).slice(2)}`
    }
    persistDraft()
    const requestPayload: CreateInstanceRequest = {
      name: form.value.name.trim(),
      packageId: form.value.packageId,
      planId: form.value.planId || undefined,
      hostId: form.value.hostId,
      image: form.value.image,
      cpu: form.value.cpu,
      memory: form.value.memory,
      disk: form.value.disk,
      sshKeyId: form.value.sshKeyId ?? undefined,
      password: rootPassword.value || undefined,
      customInitCommandIds: form.value.customInitCommandIds.length > 0 ? form.value.customInitCommandIds : undefined,
      promoCode: (isPaidPackage.value && promoCodeValid.value && form.value.promoCode.trim()) ? form.value.promoCode.trim() : undefined,
      idempotencyKey: isPaidPackage.value ? createIntentIdempotencyKey.value || undefined : undefined,
      turnstileToken: verificationToken,
      autoRemotePort: form.value.autoRemotePort
    }

    const response = await api.instances.create(requestPayload)
    draftReady.value = false
    if (authStore.user) clearPurchaseDraft(authStore.user.id)
    createIntentIdempotencyKey.value = null
    purchaseState.value = 'success'
    
    toast.success(t('instance.createPage.createSuccess'))
    resetCreateTurnstile()
    submitting.value = false
    await router.push({
      path: instancesPath(),
      query: response.instance?.id ? { created: String(response.instance.id) } : undefined
    })
  } catch (err: any) {
    error.value = translateError(err)
    const responseData = err?.response?.data
    submissionErrorDetails.value = {
      code: err?.code || responseData?.code || responseData?.errorCode,
      requestId: err?.requestId || responseData?.requestId || responseData?.errorRequestId,
      taskId: err?.taskId || responseData?.taskId,
      detail: responseData?.detail || responseData?.errorDetail,
      retryable: responseData?.retryable ?? responseData?.errorRetryable
    }
    purchaseState.value = 'failure'
  } finally {
    if (submitting.value) {
      resetCreateTurnstile()
    }
    submitting.value = false
    if (purchaseState.value === 'creating') purchaseState.value = 'idle'
  }
}

</script>

<template>
  <div class="purchase-page kawaii-page flex h-full min-w-0 flex-col [overflow-wrap:anywhere]">
    <header class="mb-2 flex shrink-0 items-center justify-between gap-2 border-b border-themed pb-2 sm:mb-4 sm:items-end sm:gap-4 sm:pb-4 lg:mb-3">
      <div class="min-w-0">
        <h1 class="page-title">{{ $t('instance.createPage.title') }}</h1>
        <p class="mt-1.5 hidden text-sm text-themed-muted sm:block">{{ $t('instance.createPage.description') }}</p>
      </div>
      <RouterLink :to="instancesPath()" class="btn-secondary purchase-back shrink-0">
        <svg class="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M19 12H5M12 19l-7-7 7-7" /></svg>
        {{ $t('common.back') }}
      </RouterLink>
    </header>

    <div v-if="!loading && activeStep === 1" class="purchase-intro mb-4 hidden shrink-0 flex-wrap items-center gap-2 border-b border-themed pb-4 sm:flex lg:mb-3">
      <span class="text-xs font-semibold uppercase tracking-[0.16em] text-themed-muted">{{ t('instance.createPage.flowLabel') }}</span>
      <span class="text-sm text-themed-muted">{{ t('instance.createPage.flowHint') }}</span>
    </div>
    <div v-if="!loading && activeStep === 1" class="mb-2 flex shrink-0 justify-start sm:mb-4 sm:justify-center lg:mb-3">
      <div
        class="inline-flex max-w-full items-center gap-0.5 overflow-x-auto rounded-md bg-themed-secondary p-0.5"
      >
        <button
          v-for="source in sourceTabs"
          :key="source.key"
          type="button"
          :disabled="sourceLoading"
          class="nimbus-seg-pill btn btn-sm max-w-full shrink-0"
          :aria-pressed="packageSource === source.key"
          @click="switchPackageSource(source.key)"
        >
          <span class="flex min-w-0 items-center gap-1.5">
            <!-- 加载中 -->
            <svg 
              v-if="sourceLoading && packageSource === source.key"
              class="w-4 h-4 animate-spin" 
              fill="none" viewBox="0 0 24 24"
            >
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
            </svg>
            <!-- 图标 -->
            <template v-else>
              <svg v-if="source.type === 'official'" class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 12l2 2 4-4m5.618-4.016A11.955 11.955 0 0112 2.944a11.955 11.955 0 01-8.618 3.04A12.02 12.02 0 003 9c0 5.591 3.824 10.29 9 11.622 5.176-1.332 9-6.03 9-11.622 0-1.042-.133-2.052-.382-3.016z" />
              </svg>
              <img
                v-else-if="source.type === 'zone'"
                :src="source.logoUrl"
                :alt="source.label"
                class="w-5 h-5 rounded-full object-cover"
              />
              <svg v-else class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M3 3h2l.4 2M7 13h10l4-8H5.4M7 13L5.4 5M7 13l-2.293 2.293c-.63.63-.184 1.707.707 1.707H17m0 0a2 2 0 100 4 2 2 0 000-4zm-8 2a2 2 0 11-4 0 2 2 0 014 0z" />
              </svg>
            </template>
            {{ source.label }}
          </span>
        </button>
      </div>
    </div>

    <div v-if="loading" class="mx-auto min-h-0 w-full max-w-5xl flex-1 space-y-4 overflow-y-auto" aria-live="polite">
      <div class="card space-y-4 p-5 sm:p-6">
        <div class="flex items-center gap-3 text-sm font-medium text-themed-muted">
          <svg class="h-5 w-5 animate-spin" fill="none" viewBox="0 0 24 24"><circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle><path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path></svg>
          {{ $t('common.loading') }}
        </div>
        <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
          <div v-for="placeholder in 6" :key="placeholder" class="h-28 animate-pulse rounded-lg border border-themed bg-themed-tertiary"></div>
        </div>
      </div>
      <div class="card space-y-3 p-5"><div class="h-5 w-36 animate-pulse rounded bg-themed-tertiary"></div><div class="h-12 animate-pulse rounded bg-themed-tertiary"></div><div class="h-12 animate-pulse rounded bg-themed-tertiary"></div></div>
    </div>

    <div v-else class="purchase-stage min-h-0 flex-1">
    <div class="purchase-layout" :class="{ 'summary-open': summaryExpanded }">
    <button type="button" class="purchase-summary-toggle min-h-11 items-center justify-between gap-2 border-y border-themed px-1 text-left text-sm"
      :aria-expanded="summaryExpanded" aria-controls="purchase-summary" @click="summaryExpanded = !summaryExpanded">
      <span class="min-w-0 truncate">{{ summaryExpanded ? t('common.close') : t('instanceUX.summary') }} · {{ selectedPackage?.name || '—' }}</span>
      <strong class="shrink-0">{{ summaryPrice }} {{ summaryExpanded ? '−' : '+' }}</strong>
    </button>
    <aside id="purchase-summary" class="purchase-summary-card card min-w-0 space-y-4 p-4 text-sm [overflow-wrap:anywhere]" :aria-label="t('instanceUX.summary')">
      <div class="purchase-summary-hero">
        <div class="purchase-summary-icon" aria-hidden="true">
          <PackageOpen :size="19" />
        </div>
        <div class="min-w-0">
          <p class="purchase-summary-kicker">{{ t('instanceUX.summary') }}</p>
          <h2 class="truncate text-base font-semibold text-themed">{{ selectedPackage?.name || '—' }}</h2>
          <p class="mt-0.5 truncate text-xs text-themed-muted">{{ selectedPlan?.name || t('instanceUX.packageStep') }}</p>
        </div>
      </div>

      <div class="purchase-summary-details">
        <div v-if="selectedHost" class="purchase-summary-item">
          <span class="purchase-summary-item-icon" aria-hidden="true"><MapPin :size="15" /></span>
          <div class="min-w-0">
            <span class="purchase-summary-item-label">{{ selectedHost.location || selectedHost.countryCode }}</span>
            <strong class="block break-words text-themed">{{ selectedHost.name }}<span v-if="selectedHost.architecture" class="font-normal text-themed-muted"> · {{ selectedHost.architecture }}</span></strong>
          </div>
        </div>

        <div v-if="selectedPackage && (!isPaidPackage || selectedPlan)" class="purchase-summary-resource-grid">
          <div class="purchase-summary-resource">
            <Cpu :size="15" aria-hidden="true" />
            <span><small>CPU</small><strong>{{ form.cpu }}%</strong></span>
          </div>
          <div class="purchase-summary-resource">
            <Server :size="15" aria-hidden="true" />
            <span><small>{{ t('instance.memory') }}</small><strong>{{ formatMemory(form.memory) }}</strong></span>
          </div>
          <div class="purchase-summary-resource">
            <HardDrive :size="15" aria-hidden="true" />
            <span><small>{{ t('instance.disk') }}</small><strong>{{ formatDisk(form.disk) }}</strong></span>
          </div>
        </div>

        <div v-if="form.image" class="purchase-summary-item">
          <span class="purchase-summary-item-icon" aria-hidden="true"><Image :size="15" /></span>
          <div class="min-w-0">
            <span class="purchase-summary-item-label">{{ t('instance.image') }}</span>
            <strong class="block break-words text-themed">{{ form.image }}</strong>
          </div>
        </div>

        <div v-if="form.name" class="purchase-summary-item">
          <span class="purchase-summary-item-icon" aria-hidden="true"><Tag :size="15" /></span>
          <div class="min-w-0">
            <span class="purchase-summary-item-label">{{ t('instance.name') }}</span>
            <strong class="block break-words text-themed">{{ form.name }}</strong>
          </div>
        </div>
      </div>

      <div v-if="selectedPlan && planPriceInfo" class="purchase-summary-price-box">
        <div class="flex items-center justify-between gap-2">
          <span class="purchase-summary-item-label flex items-center gap-1.5"><ReceiptText :size="14" aria-hidden="true" />{{ t('instanceUX.price') }}</span>
          <span class="purchase-summary-cycle">{{ getBillingCycleLabel(selectedPlan.billingCycle) }}</span>
        </div>
        <dl class="purchase-summary-price-rows">
          <div><dt>{{ t('instanceUX.setupFee') }}</dt><dd>¥0.00</dd></div>
          <div><dt>{{ t('instanceUX.renewBase') }}</dt><dd>¥{{ planPriceInfo.originalPrice.toFixed(2) }}</dd></div>
        </dl>
        <div class="purchase-summary-total">
          <span class="flex items-center gap-1.5"><Wallet :size="15" aria-hidden="true" />{{ pricingLabel }}</span>
          <strong>{{ summaryPrice }}</strong>
        </div>
      </div>
      <div v-else class="purchase-summary-awaiting">
        <ReceiptText :size="15" aria-hidden="true" />
        <span>{{ pricingLabel }} · {{ summaryPrice }}</span>
      </div>
    </aside>
    <form ref="rightPanelScrollRef" :inert="submitting || sourceLoading" class="min-h-0 space-y-4 overflow-y-auto min-w-0 overscroll-y-contain" @submit.prevent>
      <div class="mx-auto w-full max-w-5xl space-y-4 pb-4">
        <div class="space-y-4 p-0.5" :class="{ 'purchase-catalog': activeStep === 1 }">
          <section v-if="activeStep === 1" class="create-step-heading purchase-source-heading">
            <span class="create-step-number">1</span>
            <div><h2>{{ getCreatePageText('sourceTitle') }}</h2><p>{{ getCreatePageText('sourceHint') }}</p></div>
          </section>
          <div
            v-if="activeStep === 1 && selectedHostingZone"
            class="flex items-center gap-2 rounded-xl border border-themed bg-themed-tertiary px-3 py-2 sm:gap-3 sm:px-5 sm:py-3"
          >
            <svg class="h-5 w-5 shrink-0 text-primary-500" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10" /><path d="M12 16v-4M12 8h.01" /></svg>
            <p class="text-sm font-medium leading-6 text-themed-secondary">
              {{ $t('instance.createPage.zoneNotice.content', { uid: selectedHostingZone.ownerId, username: selectedHostingZone.ownerUsername }) }}
            </p>
          </div>
          <RegionSelector
            v-if="activeStep === 1 && regions.length > 0"
            :regions="regions"
            :selected-region="selectedRegion"
            :loading="regionsLoading"
            :title="getCreatePageText('selectRegion')"
            :package-count-label-key="packageCountLabelKey"
            @select="selectRegion"
          />
          <PackageSelector
            v-if="activeStep === 1"
            :packages="filteredPackages"
            :selected-package-id="form.packageId"
            :step-number="regions.length > 0 ? 2 : 1"
            :title="getCreatePageText('selectPackage')"
            :empty-message="getCreatePageText('noPackages')"
            :sold-out-label="getCreatePageText('planSoldOut')"
            @select="selectPackage"
            @show-owner-info="(packageId) => loadHostOwnerInfo(packageId)"
          />
          <div class="min-h-0 space-y-4 empty:hidden">
            <button v-if="activeStep === 1 && selectedPackage && !plansLoading && plansLoadedPackageId !== form.packageId" type="button"
              class="btn btn-secondary" @click="selectPackage(selectedPackage)">{{ t('instanceUX.retryPlan') }}</button>
            <section v-if="activeStep === 2" class="create-step-heading">
              <span class="create-step-number">{{ regions.length > 0 ? 3 : 2 }}</span>
              <div><h2>{{ getCreatePageText('configurationTitle') }}</h2><p>{{ getCreatePageText('configurationHint') }}</p></div>
            </section>
            <PlanSelector
              v-if="activeStep === 2 && isPaidPackage"
              :plans="packagePlans"
              :selected-plan-id="form.planId"
              :instance-type="(selectedPackage?.instance_type === 'vm' ? 'vm' : 'container')"
              :loading="plansLoading"
              :step-number="regions.length > 0 ? 4 : 3"
              :prerequisite-message="prerequisiteMissing ? prerequisiteMessage : null"
              :free-site-mode="configStore.freeSiteMode"
              :title="getCreatePageText('selectPlan')"
              :description="getCreatePageText('planDesc')"
              :empty-message="getCreatePageText('noPlans')"
              :sold-out-label="getCreatePageText('planSoldOut')"
              :custom-plan-hint="getCreatePageText('customPlanHint')"
              @select="selectPlan"
            />
            <div
              v-else-if="activeStep === 2 && prerequisiteMissing"
              class="rounded-xl border border-amber-500/30 bg-amber-500/10 px-4 py-3 text-sm text-amber-700 dark:text-amber-300"
            >
              {{ prerequisiteMessage }}
            </div>
            <ResourceSliders
              v-else-if="activeStep === 2"
              :selected-package="selectedPackage || null"
              :user-quota="userQuota"
              :cpu="form.cpu"
              :memory="form.memory"
              :disk="form.disk"
              :step-number="regions.length > 0 ? 4 : 3"
              @update:cpu="form.cpu = $event"
              @update:memory="form.memory = $event"
              @update:disk="form.disk = $event"
            />
            <div v-if="activeStep === 2" class="create-step-heading">
              <span class="create-step-number">{{ regions.length > 0 ? 5 : 4 }}</span>
              <div><h2>{{ getCreatePageText('hostTitle') }}</h2><p>{{ getCreatePageText('hostHint') }}</p></div>
            </div>
            <HostSelector
              v-if="activeStep === 2"
              :available-hosts="availableHosts"
              :selected-host-id="form.hostId"
              :hosts-loading="hostsLoading"
              :hosts-insufficient="hostsInsufficient && !hostsFailed"
              :cpu="form.cpu"
              :memory="form.memory"
              :selected-package="selectedPackage || null"
              :show-deduction="!isPaidPackage || form.planId !== null"
              :title="getCreatePageText('selectHost')"
              :auto-selected-label="getCreatePageText('hostAutoSelected')"
              @update:selected-host-id="form.hostId = $event"
            />
            <div v-if="activeStep === 2 && (hostsInsufficient || hostsFailed)" class="flex flex-wrap gap-2">
              <button type="button" class="btn btn-secondary" @click="loadAvailableHosts">{{ t('common.retry') }}</button>
              <button type="button" class="btn btn-secondary" @click="setPurchaseStep(1)">{{ t('instanceUX.changePackage') }}</button>
            </div>
            <PurchaseNetworkProbe v-if="activeStep === 2 && isPaidPackage && form.packageId && form.hostId" :key="`${form.packageId}:${form.hostId}`" :package-id="form.packageId" :host-id="form.hostId" />
            <ImageSelector
              v-if="activeStep === 2 && selectedHost && !imagesFailed"
              :available-images="availableImages"
              :selected-image="form.image"
              :images-loading="imagesLoading"
              :step-number="regions.length > 0 ? 5 : 4"
              :title="getCreatePageText('selectSystem')"
              :empty-message="getCreatePageText('noImages')"
              @update:selected-image="form.image = $event"
            />
            <p v-if="activeStep === 2 && selectedHost" class="text-sm text-themed-secondary">
              {{ t('instanceUX.imageFilter', { arch: selectedHost.architecture || '—' }) }}
              <button v-if="imagesFailed || (!imagesLoading && !availableImages.length)" type="button" class="btn btn-secondary" @click="reloadImages">{{ t('common.retry') }}</button>
            </p>
            <div v-if="activeStep === 2 && form.image" class="card p-5">
              <InitCommandSelector v-model="form.customInitCommandIds" :distro="selectedImageDistro" />
            </div>
            <SSHKeySelector
              v-if="activeStep === 2"
              :ssh-keys="sshKeys"
              :selected-key-id="form.sshKeyId"
              :step-number="regions.length > 0 ? 6 : 5"
              :title="getCreatePageText('selectSshKey')"
              @update:selected-key-id="form.sshKeyId = $event"
            />
            <div v-if="activeStep === 2" class="space-y-3">
              <div class="flex flex-wrap items-center gap-2 text-sm text-themed-muted">
                <button type="button" class="btn-secondary aria-pressed:border-primary aria-pressed:text-primary" :aria-pressed="form.sshKeyId === null" @click="form.sshKeyId = null">
                  {{ t('instance.createPage.passwordOnly') }}
                </button>
                <router-link v-if="sshKeys.length === 0" :to="profilePath()" class="underline">
                  {{ t('instance.createPage.addSshKey') }}
                </router-link>
                <span>{{ t('instance.createPage.passwordDeliveryHint') }}</span>
              </div>
              <div class="grid gap-3 sm:grid-cols-2">
                <label class="block text-sm text-themed-muted">
                  <span class="mb-1 block">{{ t('instance.createPage.rootPassword') }}</span>
                  <div class="flex gap-2">
                    <input v-model="rootPassword" :type="showRootPassword ? 'text' : 'password'" autocomplete="new-password" class="input min-w-0 flex-1" />
                    <button type="button" class="btn-secondary" :aria-label="t(showRootPassword ? 'instance.createPage.hidePassword' : 'instance.createPage.showPassword')" @click="showRootPassword = !showRootPassword">{{ t(showRootPassword ? 'instance.createPage.hidePassword' : 'instance.createPage.showPassword') }}</button>
                  </div>
                </label>
                <label class="block text-sm text-themed-muted">
                  <span class="mb-1 block">{{ t('instance.createPage.confirmRootPassword') }}</span>
                  <input v-model="rootPasswordConfirmation" :type="showRootPassword ? 'text' : 'password'" autocomplete="new-password" class="input w-full" />
                </label>
              </div>
              <p v-if="rootPasswordError" class="text-sm text-red-600" role="alert">{{ rootPasswordError }}</p>
            </div>
            <div v-if="activeStep === 3 && isPaidPackage && form.planId && selectedPlan" class="card p-5">
              <div class="flex items-center gap-3 mb-5">
                <div class="w-10 h-10 rounded-xl flex items-center justify-center flex-shrink-0 bg-primary-500/10 text-primary-600 dark:text-primary-400">
                  <svg class="w-5 h-5" fill="none" stroke="currentColor" stroke-width="1.7" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M9 5H7a2 2 0 00-2 2v12a2 2 0 002 2h10a2 2 0 002-2V7a2 2 0 00-2-2h-2M9 5a2 2 0 002 2h2a2 2 0 002-2M9 5a2 2 0 012-2h2a2 2 0 012 2m-3 7h3m-3 4h3m-6-4h.01M9 16h.01" />
                  </svg>
                </div>
                <div class="min-w-0">
                  <h3 class="font-semibold text-themed">{{ configStore.freeSiteMode ? freeSiteCopy.createOrderSummary : $t('instance.createPage.orderSummary') }}</h3>
                  <p class="text-xs text-themed-muted truncate">{{ selectedPackage?.name }} - {{ selectedPlan.name }}</p>
                </div>
              </div>
              <div class="space-y-4">
                <div class="min-w-0 p-4 rounded-xl border border-themed bg-themed-tertiary">
                  <div class="flex flex-wrap items-center justify-between gap-2 mb-3">
                    <span class="px-2.5 py-1 rounded-full text-xs font-medium bg-themed-secondary text-themed-secondary">{{ getBillingCycleLabel(selectedPlan.billingCycle) }}</span>
                    <span v-if="selectedPlan.slaGuarantee" class="flex items-center gap-1 text-xs text-success">
                      <svg class="w-3.5 h-3.5" fill="currentColor" viewBox="0 0 20 20"><path fill-rule="evenodd" d="M2.166 4.999A11.954 11.954 0 0010 1.944 11.954 11.954 0 0017.834 5c.11.65.166 1.32.166 2.001 0 5.225-3.34 9.67-8 11.317C5.34 16.67 2 12.225 2 7c0-.682.057-1.35.166-2.001zm11.541 3.708a1 1 0 00-1.414-1.414L9 10.586 7.707 9.293a1 1 0 00-1.414 1.414l2 2a1 1 0 001.414 0l4-4z" clip-rule="evenodd" /></svg>
                      SLA {{ selectedPlan.slaGuarantee }}%
                    </span>
                  </div>
                  <div class="grid grid-cols-2 sm:grid-cols-4 gap-3 text-center">
                    <div><div class="text-lg font-mono font-semibold tabular-nums text-themed">{{ selectedPlan.cpu }}%</div><div class="text-xs text-themed-muted">CPU</div></div>
                    <div>
                      <div class="text-lg font-mono font-semibold tabular-nums text-themed">{{ formatMemory(selectedPlan.memory) }}</div>
                      <div class="text-xs text-themed-muted leading-tight">
                        <div>{{ $t('instance.memory') }}</div>
                        <div v-if="selectedPackage?.instance_type !== 'vm' && selectedPlan.swapSize > 0" class="mt-0.5 flex items-center justify-center gap-1 text-success">
                          <span>SWAP</span>
                          <svg class="h-3 w-3" fill="currentColor" viewBox="0 0 20 20"><path fill-rule="evenodd" d="M16.7 5.3a1 1 0 010 1.4l-7.5 7.5a1 1 0 01-1.4 0L3.3 9.7a1 1 0 111.4-1.4l3.1 3.1 6.8-6.8a1 1 0 011.4 0z" clip-rule="evenodd" /></svg>
                        </div>
                      </div>
                    </div>
                    <div><div class="text-lg font-mono font-semibold tabular-nums text-themed">{{ formatDisk(selectedPlan.disk) }}</div><div class="text-xs text-themed-muted">{{ $t('instance.disk') }}</div></div>
                    <div><div class="text-lg font-mono font-semibold tabular-nums text-themed">{{ formatTraffic(selectedPlan.trafficLimit) }}</div><div class="text-xs text-themed-muted">{{ $t('billing.traffic') }} <span class="opacity-60">({{ $t('billing.trafficBidirectional') }})</span></div></div>
                  </div>
                  <div class="flex flex-wrap items-center justify-center gap-x-4 gap-y-1 mt-3 pt-3 border-t border-themed text-xs">
                    <span class="text-themed-muted"><span class="opacity-75">{{ $t('instance.ports') }}:</span> <span class="font-mono tabular-nums text-themed-secondary">{{ selectedPlan.portLimit }}</span></span>
                    <span class="text-themed-muted"><span class="opacity-75">{{ $t('instance.snapshots') }}:</span> <span class="font-mono tabular-nums text-themed-secondary">{{ selectedPlan.snapshotLimit }}</span></span>
                  </div>
                </div>
                <div class="space-y-3">
                  <div>
                    <label for="instance-create-promo-code" class="label text-xs uppercase tracking-wide text-themed-muted mb-2">{{ configStore.freeSiteMode ? freeSiteCopy.createPromoCode : $t('aff.promoCode') }}</label>
                    <div class="relative">
                      <input id="instance-create-promo-code" v-model="form.promoCode" type="text" class="input w-full pr-10" :placeholder="isHostedMarketPackage ? (configStore.freeSiteMode ? freeSiteCopy.createPromoHostedDisabled : $t('aff.promoCodeHostedDisabled')) : (configStore.freeSiteMode ? freeSiteCopy.createPromoPlaceholder : $t('aff.promoCodePlaceholder'))" :disabled="promoCodeVerifying || isHostedMarketPackage" @blur="verifyPromoCode" @keyup.enter="verifyPromoCode" />
                      <div v-if="promoCodeVerifying" class="absolute right-3 top-1/2 -translate-y-1/2"><svg class="w-5 h-5 animate-spin text-themed-muted" fill="none" viewBox="0 0 24 24"><circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle><path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path></svg></div>
                      <div v-else-if="promoCodeValid === true" class="absolute right-3 top-1/2 -translate-y-1/2"><svg class="w-5 h-5 text-success" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M5 13l4 4L19 7" /></svg></div>
                      <div v-else-if="promoCodeValid === false" class="absolute right-3 top-1/2 -translate-y-1/2"><svg class="w-5 h-5 text-error" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" /></svg></div>
                    </div>
                    <p v-if="promoCodeValid === true" class="text-xs text-success mt-1.5 flex items-center gap-1"><svg class="w-3.5 h-3.5" fill="currentColor" viewBox="0 0 20 20"><path fill-rule="evenodd" d="M10 18a8 8 0 100-16 8 8 0 000 16zm3.707-9.293a1 1 0 00-1.414-1.414L9 10.586 7.707 9.293a1 1 0 00-1.414 1.414l2 2a1 1 0 001.414 0l4-4z" clip-rule="evenodd" /></svg>{{ configStore.freeSiteMode ? freeSiteCopy.createPromoValid.replace('{rate}', (promoCodeDiscount * 100).toFixed(0) + '%') : $t('aff.promoCodeValid', { rate: (promoCodeDiscount * 100).toFixed(0) + '%' }) }}</p>
                    <p v-else-if="promoCodeError" class="text-xs text-error mt-1.5">{{ promoCodeError }}</p>
                  </div>
                  <div v-if="promoCodeValid === true" class="p-3 rounded-xl border border-themed bg-themed-tertiary text-sm text-themed-secondary">
                    <div class="flex items-start gap-2">
                      <svg class="w-4 h-4 mt-0.5 flex-shrink-0" fill="currentColor" viewBox="0 0 20 20"><path fill-rule="evenodd" d="M18 10a8 8 0 11-16 0 8 8 0 0116 0zm-7-4a1 1 0 11-2 0 1 1 0 012 0zM9 9a1 1 0 000 2v3a1 1 0 001 1h1a1 1 0 100-2v-3a1 1 0 00-1-1H9z" clip-rule="evenodd" /></svg>
                      <div>
                        <p class="font-medium">{{ configStore.freeSiteMode ? freeSiteCopy.createPromoUsing : $t('aff.usingPromoCode') }}</p>
                        <p class="text-xs mt-1 opacity-80">{{ configStore.freeSiteMode ? freeSiteCopy.createPromoBenefit : $t('aff.promoCodeBenefit', { discount: (promoCodeDiscount * 100).toFixed(0) + '%', commission: (promoCodeCommissionRate * 100).toFixed(0) }) }}</p>
                        <p v-if="planPriceInfo && selectedPlan" class="text-xs mt-1 opacity-80">{{ configStore.freeSiteMode ? freeSiteCopy.createCommissionEstimate.replace('{amount}', (planPriceInfo.planPrice * promoCodeCommissionRate).toFixed(2)) : $t('aff.commissionEstimate', { amount: (planPriceInfo.planPrice * promoCodeCommissionRate).toFixed(2) }) }}</p>
                      </div>
                    </div>
                  </div>
                </div>
                <div v-if="planPriceInfo" class="space-y-3">
                  <div v-if="promoCodeValid && planPriceInfo.discountAmount > 0" class="p-4 rounded-xl space-y-2 bg-themed-tertiary">
                    <div class="flex flex-wrap justify-between gap-1 text-sm"><span class="text-themed-muted">{{ configStore.freeSiteMode ? freeSiteCopy.createPlanFee : $t('instance.createPage.planFee') }}</span><span class="font-mono tabular-nums font-medium text-themed">¥{{ planPriceInfo.planPrice.toFixed(2) }}</span></div>
                    <div v-if="promoCodeValid && planPriceInfo.discountAmount > 0" class="flex flex-wrap justify-between gap-1 text-sm pt-1 border-t border-themed/40">
                      <span class="text-success flex items-center gap-1"><svg class="w-3.5 h-3.5" fill="currentColor" viewBox="0 0 20 20"><path fill-rule="evenodd" d="M5 2a2 2 0 00-2 2v14l3.5-2 3.5 2 3.5-2 3.5 2V4a2 2 0 00-2-2H5zm2.5 3a1.5 1.5 0 100 3 1.5 1.5 0 000-3zm6.207.293a1 1 0 00-1.414 0l-6 6a1 1 0 101.414 1.414l6-6a1 1 0 000-1.414zM12.5 10a1.5 1.5 0 100 3 1.5 1.5 0 000-3z" clip-rule="evenodd" /></svg>{{ $t('aff.discountAmount') }} (-{{ (planPriceInfo.discountRate * 100).toFixed(0) }}%)</span>
                      <span class="font-mono tabular-nums font-medium text-green-600 dark:text-green-400">-¥{{ planPriceInfo.discountAmount.toFixed(2) }}</span>
                    </div>
                  </div>
                  <div class="rounded-xl overflow-hidden border border-themed">
                    <div class="flex flex-col items-start gap-2 p-4 bg-themed-secondary sm:flex-row sm:items-center sm:justify-between sm:gap-3 sm:p-5">
                      <div class="min-w-0">
                        <div class="text-sm font-medium text-themed-secondary">{{ configStore.freeSiteMode ? freeSiteCopy.finalPrice : $t('aff.finalPrice') }}</div>
                        <div v-if="selectedPlan.billingCycle > 1" class="text-xs mt-1">
                          <span class="font-mono tabular-nums text-themed-muted">{{ configStore.freeSiteMode ? freeSiteCopy.createMonthlyEquivalent : `≈ ¥${(planPriceInfo.finalPrice / selectedPlan.billingCycle).toFixed(2)}/${$t('instance.createPage.month')}` }}</span>
                        </div>
                      </div>
                      <div class="max-w-full break-words text-2xl font-mono font-semibold tabular-nums tracking-tight text-themed sm:text-3xl"><span class="align-[0.14em] text-[0.62em] font-medium text-themed-muted">¥</span>{{ planPriceInfo.finalPrice.toFixed(2) }}</div>
                    </div>
                    <div v-if="isHostedMarketPackage" class="px-4 py-3 flex items-center gap-2 bg-amber-500/10 border-t border-amber-500/25">
                      <svg class="w-4 h-4 flex-shrink-0 text-amber-600 dark:text-amber-400" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-3L13.732 4c-.77-1.333-2.694-1.333-3.464 0L3.34 16c-.77 1.333.192 3 1.732 3z" /></svg>
                      <p class="text-xs text-amber-700 dark:text-amber-300"><span class="font-medium">{{ $t('instance.createPage.hostedDisclaimer.title') }}</span> {{ $t('instance.createPage.hostedDisclaimer.content', { uid: selectedPackage?.ownerId }) }}</p>
                    </div>
                  </div>
                </div>
              </div>
            </div>
            <section v-if="activeStep === 3 || activeStep === 4" class="card space-y-4 p-3 sm:p-4">
              <div class="create-step-heading">
                <span class="create-step-number">{{ regions.length > 0 ? 7 : 6 }}</span>
                <div><h2>{{ t('instance.createPage.identityTitle') }}</h2><p>{{ t('instance.createPage.identityHint') }}</p></div>
              </div>
            <div>
              <label class="block text-sm font-medium text-themed-secondary mb-1.5">{{ $t('instance.createPage.instanceName') }}</label>
              <p v-if="showDestroyTrafficNotice" class="mb-2 text-xs leading-relaxed flex items-start gap-1.5 text-amber-700 dark:text-amber-300">
                <svg class="w-3.5 h-3.5 mt-0.5 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M12 3a9 9 0 110 18 9 9 0 010-18z" />
                </svg>
                <span>{{ $t('instance.createPage.destroyTrafficNotice') }}</span>
              </p>
              <div class="flex flex-col gap-2 sm:flex-row">
                <input
                  v-model="form.name"
                  type="text"
                  class="input min-w-0 flex-1"
                  :placeholder="$t('instance.createPage.instanceNamePlaceholder')"
                  @input="handleInstanceNameInput"
                />
                <button
                  type="button"
                  class="btn-secondary w-full shrink-0 sm:w-auto"
                  :disabled="!form.hostId"
                  @click="refreshGeneratedInstanceName(true)"
                >
                  {{ $t('instance.createPage.regenerateName') }}
                </button>
              </div>
              <p class="mt-1.5 text-xs text-themed-muted">{{ $t('instance.createPage.autoNameHint') }}</p>
            </div>
            <div v-if="!quotaCheck.valid" class="p-3 rounded-xl border border-rose-500/30 bg-rose-500/10">
              <p class="text-sm font-medium mb-2 text-rose-700 dark:text-rose-400">{{ $t('instance.createPage.quotaInsufficient') }}</p>
              <ul class="text-xs space-y-1 text-rose-600 dark:text-rose-300"><li v-for="(err, idx) in quotaCheck.errors" :key="idx">• {{ err }}</li></ul>
            </div>
            <div v-if="!resourceLimitCheck.valid" class="p-3 rounded-xl border border-rose-500/30 bg-rose-500/10">
              <p class="text-sm font-medium mb-2 text-rose-700 dark:text-rose-400">{{ $t('instance.createPage.resourceLimit.title') }}</p>
              <ul class="text-xs space-y-1 text-rose-600 dark:text-rose-300"><li v-for="(err, idx) in resourceLimitCheck.errors" :key="idx">• {{ err }}</li></ul>
            </div>
            <div v-if="isOwnPaidPackage" class="p-3 rounded-xl border border-amber-500/30 bg-amber-500/10">
              <p class="text-sm font-medium text-amber-700 dark:text-amber-400">{{ $t('instance.createPage.ownPaidPackageWarning') }}</p>
            </div>
            <div v-if="prerequisiteMissing" class="p-3 rounded-xl border border-amber-500/30 bg-amber-500/10">
              <p class="text-sm font-medium text-amber-700 dark:text-amber-400">{{ prerequisiteMessage }}</p>
            </div>
            <div v-if="activeStep === 3" class="border-t border-themed pt-4">
              <div class="create-step-heading mb-3">
                <span class="create-step-number">{{ regions.length > 0 ? 8 : 7 }}</span>
                <div><h2>{{ t('instance.createPage.advancedTitle') }}</h2><p>{{ t('instance.createPage.advancedHint') }}</p></div>
              </div>
              <label class="flex items-start gap-3 rounded-lg border border-themed bg-themed-tertiary p-3 cursor-pointer">
              <input
                v-model="form.autoRemotePort"
                type="checkbox"
                class="mt-0.5 h-4 w-4 shrink-0 cursor-pointer"
              />
              <span class="text-sm">
                <span class="font-medium text-themed">{{ $t('instance.createPage.autoRemotePort') }}</span>
                <span class="mt-1 block text-xs text-themed-muted">{{ $t('instance.createPage.autoRemotePortDesc') }}</span>
              </span>
              </label>
            </div>
            <div v-if="activeStep === 4" class="border-t border-themed pt-4">
              <div class="create-step-heading mb-3">
                <span class="create-step-number">{{ regions.length > 0 ? 9 : 8 }}</span>
                <div><h2>{{ t('instance.createPage.paymentTitle') }}</h2><p>{{ t('instance.createPage.paymentHint') }}</p></div>
              </div>
              <div v-if="draftRestored" class="mb-3 rounded-lg border border-themed bg-themed-tertiary p-3 text-sm text-themed-secondary">{{ t('operations.draft') }}</div>
              <div v-if="isPaidPackage || form.planId !== null || plansLoadedPackageId !== form.packageId" class="space-y-3 rounded-lg border border-themed p-3">
                <div class="grid gap-2 text-sm sm:grid-cols-2">
                  <span class="text-themed-muted">{{ t('operations.balance') }} <strong class="font-mono text-themed">{{ purchaseBalance === null ? '—' : `¥${purchaseBalance.toFixed(2)}` }}</strong></span>
                  <span>{{ t('operations.shortfall') }} <strong>{{ purchaseBalance === null || !planPriceInfo ? '—' : '¥' + purchaseShortfall.toFixed(2) }}</strong></span>
                  <span>{{ pricingLabel }} <strong>{{ summaryPrice }}</strong> · {{ selectedPlan && getBillingCycleLabel(selectedPlan.billingCycle) }}</span>
                </div>
                <div class="flex flex-wrap gap-2">
                  <button type="button" class="btn btn-secondary" :disabled="purchaseReviewLoading || submitting" @click="reviewPurchase()">{{ t('operations.review') }}</button>
                  <button type="button" class="btn btn-secondary" @click="rechargeForPurchase">{{ t('operations.recharge') }}</button>
                  <RouterLink class="btn btn-secondary" :to="{ name: 'tasks', query: { kind: 'create' } }">{{ t('operations.title') }}</RouterLink>
                </div>
                <label class="flex min-w-0 items-start gap-2 text-sm"><input v-model="purchaseReviewed" type="checkbox" :disabled="!purchaseReviewReady || purchaseReviewLoading || purchaseBalance === null || selectedPlan?.isSoldOut || selectedPackage?.soldOut" />{{ t('operations.confirm') }}</label>
              </div>
            </div>
            <div
              v-if="activeStep === 4 && isCreateTurnstileRequired"
              ref="turnstileSectionRef"
              tabindex="-1"
              class="space-y-3 p-3 rounded-xl border border-themed bg-themed-tertiary text-sm text-themed-secondary"
            >
              <div>
                <p class="font-medium">{{ $t('instance.createPage.turnstileRequiredTitle') }}</p>
                <p class="mt-1 text-xs opacity-80">{{ $t('instance.createPage.turnstileRequiredDesc') }}</p>
              </div>
              <TurnstileWidget
                ref="turnstileRef"
                v-model="turnstileToken"
                :site-key="createTurnstileSiteKey"
                :theme="themeStore.isDark ? 'dark' : 'light'"
                :action="turnstileAction"
                @verify="onTurnstileVerify"
                @expire="onTurnstileExpire"
                @error="onTurnstileError"
              />
            </div>
            <div v-if="error" role="alert" class="space-y-3 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-700 dark:text-rose-300" data-state="failure">
              <div>{{ error }}</div>
              <div v-if="submissionErrorDetails.detail || submissionErrorDetails.code || submissionErrorDetails.requestId || submissionErrorDetails.taskId" class="space-y-1 border-t border-rose-500/20 pt-2 text-xs">
                <div v-if="submissionErrorDetails.detail">{{ submissionErrorDetails.detail }}</div>
                <div v-if="submissionErrorDetails.code">{{ submissionErrorDetails.code }}</div>
                <div v-if="submissionErrorDetails.requestId">Request ID: {{ submissionErrorDetails.requestId }}</div>
                <div v-if="submissionErrorDetails.taskId">Task ID: {{ submissionErrorDetails.taskId }}</div>
                <div v-if="submissionErrorDetails.retryable === true">{{ t('instance.createPage.retryableError') }}</div>
              </div>
            </div>
            </section>
          </div>
        </div>
      </div>
    </form>
    <InstancePurchaseStepper
      :active-step="activeStep"
      :blocker="purchaseBlocker"
      :paid="isPaidPackage"
      class="w-full min-w-0 shrink-0"
      :can-continue="canContinuePurchase"
      :can-submit="canSubmit"
      :submitting="submitting"
      :status="purchaseState"
      @update:active-step="setPurchaseStep"
      @next="goToNextPurchaseStep"
      @previous="goToPreviousPurchaseStep"
      @submit="handleSubmit"
    />
    </div>
    </div>
  </div>

  <!-- 托管者信息弹窗 -->
  <Teleport to="body">
    <Transition name="modal">
      <div v-if="showHostOwnerModal" class="modal-overlay">
        <div class="modal-backdrop" @click="showHostOwnerModal = false"></div>
        <div v-dialog-focus @keydown.esc.stop="showHostOwnerModal = false" class="modal-content max-w-sm">
          <div class="modal-header">
            <h3 class="modal-title">{{ $t('instance.detail.info.hostOwnerTitle') }}</h3>
            <button type="button" class="btn-ghost text-themed-muted" :aria-label="$t('common.close')" @click="showHostOwnerModal = false">
              <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>
          <div class="modal-body">
            <!-- 加载状态 -->
            <div v-if="hostOwnerLoading" class="flex justify-center py-8">
              <svg class="w-8 h-8 animate-spin text-themed-muted" fill="none" viewBox="0 0 24 24">
                <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
              </svg>
            </div>
            <!-- 托管者信息 -->
            <template v-else-if="hostOwnerInfo">
              <!-- 用户头像区域 -->
              <div class="flex items-center gap-4 mb-6">
                <UserAvatar
                  :username="hostOwnerInfo.username"
                  :email="hostOwnerInfo.email"
                  :avatar-style="hostOwnerInfo.avatarStyle"
                  :badge-id="hostOwnerInfo.avatarBadgeId || null"
                  :size="56"
                />
                <div class="flex-1">
                  <p class="font-medium text-themed truncate">{{ hostOwnerInfo.username }}</p>
                  <p class="text-sm text-themed-muted">UID: <span class="font-mono tabular-nums">{{ hostOwnerInfo.id }}</span></p>
                </div>
                <!-- VIP徽章 -->
                <div 
                  v-if="hostOwnerInfo.vipLevel > 0"
                  class="px-3 py-1.5 rounded-full border text-xs font-bold flex items-center gap-1.5 shadow-sm"
                  :style="getVipBadgeInlineStyle(normalizeVipBadgeStyle(hostOwnerInfo.vipBadgeStyle, hostOwnerInfo.vipLevel))"
                >
                  <svg class="w-3.5 h-3.5" fill="currentColor" viewBox="0 0 24 24">
                    <path d="M12 2L15.09 8.26L22 9.27L17 14.14L18.18 21.02L12 17.77L5.82 21.02L7 14.14L2 9.27L8.91 8.26L12 2Z" />
                  </svg>
                  VIP{{ hostOwnerInfo.vipLevel }}
                </div>
              </div>
              <!-- 详细信息 -->
              <div class="space-y-3">
                <div class="flex items-center justify-between p-3 rounded-xl bg-themed-tertiary">
                  <span class="text-sm text-themed-muted flex items-center gap-2">
                    <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                      <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M5 12h14M5 12a2 2 0 01-2-2V6a2 2 0 012-2h14a2 2 0 012 2v4a2 2 0 01-2 2M5 12a2 2 0 00-2 2v4a2 2 0 002 2h14a2 2 0 002-2v-4a2 2 0 00-2-2m-2-4h.01M17 16h.01" />
                    </svg>
                    {{ $t('instance.detail.info.hostOwnerHostCount') }}
                  </span>
                  <span class="text-sm font-mono font-semibold tabular-nums text-themed">
                    {{ hostOwnerInfo.hostCount }}
                  </span>
                </div>
                <div class="flex items-center justify-between p-3 rounded-xl bg-themed-tertiary">
                  <span class="text-sm text-themed-muted flex items-center gap-2">
                    <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                      <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 11H5m14 0a2 2 0 012 2v6a2 2 0 01-2 2H5a2 2 0 01-2-2v-6a2 2 0 012-2m14 0V9a2 2 0 00-2-2M5 11V9a2 2 0 012-2m0 0V5a2 2 0 012-2h6a2 2 0 012 2v2M7 7h10" />
                    </svg>
                    {{ $t('instance.detail.info.hostOwnerInstanceCount') }}
                  </span>
                  <span class="text-sm font-mono font-semibold tabular-nums text-themed">
                    {{ hostOwnerInfo.instanceCount }}
                  </span>
                </div>
                <div class="flex items-center justify-between p-3 rounded-xl bg-themed-tertiary">
                  <span class="text-sm text-themed-muted flex items-center gap-2">
                    <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                      <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 7V3m8 4V3m-9 8h10M5 21h14a2 2 0 002-2V7a2 2 0 00-2-2H5a2 2 0 00-2 2v12a2 2 0 002 2z" />
                    </svg>
                    {{ $t('instance.detail.info.hostOwnerRegisteredDays') }}
                  </span>
                  <span class="text-sm font-semibold text-themed">
                    <span class="font-mono tabular-nums">{{ hostOwnerInfo.registeredDays }}</span> {{ $t('common.days') }}
                  </span>
                </div>
              </div>
            </template>
          </div>
          <div class="modal-footer">
            <button type="button" class="btn-primary" @click="showHostOwnerModal = false">
              {{ $t('common.close') }}
            </button>
          </div>
        </div>
      </div>
    </Transition>
  </Teleport>
</template>

<style scoped>
.purchase-summary-card {
  border-color: color-mix(in srgb, var(--border) 82%, transparent);
  background: color-mix(in srgb, var(--card) 92%, var(--muted));
  box-shadow: var(--surface-shadow);
}

.purchase-summary-hero {
  display: flex;
  min-width: 0;
  align-items: center;
  gap: 0.75rem;
  padding-bottom: 0.25rem;
}

.purchase-summary-icon {
  display: inline-flex;
  width: 2.5rem;
  height: 2.5rem;
  flex: 0 0 2.5rem;
  align-items: center;
  justify-content: center;
  border: 1px solid color-mix(in srgb, var(--primary) 32%, var(--border));
  border-radius: 0.875rem;
  color: var(--primary);
  background: color-mix(in srgb, var(--primary) 12%, var(--card));
}

.purchase-summary-kicker,
.purchase-summary-item-label {
  color: var(--muted-foreground);
  font-size: 0.6875rem;
  font-weight: 600;
  letter-spacing: 0.04em;
  line-height: 1.35;
}

.purchase-summary-kicker {
  margin-bottom: 0.125rem;
  text-transform: uppercase;
}

.purchase-summary-details {
  display: grid;
  gap: 0.625rem;
}

.purchase-summary-item {
  display: flex;
  min-width: 0;
  align-items: flex-start;
  gap: 0.625rem;
  padding: 0.625rem 0.6875rem;
  border: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
  border-radius: 0.75rem;
  background: color-mix(in srgb, var(--muted) 52%, transparent);
}

.purchase-summary-item-icon {
  display: inline-flex;
  flex: 0 0 auto;
  margin-top: 0.125rem;
  color: var(--primary);
}

.purchase-summary-resource-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 0.5rem;
}

.purchase-summary-resource {
  display: flex;
  min-width: 0;
  flex-direction: column;
  align-items: flex-start;
  gap: 0.3rem;
  padding: 0.625rem 0.5rem;
  border: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
  border-radius: 0.75rem;
  color: var(--primary);
  background: color-mix(in srgb, var(--muted) 42%, transparent);
}

.purchase-summary-resource span {
  display: flex;
  min-width: 0;
  flex-direction: column;
  gap: 0.125rem;
}

.purchase-summary-resource small {
  overflow: hidden;
  color: var(--muted-foreground);
  font-size: 0.625rem;
  line-height: 1.25;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.purchase-summary-resource strong {
  overflow-wrap: anywhere;
  color: var(--foreground);
  font-family: var(--font-mono, ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace);
  font-size: 0.75rem;
  font-weight: 600;
  line-height: 1.35;
}

.purchase-summary-price-box {
  padding: 0.75rem;
  border: 1px solid color-mix(in srgb, var(--primary) 25%, var(--border));
  border-radius: 0.875rem;
  background: linear-gradient(145deg, color-mix(in srgb, var(--primary) 10%, var(--card)), var(--card));
}

.purchase-summary-cycle {
  display: inline-flex;
  align-items: center;
  min-height: 1.5rem;
  padding: 0.125rem 0.5rem;
  border: 1px solid color-mix(in srgb, var(--border) 80%, transparent);
  border-radius: 999px;
  color: var(--foreground);
  background: var(--muted);
  font-size: 0.6875rem;
  font-weight: 600;
}

.purchase-summary-price-rows {
  display: grid;
  gap: 0.375rem;
  margin-top: 0.75rem;
  padding-top: 0.625rem;
  border-top: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
}

.purchase-summary-price-rows > div,
.purchase-summary-total {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
}

.purchase-summary-price-rows dt {
  color: var(--muted-foreground);
  font-size: 0.75rem;
}

.purchase-summary-price-rows dd {
  color: var(--foreground);
  font-family: var(--font-mono, ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace);
  font-size: 0.75rem;
  font-variant-numeric: tabular-nums;
}

.purchase-summary-total {
  margin-top: 0.75rem;
  padding-top: 0.75rem;
  border-top: 1px solid color-mix(in srgb, var(--primary) 24%, var(--border));
  color: var(--primary);
  font-size: 0.75rem;
  font-weight: 600;
}

.purchase-summary-total strong {
  color: var(--foreground);
  font-family: var(--font-mono, ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace);
  font-size: 1.125rem;
  font-variant-numeric: tabular-nums;
  letter-spacing: -0.02em;
}

.purchase-summary-awaiting {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  padding: 0.75rem;
  border: 1px dashed var(--border);
  border-radius: 0.875rem;
  color: var(--muted-foreground);
  background: color-mix(in srgb, var(--muted) 40%, transparent);
  font-size: 0.75rem;
}

.purchase-stage { container-type: inline-size; }
.purchase-layout {
  height: 100%;
  display: grid;
  grid-template: "form" minmax(0, 1fr) "toggle" auto "steps" auto / minmax(0, 1fr);
}
.purchase-layout > form { grid-area: form; min-width: 0; }
.purchase-summary-toggle { grid-area: toggle; display: flex; }
.purchase-layout > .purchase-stepper {
  grid-area: steps;
  width: calc(100% - 0.25rem);
  max-width: calc(64rem - 0.25rem);
  min-width: 0;
  justify-self: start;
  margin-inline: 0;
  box-sizing: border-box;
}
#purchase-summary { grid-area: form; overflow-y: auto; display: none; }
@container (min-width: 38rem) {
  .purchase-layout { grid-template: "toggle" auto "form" minmax(0, 1fr) "steps" auto / minmax(0, 1fr); }
}
@container (max-width: 67.99rem) {
  .summary-open > form { visibility: hidden; }
  .summary-open #purchase-summary { display: block; }
}
@container (min-width: 68rem) {
  .purchase-layout { grid-template: "form summary" minmax(0, 1fr) "steps summary" auto / minmax(0, 1fr) 17rem; column-gap: 1rem; }
  .purchase-summary-toggle { display: none; }
  #purchase-summary { grid-area: summary; display: block; align-self: start; max-height: 100%; }
}
@media (max-height: 650px) {
  .purchase-page > header, .purchase-intro { display: none; }
}

.nimbus-seg-pill {
  color: var(--muted-foreground);
}
.nimbus-seg-pill:hover {
  color: var(--foreground);
}
.nimbus-seg-pill[aria-pressed="true"] {
  color: var(--foreground);
  background: var(--card);
  box-shadow: var(--surface-shadow);
}
@media (max-width: 767px), (pointer: coarse) {
  .nimbus-seg-pill, .purchase-back { min-height: var(--tap-target); }
}

.create-step-heading {
  display: flex;
  align-items: flex-start;
  gap: 0.75rem;
}

.create-step-heading h2 {
  color: var(--kawaii-text);
  font-size: 0.95rem;
  font-weight: 600;
  line-height: 1.4;
}

.create-step-heading p {
  color: var(--kawaii-muted);
  font-size: 0.75rem;
  line-height: 1.5;
}

.create-step-number {
  display: none;
}

@media (max-width: 639px) {
  .purchase-catalog > .purchase-source-heading { display: none; }
  .purchase-catalog > :deep(.card) { padding: 0.625rem; }
}
</style>
