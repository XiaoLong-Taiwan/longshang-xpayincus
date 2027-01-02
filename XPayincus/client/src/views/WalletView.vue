<script setup lang="ts">
import { ref, onMounted, computed, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter, useRoute } from 'vue-router'
import { statusClass } from '@/utils/orderStatus'
import BillingAmount from '@/components/BillingAmount.vue'
import BillingTabs from '@/components/BillingTabs.vue'
import RechargeReceipt from '@/components/RechargeReceipt.vue'
import ListPagination from '@/components/ListPagination.vue'
import ManualPaymentModal from '@/components/ManualPaymentModal.vue'
import RechargeOrderActions from '@/components/RechargeOrderActions.vue'
import { useRechargePayment, isOrderExpired } from '@/composables/useRechargePayment'
import { formatMoney as formatCurrencyAmount, formatDate as formatDateTime } from '@/utils/formatters'
import RenewalForecast from '@/components/RenewalForecast.vue'
import { readPurchaseDraft } from '@/utils/purchaseDraft'
import { useAuthStore } from '@/stores/auth'
import { instanceCreatePath } from '@/utils/app-paths'
import api from '@/api'
import { useToast } from '@/stores/toast'
import { useConfigStore } from '@/stores/config'
import TermsOfServiceModal from '@/components/TermsOfServiceModal.vue'
import { freeSiteCopy } from '@/utils/freeSiteFun'
import { instanceDetailPath, walletPath } from '@/utils/app-paths'
import { useReveal } from '@/composables/useReveal'
import { Activity, ArrowRight, ChartColumn, CreditCard, History, Share2, Wallet } from 'lucide-vue-next'

const revealRoot = ref<HTMLElement | null>(null)
useReveal(revealRoot)

const { t, locale } = useI18n()
const toast = useToast()
const router = useRouter()
const route = useRoute()
const purchaseUser = useAuthStore()
const purchaseDraft = computed(() => purchaseUser.user ? readPurchaseDraft(purchaseUser.user.id) : null)
const configStore = useConfigStore()

type WalletTab = 'balance' | 'logs' | 'records' | 'aff'
type MetricTone = 'slate' | 'emerald' | 'rose' | 'amber' | 'blue' | 'violet'

interface WalletMetric {
  label: string
  value: string
  tone: MetricTone
}

// 当前 TAB
const activeTab = ref<WalletTab>('balance')
const walletTabs = computed((): Array<{ key: WalletTab; label: string }> => [
  { key: 'balance', label: configStore.freeSiteMode ? freeSiteCopy.walletBalanceTab : t('wallet.tabs.balance') },
  { key: 'logs', label: configStore.freeSiteMode ? freeSiteCopy.walletLogsTab : t('wallet.tabs.logs') },
  ...(
    configStore.freeSiteMode
      ? []
      : [
          { key: 'records' as WalletTab, label: t('wallet.tabs.records') },
          { key: 'aff' as WalletTab, label: t('aff.title') }
        ]
  )
])

// 余额数据
const balance = ref({
  balance: 0,
  totalRecharge: 0,
  totalConsume: 0,
  destroyedValue: 0
})
const loading = ref(true)
const balanceError = ref(false)
const balanceChecked = ref<number>()

// 余额日志
const logs = ref<any[]>([])
const logsLoading = ref(false)
const logsPage = ref(1)
const logsPageSize = ref(10)
const logsTotal = ref(0)
const showLotteryGiftOnly = ref(false) // 抽奖赠送筛选：false=排除抽奖赠送, true=仅显示抽奖赠送

// 充值弹窗
const showRechargeModal = ref(false)
const rechargeLoading = ref(false)
const providersLoading = ref(false)
const providers = ref<any[]>([])
const selectedProvider = ref<number | null>(null)
const rechargeAmount = ref(10)
// 新增：支付方式选择
const selectedPaymentMethod = ref<string>('')
// 服务条款勾选
const agreedToTerms = ref(false)
const showTermsModal = ref(false)
// 无退款确认
const agreedToNoRefund = ref(false)
const agreedToRechargeNotice = ref(false)
const providersError = ref(false)
let providersLoadSeq = 0

// 充值记录
const rechargeRecords = ref<any[]>([])
const recordsLoading = ref(false)
const recordsPage = ref(1)
const recordsPageSize = ref(10)
const recordsTotal = ref(0)

const recordsError = ref(false)
let recordsSequence = 0
let balanceSequence = 0
const payment = useRechargePayment(async () => {
  await Promise.all([loadBalance(), loadRecords()])
})

// AFF 推荐计划数据
interface AffStatus {
  activated: boolean
  totalEarnings: number
  totalConverted: number
  currentBalance: number
  totalCodes: number
  totalUsed: number
}
interface AffCode {
  id: number
  code: string
  packagePlanId: number | null
  planName: string | null
  packageName: string | null
  price: number | null
  discountRate: number
  commissionRate: number
  usedCount: number
  totalEarnings: number
  createdAt: string
  isGlobal: boolean
}
interface AffPlan {
  id: number
  name: string
  packageName: string
  price: string
  hasCode: boolean
}
interface AffLog {
  id: number
  type: string
  amount: number
  originalAmount: number | null
  balanceBefore: number
  balanceAfter: number
  instanceId: number | null
  affCodeId: number | null
  affCode: string | null
  remark: string | null
  createdAt: string
}
interface AffWithdrawal {
  id: number
  amount: number
  status: string
  rejectReason: string | null
  createdAt: string
  reviewedAt: string | null
}

const affStatus = ref<AffStatus | null>(null)
const affCodes = ref<AffCode[]>([])
const affPlans = ref<AffPlan[]>([])
const affLogs = ref<AffLog[]>([])
const affWithdrawals = ref<AffWithdrawal[]>([])
const affLoading = ref(false)
const affCodesLoading = ref(false)
const affPlansLoading = ref(false)
const affLogsLoading = ref(false)
const affWithdrawalsLoading = ref(false)
const affLogsPage = ref(1)
const affLogsPageSize = ref(10)
const affLogsTotal = ref(0)
const affWithdrawalsPage = ref(1)
const affWithdrawalsPageSize = ref(10)
const affWithdrawalsTotal = ref(0)

// 创建优惠码弹窗
const showCreateCodeModal = ref(false)
const createCodeLoading = ref(false)
const selectedPlanId = ref<number | null>(null)

// 删除优惠码
const deleteCodeLoading = ref<number | null>(null)

// 转化申请弹窗
const showConvertModal = ref(false)
const convertLoading = ref(false)
const convertAmount = ref<number>(0)

// AFF 榜单弹窗
interface LeaderboardEntry {
  rank: number
  username: string
  totalEarnings: number
  isCurrentUser: boolean
}
const showLeaderboardModal = ref(false)
const leaderboardLoading = ref(false)
const leaderboard = ref<LeaderboardEntry[]>([])

onMounted(async () => {
  await configStore.loadPublicConfig()
  loadBalance()
  
  const callbackOrder = route.query.recharge === 'success' ? route.query.out_trade_no : undefined
  const returning = !configStore.freeSiteMode && (route.query.recharge === 'success' || !!window.history.state?.checkoutOrderNo)
  if (route.query.recharge === 'success') await router.replace({ path: walletPath() })
  if (returning) {
    switchTab('records', false)
    await router.replace({ path: walletPath(), query: { tab: 'records' } })
    await payment.resume(callbackOrder)
  } else {
    restoreWalletTab()
  }
})

function restoreWalletTab() {
  const tab = walletTabs.value.find(item => item.key === route.query.tab)?.key || 'balance'
  if (tab !== activeTab.value) switchTab(tab, false)
}
watch(() => route.query.tab, restoreWalletTab)

async function copyTransaction(value: string) {
  try {
    await navigator.clipboard.writeText(value)
    toast.success(t('common.copied'))
  } catch {
    toast.error(t('common.copyFailed'))
  }
}

async function loadBalance() {
  const seq = ++balanceSequence
  loading.value = true
  try {
    const res = await api.billing.getUserBalance()
    if (seq !== balanceSequence) return
    balanceError.value = false
    balanceChecked.value = Date.now()
    balance.value = {
      ...balance.value,
      ...res.balance
    }
  } catch {
    if (seq === balanceSequence) balanceError.value = true
  } finally {
    if (seq === balanceSequence) loading.value = false
  }
}

async function loadLogs() {
  logsLoading.value = true
  try {
    const res = await api.billing.getBalanceLogs({
      page: logsPage.value,
      pageSize: logsPageSize.value,
      lotteryGift: showLotteryGiftOnly.value ? 'only' : 'exclude'
    })
    logs.value = res.records || []
    logsTotal.value = res.total
  } catch (err: any) {
    toast.error(t('wallet.loadLogsFailed') + ': ' + err.message)
  } finally {
    logsLoading.value = false
  }
}

function resetRechargeProviderSelection() {
  providers.value = []
  selectedProvider.value = null
  selectedPaymentMethod.value = ''
}

async function loadProviders() {
  const loadSeq = ++providersLoadSeq
  providersLoading.value = true
  providersError.value = false
  resetRechargeProviderSelection()
  try {
    const res = await api.billing.getPaymentProviders()
    if (loadSeq !== providersLoadSeq) return

    providers.value = res.providers || []
    if (providers.value.length > 0) {
      selectedProvider.value = providers.value[0].id
      // 自动选中第一个支付方式
      updateDefaultPaymentMethod(providers.value[0])
    }
  } catch (err: any) {
    if (loadSeq === providersLoadSeq) {
      providersError.value = true
      toast.error(t('wallet.loadProvidersFailed') + ': ' + err.message)
    }
  } finally {
    if (loadSeq === providersLoadSeq) {
      providersLoading.value = false
    }
  }
}

// 更新默认支付方式
function updateDefaultPaymentMethod(provider: any) {
  if (provider?.type === 'heleket') {
    selectedPaymentMethod.value = ''
  } else if (provider && provider.methods && provider.methods.length > 0) {
    selectedPaymentMethod.value = provider.methods[0]
  } else {
    selectedPaymentMethod.value = ''
  }
}

// 监听支付渠道变化，自动更新默认支付方式
watch(selectedProvider, (newProviderId) => {
  if (newProviderId) {
    const provider = providers.value.find(p => p.id === newProviderId)
    updateDefaultPaymentMethod(provider)
  }
})

async function loadRecords() {
  const seq = ++recordsSequence
  recordsLoading.value = true
  recordsError.value = false
  try {
    const res = await api.billing.getRechargeOrders({
      page: recordsPage.value,
      pageSize: recordsPageSize.value
    })
    if (seq !== recordsSequence) return
    rechargeRecords.value = res.records
    recordsTotal.value = res.total
  } catch {
    if (seq === recordsSequence) recordsError.value = true
  } finally {
    if (seq === recordsSequence) recordsLoading.value = false
  }
}

function goRecordsPage(page: number) {
  recordsPage.value = page
  void loadRecords()
}

function switchTab(tab: WalletTab, sync = true) {
  if (configStore.freeSiteMode && (tab === 'records' || tab === 'aff')) {
    activeTab.value = 'balance'
    return
  }

  activeTab.value = tab
  if (sync && tab !== (route.query.tab || 'balance')) {
    void router.push({ path: walletPath(), query: tab === 'balance' ? {} : { tab } })
  }
  if (tab === 'logs' && logs.value.length === 0) {
    loadLogs()
  } else if (tab === 'records' && rechargeRecords.value.length === 0) {
    loadRecords()
  } else if (tab === 'aff' && affStatus.value === null) {
    loadAffStatus()
  }
}

function openRechargeModal() {
  if (configStore.freeSiteMode) return
  if (!rechargeAmount.value || rechargeAmount.value <= 0) rechargeAmount.value = 10
  agreedToTerms.value = false
  agreedToNoRefund.value = false
  agreedToRechargeNotice.value = false
  loadProviders()
  showRechargeModal.value = true
}

async function createRechargeOrder() {
  if (configStore.freeSiteMode) return

  if (providersLoading.value) {
    toast.info(t('common.loading'))
    return
  }
  if (!selectedProvider.value) {
    toast.error(t('wallet.selectProvider'))
    return
  }
  if (rechargeAmount.value <= 0) {
    toast.error(t('wallet.invalidAmount'))
    return
  }

  rechargeLoading.value = true
  try {
    // 获取选中的支付方式
    const provider = providers.value.find(p => p.id === selectedProvider.value)
    let paymentMethod = ''
    if (provider && provider.type !== 'heleket' && provider.methods && provider.methods.length > 0) {
      // 如果用户选择了特定支付方式，使用该方式；否则使用默认第一个
      paymentMethod = selectedPaymentMethod.value || provider.methods[0]
    }
    
    const res = await api.billing.createRechargeOrder(selectedProvider.value, rechargeAmount.value, paymentMethod)
    
    showRechargeModal.value = false
    payment.presentPayment(res, res.provider.name)
    if (res.manualPayment?.instructions) toast.success(t('wallet.manualPaymentCreated'))
    recordsPage.value = 1
    await loadRecords()
  } catch (err: any) {
    toast.error(t('wallet.createOrderFailed') + ': ' + err.message)
  } finally {
    rechargeLoading.value = false
  }
}

function formatMoney(amount: number | null | undefined): string {
  const formatted = formatCurrencyAmount(amount, locale.value)
  return formatted === '-' ? '—' : `¥${formatted}`
}

function formatDate(dateStr: string): string {
  return formatDateTime(dateStr, locale.value)
}

function getLogTypeName(type: string): string {
  const map: Record<string, string> = {
    recharge: t('wallet.logTypes.recharge'),
    consume: t('wallet.logTypes.consume'),
    refund: t('wallet.logTypes.refund'),
    admin_adjust: t('wallet.logTypes.adminAdjust'),
    gift: t('wallet.logTypes.gift'),
    transfer_fee: t('wallet.logTypes.transferFee'),
    transfer_refund: t('wallet.logTypes.transferRefund'),
    hosting_withdraw: t('wallet.logTypes.hostingWithdraw'),
    hosting_deduction: t('wallet.logTypes.hostingDeduction'),
    invite_generate: t('orderCenter.invite')
  }
  return map[type] || type
}

function getPaymentMethodName(method: string): string {
  const map: Record<string, string> = {
    alipay: t('wallet.paymentMethods.alipay'),
    wxpay: t('wallet.paymentMethods.wxpay'),
    qqpay: t('wallet.paymentMethods.qqpay'),
    bank: t('wallet.paymentMethods.bank'),
    jdpay: t('wallet.paymentMethods.jdpay'),
  }
  if (map[method]) {
    return map[method]
  }

  const normalized = method.trim()
  const matched = normalized.match(/^([A-Za-z0-9._-]+)\s*(?:[@:/]\s*([A-Za-z0-9._-]+))?$/)
  if (!matched) {
    return normalized || method
  }

  const currency = matched[1]?.toUpperCase() || normalized
  const network = matched[2]?.toUpperCase()
  return network ? `${currency} (${network})` : currency
}

function getRechargeMethodDisplay(rec: any): string {
  if (rec.actualPaymentMethod) {
    return getPaymentMethodName(rec.actualPaymentMethod)
  }
  if (rec.paymentMethod) {
    return getPaymentMethodName(rec.paymentMethod)
  }
  return ''
}

function getRechargeCreditLabelKey(status: string): string {
  return status === 'completed' ? 'wallet.actualAmount' : 'wallet.estimatedAmount'
}

function getRechargeGatewayStatusText(rec: any): string {
  return rec.status === 'pending' && rec.gatewayStatusDescription ? rec.gatewayStatusDescription : ''
}

const metricColors: Record<MetricTone, string> = {
  slate: 'text-themed-muted',
  emerald: 'text-[var(--success)]',
  rose: 'text-[var(--destructive)]',
  amber: 'text-[var(--warning)]',
  blue: 'text-[var(--info)]',
  violet: 'text-[var(--primary)]'
}

function getTagClass(tone: MetricTone): string {
  return 'wallet-tag ' + metricColors[tone]
}

function getAmountValueClass(amount: number): string {
  return amount >= 0 ? 'text-[var(--success)]' : 'text-themed'
}

function getLogTypeTagClass(type: string): string {
  const map: Record<string, MetricTone> = {
    recharge: 'emerald',
    refund: 'blue',
    admin_adjust: 'blue',
    gift: 'violet',
    transfer_refund: 'blue',
    consume: 'rose',
    transfer_fee: 'slate',
    hosting_withdraw: 'slate',
    hosting_deduction: 'rose',
    invite_generate: 'violet'
  }

  return getTagClass(map[type] || 'slate')
}

function getAffLogTypeTagClass(type: string): string {
  const map: Record<string, MetricTone> = {
    new_purchase: 'emerald',
    renew: 'blue',
    convert: 'violet'
  }

  return getTagClass(map[type] || 'slate')
}

function getWithdrawalStatusTagClass(status: string): string {
  const map: Record<string, MetricTone> = {
    pending: 'amber',
    approved: 'emerald',
    rejected: 'rose'
  }

  return getTagClass(map[status] || 'slate')
}

const logsTotalPages = computed(() => Math.ceil(logsTotal.value / logsPageSize.value))
const selectedProviderInfo = computed(() => providers.value.find(p => p.id === selectedProvider.value))
function getSelectedPaymentMethodForProvider(provider: any): string {
  if (!provider || provider.type === 'heleket') return ''
  if (!provider.methods || provider.methods.length === 0) return ''
  return selectedPaymentMethod.value || provider.methods[0]
}

function getProviderFeeConfig(provider: any, method?: string): { feeRate: number; feeFixed: number } {
  const methodFee = provider?.type === 'yipay' && method && provider?.methodFees ? provider.methodFees[method] : null
  if (methodFee) {
    return {
      feeRate: Number(methodFee.feeRate || 0),
      feeFixed: Number(methodFee.feeFixed || 0)
    }
  }

  return {
    feeRate: Number(provider?.feeRate || 0),
    feeFixed: Number(provider?.feeFixed || 0)
  }
}

const selectedFeeConfig = computed(() => {
  const provider = selectedProviderInfo.value
  return getProviderFeeConfig(provider, getSelectedPaymentMethodForProvider(provider))
})

const selectedRechargeFee = computed(() => {
  const amount = Number(rechargeAmount.value || 0)
  const feeRate = selectedFeeConfig.value.feeRate
  const feeFixed = selectedFeeConfig.value.feeFixed
  return Math.max(0, Math.round((amount * feeRate + feeFixed) * 100) / 100)
})

const selectedFeeIsSurcharge = computed(() => selectedProviderInfo.value?.type === 'yipay')

const selectedPayableAmount = computed(() => {
  const amount = Number(rechargeAmount.value || 0)
  const total = selectedFeeIsSurcharge.value ? amount + selectedRechargeFee.value : amount
  return Math.max(0, Math.round(total * 100) / 100)
})

const selectedCreditAmount = computed(() => {
  const amount = Number(rechargeAmount.value || 0)
  const total = selectedFeeIsSurcharge.value ? amount : amount - selectedRechargeFee.value
  return Math.max(0, Math.round(total * 100) / 100)
})
const affLogsTotalPages = computed(() => Math.ceil(affLogsTotal.value / affLogsPageSize.value))
const affWithdrawalsTotalPages = computed(() => Math.ceil(affWithdrawalsTotal.value / affWithdrawalsPageSize.value))
const logsPositiveAmount = computed(() => logs.value.filter(log => log.amount > 0).reduce((sum, log) => sum + log.amount, 0))
const logsNegativeAmount = computed(() => logs.value.filter(log => log.amount < 0).reduce((sum, log) => sum + Math.abs(log.amount), 0))
const pendingRechargeCount = computed(() => rechargeRecords.value.filter(rec => rec.status === 'pending' && !isOrderExpired(rec.expiredAt)).length)
const completedRechargeCount = computed(() => rechargeRecords.value.filter(rec => rec.status === 'completed').length)
const expiredRechargeCount = computed(() => rechargeRecords.value.filter(rec => rec.status === 'pending' && isOrderExpired(rec.expiredAt)).length)
const affPendingWithdrawalCount = computed(() => affWithdrawals.value.filter(withdrawal => withdrawal.status === 'pending').length)
const logMetrics = computed<WalletMetric[]>(() => [
  { label: configStore.freeSiteMode ? freeSiteCopy.walletTotalRecharge : t('wallet.totalRecharge'), value: formatMoney(logsPositiveAmount.value), tone: 'emerald' },
  { label: configStore.freeSiteMode ? freeSiteCopy.walletTotalConsume : t('wallet.totalConsume'), value: formatMoney(logsNegativeAmount.value), tone: 'rose' }
])
const recordMetrics = computed<WalletMetric[]>(() => [
  { label: t('wallet.status.pending'), value: pendingRechargeCount.value.toLocaleString(), tone: 'amber' },
  { label: t('wallet.status.completed'), value: completedRechargeCount.value.toLocaleString(), tone: 'emerald' },
  { label: t('wallet.orderExpired'), value: expiredRechargeCount.value.toLocaleString(), tone: 'slate' }
])
const affMetrics = computed<WalletMetric[]>(() => {
  if (!affStatus.value) return []
  return [
    { label: t('aff.totalEarnings'), value: formatMoney(affStatus.value.totalEarnings), tone: 'emerald' },
    { label: t('aff.myCodes'), value: affStatus.value.totalCodes.toLocaleString(), tone: 'blue' },
    { label: t('aff.usedCount'), value: affStatus.value.totalUsed.toLocaleString(), tone: 'amber' },
    { label: t('aff.withdrawalStatus.pending'), value: affPendingWithdrawalCount.value.toLocaleString(), tone: 'violet' }
  ]
})

// AFF 加载函数
async function loadAffStatus() {
  affLoading.value = true
  try {
    const res = await api.aff.getStatus()
    affStatus.value = res as AffStatus
    // 如果已激活，加载优惠码列表
    if (affStatus.value?.activated) {
      loadAffCodes()
      loadAffLogs()
      loadAffWithdrawals()
    }
  } catch (err: any) {
    console.error('Failed to load AFF status:', err)
  } finally {
    affLoading.value = false
  }
}

async function loadAffCodes() {
  affCodesLoading.value = true
  try {
    const res = await api.aff.getCodes()
    affCodes.value = (res as any).codes || []
  } catch (err: any) {
    console.error('Failed to load AFF codes:', err)
  } finally {
    affCodesLoading.value = false
  }
}

async function loadAffPlans() {
  affPlansLoading.value = true
  try {
    const res = await api.aff.getAvailablePlans()
    affPlans.value = (res as any).plans || []
  } catch (err: any) {
    console.error('Failed to load AFF plans:', err)
  } finally {
    affPlansLoading.value = false
  }
}

async function loadAffLogs() {
  affLogsLoading.value = true
  try {
    const res = await api.aff.getLogs({
      page: affLogsPage.value,
      pageSize: affLogsPageSize.value
    })
    affLogs.value = (res as any).logs || []
    affLogsTotal.value = (res as any).total || 0
  } catch (err: any) {
    console.error('Failed to load AFF logs:', err)
  } finally {
    affLogsLoading.value = false
  }
}

async function loadAffWithdrawals() {
  affWithdrawalsLoading.value = true
  try {
    const res = await api.aff.getWithdrawals({
      page: affWithdrawalsPage.value,
      pageSize: affWithdrawalsPageSize.value
    })
    affWithdrawals.value = (res as any).withdrawals || []
    affWithdrawalsTotal.value = (res as any).total || 0
  } catch (err: any) {
    console.error('Failed to load AFF withdrawals:', err)
  } finally {
    affWithdrawalsLoading.value = false
  }
}

// 打开创建优惠码弹窗
function openCreateCodeModal() {
  selectedPlanId.value = null
  loadAffPlans()
  showCreateCodeModal.value = true
}

// 创建优惠码
async function createAffCode() {
  if (selectedPlanId.value === null) return
  createCodeLoading.value = true
  try {
    // selectedPlanId = -1 表示全局码
    if (selectedPlanId.value === -1) {
      await api.aff.createCode(undefined)
    } else {
      await api.aff.createCode(selectedPlanId.value)
    }
    toast.success(t('aff.createSuccess'))
    showCreateCodeModal.value = false
    loadAffCodes()
    loadAffPlans() // 刷新全局码状态
  } catch (err: any) {
    toast.error(t('aff.createFailed') + ': ' + err.message)
  } finally {
    createCodeLoading.value = false
  }
}

// 打开转化申请弹窗
function openConvertModal() {
  convertAmount.value = affStatus.value?.currentBalance || 0
  showConvertModal.value = true
}

// 打开 AFF 榜单弹窗
async function openLeaderboardModal() {
  showLeaderboardModal.value = true
  leaderboardLoading.value = true
  try {
    const res = await api.aff.getLeaderboard()
    leaderboard.value = res.leaderboard
  } catch (err: any) {
    toast.error(t('aff.leaderboard.loadFailed') + ': ' + err.message)
  } finally {
    leaderboardLoading.value = false
  }
}

// 获取榜单排名样式（收敛为纯色状态底，去掉渐变奖牌观感）
function getRankStyle(rank: number): string {
  if (rank === 1) return 'bg-amber-100 text-amber-800 dark:bg-amber-500/15 dark:text-amber-300'
  if (rank === 2) return 'bg-gray-100 text-gray-700 dark:bg-gray-500/15 dark:text-gray-300'
  if (rank === 3) return 'bg-orange-100 text-orange-800 dark:bg-orange-500/15 dark:text-orange-300'
  return 'bg-themed-secondary text-themed'
}

// 获取榜单排名标记（去掉奖牌 emoji，用纯数字名次）
function getRankEmoji(rank: number): string {
  if (rank <= 3) return String(rank)
  return ''
}

// 提交转化申请
async function submitConvert() {
  if (convertAmount.value < 0.1) {
    toast.error(t('aff.convertModal.invalidAmount'))
    return
  }
  convertLoading.value = true
  try {
    await api.aff.createConvert(convertAmount.value)
    toast.success(t('aff.convertModal.success'))
    showConvertModal.value = false
    // 刷新 AFF 状态和转化记录
    loadAffStatus()
    loadAffWithdrawals()
    // 刷新账户余额（转化成功后已转入主余额）
    loadBalance()
    // 切换到账户余额标签页，让用户看到更新后的余额
    switchTab('balance')
  } catch (err: any) {
    toast.error(t('aff.convertModal.failed') + ': ' + err.message)
  } finally {
    convertLoading.value = false
  }
}

// AFF 日志类型名称
function getAffLogTypeName(type: string): string {
  const map: Record<string, string> = {
    new_purchase: t('aff.logType.new_purchase'),
    renew: t('aff.logType.renew'),
    convert: t('aff.logType.convert')
  }
  return map[type] || type
}

// AFF 转化状态名称
function getWithdrawalStatusName(status: string): string {
  const map: Record<string, string> = {
    pending: t('aff.withdrawalStatus.pending'),
    approved: t('aff.withdrawalStatus.approved'),
    rejected: t('aff.withdrawalStatus.rejected')
  }
  return map[status] || status
}

// AFF 转化状态样式
// 复制优惠码
async function copyCode(code: string) {
  try {
    await navigator.clipboard.writeText(code)
    toast.success(t('common.copied'))
  } catch {
    toast.error(t('common.copyFailed'))
  }
}

// 删除优惠码
async function deleteAffCode(codeId: number, code: string) {
  if (!confirm(t('aff.deleteCodeConfirm', { code }))) {
    return
  }
  
  deleteCodeLoading.value = codeId
  try {
    await api.aff.deleteCode(codeId)
    toast.success(t('aff.deleteCodeSuccess'))
    loadAffCodes()
  } catch (err: any) {
    toast.error(t('aff.deleteCodeFailed') + ': ' + err.message)
  } finally {
    deleteCodeLoading.value = null
  }
}

// 格式化金额：限制两位小数
function formatAmount() {
  if (rechargeAmount.value) {
    rechargeAmount.value = Math.round(rechargeAmount.value * 100) / 100
  }
}
</script>

<template>
  <div ref="revealRoot" class="wallet-page min-w-0 space-y-5 animate-fade-in">
    <RouterLink v-if="purchaseDraft" :to="{ path: instanceCreatePath(), query: { resume: '1' } }" class="btn btn-secondary">{{ t('operations.resume') }}</RouterLink>
    <RenewalForecast v-if="!configStore.freeSiteMode" />
    <div data-reveal class="page-header flex-col sm:flex-row">
      <div>
        <h1 class="page-title">{{ configStore.freeSiteMode ? freeSiteCopy.walletBalanceTab : $t('wallet.title') }}</h1>
        <p class="page-description">
          {{ configStore.freeSiteMode ? freeSiteCopy.walletDescription : $t('wallet.description') }}
        </p>
      </div>
      <button v-if="!configStore.freeSiteMode" class="btn btn-primary w-full justify-center sm:w-auto" @click="openRechargeModal">
        <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 4v16m8-8H4" />
        </svg>
        {{ $t('wallet.recharge') }}
      </button>
    </div>

    <RechargeReceipt v-if="!configStore.freeSiteMode" :payment="payment" />
    <BillingTabs prefix="wallet" :label="t('wallet.title')" :tabs="walletTabs" :active="activeTab" @select="switchTab" />
    <div v-if="balanceError" role="alert" class="flex flex-wrap items-center gap-2 text-sm">
      {{ t('billingUX.balanceError') }}
      <span v-if="balanceChecked">{{ t('billingUX.lastChecked', { time: formatDateTime(balanceChecked, locale) }) }}</span>
      <button class="btn btn-secondary" :disabled="loading" @click="loadBalance">{{ t('common.retry') }}</button>
    </div>

    <!-- 帳戶餘額 TAB -->
    <div v-show="activeTab === 'balance'" id="wallet-panel-balance" role="tabpanel" tabindex="0" aria-labelledby="wallet-tab-balance" class="wallet-balance-panel space-y-5">
      <div v-if="loading" class="wallet-summary-grid animate-pulse" aria-label="loading">
        <div v-for="i in 3" :key="i" class="wallet-stat-card wallet-stat-card-skeleton"></div>
      </div>
      <div v-else-if="balanceChecked" class="wallet-summary-grid" data-reveal>
        <article class="wallet-stat-card">
          <div class="wallet-stat-icon wallet-stat-icon--emerald" aria-hidden="true"><Wallet :size="17" /></div>
          <div class="min-w-0">
            <p class="wallet-stat-label">{{ configStore.freeSiteMode ? freeSiteCopy.walletCurrentBalance : $t('wallet.currentBalance') }}</p>
            <strong class="wallet-stat-value">{{ formatMoney(balance.balance) }}</strong>
            <span class="wallet-stat-hint">{{ $t('wallet.balanceAfter') }}</span>
          </div>
        </article>
        <article class="wallet-stat-card">
          <div class="wallet-stat-icon wallet-stat-icon--blue" aria-hidden="true"><ChartColumn :size="17" /></div>
          <div class="min-w-0">
            <p class="wallet-stat-label">{{ configStore.freeSiteMode ? freeSiteCopy.walletTotalRecharge : $t('wallet.totalRecharge') }}</p>
            <strong class="wallet-stat-value">{{ formatMoney(balance.totalRecharge) }}</strong>
            <span class="wallet-stat-hint">{{ $t('wallet.actualAmount') }}</span>
          </div>
        </article>
        <article class="wallet-stat-card">
          <div class="wallet-stat-icon wallet-stat-icon--violet" aria-hidden="true"><Activity :size="17" /></div>
          <div class="min-w-0">
            <p class="wallet-stat-label">{{ configStore.freeSiteMode ? freeSiteCopy.walletTotalConsume : $t('wallet.totalConsume') }}</p>
            <strong class="wallet-stat-value">{{ formatMoney(balance.totalConsume) }}</strong>
            <span class="wallet-stat-hint">{{ $t('wallet.totalDestroyedValue') }} · {{ formatMoney(balance.destroyedValue) }}</span>
          </div>
        </article>
      </div>

      <section v-if="!configStore.freeSiteMode" class="wallet-recharge-card" data-reveal>
        <header class="wallet-card-heading">
          <div class="flex min-w-0 items-center gap-3">
            <div class="wallet-heading-icon wallet-heading-icon--emerald" aria-hidden="true"><Wallet :size="18" /></div>
            <div class="min-w-0">
              <h2 class="wallet-card-title">{{ $t('wallet.recharge') }}</h2>
              <p class="wallet-card-subtitle">{{ $t('wallet.description') }}</p>
            </div>
          </div>
          <button class="btn btn-secondary shrink-0" type="button" @click="switchTab('records')">
            <History :size="15" aria-hidden="true" />
            {{ $t('wallet.tabs.records') }}
          </button>
        </header>

        <div class="wallet-recharge-body">
          <div class="wallet-section-label">{{ $t('wallet.amountLabel') }}</div>
          <div class="wallet-amount-grid">
            <button
              v-for="amount in [10, 50, 100, 200]"
              :key="amount"
              type="button"
              class="wallet-amount-option"
              :aria-pressed="rechargeAmount === amount"
              @click="rechargeAmount = amount"
            >
              <strong>¥{{ amount.toLocaleString() }}</strong>
              <span>{{ $t('wallet.payableAmount') }} ¥{{ amount.toLocaleString() }}</span>
            </button>
          </div>

          <div class="wallet-custom-amount">
            <label for="wallet-inline-recharge-amount" class="wallet-section-label">{{ $t('wallet.amountLabel') }}</label>
            <div class="wallet-custom-amount-row">
              <div class="relative min-w-0 flex-1">
                <span class="absolute left-3 top-1/2 -translate-y-1/2 font-medium text-themed-muted">¥</span>
                <input
                  id="wallet-inline-recharge-amount"
                  v-model.number="rechargeAmount"
                  type="number"
                  min="1"
                  step="0.01"
                  class="input w-full pl-8 font-mono tabular-nums"
                  @blur="formatAmount"
                />
              </div>
              <div class="wallet-payable-amount">
                <span>{{ $t('wallet.payableAmount') }}</span>
                <strong>{{ formatMoney(rechargeAmount) }}</strong>
              </div>
            </div>
          </div>

          <div class="wallet-payment-callout">
            <div class="flex min-w-0 items-center gap-3">
              <div class="wallet-inline-icon wallet-inline-icon--blue" aria-hidden="true"><CreditCard :size="17" /></div>
              <div class="min-w-0">
                <p class="font-semibold text-themed">{{ $t('wallet.paymentMethod') }}</p>
                <p class="mt-0.5 text-xs text-themed-muted">{{ $t('wallet.paymentMethodType') }}</p>
              </div>
            </div>
            <button class="btn btn-primary shrink-0" type="button" @click="openRechargeModal">
              {{ $t('wallet.pay') }}
              <ArrowRight :size="15" aria-hidden="true" />
            </button>
          </div>
        </div>
      </section>

      <section v-if="!configStore.freeSiteMode" class="wallet-referral-card" data-reveal>
        <div class="wallet-inline-icon wallet-inline-icon--amber" aria-hidden="true"><Share2 :size="17" /></div>
        <div class="min-w-0 flex-1">
          <h2 class="wallet-referral-title">{{ $t('aff.title') }}</h2>
          <p class="wallet-referral-description">{{ $t('aff.balanceHint') }}</p>
        </div>
        <button class="btn btn-secondary shrink-0" type="button" @click="switchTab('aff')">
          {{ $t('common.details') }}
          <ArrowRight :size="15" aria-hidden="true" />
        </button>
      </section>
    </div>

    <!-- 余额明细 TAB -->
    <div v-show="activeTab === 'logs'" id="wallet-panel-logs" role="tabpanel" tabindex="0" aria-labelledby="wallet-tab-logs" class="space-y-6">
      <div class="card min-w-0 p-4 sm:p-6">
        <div class="flex flex-col gap-6">
          <div class="flex flex-col gap-6 sm:flex-row sm:items-start sm:justify-between">
            <div>
              <div class="text-sm font-medium text-themed-muted">
                {{ configStore.freeSiteMode ? freeSiteCopy.walletLogsTab : $t('wallet.tabs.logs') }}
              </div>
              <div class="mt-2 text-3xl font-semibold tracking-tight text-themed tabular-nums sm:text-4xl">
                {{ logsTotal.toLocaleString() }}
              </div>
              <div class="mt-2 text-sm text-themed-muted">
                {{ $t('common.total') }} {{ logsTotal }} {{ $t('common.items') }}
              </div>
            </div>

            <button
              class="btn-secondary wallet-option"
              :aria-pressed="showLotteryGiftOnly"
              @click="showLotteryGiftOnly = !showLotteryGiftOnly; logsPage = 1; loadLogs()"
            >
              <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 8c-1.657 0-3 .895-3 2s1.343 2 3 2 3 .895 3 2-1.343 2-3 2m0-8c1.11 0 2.08.402 2.599 1M12 8V7m0 1v8m0 0v1m0-1c-1.11 0-2.08-.402-2.599-1M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path>
              </svg>
              {{ showLotteryGiftOnly ? $t('wallet.showingLotteryGift') : $t('wallet.showLotteryGift') }}
            </button>
          </div>

          <div class="grid gap-3 lg:grid-cols-2">
            <div
              v-for="metric in logMetrics"
              :key="metric.label"
              class="min-w-0 rounded-md border border-themed bg-themed p-4"
            >
              <div class="flex items-center gap-2">
                <span class="h-2 w-2 shrink-0 rounded-full bg-current" :class="metricColors[metric.tone]"></span>
                <div class="text-sm font-medium text-themed-muted">
                  {{ metric.label }}
                </div>
              </div>
              <div class="mt-2 text-xl font-semibold tracking-tight text-themed tabular-nums sm:text-2xl">
                {{ metric.value }}
              </div>
            </div>
          </div>
        </div>
      </div>

      <div class="card overflow-hidden rounded-2xl border border-themed bg-themed-surface">
        <div class="border-b border-themed px-5 py-5 sm:px-6">
          <div class="text-base font-semibold text-themed">{{ configStore.freeSiteMode ? freeSiteCopy.walletLogsTab : $t('wallet.tabs.logs') }}</div>
          <div class="mt-1 text-sm text-themed-muted">
            {{ showLotteryGiftOnly ? $t('wallet.showingLotteryGift') : (configStore.freeSiteMode ? freeSiteCopy.walletLogsDescription : $t('wallet.description')) }}
          </div>
        </div>

        <div v-if="logsLoading" class="p-8 text-center text-themed-muted">
          {{ $t('common.loading') }}...
        </div>
        <div v-else-if="logs.length === 0" class="p-12 text-center">
          <div class="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-2xl border border-themed bg-themed-secondary">
            <svg class="h-7 w-7 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M9 12h6m-6 4h6m2 5H7a2 2 0 01-2-2V5a2 2 0 012-2h5.586a1 1 0 01.707.293l5.414 5.414a1 1 0 01.293.707V19a2 2 0 01-2 2z" />
            </svg>
          </div>
          <p class="text-themed-secondary">{{ $t('wallet.noLogs') }}</p>
        </div>
        <div v-else>
          <div class="hidden grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.25fr)] gap-4 border-b border-themed bg-[var(--table-header)] px-5 py-3 text-sm font-medium text-themed-muted lg:grid sm:px-6">
            <div>{{ $t('wallet.instanceOrRemark') }}</div>
            <div>{{ $t('wallet.amount') }}</div>
            <div>{{ $t('wallet.balanceAfter') }}</div>
            <div>{{ $t('wallet.time') }}</div>
          </div>

          <div class="divide-y divide-themed">
            <div
              v-for="log in logs"
              :key="log.id"
              class="grid grid-cols-1 gap-4 px-5 py-5 transition-colors hover:bg-themed-hover sm:px-6 lg:grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.25fr)] lg:items-center lg:py-3.5"
            >
              <div class="min-w-0">
                <div class="lg:hidden">
                  <div class="flex flex-wrap items-center gap-2.5">
                    <span :class="['inline-flex items-center rounded-md border px-2 py-0.5 text-xs font-medium', getLogTypeTagClass(log.type)]">
                      {{ getLogTypeName(log.type) }}
                    </span>
                    <button
                      v-if="log.instanceId"
                      class="link-primary text-sm font-medium"
                      @click="router.push(instanceDetailPath(log.instanceId))"
                    >
                      #{{ log.instanceId }}
                    </button>
                  </div>
                  <div class="mt-3 text-sm leading-6 text-themed-muted">
                    {{ log.remark || '-' }}
                  </div>
                </div>

                <div class="hidden min-w-0 flex-wrap items-center gap-2 lg:flex">
                  <span :class="['inline-flex max-w-full items-center rounded-md border px-2 py-0.5 text-xs font-medium', getLogTypeTagClass(log.type)]">
                    {{ getLogTypeName(log.type) }}
                  </span>
                  <button
                    v-if="log.instanceId"
                    class="shrink-0 link-primary text-sm font-medium"
                    @click="router.push(instanceDetailPath(log.instanceId))"
                  >
                    #{{ log.instanceId }}
                  </button>
                  <span class="min-w-0 [overflow-wrap:anywhere] text-sm leading-6 text-themed-secondary">
                    {{ log.remark || '-' }}
                  </span>
                </div>
              </div>

              <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                <div class="text-sm font-medium text-themed-muted lg:hidden">
                  {{ $t('wallet.amount') }}
                </div>
                <div class="font-mono text-sm font-semibold tabular-nums" :class="getAmountValueClass(log.amount)">
                  <BillingAmount :amount="log.amount" :type="log.type" ledger />
                </div>
              </div>

              <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                <div class="text-sm font-medium text-themed-muted lg:hidden">
                  {{ $t('wallet.balanceAfter') }}
                </div>
                <div class="font-mono text-sm font-medium text-themed tabular-nums">
                  {{ formatMoney(log.balanceAfter) }}
                </div>
              </div>

              <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                <div class="text-sm font-medium text-themed-muted lg:hidden">
                  {{ $t('wallet.time') }}
                </div>
                <div class="text-sm leading-6 text-themed-secondary">
                  {{ formatDate(log.createdAt) }}
                </div>
              </div>
            </div>
          </div>

          <div v-if="logsTotalPages > 1" class="flex flex-col gap-3 border-t border-themed px-5 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-6">
            <span class="text-sm text-themed-muted">
              {{ $t('common.total') }} {{ logsTotal }} {{ $t('common.items') }}
            </span>
            <div class="flex flex-wrap items-center gap-2">
              <button
                class="btn btn-sm btn-ghost"
                :disabled="logsPage <= 1"
                @click="logsPage--; loadLogs()"
              >
                {{ $t('common.prevPage') }}
              </button>
              <span class="rounded-md border border-themed px-2 py-1 text-sm text-themed-muted">
                {{ logsPage }} / {{ logsTotalPages }}
              </span>
              <button
                class="btn btn-sm btn-ghost"
                :disabled="logsPage >= logsTotalPages"
                @click="logsPage++; loadLogs()"
              >
                {{ $t('common.nextPage') }}
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>

    <!-- 充值记录 TAB -->
    <div v-if="!configStore.freeSiteMode" v-show="activeTab === 'records'" id="wallet-panel-records" role="tabpanel" tabindex="0" aria-labelledby="wallet-tab-records" class="space-y-6">
      <div class="card min-w-0 p-4 sm:p-6">
        <div class="flex flex-col gap-6">
          <div class="flex flex-col gap-6 sm:flex-row sm:items-start sm:justify-between">
            <div>
              <div class="text-sm font-medium text-themed-muted">
                {{ $t('wallet.tabs.records') }}
              </div>
              <div class="mt-2 text-3xl font-semibold tracking-tight text-themed tabular-nums sm:text-4xl">
                {{ recordsTotal.toLocaleString() }}
              </div>
              <div class="mt-2 text-sm text-themed-muted">
                {{ $t('common.total') }} {{ recordsTotal }} {{ $t('common.items') }}
              </div>
              <div v-if="payment.action === 'verify'" :class="['mt-4 inline-flex items-center rounded-md border px-2 py-0.5 text-xs font-medium', getTagClass('blue')]">
                {{ $t('wallet.verifyingPayment') }}
              </div>
            </div>

            <button class="btn btn-primary btn-lg" @click="openRechargeModal">
              <svg class="mr-2 h-5 w-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 4v16m8-8H4" />
              </svg>
              {{ $t('wallet.recharge') }}
            </button>
          </div>

          <div class="grid gap-3 lg:grid-cols-3">
            <div
              v-for="metric in recordMetrics"
              :key="metric.label"
              class="min-w-0 rounded-md border border-themed bg-themed p-4"
            >
              <div class="flex items-center gap-2">
                <span class="h-2 w-2 shrink-0 rounded-full bg-current" :class="metricColors[metric.tone]"></span>
                <div class="text-sm font-medium text-themed-muted">
                  {{ metric.label }}
                </div>
              </div>
              <div class="mt-2 text-xl font-semibold tracking-tight text-themed tabular-nums sm:text-2xl">
                {{ metric.value }}
              </div>
            </div>
          </div>
        </div>
      </div>

      <div class="card overflow-hidden rounded-2xl border border-themed bg-themed-surface">
        <div class="border-b border-themed px-5 py-5 sm:px-6">
          <div class="text-base font-semibold text-themed">{{ $t('wallet.tabs.records') }}</div>
          <div class="mt-1 text-sm text-themed-muted">{{ $t('wallet.description') }}</div>
        </div>

        <div v-if="recordsLoading" class="p-8 text-center text-themed-muted">
          {{ $t('common.loading') }}...
        </div>
        <div v-else-if="recordsError" role="alert" class="flex flex-wrap items-center justify-center gap-3 p-6">
          {{ t('wallet.loadRecordsFailed') }}
          <button class="btn btn-secondary" @click="loadRecords">{{ t('common.retry') }}</button>
        </div>
        <div v-else-if="rechargeRecords.length === 0" class="p-12 text-center">
          <div class="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-2xl border border-themed bg-themed-secondary">
            <svg class="h-7 w-7 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M3 10h18M7 15h1m4 0h1m-7 4h12a3 3 0 003-3V8a3 3 0 00-3-3H6a3 3 0 00-3 3v8a3 3 0 003 3z" />
            </svg>
          </div>
          <p class="text-themed-secondary">{{ $t('wallet.noRecords') }}</p>
        </div>
        <div v-else>
          <div class="hidden grid-cols-[minmax(0,1.2fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.5fr)] gap-4 border-b border-themed bg-[var(--table-header)] px-5 py-3 text-sm font-medium text-themed-muted lg:grid sm:px-6">
            <div>{{ $t('wallet.orderNo') }}</div>
            <div>{{ $t('wallet.amount') }}</div>
            <div>{{ $t('wallet.paymentChannel') }}</div>
            <div>{{ $t('wallet.statusLabel') }}</div>
            <div>{{ $t('wallet.time') }}</div>
            <div>{{ $t('common.actions') }}</div>
          </div>

          <div class="divide-y divide-themed">
            <div
              v-for="rec in rechargeRecords"
              :key="rec.id"
              class="grid grid-cols-1 gap-3 px-4 py-5 transition-colors [overflow-wrap:anywhere] hover:bg-themed-hover sm:px-6 lg:grid-cols-[minmax(0,1.2fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.5fr)] lg:items-center lg:py-3.5"
            >
              <div class="flex flex-wrap items-center justify-between gap-2 lg:hidden">
                <span class="font-mono text-base font-semibold tabular-nums">{{ formatMoney(rec.payableAmount ?? rec.amount) }}</span>
                <span :class="['rounded-md border px-2 py-0.5 text-xs font-medium', statusClass(rec.status)]">{{ payment.statusLabel(rec.status) }}</span>
              </div>
              <div class="min-w-0">
                <button class="text-left font-mono text-sm font-semibold underline [overflow-wrap:anywhere]" :aria-label="t('common.copy') + ' ' + rec.orderNo" @click="copyTransaction(rec.orderNo)">
                  {{ rec.orderNo }}
                </button>
              </div>
              <div class="text-sm tabular-nums">
                <span class="hidden font-mono text-base font-medium lg:block">{{ formatMoney(rec.payableAmount ?? rec.amount) }}</span>
                <span v-if="rec.actualAmount != null">{{ $t(getRechargeCreditLabelKey(rec.status)) }} {{ formatMoney(rec.actualAmount) }}</span>
              </div>
              <div class="text-sm text-themed-secondary">
                {{ rec.provider?.name || '—' }}<span v-if="getRechargeMethodDisplay(rec)"> · {{ getRechargeMethodDisplay(rec) }}</span>
              </div>
              <div class="hidden lg:block">
                <span :class="['inline-flex rounded-md border px-2 py-0.5 text-xs font-medium', statusClass(rec.status)]">{{ payment.statusLabel(rec.status) }}</span>
              </div>
              <div class="text-sm tabular-nums">{{ formatDate(rec.createdAt) }}</div>
              <RechargeOrderActions :payment="payment" :order-no="rec.orderNo" :status="rec.status"
                :expired-at="rec.expiredAt" :provider-name="rec.provider?.name" :payable-amount="rec.payableAmount" />
              <details class="text-sm lg:col-span-full">
                <summary class="cursor-pointer py-1 font-medium">{{ t('common.details') }}</summary>
                <div class="mt-2 space-y-2 rounded-lg bg-themed-secondary p-3 tabular-nums">
                  <p>{{ t('wallet.payableAmount') }} {{ formatMoney(rec.payableAmount ?? rec.amount) }}</p>
                  <p>{{ t('wallet.feeNote') }} {{ formatMoney(rec.fee) }}</p>
                  <p v-if="rec.completedAt">{{ t('wallet.completedAt') }} {{ formatDate(rec.completedAt) }}</p>
                  <p v-if="rec.expiredAt && rec.status === 'pending'">{{ t('billingUX.expires') }} {{ formatDate(rec.expiredAt) }}</p>
                  <p v-if="rec.status === 'pending' && isOrderExpired(rec.expiredAt)">{{ t('billingUX.expired') }}</p>
                  <p v-if="getRechargeGatewayStatusText(rec)">{{ getRechargeGatewayStatusText(rec) }}</p>
                  <button v-for="value in [rec.tradeNo, rec.paymentUuid, rec.paymentTxid].filter(Boolean)" :key="value"
                    class="block max-w-full text-left font-mono underline" @click="copyTransaction(value)">{{ t('common.copy') }} · {{ value }}</button>
                </div>
              </details>
            </div>
          </div>
          <ListPagination class="border-t border-themed px-5" :page="recordsPage" :page-size="recordsPageSize"
            :total="recordsTotal" :disabled="recordsLoading || !!payment.busyOrderNo" @change="goRecordsPage" />
        </div>
      </div>
    </div>

    <!-- 推荐计划 TAB -->
    <div v-if="!configStore.freeSiteMode" v-show="activeTab === 'aff'" id="wallet-panel-aff" role="tabpanel" tabindex="0" aria-labelledby="wallet-tab-aff" class="space-y-6">
      <!-- 加载中 -->
      <div v-if="affLoading" class="card p-8 text-center text-themed-muted">
        {{ $t('common.loading') }}...
      </div>

      <div v-else-if="affStatus && !affStatus.activated" class="card rounded-2xl border border-themed bg-themed-surface p-8 text-center sm:p-10">
        <div>
          <div class="mx-auto mb-4 flex h-16 w-16 items-center justify-center rounded-2xl bg-primary-500/10 text-primary-600 dark:text-primary-300">
            <svg class="h-8 w-8" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M17 20h5v-2a3 3 0 00-5.356-1.857M17 20H7m10 0v-2c0-.656-.126-1.283-.356-1.857M7 20H2v-2a3 3 0 015.356-1.857M7 20v-2c0-.656.126-1.283.356-1.857m0 0a5.002 5.002 0 019.288 0M15 7a3 3 0 11-6 0 3 3 0 016 0zm6 3a2 2 0 11-4 0 2 2 0 014 0zM7 10a2 2 0 11-4 0 2 2 0 014 0z" />
            </svg>
          </div>
          <h3 class="text-xl font-semibold text-themed">{{ $t('aff.notActivated') }}</h3>
          <p class="mx-auto mt-3 max-w-2xl text-sm leading-6 text-themed-muted">{{ $t('aff.activateHint') }}</p>
          <div class="mt-6 flex justify-center">
            <button class="btn btn-primary" @click="switchTab('balance'); openRechargeModal()">
              {{ $t('aff.goRecharge') }}
            </button>
          </div>
        </div>
      </div>

      <template v-else-if="affStatus && affStatus.activated">
        <div class="card min-w-0 p-4 sm:p-6">
          <div class="flex flex-col gap-6">
            <div class="flex flex-col gap-6 lg:flex-row lg:items-start lg:justify-between">
              <div class="min-w-0 flex-1">
                <div class="text-sm font-medium text-themed-muted">
                  {{ $t('aff.affBalance') }}
                </div>
                <div class="mt-2 text-3xl font-semibold tracking-tight text-themed tabular-nums sm:text-4xl">
                  {{ formatMoney(affStatus.currentBalance) }}
                </div>
                <p class="mt-4 max-w-2xl text-sm leading-6 text-themed-muted">
                  {{ $t('aff.balanceHint') }}
                </p>
              </div>

              <div class="flex flex-wrap gap-2">
                <button class="btn btn-secondary" @click="openLeaderboardModal">
                  <svg class="mr-1 h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 19v-6a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2h2a2 2 0 002-2zm0 0V9a2 2 0 012-2h2a2 2 0 012 2v10m-6 0a2 2 0 002 2h2a2 2 0 002-2m0 0V5a2 2 0 012-2h2a2 2 0 012 2v14a2 2 0 01-2 2h-2a2 2 0 01-2-2z" />
                  </svg>
                  {{ $t('aff.leaderboard.title') }}
                </button>
                <button
                  class="btn btn-primary"
                  :disabled="affStatus.currentBalance < 0.1"
                  @click="openConvertModal"
                >
                  {{ $t('aff.convert') }}
                </button>
              </div>
            </div>

            <div class="grid gap-3 xl:grid-cols-4">
              <div
                v-for="metric in affMetrics"
                :key="metric.label"
                class="min-w-0 rounded-md border border-themed bg-themed p-4"
              >
                <div class="flex items-center gap-2">
                  <span class="h-2 w-2 shrink-0 rounded-full bg-current" :class="metricColors[metric.tone]"></span>
                  <div class="text-sm font-medium text-themed-muted">
                    {{ metric.label }}
                  </div>
                </div>
                <div class="mt-2 text-xl font-semibold tracking-tight text-themed tabular-nums sm:text-2xl">
                  {{ metric.value }}
                </div>
              </div>
            </div>
          </div>
        </div>

        <div class="card overflow-hidden rounded-2xl border border-themed bg-themed-surface">
          <div class="flex flex-col gap-4 border-b border-themed px-5 py-5 sm:flex-row sm:items-center sm:justify-between sm:px-6">
            <div>
              <div class="text-base font-semibold text-themed">{{ $t('aff.myCodes') }}</div>
              <div class="mt-1 text-sm text-themed-muted">
                {{ $t('common.total') }} {{ affStatus.totalCodes }} {{ $t('common.items') }}
              </div>
            </div>
            <button class="btn btn-sm btn-primary" @click="openCreateCodeModal">
              <svg class="mr-1 h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 4v16m8-8H4" />
              </svg>
              {{ $t('aff.createCode') }}
            </button>
          </div>
          
          <div v-if="affCodesLoading" class="p-8 text-center text-themed-muted">
            {{ $t('common.loading') }}...
          </div>
          <div v-else-if="affCodes.length === 0" class="p-12 text-center">
            <div class="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-2xl border border-themed bg-themed-secondary">
              <svg class="h-7 w-7 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M7 7h.01M7 3h5c.512 0 1.024.195 1.414.586l7 7a2 2 0 010 2.828l-7 7a2 2 0 01-2.828 0l-7-7A1.994 1.994 0 013 12V7a4 4 0 014-4z" />
              </svg>
            </div>
            <p class="text-themed-secondary">{{ $t('aff.noCodes') }}</p>
          </div>
          <div v-else>
            <div class="hidden grid-cols-[minmax(0,1.5fr)_minmax(0,1.25fr)_minmax(0,1.1fr)_minmax(0,0.8fr)_minmax(0,1.1fr)_3rem] gap-4 border-b border-themed bg-[var(--table-header)] px-5 py-3 text-sm font-medium text-themed-muted lg:grid sm:px-6">
              <div>{{ $t('aff.code') }}</div>
              <div>{{ $t('aff.plan') }}</div>
              <div>{{ $t('aff.discount') }}/{{ $t('aff.commission') }}</div>
              <div>{{ $t('aff.usedCount') }}</div>
              <div>{{ $t('aff.earnings') }}</div>
              <div></div>
            </div>

            <div class="divide-y divide-themed">
              <div
                v-for="code in affCodes"
                :key="code.id"
                class="grid grid-cols-1 gap-4 px-5 py-5 transition-colors hover:bg-themed-hover sm:px-6 lg:grid-cols-[minmax(0,1.5fr)_minmax(0,1.25fr)_minmax(0,1.1fr)_minmax(0,0.8fr)_minmax(0,1.1fr)_3rem] lg:items-center lg:py-3.5"
              >
                <div class="min-w-0">
                  <div class="flex flex-wrap items-center gap-2">
                    <span class="font-mono text-sm font-semibold text-themed">{{ code.code }}</span>
                    <button class="btn-ghost btn-sm text-themed-muted hover:text-themed" :aria-label="$t('common.copy') + ' · #' + code.id" @click="copyCode(code.code)">
                      <svg aria-hidden="true" class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 16H6a2 2 0 01-2-2V6a2 2 0 012-2h8a2 2 0 012 2v2m-6 12h8a2 2 0 002-2v-8a2 2 0 00-2-2h-8a2 2 0 00-2 2v8a2 2 0 002 2z" />
                      </svg>
                    </button>
                    <span
                      v-if="code.isGlobal"
                      :class="['inline-flex items-center rounded-md border px-2 py-0.5 text-xs font-medium', getTagClass('blue')]"
                    >
                      {{ $t('aff.globalCodeBadge') }}
                    </span>
                  </div>
                </div>

                <div class="text-sm leading-6 text-themed-secondary lg:truncate">
                  {{ code.isGlobal ? $t('aff.globalCode') : `${code.packageName} / ${code.planName}` }}
                </div>

                <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                  <div class="text-sm font-medium text-themed-muted lg:hidden">
                    {{ $t('aff.discount') }}/{{ $t('aff.commission') }}
                  </div>
                  <div class="font-mono text-sm leading-6 text-themed-secondary tabular-nums">
                    {{ (code.discountRate * 100).toFixed(0) }}% / {{ (code.commissionRate * 100).toFixed(0) }}%
                  </div>
                </div>

                <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                  <div class="text-sm font-medium text-themed-muted lg:hidden">
                    {{ $t('aff.usedCount') }}
                  </div>
                  <div class="font-mono text-sm font-medium text-themed tabular-nums">
                    {{ code.usedCount.toLocaleString() }}
                  </div>
                </div>

                <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                  <div class="text-sm font-medium text-themed-muted lg:hidden">
                    {{ $t('aff.earnings') }}
                  </div>
                  <div class="font-mono text-sm font-medium text-themed tabular-nums">
                    {{ formatMoney(code.totalEarnings) }}
                  </div>
                </div>

                <div class="flex justify-start lg:justify-end">
                  <button
                    v-if="code.usedCount === 0"
                    class="btn-danger btn-sm"
                    :aria-label="$t('common.delete') + ' · #' + code.id"
                    :disabled="deleteCodeLoading === code.id"
                    :title="$t('common.delete')"
                    @click="deleteAffCode(code.id, code.code)"
                  >
                    <svg v-if="deleteCodeLoading !== code.id" class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                      <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16" />
                    </svg>
                    <svg v-else class="h-4 w-4 animate-spin" fill="none" viewBox="0 0 24 24">
                      <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                      <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
                    </svg>
                  </button>
                </div>
              </div>
            </div>
          </div>
        </div>

        <div class="grid min-w-0 grid-cols-1 gap-5 2xl:grid-cols-2">
          <div class="card overflow-hidden rounded-2xl border border-themed bg-themed-surface">
            <div class="border-b border-themed px-5 py-5 sm:px-6">
              <div class="text-base font-semibold text-themed">{{ $t('aff.earningsLog') }}</div>
              <div class="mt-1 text-sm text-themed-muted">{{ $t('common.total') }} {{ affLogsTotal }} {{ $t('common.items') }}</div>
            </div>

            <div v-if="affLogsLoading" class="p-8 text-center text-themed-muted">
              {{ $t('common.loading') }}...
            </div>
            <div v-else-if="affLogs.length === 0" class="p-12 text-center">
              <div class="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-2xl border border-themed bg-themed-secondary">
                <svg class="h-7 w-7 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M9 12h6m-6 4h6m2 5H7a2 2 0 01-2-2V5a2 2 0 012-2h5.586a1 1 0 01.707.293l5.414 5.414a1 1 0 01.293.707V19a2 2 0 01-2 2z" />
                </svg>
              </div>
              <p class="text-themed-secondary">{{ $t('aff.noLogs') }}</p>
            </div>
            <div v-else>
              <div class="hidden grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.25fr)] gap-4 border-b border-themed bg-[var(--table-header)] px-5 py-3 text-sm font-medium text-themed-muted lg:grid sm:px-6">
                <div>{{ $t('wallet.instanceOrRemark') }}</div>
                <div>{{ $t('wallet.amount') }}</div>
                <div>{{ $t('wallet.balanceAfter') }}</div>
                <div>{{ $t('wallet.time') }}</div>
              </div>

              <div class="divide-y divide-themed">
                <div
                  v-for="log in affLogs"
                  :key="log.id"
                  class="grid grid-cols-1 gap-4 px-5 py-5 transition-colors hover:bg-themed-hover sm:px-6 lg:grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.25fr)] lg:items-center lg:py-3.5"
                >
                  <div class="min-w-0">
                    <div class="lg:hidden">
                      <div class="flex flex-wrap items-center gap-2">
                        <span :class="['inline-flex items-center rounded-md border px-2 py-0.5 text-xs font-medium', getAffLogTypeTagClass(log.type)]">
                          {{ getAffLogTypeName(log.type) }}
                        </span>
                        <button
                          v-if="log.instanceId"
                          class="link-primary text-sm font-medium"
                          @click="router.push(instanceDetailPath(log.instanceId))"
                        >
                          #{{ log.instanceId }}
                        </button>
                        <span v-else-if="log.affCode" class="font-mono text-sm text-themed-muted">
                          {{ log.affCode }}
                        </span>
                      </div>
                      <div class="mt-3 text-sm leading-6 text-themed-muted">
                        {{ log.remark || '-' }}
                      </div>
                    </div>

                    <div class="hidden min-w-0 flex-wrap items-center gap-2 lg:flex">
                      <span :class="['inline-flex max-w-full items-center rounded-md border px-2 py-0.5 text-xs font-medium', getAffLogTypeTagClass(log.type)]">
                        {{ getAffLogTypeName(log.type) }}
                      </span>
                      <button
                        v-if="log.instanceId"
                        class="shrink-0 link-primary text-sm font-medium"
                        @click="router.push(instanceDetailPath(log.instanceId))"
                      >
                        #{{ log.instanceId }}
                      </button>
                      <span v-else-if="log.affCode" class="shrink-0 font-mono text-sm text-themed-muted">
                        {{ log.affCode }}
                      </span>
                      <span class="min-w-0 [overflow-wrap:anywhere] text-sm leading-6 text-themed-secondary">
                        {{ log.remark || '-' }}
                      </span>
                    </div>
                  </div>

                  <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                    <div class="text-sm font-medium text-themed-muted lg:hidden">
                      {{ $t('wallet.amount') }}
                    </div>
                    <div class="font-mono text-sm font-semibold tabular-nums" :class="getAmountValueClass(log.amount)">
                      <BillingAmount :amount="log.amount" :type="log.type" ledger />
                    </div>
                  </div>

                  <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                    <div class="text-sm font-medium text-themed-muted lg:hidden">
                      {{ $t('wallet.balanceAfter') }}
                    </div>
                    <div class="font-mono text-sm font-medium text-themed tabular-nums">
                      {{ formatMoney(log.balanceAfter) }}
                    </div>
                  </div>

                  <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                    <div class="text-sm font-medium text-themed-muted lg:hidden">
                      {{ $t('wallet.time') }}
                    </div>
                    <div class="text-sm leading-6 text-themed-secondary">
                      {{ formatDate(log.createdAt) }}
                    </div>
                  </div>
                </div>
              </div>

              <div v-if="affLogsTotalPages > 1" class="flex flex-col gap-3 border-t border-themed px-5 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-6">
                <span class="text-sm text-themed-muted">
                  {{ $t('common.total') }} {{ affLogsTotal }} {{ $t('common.items') }}
                </span>
                <div class="flex flex-wrap items-center gap-2">
                  <button
                    class="btn btn-sm btn-ghost"
                    :disabled="affLogsPage <= 1"
                    @click="affLogsPage--; loadAffLogs()"
                  >
                    {{ $t('common.prevPage') }}
                  </button>
                  <span class="rounded-md border border-themed px-2 py-1 text-sm text-themed-muted">
                    {{ affLogsPage }} / {{ affLogsTotalPages }}
                  </span>
                  <button
                    class="btn btn-sm btn-ghost"
                    :disabled="affLogsPage >= affLogsTotalPages"
                    @click="affLogsPage++; loadAffLogs()"
                  >
                    {{ $t('common.nextPage') }}
                  </button>
                </div>
              </div>
            </div>
          </div>

          <div class="card overflow-hidden rounded-2xl border border-themed bg-themed-surface">
            <div class="border-b border-themed px-5 py-5 sm:px-6">
              <div class="text-base font-semibold text-themed">{{ $t('aff.withdrawals') }}</div>
              <div class="mt-1 text-sm text-themed-muted">{{ $t('common.total') }} {{ affWithdrawalsTotal }} {{ $t('common.items') }}</div>
            </div>

            <div v-if="affWithdrawalsLoading" class="p-8 text-center text-themed-muted">
              {{ $t('common.loading') }}...
            </div>
            <div v-else-if="affWithdrawals.length === 0" class="p-12 text-center">
              <div class="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-2xl border border-themed bg-themed-secondary">
                <svg class="h-7 w-7 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M12 8c-1.657 0-3 .895-3 2s1.343 2 3 2 3 .895 3 2-1.343 2-3 2m0-8c1.11 0 2.08.402 2.599 1M12 8V7m0 1v8m0 0v1m0-1c-1.11 0-2.08-.402-2.599-1M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
                </svg>
              </div>
              <p class="text-themed-secondary">{{ $t('aff.noWithdrawals') }}</p>
            </div>
            <div v-else>
              <div class="hidden grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.25fr)_minmax(0,1.5fr)] gap-4 border-b border-themed bg-[var(--table-header)] px-5 py-3 text-sm font-medium text-themed-muted lg:grid sm:px-6">
                <div>{{ $t('wallet.amount') }}</div>
                <div>{{ $t('aff.status') }}</div>
                <div>{{ $t('aff.requestTime') }}</div>
                <div>{{ $t('aff.rejectReason') }}</div>
              </div>

              <div class="divide-y divide-themed">
                <div
                  v-for="w in affWithdrawals"
                  :key="w.id"
                  class="grid grid-cols-1 gap-4 px-5 py-5 transition-colors hover:bg-themed-hover sm:px-6 lg:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.25fr)_minmax(0,1.5fr)] lg:items-center lg:py-3.5"
                >
                  <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                    <div class="text-sm font-medium text-themed-muted lg:hidden">
                      {{ $t('wallet.amount') }}
                    </div>
                    <div class="font-mono text-sm font-medium text-themed tabular-nums">
                      {{ formatMoney(w.amount) }}
                    </div>
                  </div>

                  <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                    <div class="text-sm font-medium text-themed-muted lg:hidden">
                      {{ $t('aff.status') }}
                    </div>
                    <span :class="['inline-flex items-center rounded-md border px-2 py-0.5 text-xs font-medium', getWithdrawalStatusTagClass(w.status)]">
                      {{ getWithdrawalStatusName(w.status) }}
                    </span>
                  </div>

                  <div class="flex flex-wrap items-center justify-between gap-2 lg:block">
                    <div class="text-sm font-medium text-themed-muted lg:hidden">
                      {{ $t('aff.requestTime') }}
                    </div>
                    <div class="text-sm leading-6 text-themed-secondary">
                      {{ formatDate(w.createdAt) }}
                    </div>
                  </div>

                  <div class="text-sm leading-6 text-themed-muted">
                    {{ w.rejectReason || '-' }}
                  </div>
                </div>
              </div>

              <div v-if="affWithdrawalsTotalPages > 1" class="flex flex-col gap-3 border-t border-themed px-5 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-6">
                <span class="text-sm text-themed-muted">
                  {{ $t('common.total') }} {{ affWithdrawalsTotal }} {{ $t('common.items') }}
                </span>
                <div class="flex flex-wrap items-center gap-2">
                  <button
                    class="btn btn-sm btn-ghost"
                    :disabled="affWithdrawalsPage <= 1"
                    @click="affWithdrawalsPage--; loadAffWithdrawals()"
                  >
                    {{ $t('common.prevPage') }}
                  </button>
                  <span class="rounded-md border border-themed px-2 py-1 text-sm text-themed-muted">
                    {{ affWithdrawalsPage }} / {{ affWithdrawalsTotalPages }}
                  </span>
                  <button
                    class="btn btn-sm btn-ghost"
                    :disabled="affWithdrawalsPage >= affWithdrawalsTotalPages"
                    @click="affWithdrawalsPage++; loadAffWithdrawals()"
                  >
                    {{ $t('common.nextPage') }}
                  </button>
                </div>
              </div>
            </div>
          </div>
        </div>
      </template>
    </div>

    <!-- 充值弹窗 -->
    <Teleport to="body">
      <div v-if="showRechargeModal && !configStore.freeSiteMode" class="modal-overlay" @click.self="showRechargeModal = false">
        <div v-dialog-focus role="dialog" aria-modal="true" :aria-label="t('wallet.recharge')"
          class="modal-content max-w-md" @keydown.esc.stop="showRechargeModal = false">
          <!-- 头部 -->
          <div class="modal-header">
            <div class="flex items-center gap-3">
              <div class="flex h-10 w-10 items-center justify-center rounded-xl bg-primary-500/10 text-primary-600 dark:text-primary-300">
                <svg class="h-5 w-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 8c-1.657 0-3 .895-3 2s1.343 2 3 2 3 .895 3 2-1.343 2-3 2m0-8c1.11 0 2.08.402 2.599 1M12 8V7m0 1v8m0 0v1m0-1c-1.11 0-2.08-.402-2.599-1M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
                </svg>
              </div>
              <div>
                <h3 class="modal-title text-base sm:text-lg">{{ $t('wallet.recharge') }}</h3>
                <p class="text-xs text-themed-muted">{{ $t('wallet.description') }}</p>
              </div>
            </div>
            <button :aria-label="t('common.close')" class="btn btn-ghost btn-sm rounded-lg" @click="showRechargeModal = false">
              <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>

          <div class="modal-body space-y-5">
            <!-- 支付渠道选择 -->
            <div>
              <label class="mb-2 block text-sm font-medium text-themed-muted">{{ $t('wallet.paymentMethod') }}</label>
              <div v-if="providersLoading" class="rounded-lg border border-themed bg-themed-secondary p-4 text-center text-sm text-themed-muted">
                <span class="inline-flex items-center justify-center gap-2">
                  <svg class="h-4 w-4 animate-spin" fill="none" viewBox="0 0 24 24">
                    <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                    <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
                  </svg>
                  {{ $t('common.loading') }}
                </span>
              </div>
              <div v-else-if="providers.length === 0" class="rounded-lg border border-themed bg-themed-secondary p-4 text-center text-sm text-themed-muted">
                {{ providersError ? t('wallet.loadProvidersFailed') : t('wallet.noProviders') }}
                <button class="btn btn-sm btn-secondary" @click="loadProviders">{{ t('common.retry') }}</button>
              </div>
              <div v-else class="grid grid-cols-2 gap-3">
                <button
                  v-for="p in providers"
                  :key="p.id"
                  type="button"
                  class="btn-secondary wallet-option"
                  :aria-pressed="selectedProvider === p.id"
                  @click="selectedProvider = p.id; selectedPaymentMethod = ''"
                >
                  {{ p.name }}
                </button>
              </div>
            </div>

            <!-- 支付方式选择 (仅当所选渠道支持多种方式时显示) -->
            <div v-if="selectedProviderInfo && selectedProviderInfo.type !== 'heleket' && selectedProviderInfo.methods && selectedProviderInfo.methods.length > 1">
              <label class="mb-2 block text-sm font-medium text-themed-muted">{{ $t('wallet.paymentMethodType') }}</label>
              <div class="grid grid-cols-2 gap-3">
                <button
                  v-for="method in selectedProviderInfo.methods"
                  :key="method"
                  type="button"
                  class="btn-secondary wallet-option"
                  :aria-pressed="selectedPaymentMethod === method || (!selectedPaymentMethod && selectedProviderInfo.methods[0] === method)"
                  @click="selectedPaymentMethod = method"
                >
                  <!-- 支付宝图标 -->
                  <svg v-if="method === 'alipay'" class="w-5 h-5" viewBox="0 0 24 24" fill="currentColor" :class="selectedPaymentMethod === method || (!selectedPaymentMethod && selectedProviderInfo.methods[0] === method) ? 'text-blue-500' : 'text-blue-400'">
                    <path d="M21.422 15.358c-3.83-1.153-6.055-1.84-7.358-2.22a15.503 15.503 0 001.07-3.122h-4.067v-1.2h4.89V7.69h-4.89V5.5H9.333v2.19H4.5v1.126h4.833v1.2H5.266v1.124h7.09a12.14 12.14 0 01-.671 1.883c-1.627-.396-3.177-.586-4.384-.513-3.407.206-5.136 2.051-5.26 3.708-.153 2.038 1.57 3.728 4.49 3.782 2.448.045 4.793-1.083 6.51-3.058.756.39 1.603.831 2.542 1.323.939.492 1.97 1.033 3.114 1.632h5.25v-3.514c-.167-.053-.324-.095-.525-.025zM7.028 18.93c-1.86-.143-2.66-1.062-2.583-1.95.076-.882.973-1.712 2.526-1.806.984-.06 2.243.13 3.685.508a7.016 7.016 0 01-3.628 3.248z" />
                  </svg>
                  <!-- 微信支付图标 -->
                  <svg v-else-if="method === 'wxpay'" class="w-5 h-5" viewBox="0 0 24 24" fill="currentColor" :class="selectedPaymentMethod === method || (!selectedPaymentMethod && selectedProviderInfo.methods[0] === method) ? 'text-green-500' : 'text-green-400'">
                    <path d="M8.691 2.188C3.891 2.188 0 5.476 0 9.53c0 2.212 1.17 4.203 3.002 5.55a.59.59 0 01.213.665l-.39 1.48c-.019.07-.048.141-.048.213 0 .163.13.295.29.295a.326.326 0 00.167-.054l1.903-1.114a.864.864 0 01.717-.098 10.16 10.16 0 002.837.403c.276 0 .543-.027.811-.05-.857-2.578.157-4.972 1.932-6.446 1.703-1.415 3.882-1.98 5.853-1.838-.576-3.583-4.196-6.348-8.596-6.348zM5.785 5.991c.642 0 1.162.529 1.162 1.18a1.17 1.17 0 01-1.162 1.178A1.17 1.17 0 014.623 7.17c0-.651.52-1.18 1.162-1.18zm5.813 0c.642 0 1.162.529 1.162 1.18a1.17 1.17 0 01-1.162 1.178 1.17 1.17 0 01-1.162-1.178c0-.651.52-1.18 1.162-1.18zm5.34 2.867c-1.797-.052-3.746.512-5.28 1.786-1.72 1.428-2.687 3.72-1.78 6.22.942 2.453 3.666 4.229 6.884 4.229.826 0 1.622-.12 2.361-.336a.722.722 0 01.598.082l1.584.926a.272.272 0 00.14.045c.133 0 .241-.108.241-.241 0-.06-.023-.12-.038-.177l-.327-1.233a.582.582 0 01-.023-.156.49.49 0 01.201-.398C23.024 18.48 24 16.82 24 14.98c0-3.21-2.931-5.837-6.656-6.088l-.105-.001-.301-.033zm-2.746 2.769a.96.96 0 110 1.92.96.96 0 010-1.92zm4.93 0a.96.96 0 110 1.92.96.96 0 010-1.92z" />
                  </svg>
                  <!-- 其他支付方式 -->
                  <svg v-else class="w-5 h-5 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M3 10h18M7 15h1m4 0h1m-7 4h12a3 3 0 003-3V8a3 3 0 00-3-3H6a3 3 0 00-3 3v8a3 3 0 003 3z" />
                  </svg>
                  <span>{{ getPaymentMethodName(method) }}</span>
                </button>
              </div>
            </div>

            <div v-else-if="selectedProviderInfo?.type === 'heleket'" class="rounded-lg border border-themed bg-themed-secondary px-3 py-2 text-xs text-themed-muted">
              {{ $t('wallet.heleketSelectionHint') }}
            </div>

            <!-- 充值金额 -->
            <div>
              <label for="wallet-recharge-amount" class="mb-2 block text-sm font-medium">{{ $t('wallet.amountLabel') }}</label>
              <div class="mb-3 grid grid-cols-2 gap-2 min-[420px]:grid-cols-4">
                <button
                  v-for="amt in [10, 50, 100, 200]"
                  :key="amt"
                  type="button"
                  class="btn-secondary wallet-option font-mono tabular-nums"
                  :aria-pressed="rechargeAmount === amt"
                  @click="rechargeAmount = amt"
                >
                  ¥{{ amt }}
                </button>
              </div>
              <div class="relative">
                <span class="absolute left-3 top-1/2 -translate-y-1/2 font-medium text-themed-muted">¥</span>
                <input
                  id="wallet-recharge-amount"
                  v-model.number="rechargeAmount"
                  type="number"
                  class="input w-full pl-8 font-mono tabular-nums"
                  :min="selectedProviderInfo?.minAmount || 1"
                  :max="selectedProviderInfo?.maxAmount || undefined"
                  step="0.01"
                  placeholder="0"
                  @blur="formatAmount"
                />
              </div>
              <div v-if="selectedProviderInfo" class="mt-2 flex items-center gap-1 text-xs text-themed-muted">
                <svg class="h-3.5 w-3.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
                </svg>
                {{ $t('wallet.amountRange') }}:
                {{ selectedProviderInfo.minAmount.toFixed(2) }} -
                {{ selectedProviderInfo.maxAmount ? selectedProviderInfo.maxAmount.toFixed(2) : $t('common.unlimited') }}
              </div>
            </div>

            <!-- 费用预览 -->
            <div
              v-if="selectedProviderInfo && selectedRechargeFee > 0"
              class="rounded-lg border border-amber-500/20 bg-amber-500/10 p-3 text-sm"
            >
              <div class="flex items-start gap-2 text-[var(--warning)]">
                <svg class="mt-0.5 h-4 w-4 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-3L13.732 4c-.77-1.333-2.694-1.333-3.464 0L3.34 16c-.77 1.333.192 3 1.732 3z" />
                </svg>
                <div class="min-w-0 space-y-1">
                  <div>
                    {{ $t('wallet.feeNote') }}:
                    <span v-if="selectedFeeConfig.feeRate > 0" class="font-mono font-medium tabular-nums">{{ (selectedFeeConfig.feeRate * 100).toFixed(2) }}%</span>
                    <span v-if="selectedFeeConfig.feeRate > 0 && selectedFeeConfig.feeFixed > 0"> + </span>
                    <span v-if="selectedFeeConfig.feeFixed > 0" class="font-mono font-medium tabular-nums">¥{{ selectedFeeConfig.feeFixed.toFixed(2) }}</span>
                    <span class="font-mono font-medium tabular-nums"> = ¥{{ selectedRechargeFee.toFixed(2) }}</span>
                  </div>
                  <div>
                    {{ $t('wallet.payableAmount') }}:
                    <span class="font-mono font-semibold tabular-nums">¥{{ selectedPayableAmount.toFixed(2) }}</span>
                    <span class="text-themed-muted"> / {{ $t('wallet.actualAmount') }} <span class="font-mono tabular-nums">¥{{ selectedCreditAmount.toFixed(2) }}</span></span>
                  </div>
                </div>
              </div>
            </div>

            <!-- 确认复选框组 -->
            <div class="space-y-2">
              <!-- 无退款确认 -->
              <label for="agree-no-refund" class="flex items-start gap-2 cursor-pointer">
                <input
                  id="agree-no-refund"
                  v-model="agreedToNoRefund"
                  type="checkbox"
                  class="mt-1 h-4 w-4 shrink-0 rounded border-[var(--input)] text-[var(--primary)] focus:ring-[var(--ring)]"
                />
                <span class="text-sm leading-relaxed text-[var(--destructive)]">
                  {{ $t('wallet.noRefundNotice') }}
                </span>
              </label>

              <!-- 充值须知确认 -->
              <label for="agree-recharge-notice" class="flex items-start gap-2 cursor-pointer">
                <input
                  id="agree-recharge-notice"
                  v-model="agreedToRechargeNotice"
                  type="checkbox"
                  class="mt-1 h-4 w-4 shrink-0 rounded border-[var(--input)] text-[var(--primary)] focus:ring-[var(--ring)]"
                />
                <span class="text-sm leading-relaxed text-[var(--destructive)]">
                  {{ $t('wallet.rechargeNotice') }}
                </span>
              </label>

              <!-- 服务条款勾选 -->
              <label for="agree-terms-recharge" class="flex items-start gap-2 cursor-pointer">
                <input
                  id="agree-terms-recharge"
                  v-model="agreedToTerms"
                  type="checkbox"
                  class="mt-1 h-4 w-4 shrink-0 rounded border-[var(--input)] text-[var(--primary)] focus:ring-[var(--ring)]"
                />
                <span class="text-sm leading-relaxed text-[var(--destructive)]">
                  {{ $t('auth.tos.agreePrefix') }}
                  <button
                    type="button"
                    class="font-medium underline underline-offset-4 hover:decoration-2"
                    @click.prevent="showTermsModal = true"
                  >
                    {{ $t('auth.tos.termsLink') }}
                  </button>
                </span>
              </label>
            </div>
          </div>
          
          <div class="modal-footer">
            <button class="btn btn-ghost" @click="showRechargeModal = false">{{ $t('common.cancel') }}</button>
            <button
              class="btn btn-primary"
              :disabled="providersLoading || rechargeLoading || !selectedProvider || rechargeAmount <= 0 || !agreedToNoRefund || !agreedToRechargeNotice || !agreedToTerms"
              @click="createRechargeOrder"
            >
              <svg v-if="!providersLoading && !rechargeLoading" class="w-4 h-4 mr-1.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M17 9V7a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2h2m2 4h10a2 2 0 002-2v-6a2 2 0 00-2-2H9a2 2 0 00-2 2v6a2 2 0 002 2zm7-5a2 2 0 11-4 0 2 2 0 014 0z" />
              </svg>
              <svg v-else class="w-4 h-4 mr-1.5 animate-spin" fill="none" viewBox="0 0 24 24">
                <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
              </svg>
              {{ providersLoading ? $t('common.loading') : (rechargeLoading ? $t('common.processing') : $t('wallet.pay')) }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>

    <ManualPaymentModal :payment="payment" />

    <!-- 创建优惠码弹窗 -->
    <Teleport to="body">
      <div v-if="showCreateCodeModal" class="modal-overlay" @click.self="!createCodeLoading && (showCreateCodeModal = false)">
        <div v-dialog-focus aria-labelledby="dialog-CreateCode" @keydown.esc.stop="!createCodeLoading && (showCreateCodeModal = false)" class="modal-content max-w-md">
          <div class="modal-header">
            <h3 id="dialog-CreateCode" class="modal-title">{{ $t('aff.createCode') }}</h3>
            <button :aria-label="t('common.close')" :disabled="createCodeLoading" class="btn btn-ghost btn-sm" @click="showCreateCodeModal = false">
              <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>
          
          <div class="modal-body space-y-4">
            <div>
              <label class="label text-sm mb-2">{{ $t('aff.selectPlan') }}</label>
              <p class="text-xs text-themed-muted mb-3">{{ $t('aff.selectPlanHint') }}</p>
              
              <div v-if="affPlansLoading" class="p-4 text-center text-themed-muted">
                {{ $t('common.loading') }}...
              </div>
              <div v-else-if="affPlans.length === 0" class="p-4 text-center text-themed-muted">
                {{ $t('aff.noCodes') }}
              </div>
              <div v-else class="max-h-64 space-y-2 overflow-y-auto">
                <!-- 全局优惠码选项 -->
                <label
                  class="flex cursor-pointer items-center gap-3 rounded-lg border p-3 transition-colors"
                  :class="[
                    selectedPlanId === -1
                      ? 'border-primary-500 bg-primary-500/10'
                      : 'border-themed hover:border-themed hover:bg-themed-hover'
                  ]"
                >
                  <input
                    v-model="selectedPlanId"
                    type="radio"
                    :value="-1"
                    class="h-4 w-4"
                  />
                  <div class="min-w-0 flex-1">
                    <div class="flex items-center gap-2">
                      <span class="font-medium text-themed">{{ $t('aff.globalCode') }}</span>
                      <span class="badge badge-default text-sm">{{ $t('aff.globalCodeBadge') }}</span>
                    </div>
                    <div class="text-xs text-themed-muted">{{ $t('aff.globalCodeHint') }}</div>
                  </div>
                </label>

                <!-- 分隔线 -->
                <div v-if="affPlans.length > 0" class="relative py-2">
                  <div class="absolute inset-0 flex items-center">
                    <div class="w-full border-t border-themed"></div>
                  </div>
                  <div class="relative flex justify-center text-xs">
                    <span class="bg-themed px-2 text-themed-muted">{{ $t('aff.orSelectPlan') }}</span>
                  </div>
                </div>

                <!-- 方案专有码选项 -->
                <label
                  v-for="plan in affPlans"
                  :key="plan.id"
                  class="flex cursor-pointer items-center gap-3 rounded-lg border p-3 transition-colors"
                  :class="[
                    plan.hasCode
                      ? 'cursor-not-allowed border-themed bg-themed-secondary opacity-50'
                      : selectedPlanId === plan.id
                        ? 'border-primary-500 bg-primary-500/10'
                        : 'border-themed hover:border-themed hover:bg-themed-hover'
                  ]"
                >
                  <input
                    v-model="selectedPlanId"
                    type="radio"
                    :value="plan.id"
                    :disabled="plan.hasCode"
                    class="h-4 w-4"
                  />
                  <div class="min-w-0 flex-1">
                    <div class="flex items-center gap-2">
                      <span class="font-medium text-themed">{{ plan.name }}</span>
                      <span v-if="plan.hasCode" class="text-xs text-themed-muted">({{ $t('aff.alreadyCreated') }})</span>
                    </div>
                    <div class="text-xs text-themed-muted">{{ plan.packageName }} · <span class="font-mono tabular-nums">¥{{ (parseFloat(plan.price) / 100).toFixed(2) }}</span></div>
                  </div>
                </label>
              </div>
            </div>

            <!-- 固定折扣说明 -->
            <div class="mt-5 border-t border-themed pt-4">
              <div class="flex items-center justify-between">
                <div>
                  <label class="text-sm font-medium text-themed">{{ $t('aff.fixedRate') }}</label>
                  <p class="mt-0.5 text-xs text-themed-muted">{{ $t('aff.fixedRateHint') }}</p>
                </div>
                <div class="text-right">
                  <div class="font-mono text-2xl font-bold text-themed tabular-nums">5%</div>
                  <div class="text-xs text-themed-muted">{{ $t('aff.discount') }} 5% / {{ $t('aff.commission') }} 5%</div>
                </div>
              </div>
            </div>
          </div>
          
          <div class="modal-footer">
            <button class="btn btn-ghost" :disabled="createCodeLoading" @click="showCreateCodeModal = false">{{ $t('common.cancel') }}</button>
            <button
              class="btn btn-primary"
              :disabled="createCodeLoading || selectedPlanId === null"
              @click="createAffCode"
            >
              {{ createCodeLoading ? $t('common.processing') : $t('common.create') }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>

    <!-- 转化申请弹窗 -->
    <Teleport to="body">
      <div v-if="showConvertModal" class="modal-overlay" @click.self="!convertLoading && (showConvertModal = false)">
        <div v-dialog-focus aria-labelledby="dialog-Convert" @keydown.esc.stop="!convertLoading && (showConvertModal = false)" class="modal-content max-w-md">
          <div class="modal-header">
            <h3 id="dialog-Convert" class="modal-title">{{ $t('aff.convertModal.title') }}</h3>
            <button :aria-label="t('common.close')" :disabled="convertLoading" class="btn btn-ghost btn-sm" @click="showConvertModal = false">
              <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>
          
          <div class="modal-body space-y-4">
            <div>
              <label class="mb-1 block text-sm font-medium text-themed-muted">{{ $t('aff.convertModal.currentBalance') }}</label>
              <div class="font-mono text-2xl font-bold text-themed tabular-nums">¥{{ affStatus?.currentBalance.toFixed(2) || '0.00' }}</div>
            </div>

            <div>
              <label class="mb-2 block text-sm font-medium text-themed-muted">{{ $t('aff.convertModal.amount') }}</label>
              <div class="relative">
                <span class="absolute left-3 top-1/2 -translate-y-1/2 font-medium text-themed-muted">¥</span>
                <input
                  v-model.number="convertAmount"
                  type="number"
                  class="input w-full pl-8 font-mono tabular-nums"
                  :max="affStatus?.currentBalance || 0"
                  min="2"
                  step="0.01"
                />
              </div>
              <p class="mt-1 text-xs text-themed-muted">{{ $t('aff.convertModal.minAmount') }}</p>
            </div>

            <div class="rounded-lg border border-amber-500/20 bg-amber-500/10 p-3">
              <div class="flex items-start gap-2 text-sm text-[var(--warning)]">
                <svg class="mt-0.5 h-4 w-4 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-3L13.732 4c-.77-1.333-2.694-1.333-3.464 0L3.34 16c-.77 1.333.192 3 1.732 3z" />
                </svg>
                <span>{{ $t('aff.convertModal.hint') }}</span>
              </div>
            </div>
          </div>
          
          <div class="modal-footer">
            <button class="btn btn-ghost" :disabled="convertLoading" @click="showConvertModal = false">{{ $t('common.cancel') }}</button>
            <button
              class="btn btn-primary"
              :disabled="convertLoading || convertAmount < 0.1 || convertAmount > (affStatus?.currentBalance || 0)"
              @click="submitConvert"
            >
              {{ convertLoading ? $t('common.processing') : $t('aff.convertModal.submit') }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>

    <!-- AFF 榜单弹窗 -->
    <Teleport to="body">
      <div v-if="showLeaderboardModal" class="modal-overlay" @click.self="showLeaderboardModal = false">
        <div v-dialog-focus aria-labelledby="dialog-Leaderboard" @keydown.esc.stop="showLeaderboardModal = false" class="modal-content max-w-md">
          <div class="modal-header">
            <div class="flex items-center gap-2">
              <h3 id="dialog-Leaderboard" class="modal-title">{{ $t('aff.leaderboard.title') }}</h3>
            </div>
            <button :aria-label="t('common.close')" class="btn btn-ghost btn-sm" @click="showLeaderboardModal = false">
              <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>
          
          <div class="modal-body p-0">
            <!-- 加载中 -->
            <div v-if="leaderboardLoading" class="p-8 text-center text-themed-muted">
              {{ $t('common.loading') }}...
            </div>
            
            <!-- 空状态 -->
            <div v-else-if="leaderboard.length === 0" class="p-8 text-center">
              <div class="w-16 h-16 mx-auto mb-4 rounded-full bg-themed-secondary flex items-center justify-center">
                <svg class="w-8 h-8 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 19v-6a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2h2a2 2 0 002-2zm0 0V9a2 2 0 012-2h2a2 2 0 012 2v10m-6 0a2 2 0 002 2h2a2 2 0 002-2m0 0V5a2 2 0 012-2h2a2 2 0 012 2v14a2 2 0 01-2 2h-2a2 2 0 01-2-2z" />
                </svg>
              </div>
              <p class="text-themed-muted">{{ $t('aff.leaderboard.empty') }}</p>
            </div>
            
            <!-- 榜单列表 -->
            <div v-else class="divide-y divide-themed">
              <div
                v-for="(entry, index) in leaderboard"
                :key="entry.rank"
                class="flex items-center justify-between px-4 py-3 transition-all duration-300"
                :class="[
                  entry.isCurrentUser ? 'bg-primary-500/10' : 'hover:bg-themed-hover',
                ]"
                :style="{ animationDelay: `${index * 50}ms` }"
              >
                <div class="flex items-center gap-3">
                  <!-- 排名 -->
                  <div
                    class="flex h-8 w-8 items-center justify-center rounded-full font-mono text-sm font-bold tabular-nums"
                    :class="getRankStyle(entry.rank)"
                  >
                    <span v-if="entry.rank <= 3">{{ getRankEmoji(entry.rank) }}</span>
                    <span v-else>{{ entry.rank }}</span>
                  </div>
                  <!-- 用户名 -->
                  <div class="flex flex-col">
                    <span
                      class="font-medium"
                      :class="entry.isCurrentUser ? 'text-primary-600 dark:text-primary-300' : 'text-themed'"
                    >
                      {{ entry.username }}
                    </span>
                    <span v-if="entry.isCurrentUser" class="text-xs text-primary-600 dark:text-primary-300">
                      {{ $t('aff.leaderboard.you') }}
                    </span>
                  </div>
                </div>
                <!-- 收益金额 -->
                <div class="text-right">
                  <span class="font-mono font-semibold text-[var(--success)] tabular-nums">¥{{ entry.totalEarnings.toFixed(2) }}</span>
                </div>
              </div>
            </div>
          </div>
          
          <div class="modal-footer border-t border-themed">
            <button class="btn btn-primary w-full" @click="showLeaderboardModal = false">
              {{ $t('common.close') }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>

    <!-- 服务条款弹窗 -->
    <TermsOfServiceModal
      :show="showTermsModal"
      @close="showTermsModal = false"
    />
  </div>
</template>

<style scoped>
.wallet-page,
.modal-body {
  overflow-wrap: anywhere;
}

.wallet-balance-panel {
  min-width: 0;
}

.wallet-summary-grid {
  display: grid;
  min-width: 0;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  overflow: hidden;
  border: 1px solid color-mix(in srgb, var(--border) 86%, transparent);
  border-radius: 0.75rem;
  background: color-mix(in srgb, var(--card) 94%, var(--muted));
  box-shadow: var(--surface-shadow);
}

.wallet-stat-card {
  display: flex;
  min-width: 0;
  align-items: flex-start;
  gap: 0.75rem;
  min-height: 7.25rem;
  padding: 1rem 1.125rem;
  border-right: 1px solid color-mix(in srgb, var(--border) 78%, transparent);
}

.wallet-stat-card:last-child {
  border-right: 0;
}

.wallet-stat-card-skeleton {
  background: linear-gradient(90deg, color-mix(in srgb, var(--muted) 55%, transparent), color-mix(in srgb, var(--card) 80%, transparent), color-mix(in srgb, var(--muted) 55%, transparent));
  background-size: 220% 100%;
  animation: wallet-shimmer 1.35s ease-in-out infinite;
}

.wallet-stat-icon,
.wallet-heading-icon,
.wallet-inline-icon {
  display: inline-flex;
  flex: 0 0 auto;
  align-items: center;
  justify-content: center;
  border-radius: 0.625rem;
}

.wallet-stat-icon {
  width: 2rem;
  height: 2rem;
}

.wallet-heading-icon {
  width: 2.25rem;
  height: 2.25rem;
}

.wallet-inline-icon {
  width: 2rem;
  height: 2rem;
}

.wallet-stat-icon--emerald,
.wallet-heading-icon--emerald {
  color: var(--success);
  background: color-mix(in srgb, var(--success) 14%, var(--card));
}

.wallet-stat-icon--blue,
.wallet-inline-icon--blue {
  color: var(--info);
  background: color-mix(in srgb, var(--info) 14%, var(--card));
}

.wallet-stat-icon--violet {
  color: var(--primary);
  background: color-mix(in srgb, var(--primary) 14%, var(--card));
}

.wallet-inline-icon--amber {
  color: var(--warning);
  background: color-mix(in srgb, var(--warning) 14%, var(--card));
}

.wallet-stat-label,
.wallet-section-label {
  color: var(--muted-foreground);
  font-size: 0.75rem;
  font-weight: 600;
  line-height: 1.35;
}

.wallet-stat-value {
  display: block;
  margin-top: 0.45rem;
  overflow-wrap: anywhere;
  color: var(--foreground);
  font-family: var(--font-mono, ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace);
  font-size: clamp(1.1rem, 1.7vw, 1.45rem);
  font-variant-numeric: tabular-nums;
  letter-spacing: -0.025em;
  line-height: 1.1;
}

.wallet-stat-hint {
  display: block;
  margin-top: 0.5rem;
  overflow-wrap: anywhere;
  color: var(--muted-foreground);
  font-size: 0.6875rem;
  line-height: 1.35;
}

.wallet-recharge-card,
.wallet-referral-card {
  min-width: 0;
  overflow: hidden;
  border: 1px solid color-mix(in srgb, var(--border) 86%, transparent);
  border-radius: 0.75rem;
  background: color-mix(in srgb, var(--card) 94%, var(--muted));
  box-shadow: var(--surface-shadow);
}

.wallet-card-heading {
  display: flex;
  min-width: 0;
  align-items: center;
  justify-content: space-between;
  gap: 1rem;
  padding: 1.125rem 1.25rem;
  border-bottom: 1px solid color-mix(in srgb, var(--border) 78%, transparent);
}

.wallet-card-title {
  color: var(--foreground);
  font-size: 1.05rem;
  font-weight: 700;
  line-height: 1.3;
}

.wallet-card-subtitle {
  margin-top: 0.25rem;
  color: var(--muted-foreground);
  font-size: 0.75rem;
  line-height: 1.4;
}

.wallet-recharge-body {
  display: grid;
  gap: 1.125rem;
  padding: 1.25rem;
}

.wallet-amount-grid {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 0.75rem;
}

.wallet-amount-option {
  display: flex;
  min-width: 0;
  min-height: 5rem;
  flex-direction: column;
  align-items: flex-start;
  justify-content: center;
  gap: 0.35rem;
  padding: 0.75rem;
  border: 1px solid color-mix(in srgb, var(--border) 88%, transparent);
  border-radius: 0.625rem;
  color: var(--foreground);
  background: color-mix(in srgb, var(--muted) 58%, transparent);
  text-align: left;
  transition: border-color 150ms ease, background-color 150ms ease, transform 150ms ease;
}

.wallet-amount-option:hover {
  border-color: color-mix(in srgb, var(--primary) 55%, var(--border));
  background: color-mix(in srgb, var(--primary) 8%, var(--card));
  transform: translateY(-1px);
}

.wallet-amount-option[aria-pressed='true'] {
  border-color: color-mix(in srgb, var(--primary) 72%, var(--border));
  background: color-mix(in srgb, var(--primary) 13%, var(--card));
  box-shadow: 0 0 0 1px color-mix(in srgb, var(--primary) 18%, transparent);
}

.wallet-amount-option strong {
  font-family: var(--font-mono, ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace);
  font-size: 1rem;
  font-variant-numeric: tabular-nums;
  line-height: 1.2;
}

.wallet-amount-option span {
  overflow: hidden;
  color: var(--muted-foreground);
  font-size: 0.6875rem;
  line-height: 1.35;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.wallet-custom-amount {
  display: grid;
  gap: 0.5rem;
}

.wallet-custom-amount-row {
  display: flex;
  min-width: 0;
  align-items: center;
  gap: 0.75rem;
}

.wallet-payable-amount {
  display: flex;
  min-width: 10rem;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  padding: 0.75rem 0.875rem;
  border: 1px solid color-mix(in srgb, var(--border) 88%, transparent);
  border-radius: 0.625rem;
  color: var(--muted-foreground);
  font-size: 0.75rem;
  white-space: nowrap;
}

.wallet-payable-amount strong {
  color: var(--foreground);
  font-family: var(--font-mono, ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace);
  font-size: 0.875rem;
  font-variant-numeric: tabular-nums;
}

.wallet-payment-callout {
  display: flex;
  min-width: 0;
  align-items: center;
  justify-content: space-between;
  gap: 1rem;
  padding-top: 1rem;
  border-top: 1px solid color-mix(in srgb, var(--border) 78%, transparent);
}

.wallet-referral-card {
  display: flex;
  min-width: 0;
  align-items: center;
  gap: 0.75rem;
  padding: 1rem 1.25rem;
}

.wallet-referral-title {
  color: var(--foreground);
  font-size: 0.875rem;
  font-weight: 700;
}

.wallet-referral-description {
  display: -webkit-box;
  margin-top: 0.25rem;
  overflow: hidden;
  color: var(--muted-foreground);
  font-size: 0.75rem;
  line-height: 1.4;
  -webkit-box-orient: vertical;
  -webkit-line-clamp: 2;
}

@keyframes wallet-shimmer {
  from { background-position: 100% 0; }
  to { background-position: -100% 0; }
}

@media (max-width: 767px) {
  .wallet-summary-grid {
    grid-template-columns: 1fr;
  }

  .wallet-stat-card {
    min-height: 5.75rem;
    border-right: 0;
    border-bottom: 1px solid color-mix(in srgb, var(--border) 78%, transparent);
  }

  .wallet-stat-card:last-child {
    border-bottom: 0;
  }

  .wallet-amount-grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}

@media (max-width: 520px) {
  .wallet-card-heading,
  .wallet-payment-callout,
  .wallet-referral-card,
  .wallet-custom-amount-row {
    align-items: stretch;
    flex-direction: column;
  }

  .wallet-card-heading .btn,
  .wallet-payment-callout .btn,
  .wallet-referral-card .btn {
    width: 100%;
    justify-content: center;
  }

  .wallet-payable-amount {
    min-width: 0;
  }
}

.wallet-tag {
  border-color: color-mix(in srgb, currentColor 18%, transparent);
  background: color-mix(in srgb, currentColor 10%, transparent);
}

.wallet-option {
  min-width: 0;
  white-space: normal;
}

.wallet-option[aria-pressed='true'] {
  color: var(--primary);
  border-color: var(--primary);
  background: color-mix(in srgb, var(--primary) 10%, var(--card));
}

.wallet-option[aria-pressed='true']:not(:disabled):hover {
  background: color-mix(in srgb, var(--primary) 16%, var(--card));
}
</style>
