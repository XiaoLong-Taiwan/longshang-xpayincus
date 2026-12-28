<script setup lang="ts">
import { computed, ref, onMounted, onDeactivated } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api/admin'
import { useToast } from '@/stores/toast'
import SkeletonLoader from '@/components/SkeletonLoader.vue'
import { formatDate, formatMoney } from '@/utils/formatters'
import { translateError } from '@/utils/errorHandler'

const props = withDefaults(defineProps<{
  embedded?: boolean
}>(), {
  embedded: false
})

const { t, locale } = useI18n()
const toast = useToast()

// 支付渠道列表
type Provider = Awaited<ReturnType<typeof api.admin.getPaymentProviders>>['providers'][number]
const providers = ref<Provider[]>([])
const loading = ref(true)
const loadError = ref('')
const statusLoading = ref(false)
let loadId = 0

// 编辑/创建弹窗
const showModal = ref(false)
const isEditing = ref(false)
const modalLoading = ref(false)
const formData = ref({
  id: 0,
  name: '',
  type: 'yipay',
  config: getDefaultConfig('yipay', 'v2'),
  methods: [] as string[],
  minAmount: 1,
  maxAmount: null as number | null,
  feeRate: 0,
  feeFixed: 0,
  sortOrder: 0
})

const DEFAULT_YIPAY_METHODS = ['alipay', 'wxpay']
const YIPAY_METHODS = ['alipay', 'wxpay', 'qqpay']
const YIPAY_PRODUCT_NAME_MAX_LENGTH = 100
const IMPLEMENTED_PROVIDER_TYPES = new Set(['yipay', 'heleket', 'antom', 'manual'])

const yipayProductName = computed({
  get() {
    const value = formData.value.config.productName
    return typeof value === 'string' ? value : ''
  },
  set(value: string) {
    formData.value.config.productName = value
  }
})

// The gateway uses the same default in every UI language.
const gatewayProductName = computed(() => yipayProductName.value.trim() || '账户充值')
const replacingSecret = computed(() => ['key', 'merchant_private_key', 'api_key', 'secret_key', 'webhook_secret', 'private_key']
  .some(key => !!formData.value.config[key]))

function missingFields(provider: Provider): string[] {
  const config = provider.config ?? {}
  const required: Record<string, string> = provider.type === 'manual'
    ? { instructions: 'instructions' }
    : provider.type === 'heleket'
      ? { merchant_uuid: 'heleketMerchantUuid', api_key: 'heleketApiKey' }
      : provider.type === 'antom'
        ? { clientId: 'clientId', antom_public_key: 'antomPublicKey', merchant_private_key: 'merchantPrivateKey' }
        : config.version === 'v1'
          ? { apiurl: 'apiurl', pid: 'pid', key: 'key' }
          : { apiurl: 'apiurl', pid: 'pid', platform_public_key: 'platformPublicKey', merchant_private_key: 'merchantPrivateKey' }
  return Object.entries(required)
    .filter(([key]) => config[`${key}Configured`] !== true && !String(config[key] ?? '').trim())
    .map(([, label]) => label === 'clientId' ? t('cardCenter.clientId') : t(`admin.paymentProviders.config.${label}`))
}

function getConfigMethodFees(config: Record<string, unknown>): Record<string, { feeRate?: number; feeFixed?: number }> {
  const raw = (config as any).methodFees
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return {}
  }
  return raw as Record<string, { feeRate?: number; feeFixed?: number }>
}

function getYipayMethodFeePercent(method: string): number {
  const methodFees = getConfigMethodFees(formData.value.config)
  const feeRate = methodFees[method]?.feeRate !== undefined
    ? Number(methodFees[method]?.feeRate || 0)
    : Number(formData.value.feeRate || 0) / 100
  return Number.isFinite(feeRate) ? Number((feeRate * 100).toFixed(2)) : 0
}

function setYipayMethodFeePercent(method: string, value: string | number) {
  const percent = Number(value)
  const feeRate = Number.isFinite(percent) && percent > 0 ? percent / 100 : 0
  const methodFees = {
    ...getConfigMethodFees(formData.value.config),
    [method]: {
      ...getConfigMethodFees(formData.value.config)[method],
      feeRate
    }
  }
  formData.value.config = {
    ...formData.value.config,
    methodFees
  }
}

function getProviderMethodFeePercent(provider: Provider, method: string): number {
  const methodFees = getConfigMethodFees(provider.config || {})
  const feeRate = methodFees[method]?.feeRate !== undefined
    ? Number(methodFees[method]?.feeRate || 0)
    : Number(provider.feeRate || 0)
  return Number.isFinite(feeRate) ? feeRate * 100 : 0
}

function getProviderMethodSummary(provider: Provider): string {
  const methods = provider.methods || []
  if (provider.type !== 'yipay' || methods.length === 0) {
    return methods.join(', ') || '-'
  }

  return methods.map((method: string) => {
    const percent = getProviderMethodFeePercent(provider, method)
    const name = t(`wallet.paymentMethods.${method}`)
    const label = name === `wallet.paymentMethods.${method}` ? method : name
    return percent > 0 ? `${label} (${percent.toFixed(2)}%)` : label
  }).join(', ')
}

function getSecretPlaceholder(key: string, fallback: string): string {
  return isEditing.value && (formData.value.config as any)[`${key}Configured`]
    ? t('admin.paymentProviders.config.secretKeepPlaceholder')
    : fallback
}

function getSecretHint(key: string, fallback: string): string {
  const configuredHint = isEditing.value && (formData.value.config as any)[`${key}Configured`]
    ? `${t('admin.paymentProviders.config.secretKeepHint')} `
    : ''
  return `${configuredHint}${fallback}`.trim()
}

// Only implemented types are available for new providers. Preserve labels and
// the existing configuration form when maintaining a legacy record.
const providerTypes = computed(() => Array.from(IMPLEMENTED_PROVIDER_TYPES, value => ({
  value, label: t(`admin.paymentProviders.providerTypes.${value}`)
})))
const legacyLabels = computed(() => new Map([
  ['stripe', t('admin.paymentProviders.providerTypes.stripe')],
  ['alipay_direct', t('admin.paymentProviders.providerTypes.alipayDirect')],
  ['wechat_direct', t('admin.paymentProviders.providerTypes.wechatDirect')]
]))

// 状态选项
const statusOptions = computed(() => [
  { value: 'active', label: t('admin.paymentProviders.statusActive'), class: 'badge-success' },
  { value: 'disabled', label: t('admin.paymentProviders.statusDisabled'), class: 'badge-error' },
  { value: 'testing', label: t('admin.paymentProviders.statusTesting'), class: 'badge-warning' }
])

// 删除确认弹窗
const showDeleteModal = ref(false)
const deleteTarget = ref<Provider | null>(null)
const deleteLoading = ref(false)

onMounted(() => {
  loadProviders()
})

onDeactivated(() => {
  showModal.value = false
  formData.value.config = {}
})

async function loadProviders() {
  const current = ++loadId
  loading.value = true
  loadError.value = ''
  try {
    const res = await api.admin.getPaymentProviders()
    if (current === loadId) providers.value = res.providers || []
  } catch (err) {
    if (current === loadId) loadError.value = translateError(err)
  } finally {
    if (current === loadId) loading.value = false
  }
}

// 根据渠道类型获取默认配置
function getDefaultConfig(type: string, version?: string): Record<string, unknown> {
  switch (type) {
    case 'yipay':
      if (version === 'v1') {
        return {
          version: 'v1',
          apiurl: '',
          pid: '',
          productName: '',
          key: '',
          methodFees: {}
        }
      }
      return {
        version: 'v2',
        apiurl: '',
        pid: '',
        productName: '',
        platform_public_key: '',
        merchant_private_key: '',
        methodFees: {}
      }
    case 'heleket':
      return {
        apiurl: 'https://api.heleket.com',
        merchant_uuid: '',
        api_key: '',
        currency: 'CNY',
        lifetime: 3600
      }
    case 'antom':
      return {
        environment: 'sandbox',
        apiurl: 'https://open-sea-global.alipay.com',
        clientId: '',
        antom_public_key: '',
        merchant_private_key: '',
        keyVersion: 1,
        currency: 'USD',
        currencyRate: 1,
        currencyExponent: 2,
        merchantRegion: '',
        settlementCurrency: '',
        merchantAccountId: '',
        locale: 'zh_CN',
        orderDescription: 'XPayincus account recharge',
        sessionExpiryMinutes: 30
      }
    case 'stripe':
      return {
        publishable_key: '',
        secret_key: '',
        webhook_secret: ''
      }
    case 'alipay_direct':
      return {
        app_id: '',
        private_key: '',
        public_key: ''
      }
    case 'wechat_direct':
      return {
        app_id: '',
        mch_id: '',
        api_key: '',
        cert_path: '',
        key_path: ''
      }
    case 'manual':
      return {
        instructions: ''
      }
    default:
      return {}
  }
}

function getDefaultMethods(type: string): string[] {
  switch (type) {
    case 'yipay':
      return [...DEFAULT_YIPAY_METHODS]
    default:
      return []
  }
}

function handleProviderTypeChange(type: string) {
  formData.value.config = getDefaultConfig(type)
  formData.value.methods = getDefaultMethods(type)
}

function handleYipayVersionChange(version: string) {
  formData.value.config = {
    ...getDefaultConfig('yipay', version),
    productName: yipayProductName.value
  }
}

function openCreateModal() {
  isEditing.value = false
  formData.value = {
    id: 0,
    name: '',
    type: 'yipay',
    config: getDefaultConfig('yipay', 'v2'),
    methods: getDefaultMethods('yipay'),
    minAmount: 1,
    maxAmount: null,
    feeRate: 0,
    feeFixed: 0,
    sortOrder: 0
  }
  showModal.value = true
}

function openEditModal(provider: Provider) {
  isEditing.value = true
  // 确保 config 字段有默认值
  const version = provider.config?.version === 'v1' ? 'v1' : 'v2'
  const defaultConfig = getDefaultConfig(provider.type, version)
  const mergedConfig = { ...defaultConfig, ...(provider.config || {}) }
  
  formData.value = {
    id: provider.id,
    name: provider.name,
    type: provider.type,
    config: mergedConfig,
    methods: provider.methods?.length ? [...provider.methods] : getDefaultMethods(provider.type),
    minAmount: provider.minAmount,
    maxAmount: provider.maxAmount,
    feeRate: provider.feeRate * 100, // 转换为百分比显示
    feeFixed: provider.feeFixed,
    sortOrder: provider.sortOrder
  }
  showModal.value = true
}

function buildConfigForSave(productName: string): Record<string, unknown> {
  if (formData.value.type !== 'yipay') {
    return formData.value.config
  }

  const sourceFees = getConfigMethodFees(formData.value.config)
  const methodFees: Record<string, { feeRate: number; feeFixed: number }> = {}
  const globalFallbackRate = Number(formData.value.feeRate || 0) / 100
  const globalFallbackFixed = Number(formData.value.feeFixed || 0)
  for (const method of formData.value.methods) {
    const feeRate = sourceFees[method]?.feeRate !== undefined
      ? Number(sourceFees[method]?.feeRate || 0)
      : globalFallbackRate
    const feeFixed = sourceFees[method]?.feeFixed !== undefined
      ? Number(sourceFees[method]?.feeFixed || 0)
      : globalFallbackFixed
    methodFees[method] = {
      feeRate: Number.isFinite(feeRate) && feeRate > 0 ? feeRate : 0,
      feeFixed: Number.isFinite(feeFixed) && feeFixed > 0 ? feeFixed : 0
    }
  }

  return {
    ...formData.value.config,
    productName,
    methodFees
  }
}

function closeProviderModal() {
  if (modalLoading.value) return
  showModal.value = false
  formData.value.config = {}
}

function closeDeleteModal() {
  if (deleteLoading.value) return
  showDeleteModal.value = false
  deleteTarget.value = null
}

async function saveProvider() {
  if (modalLoading.value || (!isEditing.value && !IMPLEMENTED_PROVIDER_TYPES.has(formData.value.type))) return
  if (!formData.value.name.trim()) {
    toast.error(t('admin.paymentProviders.nameRequired'))
    return
  }

  const productName = yipayProductName.value.trim()
  if (formData.value.type === 'yipay' &&
    (productName.length > YIPAY_PRODUCT_NAME_MAX_LENGTH || /[\p{Cc}\p{Cs}\p{Zl}\p{Zp}&=]/u.test(productName))) {
    toast.error(t('admin.paymentProviders.config.yipayProductNameInvalid', { max: YIPAY_PRODUCT_NAME_MAX_LENGTH }))
    return
  }
  
  modalLoading.value = true
  try {
    const data = {
      name: formData.value.name.trim(),
      type: formData.value.type,
      config: buildConfigForSave(productName),
      methods: formData.value.methods,
      minAmount: formData.value.minAmount,
      maxAmount: formData.value.maxAmount,
      feeRate: formData.value.type === 'yipay' ? 0 : formData.value.feeRate / 100, // 转换回小数
      feeFixed: formData.value.type === 'yipay' ? 0 : formData.value.feeFixed,
      sortOrder: formData.value.sortOrder
    }
    
    if (isEditing.value) {
      await api.admin.updatePaymentProvider(formData.value.id, data)
      toast.success(t('admin.paymentProviders.updateSuccess'))
    } else {
      await api.admin.createPaymentProvider(data)
      toast.success(t('admin.paymentProviders.createSuccess'))
    }
    
    showModal.value = false
    formData.value.config = {}
    await loadProviders()
  } catch (err: any) {
    toast.error((isEditing.value ? t('admin.paymentProviders.updateFailed') : t('admin.paymentProviders.createFailed')) + ': ' + err.message)
  } finally {
    modalLoading.value = false
  }
}

async function updateStatus(provider: Provider, event: Event) {
  const select = event.target as HTMLSelectElement
  const newStatus = select.value
  select.value = provider.status
  if (statusLoading.value || (newStatus !== 'disabled' && !IMPLEMENTED_PROVIDER_TYPES.has(provider.type))) return
  statusLoading.value = true
  try {
    await api.admin.updatePaymentProviderStatus(provider.id, newStatus)
    toast.success(t('admin.paymentProviders.statusUpdateSuccess'))
    await loadProviders()
  } catch (err) {
    toast.error(t('admin.paymentProviders.statusUpdateFailed') + ' ' + translateError(err))
  } finally {
    statusLoading.value = false
  }
}

function confirmDelete(provider: Provider) {
  deleteTarget.value = provider
  showDeleteModal.value = true
}

async function deleteProvider() {
  if (!deleteTarget.value) return
  
  deleteLoading.value = true
  try {
    await api.admin.deletePaymentProvider(deleteTarget.value.id)
    toast.success(t('admin.paymentProviders.deleteSuccess'))
    showDeleteModal.value = false
    deleteTarget.value = null
    await loadProviders()
  } catch (err: any) {
    toast.error(t('admin.paymentProviders.deleteFailed') + ': ' + err.message)
  } finally {
    deleteLoading.value = false
  }
}

function getTypeName(type: string): string {
  return providerTypes.value.find(option => option.value === type)?.label || legacyLabels.value.get(type) || type
}

function getStatusInfo(status: string) {
  return statusOptions.value.find(s => s.value === status) || { label: status, class: '' }
}

function togglePaymentMethod(method: string) {
  const index = formData.value.methods.indexOf(method)
  if (index === -1) {
    formData.value.methods.push(method)
  } else {
    formData.value.methods.splice(index, 1)
  }
}
</script>

<template>
  <div :class="['animate-fade-in', props.embedded ? 'space-y-4' : 'kawaii-page space-y-6']">
    <!-- 页面头部 -->
    <div class="page-header flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
      <div>
        <h1 class="page-title">{{ $t('admin.paymentProviders.title') }}</h1>
        <p class="text-sm text-themed-muted mt-1">{{ $t('admin.paymentProviders.description') }}</p>
      </div>
      <button class="btn btn-primary" @click="openCreateModal">
        <svg class="w-4 h-4 mr-1.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 4v16m8-8H4" />
        </svg>
        {{ $t('admin.paymentProviders.add') }}
      </button>
    </div>

    <!-- 加载中 -->
    <SkeletonLoader v-if="loading" :count="3" />
    <div v-else-if="loadError" class="card flex flex-wrap items-center gap-3 p-4" role="alert">
      <p class="text-sm text-rose-600 dark:text-rose-400">{{ t('admin.paymentProviders.loadFailed') }} {{ loadError }}</p>
      <button class="btn btn-secondary btn-sm" @click="loadProviders">{{ t('common.retry') }}</button>
    </div>

    <!-- 支付渠道列表 -->
    <div v-else-if="providers.length > 0" class="space-y-4">
      <div
        v-for="provider in providers"
        :key="provider.id"
        class="card p-4 pp-reveal [overflow-wrap:anywhere]"
      >
        <div class="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
          <div class="min-w-0 flex-1">
            <div class="flex flex-wrap items-center gap-3">
              <h3 class="font-medium text-themed">{{ provider.name }}</h3>
              <span :class="['badge', getStatusInfo(provider.status).class]">
                {{ getStatusInfo(provider.status).label }}
              </span>
              <span class="badge badge-info">{{ getTypeName(provider.type) }}</span>
            </div>
            <p v-if="!IMPLEMENTED_PROVIDER_TYPES.has(provider.type)" class="mt-2 text-xs text-amber-700 dark:text-amber-400">{{ t('cardCenter.legacyProvider') }}</p>
            <p v-else-if="missingFields(provider).length" class="mt-2 text-sm text-amber-700 dark:text-amber-400">{{ t('billingUX.configMissing', { fields: missingFields(provider).join(', ') }) }}</p>
            <p v-else class="mt-2 text-sm">{{ provider.type === 'manual' ? t('billingUX.configManual') : t('billingUX.configReady') }}</p>
            <p class="mt-1 text-sm text-themed-muted">{{ t('billingUX.configTime', { time: formatDate(provider.updatedAt, locale) }) }}</p>
            
            <div class="mt-3 grid grid-cols-2 md:grid-cols-4 gap-4">
              <div>
                <div class="text-2xs uppercase tracking-wide text-themed-muted">{{ $t('admin.paymentProviders.minAmount') }}</div>
                <div class="mt-0.5 text-sm text-themed tabular-nums">¥{{ formatMoney(provider.minAmount, locale) }}</div>
              </div>
              <div>
                <div class="text-2xs uppercase tracking-wide text-themed-muted">{{ $t('admin.paymentProviders.maxAmount') }}</div>
                <div class="mt-0.5 text-sm text-themed tabular-nums">{{ provider.maxAmount ? `¥${formatMoney(provider.maxAmount, locale)}` : $t('common.unlimited') }}</div>
              </div>
              <div>
                <div class="text-2xs uppercase tracking-wide text-themed-muted">{{ $t('admin.paymentProviders.feeRate') }}</div>
                <div class="mt-0.5 text-sm text-themed tabular-nums">{{ (provider.feeRate * 100).toFixed(2) }}%</div>
              </div>
              <div>
                <div class="text-2xs uppercase tracking-wide text-themed-muted">{{ $t('admin.paymentProviders.feeFixed') }}</div>
                <div class="mt-0.5 text-sm text-themed tabular-nums">¥{{ formatMoney(provider.feeFixed, locale) }}</div>
              </div>
            </div>

            <div class="mt-3 text-xs text-themed-muted">
              <span class="text-2xs uppercase tracking-wide">{{ $t('admin.paymentProviders.methods') }}</span>
              <span class="ml-1.5 text-themed">{{ getProviderMethodSummary(provider) }}</span>
            </div>
          </div>
          
          <div class="flex flex-wrap items-center gap-2 lg:ml-4 lg:justify-end">
            <!-- 状态切换 -->
            <select
              :value="provider.status"
              class="input input-sm w-32"
              :aria-label="provider.name + ' ' + t('admin.paymentProviders.status')"
              :disabled="statusLoading || (!IMPLEMENTED_PROVIDER_TYPES.has(provider.type) && provider.status === 'disabled')"
              @change="updateStatus(provider, $event)"
            >
              <option v-for="opt in statusOptions" :key="opt.value" :value="opt.value"
                :disabled="opt.value !== 'disabled' && !IMPLEMENTED_PROVIDER_TYPES.has(provider.type)">
                {{ opt.label }}
              </option>
            </select>
            
            <button class="btn btn-sm btn-ghost" :aria-label="t('admin.paymentProviders.edit') + ' ' + provider.name"
              :disabled="statusLoading || (!IMPLEMENTED_PROVIDER_TYPES.has(provider.type) && (provider.status === 'active' || !legacyLabels.has(provider.type)))"
              @click="openEditModal(provider)">
              <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M11 5H6a2 2 0 00-2 2v11a2 2 0 002 2h11a2 2 0 002-2v-5m-1.414-9.414a2 2 0 112.828 2.828L11.828 15H9v-2.828l8.586-8.586z" />
              </svg>
            </button>
            
            <button class="btn btn-sm btn-ghost text-rose-600 dark:text-rose-400" :aria-label="t('admin.paymentProviders.delete') + ' ' + provider.name" :disabled="statusLoading" @click="confirmDelete(provider)">
              <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16" />
              </svg>
            </button>
          </div>
        </div>
      </div>
    </div>

    <!-- 空状态 -->
    <div v-else class="card flex flex-col items-center gap-4 p-12 text-center">
      <span class="flex h-14 w-14 items-center justify-center rounded-full bg-themed-secondary text-themed-muted">
        <svg class="h-7 w-7" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M3 10h18M7 15h1m4 0h1m-7 4h12a3 3 0 003-3V8a3 3 0 00-3-3H6a3 3 0 00-3 3v8a3 3 0 003 3z" />
        </svg>
      </span>
      <p class="text-sm text-themed-muted">{{ $t('admin.paymentProviders.empty') }}</p>
      <button class="btn btn-primary" @click="openCreateModal">
        {{ $t('admin.paymentProviders.add') }}
      </button>
    </div>

    <!-- 创建/编辑弹窗 -->
    <Teleport to="body">
      <div v-if="showModal" class="modal-overlay" @click.self="closeProviderModal">
        <div v-dialog-focus class="modal-content max-w-2xl" role="dialog" aria-modal="true" aria-labelledby="provider-title" @keydown.esc.stop="closeProviderModal">
          <div class="modal-header">
            <h3 id="provider-title" class="modal-title">
              {{ isEditing ? $t('admin.paymentProviders.edit') : $t('admin.paymentProviders.add') }}
            </h3>
            <button class="btn btn-ghost btn-sm" :aria-label="t('common.close')" :disabled="modalLoading" @click="closeProviderModal">
              <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>
          
          <div class="modal-body space-y-4">
            <div>
              <label class="label" for="provider-name">{{ $t('admin.paymentProviders.name') }} *</label>
              <input id="provider-name" autofocus v-model="formData.name" type="text" class="input w-full" :placeholder="$t('admin.paymentProviders.namePlaceholder')" />
            </div>
            
            <div>
              <label class="label" for="provider-type">{{ $t('admin.paymentProviders.type') }}</label>
              <select id="provider-type" v-model="formData.type" class="input w-full" :disabled="isEditing" @change="handleProviderTypeChange(formData.type)">
                <option v-if="isEditing && !IMPLEMENTED_PROVIDER_TYPES.has(formData.type)" :value="formData.type">{{ getTypeName(formData.type) }}</option>
                <option v-for="opt in providerTypes" :key="opt.value" :value="opt.value">
                  {{ opt.label }}
                </option>
              </select>
            </div>
            
            <p v-if="isEditing && !IMPLEMENTED_PROVIDER_TYPES.has(formData.type)" class="text-sm text-amber-700 dark:text-amber-400">{{ t('cardCenter.legacyProvider') }}</p>
            <p v-if="isEditing && replacingSecret" role="status" class="text-sm text-amber-700 dark:text-amber-400">{{ t('billingUX.replaceSecret') }}</p>
            <!-- 易支付配置 -->
            <template v-if="formData.type === 'yipay'">
              <!-- 版本选择 -->
              <div>
                <label class="label" for="provider-version">{{ $t('admin.paymentProviders.config.sdkVersion') }} *</label>
                <select id="provider-version"
                  v-model="(formData.config as any).version" 
                  class="input w-full"
                  @change="handleYipayVersionChange(($event.target as HTMLSelectElement).value)"
                >
                  <option value="v1">{{ $t('admin.paymentProviders.config.yipayVersionV1') }}</option>
                  <option value="v2">{{ $t('admin.paymentProviders.config.yipayVersionV2') }}</option>
                </select>
                <p class="text-xs text-themed-muted mt-1">
                  {{ (formData.config as any).version === 'v1' 
                    ? $t('admin.paymentProviders.config.yipayVersionV1Hint')
                    : $t('admin.paymentProviders.config.yipayVersionV2Hint')
                  }}
                </p>
              </div>

              <div>
                <label class="label" for="provider-apiurl">{{ $t('admin.paymentProviders.config.apiurl') }} *</label>
                <input id="provider-apiurl" v-model="(formData.config as any).apiurl" type="text" class="input w-full" :placeholder="$t('admin.paymentProviders.config.yipayApiUrlPlaceholder')" />
                <p class="text-xs text-themed-muted mt-1">{{ $t('admin.paymentProviders.config.yipayApiUrlHint') }}</p>
              </div>
              <div>
                <label class="label" for="provider-pid">{{ $t('admin.paymentProviders.config.pid') }} *</label>
                <input id="provider-pid" v-model="(formData.config as any).pid" type="text" class="input w-full" :placeholder="$t('admin.paymentProviders.config.yipayPidPlaceholder')" />
              </div>
              <div>
                <label class="label" for="yipay-product-name">{{ $t('admin.paymentProviders.config.yipayProductName') }}</label>
                <input
                  id="yipay-product-name"
                  v-model="yipayProductName"
                  type="text"
                  class="input w-full"
                  :maxlength="YIPAY_PRODUCT_NAME_MAX_LENGTH"
                  aria-describedby="yipay-product-name-hint yipay-product-name-preview"
                />
                <p id="yipay-product-name-hint" class="mt-1 flex flex-wrap justify-between gap-2 text-sm text-themed-muted">
                  {{ t('billingUX.productDefault') }}
                  <span class="tabular-nums">{{ yipayProductName.length }} / {{ YIPAY_PRODUCT_NAME_MAX_LENGTH }}</span>
                </p>
                <p id="yipay-product-name-preview" class="mt-2 rounded-lg border border-themed p-3 text-sm [overflow-wrap:anywhere]">
                  {{ t('billingUX.productPreview') }} · <strong class="whitespace-pre-wrap">{{ gatewayProductName }}</strong>
                </p>
              </div>

              <!-- V1 版本: MD5密钥 -->
              <template v-if="(formData.config as any).version === 'v1'">
                <div>
                  <label class="label" for="provider-key">{{ $t('admin.paymentProviders.config.key') }} *</label>
                  <input id="provider-key" v-model="(formData.config as any).key" type="password" class="input w-full font-mono" :placeholder="getSecretPlaceholder('key', $t('admin.paymentProviders.config.yipayKeyPlaceholder'))" />
                  <p class="text-xs text-themed-muted mt-1">{{ getSecretHint('key', $t('admin.paymentProviders.config.yipayKeyHint')) }}</p>
                </div>
              </template>

              <!-- V2 版本: RSA密钥对 -->
              <template v-else>
                <div>
                  <label class="label" for="provider-platform_public_key">{{ $t('admin.paymentProviders.config.platformPublicKey') }} *</label>
                  <textarea id="provider-platform_public_key" v-model="(formData.config as any).platform_public_key" class="input w-full h-24 resize-none font-mono text-xs" :placeholder="$t('admin.paymentProviders.config.platformPublicKeyPlaceholder')"></textarea>
                  <p class="text-xs text-themed-muted mt-1">{{ $t('admin.paymentProviders.config.platformPublicKeyHint') }}</p>
                </div>
                <div>
                  <label class="label" for="provider-merchant_private_key">{{ $t('admin.paymentProviders.config.merchantPrivateKey') }} *</label>
                  <textarea id="provider-merchant_private_key" v-model="(formData.config as any).merchant_private_key" class="input w-full h-24 resize-none font-mono text-xs" :placeholder="getSecretPlaceholder('merchant_private_key', $t('admin.paymentProviders.config.merchantPrivateKeyPlaceholder'))"></textarea>
                  <p class="text-xs text-themed-muted mt-1">{{ getSecretHint('merchant_private_key', $t('admin.paymentProviders.config.merchantPrivateKeyHint')) }}</p>
                </div>
              </template>

              <!-- 支付方式选择（V1/V2通用） -->
              <div>
                <label class="label">{{ $t('admin.paymentProviders.paymentMethods') }}</label>
                <div class="mt-2 space-y-2">
                  <div
                    v-for="method in YIPAY_METHODS"
                    :key="method"
                    class="rounded-lg border border-themed p-3"
                  >
                    <div class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
                      <label class="flex items-center gap-2 cursor-pointer">
                        <input
                          type="checkbox"
                          :checked="formData.methods.includes(method)"
                          class="checkbox checkbox-primary"
                          @change="togglePaymentMethod(method)"
                        />
                        <span class="text-themed">{{ $t(`wallet.paymentMethods.${method}`) }}</span>
                      </label>
                      <div class="flex items-center gap-2 sm:w-44">
                        <span class="whitespace-nowrap text-xs text-themed-muted">{{ $t('admin.paymentProviders.feeRate') }}</span>
                        <input
                          :aria-label="t('cardCenter.methodRate', { method: t(`wallet.paymentMethods.${method}`) })"
                          :value="getYipayMethodFeePercent(method)"
                          type="number"
                          class="input w-full font-mono tabular-nums"
                          min="0"
                          max="100"
                          step="0.01"
                          :disabled="!formData.methods.includes(method)"
                          @input="setYipayMethodFeePercent(method, ($event.target as HTMLInputElement).value)"
                        />
                        <span class="text-sm text-themed-muted">%</span>
                      </div>
                    </div>
                  </div>
                </div>
                <p class="text-xs text-themed-muted mt-1">{{ $t('admin.paymentProviders.config.yipayMethodsHint') }}</p>
                <p class="text-xs text-themed-muted mt-1">{{ $t('admin.paymentProviders.config.yipayMethodFeeHint') }}</p>
              </div>
            </template>

            <!-- Heleket 配置 -->
            <template v-else-if="formData.type === 'heleket'">
              <div>
                <label class="label" for="provider-apiurl">{{ $t('admin.paymentProviders.config.apiurl') }} *</label>
                <input id="provider-apiurl" v-model="(formData.config as any).apiurl" type="text" class="input w-full" placeholder="https://api.heleket.com" />
                <p class="text-xs text-themed-muted mt-1">{{ $t('admin.paymentProviders.config.heleketApiUrlHint') }}</p>
              </div>
              <div>
                <label class="label" for="provider-merchant_uuid">{{ $t('admin.paymentProviders.config.heleketMerchantUuid') }} *</label>
                <input id="provider-merchant_uuid" v-model="(formData.config as any).merchant_uuid" type="text" class="input w-full font-mono" :placeholder="$t('admin.paymentProviders.config.heleketMerchantUuid')" />
              </div>
              <div>
                <label class="label" for="provider-api_key">{{ $t('admin.paymentProviders.config.heleketApiKey') }} *</label>
                <input id="provider-api_key" v-model="(formData.config as any).api_key" type="password" class="input w-full font-mono" :placeholder="getSecretPlaceholder('api_key', $t('admin.paymentProviders.config.heleketApiKey'))" />
                <p class="text-xs text-themed-muted mt-1">{{ getSecretHint('api_key', '') }}</p>
              </div>
              <div>
                <label class="label" for="provider-currency">{{ $t('admin.paymentProviders.config.heleketInvoiceCurrency') }}</label>
                <input id="provider-currency" v-model="(formData.config as any).currency" type="text" class="input w-full uppercase" placeholder="CNY" />
                <p class="text-xs text-themed-muted mt-1">{{ $t('admin.paymentProviders.config.heleketCurrencyHint') }}</p>
              </div>
              <div>
                <label class="label" for="provider-lifetime">{{ $t('admin.paymentProviders.config.heleketLifetime') }}</label>
                <input id="provider-lifetime" v-model.number="(formData.config as any).lifetime" type="number" class="input w-full" min="300" max="43200" step="1" placeholder="3600" />
                <p class="text-xs text-themed-muted mt-1">{{ $t('admin.paymentProviders.config.heleketLifetimeHint') }}</p>
              </div>
            </template>

            <!-- Antom Hosted Checkout 配置 -->
            <template v-else-if="formData.type === 'antom'">
              <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
                <div>
                  <label class="label" for="provider-environment">{{ $t('admin.paymentProviders.config.antomEnvironment') }} *</label>
                  <select id="provider-environment" v-model="(formData.config as any).environment" class="input w-full">
                    <option value="sandbox">{{ $t('admin.paymentProviders.config.antomSandbox') }}</option>
                    <option value="production">{{ $t('admin.paymentProviders.config.antomProduction') }}</option>
                  </select>
                </div>
                <div>
                  <label class="label" for="provider-apiurl">{{ $t('admin.paymentProviders.config.antomEndpoint') }} *</label>
                  <select id="provider-apiurl" v-model="(formData.config as any).apiurl" class="input w-full">
                    <option value="https://open-sea-global.alipay.com">{{ t('cardCenter.asia') }}</option>
                    <option value="https://open-na-global.alipay.com">{{ t('cardCenter.northAmerica') }}</option>
                    <option value="https://open.antglobal-us.com">{{ t('cardCenter.usMerchant') }}</option>
                    <option value="https://open-de-global.alipay.com">{{ t('cardCenter.europe') }}</option>
                  </select>
                </div>
              </div>
              <p class="text-xs text-themed-muted">{{ $t('admin.paymentProviders.config.antomEnvironmentHint') }}</p>

              <div>
                <label class="label" for="provider-clientId">{{ t('cardCenter.clientId') }} *</label>
                <input id="provider-clientId" v-model="(formData.config as any).clientId" type="text" class="input w-full font-mono" placeholder="SANDBOX_..." />
              </div>
              <div>
                <label class="label" for="provider-antom_public_key">{{ $t('admin.paymentProviders.config.antomPublicKey') }} *</label>
                <textarea id="provider-antom_public_key" v-model="(formData.config as any).antom_public_key" class="input h-28 w-full resize-none font-mono text-xs" :placeholder="$t('admin.paymentProviders.config.antomPublicKeyPlaceholder')"></textarea>
                <p class="mt-1 text-xs text-themed-muted">{{ $t('admin.paymentProviders.config.antomPublicKeyHint') }}</p>
              </div>
              <div>
                <label class="label" for="provider-merchant_private_key">{{ $t('admin.paymentProviders.config.merchantPrivateKey') }} *</label>
                <textarea id="provider-merchant_private_key" v-model="(formData.config as any).merchant_private_key" class="input h-28 w-full resize-none font-mono text-xs" :placeholder="getSecretPlaceholder('merchant_private_key', $t('admin.paymentProviders.config.merchantPrivateKeyPlaceholder'))"></textarea>
                <p class="mt-1 text-xs text-themed-muted">{{ getSecretHint('merchant_private_key', $t('admin.paymentProviders.config.antomPrivateKeyHint')) }}</p>
              </div>

              <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
                <div>
                  <label class="label" for="provider-currency">{{ $t('admin.paymentProviders.config.antomCurrency') }} *</label>
                  <input id="provider-currency" v-model="(formData.config as any).currency" type="text" class="input w-full uppercase" placeholder="USD" maxlength="3" />
                </div>
                <div>
                  <label class="label" for="provider-currencyRate">{{ $t('admin.paymentProviders.config.antomCurrencyRate') }} *</label>
                  <input id="provider-currencyRate" v-model.number="(formData.config as any).currencyRate" type="number" class="input w-full" min="0.000001" step="0.000001" />
                </div>
                <div>
                  <label class="label" for="provider-currencyExponent">{{ $t('admin.paymentProviders.config.antomCurrencyExponent') }} *</label>
                  <input id="provider-currencyExponent" v-model.number="(formData.config as any).currencyExponent" type="number" class="input w-full" min="0" max="3" step="1" />
                </div>
              </div>
              <p class="text-xs text-themed-muted">{{ $t('admin.paymentProviders.config.antomCurrencyHint') }}</p>

              <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
                <div>
                  <label class="label" for="provider-merchantRegion">{{ $t('admin.paymentProviders.config.antomMerchantRegion') }}</label>
                  <input id="provider-merchantRegion" v-model="(formData.config as any).merchantRegion" type="text" class="input w-full uppercase" placeholder="SG" maxlength="2" />
                </div>
                <div>
                  <label class="label" for="provider-settlementCurrency">{{ $t('admin.paymentProviders.config.antomSettlementCurrency') }}</label>
                  <input id="provider-settlementCurrency" v-model="(formData.config as any).settlementCurrency" type="text" class="input w-full uppercase" placeholder="USD" maxlength="3" />
                </div>
                <div>
                  <label class="label" for="provider-keyVersion">{{ t('cardCenter.keyVersion') }}</label>
                  <input id="provider-keyVersion" v-model.number="(formData.config as any).keyVersion" type="number" class="input w-full" min="0" max="999" step="1" />
                </div>
                <div>
                  <label class="label" for="provider-sessionExpiryMinutes">{{ $t('admin.paymentProviders.config.antomSessionExpiry') }}</label>
                  <input id="provider-sessionExpiryMinutes" v-model.number="(formData.config as any).sessionExpiryMinutes" type="number" class="input w-full" min="5" max="60" step="1" />
                </div>
              </div>
              <div class="rounded-lg bg-themed-secondary px-3 py-2 text-xs text-themed-muted">
                {{ $t('admin.paymentProviders.config.antomCallbackHint') }}
              </div>
            </template>
            
            <!-- Stripe 配置 -->
            <template v-else-if="formData.type === 'stripe'">
              <div>
                <label class="label" for="provider-publishable_key">{{ t('cardCenter.publishableKey') }} *</label>
                <input id="provider-publishable_key" v-model="(formData.config as any).publishable_key" type="text" class="input w-full" placeholder="pk_live_..." />
              </div>
              <div>
                <label class="label" for="provider-secret_key">{{ t('cardCenter.secretKey') }} *</label>
                <input id="provider-secret_key" v-model="(formData.config as any).secret_key" type="password" class="input w-full" :placeholder="getSecretPlaceholder('secret_key', 'sk_live_...')" />
              </div>
              <div>
                <label class="label" for="provider-webhook_secret">{{ t('cardCenter.webhookSecret') }}</label>
                <input id="provider-webhook_secret" v-model="(formData.config as any).webhook_secret" type="password" class="input w-full" :placeholder="getSecretPlaceholder('webhook_secret', 'whsec_...')" />
              </div>
            </template>
            
            <!-- 支付宝直连配置 -->
            <template v-else-if="formData.type === 'alipay_direct'">
              <div>
                <label class="label" for="provider-app_id">App ID *</label>
                <input id="provider-app_id" v-model="(formData.config as any).app_id" type="text" class="input w-full" />
              </div>
              <div>
                <label class="label" for="provider-private_key">{{ t('cardCenter.privateKey') }} *</label>
                <textarea id="provider-private_key" v-model="(formData.config as any).private_key" :placeholder="getSecretPlaceholder('private_key', '')" class="input w-full h-24 resize-none font-mono text-xs"></textarea>
              </div>
              <div>
                <label class="label" for="provider-public_key">{{ t('cardCenter.publicKey') }} *</label>
                <textarea id="provider-public_key" v-model="(formData.config as any).public_key" class="input w-full h-24 resize-none font-mono text-xs"></textarea>
              </div>
            </template>
            
            <!-- 微信直连配置 -->
            <template v-else-if="formData.type === 'wechat_direct'">
              <div class="grid grid-cols-2 gap-4">
                <div>
                  <label class="label" for="provider-app_id">App ID *</label>
                  <input id="provider-app_id" v-model="(formData.config as any).app_id" type="text" class="input w-full" />
                </div>
                <div>
                  <label class="label" for="provider-mch_id">{{ t('cardCenter.merchantId') }} *</label>
                  <input id="provider-mch_id" v-model="(formData.config as any).mch_id" type="text" class="input w-full" />
                </div>
              </div>
              <div>
                <label class="label" for="provider-api_key">{{ t('cardCenter.apiKey') }} *</label>
                <input id="provider-api_key" v-model="(formData.config as any).api_key" type="password" class="input w-full" :placeholder="getSecretPlaceholder('api_key', '')" />
              </div>
            </template>
            
            <!-- 人工充值配置 -->
            <template v-else-if="formData.type === 'manual'">
              <div>
                <label class="label" for="provider-instructions">{{ $t('admin.paymentProviders.config.instructions') }}</label>
                <textarea id="provider-instructions" v-model="(formData.config as any).instructions" class="input w-full h-24 resize-none" :placeholder="$t('admin.paymentProviders.config.instructionsPlaceholder')"></textarea>
              </div>
            </template>
            
            <div class="grid grid-cols-2 gap-4">
              <div>
                <label class="label" for="provider-minAmount">{{ $t('admin.paymentProviders.minAmount') }}</label>
                <input id="provider-minAmount" v-model.number="formData.minAmount" type="number" class="input w-full font-mono tabular-nums" min="0" step="0.01" />
              </div>
              <div>
                <label class="label" for="provider-maxAmount">{{ $t('admin.paymentProviders.maxAmount') }}</label>
                <input id="provider-maxAmount" v-model.number="formData.maxAmount" type="number" class="input w-full font-mono tabular-nums" min="0" step="0.01" :placeholder="$t('common.unlimited')" />
              </div>
            </div>
            
            <div v-if="formData.type !== 'yipay'" class="grid grid-cols-2 gap-4">
              <div>
                <label class="label" for="provider-feeRate">{{ $t('admin.paymentProviders.feeRate') }} (%)</label>
                <input id="provider-feeRate" v-model.number="formData.feeRate" type="number" class="input w-full font-mono tabular-nums" min="0" max="100" step="0.01" />
              </div>
              <div>
                <label class="label" for="provider-feeFixed">{{ $t('admin.paymentProviders.feeFixed') }}</label>
                <input id="provider-feeFixed" v-model.number="formData.feeFixed" type="number" class="input w-full font-mono tabular-nums" min="0" step="0.01" />
              </div>
            </div>
            <div v-else class="rounded-lg bg-themed-secondary px-3 py-2 text-xs text-themed-muted">
              {{ $t('admin.paymentProviders.config.yipayFeeFieldHint') }}
            </div>
            
            <div>
              <label class="label" for="provider-sortOrder">{{ $t('admin.paymentProviders.sortOrder') }}</label>
              <input id="provider-sortOrder" v-model.number="formData.sortOrder" type="number" class="input w-full font-mono tabular-nums" min="0" />
            </div>
          </div>
          
          <div class="modal-footer">
            <button class="btn btn-ghost" :disabled="modalLoading" @click="closeProviderModal">{{ $t('common.cancel') }}</button>
            <button class="btn btn-primary" :disabled="modalLoading" @click="saveProvider">
              {{ modalLoading ? $t('common.saving') : $t('common.save') }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>

    <!-- 删除确认弹窗 -->
    <Teleport to="body">
      <div v-if="showDeleteModal" class="modal-overlay" @click.self="closeDeleteModal">
        <div v-dialog-focus class="modal-content max-w-sm" aria-labelledby="provider-delete-title" aria-describedby="provider-delete-warning" @keydown.esc.stop="closeDeleteModal">
          <div class="modal-header">
            <h3 id="provider-delete-title" class="modal-title text-rose-600 dark:text-rose-400">{{ $t('admin.paymentProviders.deleteConfirm') }}</h3>
          </div>
          <div class="modal-body">
            <p id="provider-delete-warning" class="text-themed-secondary">
              {{ $t('admin.paymentProviders.deleteWarning', { name: deleteTarget?.name }) }}
            </p>
          </div>
          <div class="modal-footer">
            <button class="btn btn-ghost" :disabled="deleteLoading" @click="closeDeleteModal">{{ $t('common.cancel') }}</button>
            <button class="btn btn-error" :disabled="deleteLoading" @click="deleteProvider">
              {{ deleteLoading ? $t('common.deleting') : $t('common.delete') }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>

<style scoped>
.pp-reveal {
  animation: pp-rise 0.5s cubic-bezier(0.2, 0.7, 0.2, 1) both;
}
.pp-reveal:nth-child(2) { animation-delay: 0.04s; }
.pp-reveal:nth-child(3) { animation-delay: 0.08s; }
.pp-reveal:nth-child(4) { animation-delay: 0.12s; }
.pp-reveal:nth-child(5) { animation-delay: 0.16s; }
.pp-reveal:nth-child(n + 6) { animation-delay: 0.2s; }

@keyframes pp-rise {
  from { opacity: 0; transform: translateY(10px); }
  to { opacity: 1; transform: none; }
}

@media (prefers-reduced-motion: reduce) {
  .pp-reveal {
    animation: none;
  }
  .animate-fade-in,
  .animate-fade-in *,
  .animate-fade-in *::before,
  .animate-fade-in *::after {
    animation-duration: 0.001ms !important;
    transition-duration: 0.001ms !important;
  }
}
</style>
