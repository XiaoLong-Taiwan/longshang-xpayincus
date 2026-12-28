<script setup lang="ts">
import { confirmAction } from '@/composables/useActionConfirmation'
// 为 KeepAlive exclude 匹配定义组件名称
defineOptions({
  name: 'InstanceDetailView'
})

import { ref, computed, onMounted, onUnmounted, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { onClickOutside } from '@vueuse/core'
import { Check, ChevronDown, Pencil, Power, RefreshCw, RotateCcw, Send, Trash2 } from 'lucide-vue-next'
import api from '@/api'
const adminApi = () => import('@/api/admin')
import { useAuthStore } from '@/stores/auth'
import { useThemeStore } from '@/stores/theme'
import SkeletonLoader from '@/components/SkeletonLoader.vue'
import { useToast } from '@/stores/toast'
import { useConfigStore } from '@/stores/config'
import InstanceInfoTab from '@/components/instance/InstanceInfoTab.vue'
import InstanceMonitoringPanel from '@/components/instances/InstanceMonitoringPanel.vue'
import InstanceNetworkTab from '@/components/instance/InstanceNetworkTab.vue'
import InstanceQuotaTab from '@/components/instance/InstanceQuotaTab.vue'
import InstanceConfigTab from '@/components/instance/InstanceConfigTab.vue'
import InstanceLogsTab from '@/components/instance/InstanceLogsTab.vue'
import BackupManager from '@/components/BackupManager.vue'
import SnapshotManager from '@/components/SnapshotManager.vue'
import TrafficStats from '@/components/instance/TrafficStats.vue'
import AddPortModal from '@/components/instance/modals/AddPortModal.vue'
import PortConflictModal from '@/components/instance/modals/PortConflictModal.vue'
import { hostDetailPath, instancesPath, isAdminEntry, transfersPath, ticketsPath } from '@/utils/app-paths'
import RebuildModal from '@/components/instance/modals/RebuildModal.vue'
import RecreateModal from '@/components/instance/modals/RecreateModal.vue'
import TransferModal from '@/components/instance/modals/TransferModal.vue'
import ConfigEditModal from '@/components/instance/modals/ConfigEditModal.vue'
import RenewModal from '@/components/instance/modals/RenewModal.vue'
import ApplyAffCodeModal from '@/components/instance/modals/ApplyAffCodeModal.vue'
import ChangePlanModal from '@/components/instance/modals/ChangePlanModal.vue'
import DestroyInstanceModal from '@/components/instance/modals/DestroyInstanceModal.vue'
import TerminalModal from '@/components/instance/TerminalModal.vue'
import InstanceDisplayIcon from '@/components/InstanceDisplayIcon.vue'
import InstanceBadgeModal from '@/components/instance/InstanceBadgeModal.vue'
import AnnouncementIcon from '@/components/icons/AnnouncementIcon.vue'
import { instancePowerStatus, publicIPv4, publicIPv6 } from '@/utils/instanceUX'
import { translateError } from '@/utils/errorHandler'
import { freeSiteCopy, getFreeSiteBillingCycleLabel, getFreeSiteBillingCycleShort } from '@/utils/freeSiteFun'
import type { Instance, InstanceWithDetails, Snapshot, UserQuota, UpdateInstanceRequest, Package, CloudInitState, CloudInitStatusResponse } from '@/types/api'
import { useInstanceMonitoring } from '@/composables/useInstanceMonitoring'

// 格式化镜像名称：优先使用 imageName，否则去掉 images: 前缀
function formatImageName(image: string, imageName?: string | null): string {
  if (imageName) return imageName
  return image?.replace(/^images:/, '') || ''
}

// 获取付费实例的图标类型
function getInstanceIconType(inst: { instanceType?: string; host?: { name?: string } } | null): 'pro' | 'prime' | 'peer' {
  if (!inst) return 'pro'

  // 如果节点名称以 PEER 开头（不区分大小写），则是托管实例，显示 peer 图标
  const hostName = inst.host?.name || ''
  if (/^PEER\d/i.test(hostName)) {
    return 'peer'
  }

  // 根据实例类型判断：虚拟机显示 prime，容器显示 pro
  return inst.instanceType === 'vm' ? 'prime' : 'pro'
}

const { t } = useI18n()

const route = useRoute()
const router = useRouter()
const toast = useToast()
const themeStore = useThemeStore()
const authStore = useAuthStore()
const configStore = useConfigStore()
const instanceMonitoring = useInstanceMonitoring()

interface CustomerSelfServiceApi {
  billing: {
    setAutoRenew: (instanceId: number, autoRenew: boolean) => Promise<{
      message: string
      autoRenew: boolean
    }>
    getDestroyInfo: (instanceId: number) => Promise<unknown>
    destroyInstance: (instanceId: number, options?: { feeWaiver?: string }) => Promise<{
      success: boolean
      message: string
      refundAmount: number
      feeAmount: number
      isFirstTime: boolean
      isFreeInstance: boolean
    }>
  }
  checkin: {
    redeem: (redeemCode: string, instanceId: number) => Promise<{
      codeType: string
      actualAdded: number
    }>
  }
  transfers: {
    list: (type: 'sent' | 'received', params?: { status?: string; page?: number; pageSize?: number }) => Promise<{
      transfers: Array<{ instanceId: number }>
      totalPages: number
    }>
  }
}

const customerSelfServiceApi = api as typeof api & CustomerSelfServiceApi

// 获取返回路径：如果是从宿主机页面进入，则返回到宿主机页面
function getReturnPath(): string {
  const fromHost = route.query.fromHost as string | undefined
  if (fromHost) {
    // 验证 hostId 是否为有效数字
    const hostId = parseInt(fromHost, 10)
    if (!isNaN(hostId) && hostId > 0) {
      return hostDetailPath(hostId)
    }
    // 如果 hostId 无效，返回实例列表
    return instancesPath()
  }
  return instancesPath()
}

// 标签页状态
type TabType = 'info' | 'monitoring' | 'network' | 'traffic' | 'snapshots' | 'backups' | 'quota' | 'config' | 'logs'
const activeTab = ref<TabType>('info')
const maskAddresses = ref(true)
const lastChecked = ref<Date>()
const waitingForPower = ref(false)
const taskQueryFailed = ref(false)
let instanceGeneration = 0
let detailRequest = 0
let trafficRequest = 0
let taskGeneration = 0
let transferRequest = 0

function currentInstance() {
  const generation = instanceGeneration
  const id = Number(route.params.id)
  return () => generation === instanceGeneration && isComponentMounted.value && isInstanceDetailRouteName(route.name)
    && Number(route.params.id) === id && instance.value?.id === id
}

const instanceDetailRouteNames = new Set(['instance-detail', 'admin-instance-detail'])

function isInstanceDetailRouteName(name: unknown): boolean {
  return typeof name === 'string' && instanceDetailRouteNames.has(name)
}

// 实例数据
const instance = ref<InstanceWithDetails | null>(null)
const addresses = computed(() => {
  if (!instance.value) return []
  return [publicIPv4(instance.value), publicIPv6(instance.value)].filter((ip): ip is string => !!ip)
})
const loading = ref<boolean>(true)
const loadError = ref<string>('')
const actionLoading = ref<string>('')
const copied = ref<string>('')
const showPassword = ref<Record<string, boolean>>({})  // 用于控制密码显示/隐藏
const instancePassword = ref<Record<string, string | null>>({})  // 存储实例密码
const showChangePassword = ref(false)
const newRootPassword = ref('')
const confirmRootPassword = ref('')
const changePasswordLoading = ref(false)

// 资源统计
interface ResourceStats {
  memory: { usage: number; limit: number; usagePercent: number }
  disk: { usage: number; limit: number; usagePercent: number }
  network: { bytesReceived: number; bytesSent: number }
}
const stats = ref<ResourceStats>({
  memory: { usage: 0, limit: 0, usagePercent: 0 },
  disk: { usage: 0, limit: 0, usagePercent: 0 },
  network: { bytesReceived: 0, bytesSent: 0 }
})
const statsLoading = ref<boolean>(false)

// 流量数据
interface TrafficData {
  monthlyUsed: string
  monthlyUsedFormatted: string
  monthlyLimit: string | null
  monthlyLimitFormatted: string | null
  trafficStatus: 'NORMAL' | 'WARNING' | 'LIMITED'
  percentage: number
}
const trafficData = ref<TrafficData | null>(null)
const trafficLoading = ref<boolean>(false)

// 端口映射
const showAddPortModal = ref<boolean>(false)
const portLoading = ref<boolean>(false)
const portError = ref<string>('')
// 端口冲突解决
const showPortConflictModal = ref<boolean>(false)
const portConflicts = ref<Array<{ publicPort: number; suggestedPort: number | null }>>([])// 用于冲突解决后重新提交的原始数据
const pendingBatchPortData = ref<{
  protocol: 'tcp' | 'udp' | 'both'
  privatePortStart: number
  privatePortEnd: number
  publicPortStart?: number
  publicPortEnd?: number
  remark?: string
} | null>(null)

// 快照 - 现在使用 SnapshotManager 组件
const snapshots = ref<Snapshot[]>([]) // Still needed for quota tab

// 重命名
const showRenameModal = ref<boolean>(false)
const renameLoading = ref<boolean>(false)
const newInstanceName = ref<string>('')

// 重装
const showRebuildModal = ref<boolean>(false)
const rebuildLoading = ref<boolean>(false)

// 重建
const showRecreateModal = ref<boolean>(false)
const recreateLoading = ref<boolean>(false)

interface ImageOption {
  incusAlias: string
  name: string
  description: string | null
  icon?: string | null
}

// 转移
const showTransferModal = ref<boolean>(false)
const hasPendingTransfer = ref<boolean>(false)

// 续费弹窗
const showRenewModal = ref<boolean>(false)
const showApplyAffModal = ref<boolean>(false)

// 自动续费弹窗
const showAutoRenewModal = ref<boolean>(false)
const autoRenewLoading = ref<boolean>(false)

// 变更方案弹窗
const showChangePlanModal = ref<boolean>(false)

// 销毁弹窗
const showDestroyModal = ref<boolean>(false)
const destroyLoading = ref<boolean>(false)
const errorDestroyLoading = ref<boolean>(false)
const destroyInfo = ref<{
  canDestroy: boolean
  cannotDestroyReason: string
  isFreeInstance: boolean
  isFirstTime: boolean
  rules: { feeRate: number }
  refund: { remainingDays: number; remainingValue: number; feeRate: number; feeAmount: number; refundAmount: number; destroyCount: number; maxRefundable: number }
  instance: { id: number; name: string; hostName: string; planName: string | null }
} | null>(null)

// 复制
const showCloneModal = ref<boolean>(false)
const cloneLoading = ref<boolean>(false)
const showInstanceBadgeModal = ref<boolean>(false)

// 封停/解封
const suspendLoading = ref<boolean>(false)
const showSuspendModal = ref<boolean>(false)
const suspendReason = ref<string>('')

// 同步状态
const syncStatusLoading = ref<boolean>(false)

// 重新分配 IPv6
const reassignIpv6Loading = ref<boolean>(false)

const availableImages = ref<ImageOption[]>([])
interface SshKeyOption {
  id: number
  name: string
}
const sshKeys = ref<SshKeyOption[]>([])

// 实例配额
interface InstanceQuotaForm {
  portLimit: number | null
  snapshotLimit: number | null
}
const instanceQuotaForm = ref<InstanceQuotaForm>({
  portLimit: null,
  snapshotLimit: null
})
const quotaSaving = ref<boolean>(false)
const quotaError = ref<string>('')
const userQuota = ref<UserQuota | null>(null) // 用户配额信息
interface RemainingQuota {
  port: number
  snapshot: number
}
const remainingQuota = ref<RemainingQuota>({ // 剩余额度
  port: 0,
  snapshot: 0
})

// 配置编辑
const showConfigEditModal = ref<boolean>(false)
const configEditLoading = ref<boolean>(false)
const instancePackage = ref<Package | null>(null)

// 兑换资源
const showRedeemModal = ref<boolean>(false)
const redeemCodeInput = ref<string>('')
const redeemLoading = ref<boolean>(false)


// 检查是否可以删除实例（根据套餐设置和付费状态）
// 注意：宿主机拥有者不受套餐限制，可以删除其宿主机上的所有实例
const canDeleteInstance = computed<boolean>(() => {
  if (!instance.value) return false

  // 宿主机拥有者不受套餐限制
  const inst = instance.value as { isHostOwner?: boolean } | null
  if (inst?.isHostOwner === true) return true

  // 付费实例禁止删除（无论套餐是否允许）
  if (instance.value.packagePlanId) return false

  // 没有套餐时允许删除
  if (!instance.value.package_id) return true

  // 套餐信息未加载时不允许（避免误删）
  if (!instancePackage.value) return false

  // 只有明确设置为true时才允许删除
  return (instancePackage.value as any).allow_instance_deletion === true
})

// 敏感操作验证

// 终端模态框
const showTerminalModal = ref<boolean>(false)
const showInstanceActions = ref(false)
const instanceActionsGroup = ref<HTMLElement | null>(null)
const instanceActionsToggle = ref<HTMLButtonElement | null>(null)

onClickOutside(instanceActionsGroup, () => closeInstanceActions())

function closeInstanceActions(restoreFocus = false): void {
  showInstanceActions.value = false
  if (restoreFocus) instanceActionsToggle.value?.focus()
}

function handleInstanceActionsFocusOut(event: FocusEvent): void {
  const nextTarget = event.relatedTarget
  if (!(nextTarget instanceof Node) || instanceActionsGroup.value?.contains(nextTarget)) return
  // 讓外部點擊先送達，避免手機面板收合時移走正在點擊的控制項。
  if (!isAdminEntry && nextTarget instanceof Element && nextTarget.matches(':active')) return
  closeInstanceActions()
}

const terminalConnected = ref<boolean>(false)
const terminalSessionActive = ref<boolean>(false)  // 终端会话是否存在（无论连接状态）
const terminalForceDisconnect = ref<boolean>(false)
const terminalTabCount = ref<number>(0)  // 终端标签数量

// Cloud-init 初始化状态
const cloudInitReady = ref<boolean>(true) // 默认 true，只有检测到未完成时才显示提示
const cloudInitState = ref<CloudInitState | null>(null)
const cloudInitChecking = ref<boolean>(false)
const cloudInitManualCompleting = ref<boolean>(false)
let cloudInitRetryCount = 0 // 重试计数器
let cloudInitRetryTimer: ReturnType<typeof setTimeout> | null = null // 重试定时器
const CLOUD_INIT_AUTO_RETRY_DELAY_MS = 10000
const CLOUD_INIT_MAX_AUTO_RETRIES = 12

let refreshInterval: ReturnType<typeof setInterval> | null = null
let isComponentMounted = ref<boolean>(true)  // 组件挂载状态标志
let monitoringBinding = ''

function connectInstanceMonitoring(): void {
  if (!instance.value?.id) return
  const hostId = Number((instance.value as any).hostId ?? (instance.value as any).host_id ?? instance.value.host?.id)
  if (!Number.isFinite(hostId) || hostId <= 0) return
  const monitoringName = String((instance.value as any).incusId ?? (instance.value as any).incus_id ?? instance.value.name ?? '')
  if (!monitoringName) return
  const binding = `${instance.value.id}:${hostId}:${monitoringName}`
  if (binding === monitoringBinding) return
  monitoringBinding = binding
  instanceMonitoring.connect(instance.value.id)
}

function openTerminal(): void {
  if (!instance.value || !isRunning.value) return
  showInstanceActions.value = false
  showTerminalModal.value = true
}

async function changeRootPassword(): Promise<void> {
  if (!instance.value || changePasswordLoading.value) return
  if (newRootPassword.value !== confirmRootPassword.value) {
    toast.error(t('instance.detail.password.mismatch', 'Passwords do not match'))
    return
  }
  changePasswordLoading.value = true
  try {
    await api.instances.changePassword(instance.value.id, { newPassword: newRootPassword.value })
    clearInstancePassword()
    newRootPassword.value = ''
    confirmRootPassword.value = ''
    showChangePassword.value = false
    toast.success(t('instance.detail.password.changed', 'Password changed'))
  } catch (error) {
    toast.error(translateError(error))
  } finally {
    changePasswordLoading.value = false
  }
}

function refreshDetail() {
  if (isComponentMounted.value && !document.hidden && !loading.value) void loadInstance()
}

function handleDetailVisibility() {
  if (document.hidden) return
  refreshDetail()
  if (!isAdminEntry && instance.value) void checkPendingTransfer()
}

onMounted(async () => {
  isComponentMounted.value = true
  const generation = instanceGeneration
  document.addEventListener('visibilitychange', handleDetailVisibility)
  await configStore.loadPublicConfig()
  if (!isComponentMounted.value || generation !== instanceGeneration) return
  refreshInterval = setInterval(refreshDetail, 5000)
  await loadInstance()
})

onUnmounted(() => {
  document.removeEventListener('visibilitychange', handleDetailVisibility)
  instanceGeneration++
  clearInstancePassword()
  isComponentMounted.value = false
  if (refreshInterval) {
    clearInterval(refreshInterval)
    refreshInterval = null
  }
  instanceMonitoring.disconnect()
  monitoringBinding = ''
  // 清理任务轮询
  if (taskPollingInterval) {
    clearInterval(taskPollingInterval)
    taskPollingInterval = null
  }
  // 清理 cloud-init 重试定时器
  if (cloudInitRetryTimer) {
    clearTimeout(cloudInitRetryTimer)
    cloudInitRetryTimer = null
  }
})

// 监听标签页变化以加载数据
watch(activeTab, async (tab: TabType) => {
  if (tab === 'quota') {
    // 并行加载配额相关数据，加快标签页加载速度
    await Promise.all([
      loadInstance(),
      loadSnapshotsForQuota(),
      loadUserQuota()
    ])
  }
  // 快照加载由 SnapshotManager 组件处理
})

const isRunning = computed<boolean>(() => {
  const s = instance.value?.status?.toLowerCase()
  return s === 'running'
})

const isStopped = computed<boolean>(() => {
  const s = instance.value?.status?.toLowerCase()
  return s === 'stopped'
})

const isSuspended = computed<boolean>(() => {
  const s = instance.value?.status?.toLowerCase()
  return s === 'suspended'
})

const canDestroyExpiredSuspendedPaidInstance = computed<boolean>(() => {
  if (!instance.value || !isSuspended.value) return false
  return instance.value.suspend_reason === 'expired'
    && !!instance.value.packagePlanId
    && !!instance.value.expires_at
    && new Date(instance.value.expires_at).getTime() <= Date.now()
})

const destroyButtonDisabled = computed<boolean>(() =>
  isSuspended.value && !canDestroyExpiredSuspendedPaidInstance.value
)

const subscriptionRemainingDays = computed<number>(() =>
  getRemainingDays(instance.value?.expires_at ?? null)
)

const subscriptionRemainingDisplay = computed(() =>
  getRemainingDaysDisplay(subscriptionRemainingDays.value, instance.value?.expires_at ?? null)
)

const subscriptionAutoRenewEnabled = computed<boolean>(() =>
  Boolean((instance.value as any)?.autoRenew)
)

const showPaidSubscriptionCard = computed<boolean>(() =>
  !isAdminEntry && Boolean((instance.value as any)?.planName && instance.value?.expires_at)
)

const isError = computed<boolean>(() => {
  const s = instance.value?.status?.toLowerCase()
  return s === 'error'
})

// AUTH004: 节点所有者权限控制
// 节点所有者可以操作实例（启停/删除/快照），但不能执行仅所有者的操作
const isHostOwnerOnly = computed<boolean>(() => {
  // 仅当用户是节点所有者但不是实例所有者时，才限制某些操作
  // 后端返回 isHostOwner = true 表示是节点所有者
  // 后端返回 isInstanceOwner = true 表示同时也是实例所有者
  const inst = instance.value as { isHostOwner?: boolean; isInstanceOwner?: boolean } | null
  return inst?.isHostOwner === true && inst?.isInstanceOwner !== true
})

// 节点所有者禁止的操作：转移、重建、端口映射
const canTransfer = computed<boolean>(() => !isHostOwnerOnly.value)
const canRebuild = computed<boolean>(() => !isHostOwnerOnly.value)
const hasCloudInitManualPermission = computed<boolean>(() => !isHostOwnerOnly.value)
// 复制功能仅限宿主机所有者
const canClone = computed<boolean>(() => {
  const inst = instance.value as { isHostOwner?: boolean } | null
  return inst?.isHostOwner === true
})
// 封停/解封功能仅限宿主机所有者
const canSuspend = computed<boolean>(() => {
  const inst = instance.value as { isHostOwner?: boolean } | null
  return inst?.isHostOwner === true
})
const canSyncStatus = computed<boolean>(() => {
  const inst = instance.value
  return !!inst && (inst.isHostOwner === true || inst.isInstanceOwner === true)
})
const canManagePorts = computed<boolean>(() => !isHostOwnerOnly.value)

const instanceHostName = computed<string>(() => {
  const host = (instance.value as any)?.host
  if (typeof host === 'string') return host
  return host?.name || '-'
})

// 监听路由参数变化，重新加载实例数据
watch(() => route.params.id, async (newId, oldId) => {
  if (newId !== oldId) {
    instanceGeneration++
    detailRequest++
    stopTaskPolling()
    taskQueryFailed.value = false
    waitingForPower.value = false
    lastChecked.value = undefined
    powerAction.value = ''
    maskAddresses.value = true
    trafficLoading.value = statsLoading.value = false
    showTerminalModal.value = false
    terminalConnected.value = false
    terminalSessionActive.value = false
    terminalForceDisconnect.value = false
    terminalTabCount.value = 0
    instanceMonitoring.disconnect()
    monitoringBinding = ''
    // 如果路由参数从有效变为无效，或者路由名称变化，清除定时器
    if (!newId || !isInstanceDetailRouteName(route.name)) {
      if (refreshInterval) {
        clearInterval(refreshInterval)
        refreshInterval = null
      }
    } else {
      // 切换到新实例，先清除所有定时器
      if (refreshInterval) {
        clearInterval(refreshInterval)
        refreshInterval = null
      }
      if (taskPollingInterval) {
        clearInterval(taskPollingInterval)
        taskPollingInterval = null
      }
      if (cloudInitRetryTimer) {
        clearTimeout(cloudInitRetryTimer)
        cloudInitRetryTimer = null
      }
      cloudInitRetryCount = 0

      // 重置所有状态
      loading.value = true
      activeTab.value = 'info'
      instance.value = null
      actionLoading.value = ''
      copied.value = ''
      showPassword.value = {}
      instancePassword.value = {}
      stats.value = {
        memory: { usage: 0, limit: 0, usagePercent: 0 },
        disk: { usage: 0, limit: 0, usagePercent: 0 },
        network: { bytesReceived: 0, bytesSent: 0 }
      }
      trafficData.value = null
      snapshots.value = []
      hasPendingTransfer.value = false
      destroyInfo.value = null

      // 重置配额相关状态
      instanceQuotaForm.value = { portLimit: null, snapshotLimit: null }
      quotaError.value = ''
      userQuota.value = null
      remainingQuota.value = { port: 0, snapshot: 0 }
      instancePackage.value = null

      // 重置 cloud-init 状态
      cloudInitReady.value = true
      cloudInitState.value = null
      cloudInitChecking.value = false
      cloudInitManualCompleting.value = false

      showInstanceActions.value = false

      // 关闭所有弹窗
      showAddPortModal.value = false
      showRenameModal.value = false
      showRebuildModal.value = false
      showRecreateModal.value = false
      showTransferModal.value = false
      showRenewModal.value = false
      showApplyAffModal.value = false
      showAutoRenewModal.value = false
      showChangePlanModal.value = false
      showDestroyModal.value = false
      showCloneModal.value = false
      showSuspendModal.value = false
      showConfigEditModal.value = false

      refreshInterval = setInterval(refreshDetail, 5000)
      await loadInstance()
    }
  }
})

function setDetailTab(tab: TabType) {
  if (!visibleTabs.value.some(item => item.key === tab)) return
  activeTab.value = tab
  if (tab !== route.query.tab) void router.replace({ query: { ...route.query, tab }, hash: route.hash })
}

function readDetailTab() {
  if (!instance.value) return
  activeTab.value = visibleTabs.value.find(item => item.key === route.query.tab)?.key ?? 'info'
}
watch(() => route.query.tab, readDetailTab)

// 監控狀態由 SSE composable 管理
// 注意：必须在 isRunning 定义之后
watch(isRunning, (running: boolean) => {
  // 如果组件已卸载，不执行任何操作
  if (!isComponentMounted.value) return

  if (running) {
    // 实例启动时，延迟检查 cloud-init 状态（等待实例完全就绪）
    cloudInitRetryCount = 0 // 重置重试计数器
    setTimeout(() => {
      if (isComponentMounted.value && isRunning.value) {
        checkCloudInitStatus()
      }
    }, 3000) // 延迟 3 秒再检测
  } else {
    // 实例停止时，重置 cloud-init 状态
    cloudInitReady.value = true
    cloudInitState.value = null
    // 清理重试定时器
    if (cloudInitRetryTimer) {
      clearTimeout(cloudInitRetryTimer)
      cloudInitRetryTimer = null
    }
  }
})

// 检查 Cloud-init 初始化状态
async function checkCloudInitStatus(): Promise<void> {
  if (!instance.value?.id || !isComponentMounted.value) return
  if (cloudInitChecking.value) return

  const current = currentInstance()
  cloudInitChecking.value = true
  try {
    const result = await api.instances.checkCloudInitStatus(instance.value.id) as CloudInitStatusResponse
    if (!current()) return
    cloudInitReady.value = result.ready
    cloudInitState.value = result.state

    if (result.ready) {
      cloudInitRetryCount = 0
      if (cloudInitRetryTimer) {
        clearTimeout(cloudInitRetryTimer)
        cloudInitRetryTimer = null
      }
      return
    }

    // 如果未就绪且重试次数未达上限，自动重试
    if (cloudInitRetryCount < CLOUD_INIT_MAX_AUTO_RETRIES && isComponentMounted.value && isRunning.value) {
      cloudInitRetryCount++
      console.log(`[CloudInit] 未就绪，${CLOUD_INIT_AUTO_RETRY_DELAY_MS / 1000}秒后重试 (${cloudInitRetryCount}/${CLOUD_INIT_MAX_AUTO_RETRIES})`)
      cloudInitRetryTimer = setTimeout(() => {
        if (isComponentMounted.value && isRunning.value) {
          checkCloudInitStatus()
        }
      }, CLOUD_INIT_AUTO_RETRY_DELAY_MS)
    }
  } catch (err) {
    if (!current()) return
    // 检查失败时显示未知状态，允许用户选择重试或手动结束检测
    console.error('Failed to check cloud-init status:', err)
    cloudInitReady.value = false
    cloudInitState.value = 'unknown'
  } finally {
    if (current()) cloudInitChecking.value = false
  }
}

const cloudInitNeedsManualAttention = computed<boolean>(() =>
  cloudInitState.value === 'unknown' || cloudInitState.value === 'agent_unavailable'
)

const cloudInitRetriesExhausted = computed<boolean>(() =>
  !cloudInitReady.value
  && cloudInitState.value === 'running'
  && cloudInitRetryCount >= CLOUD_INIT_MAX_AUTO_RETRIES
)

const canManualCompleteCloudInit = computed<boolean>(() =>
  hasCloudInitManualPermission.value && (cloudInitNeedsManualAttention.value || cloudInitRetriesExhausted.value)
)

const cloudInitBannerTitle = computed<string>(() =>
  cloudInitNeedsManualAttention.value
    ? t('instance.detail.cloudInit.statusUnknown')
    : cloudInitRetriesExhausted.value
      ? t('instance.detail.cloudInit.stalled')
    : t('instance.detail.cloudInit.initializing')
)

const cloudInitBannerShort = computed<string>(() =>
  cloudInitNeedsManualAttention.value
    ? t('instance.detail.cloudInit.shortUnknown')
    : cloudInitRetriesExhausted.value
      ? t('instance.detail.cloudInit.shortStalled')
    : t('instance.detail.cloudInit.short')
)

const cloudInitBannerRetryText = computed<string>(() =>
  cloudInitNeedsManualAttention.value
    ? t('instance.detail.cloudInit.retryUnknown')
    : cloudInitRetriesExhausted.value
      ? t('instance.detail.cloudInit.retryStalled')
    : t('instance.detail.cloudInit.retry')
)

const cloudInitBannerTooltip = computed<string>(() =>
  cloudInitNeedsManualAttention.value
    ? t('instance.detail.cloudInit.clickToRetryUnknown')
    : cloudInitRetriesExhausted.value
      ? t('instance.detail.cloudInit.clickToRetryStalled')
    : t('instance.detail.cloudInit.clickToRetry')
)

async function manualCompleteCloudInit(): Promise<void> {
  if (!instance.value?.id) return

  cloudInitManualCompleting.value = true
  try {
    const result = await api.instances.manualCompleteCloudInit(instance.value.id) as CloudInitStatusResponse
    cloudInitReady.value = result.ready
    cloudInitState.value = result.state
    if (cloudInitRetryTimer) {
      clearTimeout(cloudInitRetryTimer)
      cloudInitRetryTimer = null
    }
    cloudInitRetryCount = 0
    toast.success(t('instance.detail.cloudInit.manualCompleteSuccess'))
  } catch (err) {
    toast.error(translateError(err))
  } finally {
    cloudInitManualCompleting.value = false
  }
}

function handleTerminalCloudInitManualComplete(): void {
  cloudInitReady.value = true
  cloudInitState.value = 'manual'
  if (cloudInitRetryTimer) {
    clearTimeout(cloudInitRetryTimer)
    cloudInitRetryTimer = null
  }
  cloudInitRetryCount = 0
}

// 分页数据 - 已移至子组件
const portMappingsCount = computed<number>(() => (instance.value as any)?.port_mappings?.length || 0)

// Tab definitions - config tab visible to all, quota tab only visible to host owners
interface DetailTab {
  key: TabType
  labelKey: string
  icon: string
}

const allTabs: DetailTab[] = [
  { key: 'info', labelKey: 'instance.detail.tabs.info', icon: 'M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z' },
  { key: 'monitoring', labelKey: 'instance.monitoring.historyTab', icon: 'M3 3v18h18M7 14l4-4 4 3 6-7' },
  { key: 'network', labelKey: 'instance.detail.tabs.network', icon: 'M21 12a9 9 0 01-9 9m9-9a9 9 0 00-9-9m9 9H3m9 9a9 9 0 01-9-9m9 9c1.657 0 3-4.03 3-9s-1.343-9-3-9m0 18c-1.657 0-3-4.03-3-9s1.343-9 3-9m-9 9a9 9 0 019-9' },
  { key: 'traffic', labelKey: 'instance.detail.tabs.traffic', icon: 'M7 12l3-3 3 3 4-4M8 21l4-4 4 4M3 4h18M4 4h16v12a1 1 0 01-1 1H5a1 1 0 01-1-1V4z' },
  { key: 'quota', labelKey: 'instance.detail.tabs.quota', icon: 'M9 19v-6a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2h2a2 2 0 002-2zm0 0V9a2 2 0 012-2h2a2 2 0 012 2v10m-6 0a2 2 0 002 2h2a2 2 0 002-2m0 0V5a2 2 0 012-2h2a2 2 0 012 2v14a2 2 0 01-2 2h-2a2 2 0 01-2-2z' },
  { key: 'snapshots', labelKey: 'instance.detail.tabs.snapshots', icon: 'M4 16l4.586-4.586a2 2 0 012.828 0L16 16m-2-2l1.586-1.586a2 2 0 012.828 0L20 14m-6-6h.01M6 20h12a2 2 0 002-2V6a2 2 0 00-2-2H6a2 2 0 00-2 2v12a2 2 0 002 2z' },
  { key: 'backups', labelKey: 'backup.title', icon: 'M4 5h16v14H4z M4 10h16 M10 14h4' },
  { key: 'logs', labelKey: 'instance.detail.tabs.logs', icon: 'M9 12h6m-6 4h6m2 5H7a2 2 0 01-2-2V5a2 2 0 012-2h5.586a1 1 0 01.707.293l5.414 5.414a1 1 0 01.293.707V19a2 2 0 01-2 2z' },
  { key: 'config', labelKey: 'instance.detail.tabs.config', icon: 'M10.325 4.317c.426-1.756 2.924-1.756 3.35 0a1.724 1.724 0 002.573 1.066c1.543-.94 3.31.826 2.37 2.37a1.724 1.724 0 001.065 2.572c1.756.426 1.756 2.924 0 3.35a1.724 1.724 0 00-1.066 2.573c.94 1.543-.826 3.31-2.37 2.37a1.724 1.724 0 00-2.572 1.065c-.426 1.756-2.924 1.756-3.35 0a1.724 1.724 0 00-2.573-1.066c-1.543.94-3.31-.826-2.37-2.37a1.724 1.724 0 00-1.065-2.572c-1.756-.426-1.756-2.924 0-3.35a1.724 1.724 0 001.066-2.573c-.94-1.543.826-3.31 2.37-2.37.996.608 2.296.07 2.572-1.065z M15 12a3 3 0 11-6 0 3 3 0 016 0z' }
]

function normalizeQuotaLimit(value: unknown): number | null {
  if (value === null || value === undefined || value === '') return null
  const numericValue = Number(value)
  return Number.isFinite(numericValue) ? numericValue : null
}

function getInstanceQuotaLimit(type: 'snapshot'): number | null {
  const inst = instance.value as any
  if (!inst) return null

  const effectiveLimit = normalizeQuotaLimit(inst.effective_quota_limit?.[type])
  if (effectiveLimit !== null) return effectiveLimit

  return normalizeQuotaLimit(inst.snapshot_limit ?? inst.snapshotLimit)
}

const hasSnapshotQuota = computed<boolean>(() => getInstanceQuotaLimit('snapshot') !== 0)

const backupLimit = computed(() => instance.value?.effective_quota_limit?.backup ?? instance.value?.backup_limit ?? 0)
const canViewBackups = computed(() => !isAdminEntry && instance.value?.isInstanceOwner === true && backupLimit.value > 0)
function verifyRecovery() {
  setDetailTab('info')
  void loadInstance()
}

const visibleTabs = computed(() => {
  const tabs = allTabs.filter(tab => {
    if (tab.key === 'backups') return canViewBackups.value
    if (tab.key === 'snapshots') return hasSnapshotQuota.value
    return true
  })

  // Quota tab visible to host owners or admins
  // Config tab visible to all users (read-only for non-host owners)
  if (instance.value?.isHostOwner || authStore.isAdmin) {
    return tabs
  }
  return tabs.filter(tab => tab.key !== 'quota')
})

watch(visibleTabs, (tabs) => {
  if (tabs.some(tab => tab.key === activeTab.value)) return
  activeTab.value = tabs[0]?.key ?? 'info'
})

// 加载函数
async function loadInstance(): Promise<void> {
  // 如果组件已卸载，直接返回，不执行任何操作
  if (!isComponentMounted.value) {
    return
  }

  if (actionLoading.value) return

  const sequence = ++detailRequest
  const current = () => isComponentMounted.value && sequence === detailRequest && isInstanceDetailRouteName(route.name)

  try {
    // 检查当前路由是否仍然是实例详情页面
    if (!route.params.id || !isInstanceDetailRouteName(route.name)) {
      // 路由已经变化，清除定时器并返回
      if (refreshInterval) {
        clearInterval(refreshInterval)
        refreshInterval = null
      }
      return
    }

    const instanceId = parseInt(route.params.id as string)

    // 验证 ID 是否为有效数字
    if (isNaN(instanceId) || instanceId <= 0) {
      // 如果组件仍然挂载，才显示错误并跳转
      if (isComponentMounted.value) {
        toast.error(t('instance.detail.invalidId'))
        router.replace(getReturnPath())
      }
      // 清除定时器
      if (refreshInterval) {
        clearInterval(refreshInterval)
        refreshInterval = null
      }
      return
    }

    if (!instance.value) loading.value = true

    const response = await api.instances.get(instanceId)
    if (!current() || Number(route.params.id) !== instanceId) return
    loadError.value = ''
    instance.value = (response as { instance?: Instance }).instance || null
    if (instance.value) {
      lastChecked.value = new Date()
      if (!taskPollingInterval && !actionLoading.value) waitingForPower.value = false
      connectInstanceMonitoring()
      // 如果实例绑定了套餐，加载套餐信息以检查删除权限
      if (instance.value.package_id && instance.value.package_id > 0) {
        try {
          const pkgResponse = await api.packages.get(instance.value.package_id) as any
          if (!current()) return
          instancePackage.value = pkgResponse.package || pkgResponse
        } catch (err) {
          if (!current()) return
          console.error('Failed to load package:', err)
          instancePackage.value = null
        }
      } else {
        instancePackage.value = null
      }
      // 初始化配额表单
      instanceQuotaForm.value = {
        portLimit: (instance.value as any).portLimit ?? null,
        snapshotLimit: (instance.value as any).snapshotLimit ?? null
      }
      // 计算剩余额度（使用后端返回的实时数据）
      await calculateRemainingQuota()
      if (!current()) return
      // 检查是否有待处理的转移（只在首次加载时检查，避免频繁请求）
      // 转移状态变化不频繁，不需要每5秒检查一次
      if (loading.value) {
        // 并行执行独立的检查请求，加快首次加载速度
        await Promise.all([
          isAdminEntry ? Promise.resolve() : checkPendingTransfer(),
          checkActiveTask()
        ])
        // 实例加载成功后，并行加载统计信息和流量数据
        if (!current()) return
        if (instance.value.id && isComponentMounted.value) {
          const loadPromises: Promise<void>[] = []
          if (isRunning.value) {
            loadPromises.push(loadStats())
          }
          loadPromises.push(loadTrafficData())
          await Promise.all(loadPromises)
          if (current()) {
            readDetailTab()
            // A renewal link opens the same preview as the subscription card. It never purchases.
            if (route.query.renew === '1' && Number(route.params.id) === instance.value?.id) {
              if (showPaidSubscriptionCard.value && !isHostOwnerOnly.value && !isOperationDisabled.value) {
                showRenewModal.value = true
              }
              void router.replace({ query: { ...route.query, renew: undefined }, hash: route.hash })
            }
          }

        }
      } else {
        // 非首次加载时也更新流量数据（但不需要等待）
        loadTrafficData().catch(() => {
          // 静默失败
        })
      }
    } else {
      // 响应成功但实例为空，跳转到实例列表
      toast.error(t('instance.detail.notExist'))
      router.replace(getReturnPath())
    }
  } catch (error: any) {
    if (!current()) return
    console.error('Failed to load instance:', error)
    // 处理 404 或其他错误，跳转到实例列表
    const errorMsg = error?.message || t('instance.detail.loadFailed')
    if (errorMsg.includes('不存在') || errorMsg.includes('404') || errorMsg.includes('无权')) {
      toast.error(errorMsg)
      router.replace(getReturnPath())
    } else {
      loadError.value = errorMsg
    }
  } finally {
    if (current()) loading.value = false
  }
}

async function loadStats(): Promise<void> {
  // 如果组件已卸载，直接返回
  if (!isComponentMounted.value) {
    return
  }

  if (!instance.value || statsLoading.value) return

  // 只有在实例正在运行时才加载统计信息
  // 停止、重启、创建、启动、停止中等状态都不需要监控
  const status = instance.value.status?.toLowerCase()
  if (status !== 'running') {
    return  // 只有 running 状态才监控统计信息
  }

  // 使用实例对象的 ID，而不是从路由参数获取（更可靠）
  const instanceId = instance.value.id
  if (!instanceId || instanceId <= 0) {
    return
  }

  // 只在首次加载时显示 loading 状态，后续静默刷新避免闪烁
  const isInitialLoad = stats.value.memory.limit === 0 && stats.value.disk.limit === 0
  if (isInitialLoad) {
    statsLoading.value = true
  }

  try {
    const sequence = detailRequest
    const response = await api.instances.getStats(instanceId)
    if (sequence !== detailRequest || waitingForPower.value) return
    if (!isComponentMounted.value || instance.value?.id !== instanceId || Number(route.params.id) !== instanceId) return
    const newStats = (response as { stats?: ResourceStats; status?: string }).stats
    const newStatus = (response as { stats?: ResourceStats; status?: string }).status

    if (newStats) {
      // 确保完整更新stats对象，保持响应式
      stats.value = {
        memory: {
          usage: newStats.memory?.usage ?? 0,
          limit: newStats.memory?.limit ?? 0,
          usagePercent: newStats.memory?.usagePercent ?? 0
        },
        disk: {
          usage: newStats.disk?.usage ?? 0,
          limit: newStats.disk?.limit ?? 0,
          usagePercent: newStats.disk?.usagePercent ?? 0
        },
        network: {
          bytesReceived: newStats.network?.bytesReceived ?? 0,
          bytesSent: newStats.network?.bytesSent ?? 0
        }
      }
    }

    // 检查实例状态是否变化（被动同步更新）
    if (newStatus && instance.value) {
      const normalizedStatus = newStatus.toLowerCase()
      const currentStatus = instance.value.status?.toLowerCase()
      if (normalizedStatus !== currentStatus) {
        // 状态变化，立即更新实例状态
        instance.value.status = normalizedStatus as 'creating' | 'running' | 'stopped' | 'error' | 'deleted'

        // 如果实例不再运行，停止统计信息轮询
      }
    }
  } catch (error) {
    console.error('Failed to load stats:', error)
    // 失败时保持上一次的值，不做任何改变
  } finally {
    if (isInitialLoad) {
      statsLoading.value = false
    }
  }
}

async function loadTrafficData(): Promise<void> {
  if (!instance.value || trafficLoading.value) return

  const instanceId = instance.value.id
  if (!instanceId || instanceId <= 0) {
    return
  }

  // 只在首次加载时显示 loading 状态，后续静默刷新避免闪烁
  const sequence = ++trafficRequest
  const current = currentInstance()
  const isInitialLoad = !trafficData.value
  if (isInitialLoad) {
    trafficLoading.value = true
  }

  try {
    const data = await api.traffic.getInstanceTraffic(instanceId)
    if (current() && sequence === trafficRequest) trafficData.value = data
  } catch (error) {
    console.error('Failed to load traffic data:', error)
    // 失败时保持上一次的值，不重置为 null，避免闪烁
  } finally {
    if (current() && isInitialLoad) {
      trafficLoading.value = false
    }
  }
}

// 仅为配额标签页加载快照
async function loadSnapshotsForQuota(): Promise<void> {
  if (!instance.value) return
  try {
    // 使用实例对象的 ID，而不是从路由参数获取（更可靠）
    const instanceId = instance.value.id
    if (!instanceId || instanceId <= 0) {
      return
    }
    const current = currentInstance()
    const response = await api.instances.getSnapshots(instanceId)
    if (!current()) return
    snapshots.value = Array.isArray(response) ? response : []
  } catch (error) {
    console.error('Failed to load snapshots:', error)
  }
}

async function loadAvailableImages(): Promise<void> {
  try {
    const hostId = (instance.value as any)?.hostId || (instance.value as any)?.host_id
    if (!hostId) {
      toast.error(t('instance.detail.rebuild.noHostInfo'))
      return
    }

    // 根据实例类型和内存获取对应的系统镜像列表
    const instanceType = (instance.value as any)?.instanceType || (instance.value as any)?.instance_type || 'container'
    const imageType: 'container' | 'vm' = instanceType === 'vm' ? 'vm' : 'container'
    // 传递实例内存，128MB 只返回 Alpine/Debian
    const memory = instance.value?.memory

    const res = await api.images.getSystemImages(imageType, memory, hostId)
    const images = res.images || []

    availableImages.value = images.map((img: any) => ({
      incusAlias: img.remoteAlias,
      name: img.name,
      description: null,
      icon: img.icon || null
    }))
  } catch (err: any) {
    console.error('Failed to load available images:', err)
    toast.error(t('instance.detail.rebuild.loadImagesFailed') + ': ' + (err?.message || String(err)))
  }
}

// 重命名
function openRenameModal(): void {
  if (instance.value) {
    newInstanceName.value = instance.value.name
    showRenameModal.value = true
  }
}

async function doRename(): Promise<void> {
  if (!instance.value || !newInstanceName.value.trim()) return

  renameLoading.value = true
  try {
    await api.instances.rename(instance.value.id, newInstanceName.value.trim())
    toast.success(t('instance.renameModal.success'))
    showRenameModal.value = false
    await loadInstance()
  } catch (err: any) {
    toast.error(`${t('instance.renameModal.failed')}: ${translateError(err)}`)
  } finally {
    renameLoading.value = false
  }
}

// 复制实例
async function doClone(): Promise<void> {
  if (!instance.value) return

  cloneLoading.value = true
  try {
    await api.instances.clone(instance.value.id)
    toast.success(t('instance.detail.actions.cloneSuccess'))
    showCloneModal.value = false
    // 跳转到返回路径，让用户看到新复制的实例
    router.push(getReturnPath())
  } catch (err: any) {
    toast.error(`${t('instance.detail.actions.cloneFailed')}: ${translateError(err)}`)
  } finally {
    cloneLoading.value = false
  }
}

// 配置编辑
async function openConfigEditModal(): Promise<void> {
  if (!instance.value) return

  // 加载套餐信息（如果实例绑定了套餐）
  if (instance.value.package_id && instance.value.package_id > 0) {
    try {
      const response = await api.packages.get(instance.value.package_id) as any
      // API 返回 { package: {...} } 格式
      instancePackage.value = response.package || response
    } catch (err) {
      console.error('Failed to load package:', err)
      instancePackage.value = null
    }
  } else {
    // 如果没有绑定套餐，设置为 null
    instancePackage.value = null
  }

  // 加载用户配额
  await loadUserQuota()

  showConfigEditModal.value = true
}

async function handleConfigEdit(data: { cpu?: number; memory?: number; disk?: number; monthlyTrafficLimit?: string | null }): Promise<void> {
  if (!instance.value) return

  configEditLoading.value = true
  try {
    await api.instances.updateConfig(instance.value.id, data)
    toast.success(t('instance.configEdit.success'))
    showConfigEditModal.value = false
    // 并行刷新实例信息和用户配额
    await Promise.all([loadInstance(), loadUserQuota()])
  } catch (err: any) {
    toast.error(`${t('instance.configEdit.failed')}: ${translateError(err)}`)
  } finally {
    configEditLoading.value = false
  }
}

// 打开兑换资源模态框
function openRedeemModal(): void {
  if (isAdminEntry) return
  redeemCodeInput.value = ''
  showRedeemModal.value = true
}

// 兑换系统兑换码到当前实例
async function handleRedeem(): Promise<void> {
  if (isAdminEntry || !instance.value || redeemLoading.value) return
  const code = redeemCodeInput.value.trim()
  if (!code) {
    toast.warning(t('checkin.enterCode'))
    return
  }

  redeemLoading.value = true
  try {
    const result = await customerSelfServiceApi.checkin.redeem(code, instance.value.id)
    // 显示成功提示
    const typeMap: Record<string, string> = { c: t('checkin.cpu'), r: t('checkin.memory'), d: t('checkin.disk'), t: t('checkin.traffic') }
    const unitMap: Record<string, string> = { c: '%', r: 'MB', d: 'MB', t: 'GB' }
    const typeName = typeMap[result.codeType] || result.codeType
    const unit = unitMap[result.codeType] || ''
    toast.success(t('checkin.redeemToInstanceSuccess', { type: typeName, value: result.actualAdded, unit, instance: instance.value.name }))

    showRedeemModal.value = false
    redeemCodeInput.value = ''
    // 刷新实例信息
    await loadInstance()
  } catch (err: any) {
    toast.error(translateError(err))
  } finally {
    redeemLoading.value = false
  }
}

// 续费成功处理
async function handleRenewSuccess(): Promise<void> {
  toast.success(t('instance.subscription.renewSuccess'))
  await loadInstance()
}

// 绑定 AFF 优惠码成功处理
async function handleApplyAffSuccess(): Promise<void> {
  toast.success(t('instance.subscription.applyAffSuccess'))
  await loadInstance()
}

// 变更方案成功处理
async function handleChangePlanSuccess(): Promise<void> {
  toast.success(t('billing.changePlanSuccess'))
  await loadInstance()
}

// 设置自动续费
async function handleSetAutoRenew(autoRenew: boolean): Promise<void> {
  if (isAdminEntry || !instance.value) return
  autoRenewLoading.value = true
  try {
    await customerSelfServiceApi.billing.setAutoRenew(instance.value.id, autoRenew)
    toast.success(autoRenew
      ? t('instance.subscription.autoRenewEnabled')
      : t('instance.subscription.autoRenewDisabled')
    )
    await loadInstance()
    showAutoRenewModal.value = false
  } catch (err) {
    toast.error(translateError(err))
  } finally {
    autoRenewLoading.value = false
  }
}

// 加载销毁信息
async function loadDestroyInfo(): Promise<void> {
  if (isAdminEntry || !instance.value) return
  destroyInfo.value = null
  try {
    destroyInfo.value = await customerSelfServiceApi.billing.getDestroyInfo(instance.value.id) as any
  } catch {
    toast.error(t('instance.destroy.loadFailed'))
    showDestroyModal.value = false
  }
}

// 执行销毁
async function handleDestroy(): Promise<void> {
  if (isAdminEntry || !instance.value || !destroyInfo.value?.canDestroy) return
  destroyLoading.value = true
  try {
    const result = await customerSelfServiceApi.billing.destroyInstance(instance.value.id)
    if (result.isFreeInstance) {
      toast.success(t('instance.destroy.success'))
    } else {
      toast.success(t('instance.destroy.successWithRefund', { amount: result.refundAmount.toFixed(2) }))
    }
    showDestroyModal.value = false
    // 跳转到实例列表
    router.push(instancesPath())
  } catch (err) {
    const apiErr = err as { code?: string }
    if (apiErr.code === 'INSTANCE_DESTROY_TRAFFIC_LIMIT_EXCEEDED') {
      await loadDestroyInfo()
    }
    toast.error(translateError(err))
  } finally {
    destroyLoading.value = false
  }
}

// 监听销毁弹窗打开，加载销毁信息
watch(showDestroyModal, async (visible) => {
  if (visible) {
    await loadDestroyInfo()
  } else {
    destroyInfo.value = null
  }
})

// 异常实例快速销毁（免手续费）
async function handleErrorDestroy(): Promise<void> {
  if (isAdminEntry || !instance.value) return
  const current = currentInstance()
  if (errorDestroyLoading.value || !await confirmAction(`${instance.value.name} (#${instance.value.id})\n${t('instance.errorBanner.confirmDestroy')}`) || !current()) return
  errorDestroyLoading.value = true
  try {
    const result = await customerSelfServiceApi.billing.destroyInstance(instance.value.id, { feeWaiver: 'error' })
    if (result.isFreeInstance) {
      toast.success(t('instance.destroy.success'))
    } else {
      toast.success(t('instance.destroy.successWithRefund', { amount: result.refundAmount.toFixed(2) }))
    }
    router.push(instancesPath())
  } catch (err) {
    toast.error(translateError(err))
  } finally {
    errorDestroyLoading.value = false
  }
}

// 任务状态轮询
const activeTask = ref<{
  id: number
  taskType: string
  status: string
  progress?: string | null
  error?: string | null
  queuePosition: number
} | null>(null)
let taskPollingInterval: ReturnType<typeof setInterval> | null = null

// 是否禁用所有操作按钮（有任务进行中、有待处理转移或实例被封停时）
// 注意：封停状态下，实例所有者禁止所有操作，仅宿主机所有者/管理员可以解封
const isOperationDisabled = computed<boolean>(() => {
  // 封停状态下，实例所有者禁止操作（仅节点所有者可解封）
  // isHostOwner = true 表示当前用户是节点所有者
  const inst = instance.value as { isHostOwner?: boolean } | null
  const isHostOwner = inst?.isHostOwner === true
  if (isSuspended.value && !isHostOwner) {
    return true
  }
  return !!actionLoading.value || !!activeTask.value || hasPendingTransfer.value || waitingForPower.value || !!loadError.value
})

// 操作
type InstanceAction = 'start' | 'stop' | 'restart' | 'delete' | 'clone'

type PowerAction = '' | 'start' | 'stop' | 'restart' | 'forceStop' | 'forceRestart'
const powerAction = ref<PowerAction>('')
const canUsePowerOperations = computed(() => Boolean(
  isAdminEntry || instance.value?.isInstanceOwner === true || instance.value?.isHostOwner === true
))

const powerStatus = computed(() => instancePowerStatus(instance.value?.status, t, waitingForPower.value || !!activeTask.value))

async function handlePowerAction(): Promise<void> {
  const action = powerAction.value
  powerAction.value = ''
  if (!instance.value || isOperationDisabled.value) return
  if (action === 'start' && isStopped.value) {
    await handleAction('start')
  } else if (isRunning.value && canUsePowerOperations.value) {
    if (action === 'stop' || action === 'restart' || action === 'forceStop' || action === 'forceRestart') {
      const force = action === 'forceStop' || action === 'forceRestart'
      if (!force || confirm(t('instance.detail.actions.confirmForcePower', {
        action: t(action === 'forceStop' ? 'instance.detail.actions.forceStop' : 'instance.detail.actions.forceRestart'),
        name: instance.value.name
      }))) {
        await handleAction(action === 'stop' || action === 'forceStop' ? 'stop' : 'restart', force)
      }
    }
  }
}

// Poll the queued task by ID. A missing or delayed response never confirms shutdown.
function startTaskPolling(taskId: number): void {
  if (!instance.value || !taskId) return
  if (taskPollingInterval) clearInterval(taskPollingInterval)
  const generation = ++taskGeneration
  const current = currentInstance()
  waitingForPower.value = true
  let fetching = false
  const pollTask = async () => {
    if (fetching || document.hidden || !current() || generation !== taskGeneration) return
    fetching = true
    try {
      const { task } = await api.instances.getTaskById(taskId)
      if (!current() || generation !== taskGeneration) return
      if (task.id !== taskId || task.instanceId !== instance.value?.id) {
        taskQueryFailed.value = true
        return
      }
      taskQueryFailed.value = false
      if (['COMPLETED', 'FAILED', 'CANCELLED'].includes(task.status)) {
        stopTaskPolling()
        if (task.status === 'FAILED') toast.error(t('instance.detail.actions.actionFailed'))
        await loadInstance()
      } else {
        activeTask.value = task
      }
    } catch {
      if (current() && generation === taskGeneration) taskQueryFailed.value = true
    } finally {
      fetching = false
    }
  }
  taskPollingInterval = setInterval(pollTask, 2000)
  void pollTask()
}

function stopTaskPolling(): void {
  taskGeneration++
  if (taskPollingInterval) clearInterval(taskPollingInterval)
  taskPollingInterval = null
  activeTask.value = null
}

async function handleAction(action: InstanceAction, force = true): Promise<void> {
  if (!instance.value || actionLoading.value) return
  const current = currentInstance()
  const power = action === 'start' || action === 'stop' || action === 'restart'
  if (power) {
    detailRequest++
    waitingForPower.value = true
  }
  actionLoading.value = action
  try {
    if (action === 'start') {
      const response = await api.instances.start(instance.value.id)
      if (!current()) return
      toast.success(t('instance.detail.actions.taskQueued'))
      // 开始轮询任务状态
      startTaskPolling(response.taskId)
    }
    else if (action === 'stop') {
      const response = await api.instances.stop(instance.value.id, force)
      if (!current()) return
      toast.success(t('instance.detail.actions.taskQueued'))
      startTaskPolling(response.taskId)
    }
    else if (action === 'restart') {
      const response = await api.instances.restart(instance.value.id, force)
      if (!current()) return
      toast.success(t('instance.detail.actions.taskQueued'))
      startTaskPolling(response.taskId)
    }
    else if (action === 'delete') {
      if (!await confirmAction(t('instance.detail.actions.confirmDelete', { name: instance.value.name })) || !current()) {
        actionLoading.value = ''
        return
      }

      await api.instances.delete(instance.value.id)
      if (!current()) return
      toast.success(t('instance.detail.actions.deleted'))
      router.push(getReturnPath())
      return
    }
    else if (action === 'clone') {
      // 显示确认模态框
      showCloneModal.value = true
      actionLoading.value = ''
      return
    }
  } catch (error: any) {
    if (!current()) return
    // 检查是否有活跃任务
    if (error?.code === 'TASK_IN_PROGRESS') {
      toast.warning(t('instance.detail.actions.taskInProgress'))
      // 开始轮询现有任务
      if (error?.taskId) {
        startTaskPolling(error.taskId)
      }
      return
    }
    toast.error(`${t('instance.detail.actions.actionFailed')}: ${translateError(error)}`)
  } finally {
    if (current()) {
      actionLoading.value = ''
      if (power && !taskPollingInterval) void loadInstance()
    }
  }
}

// 重建系统
// 点击重建按钮时的处理：运行中提示需要先关机
function handleRebuildClick(): void {
  if (isRunning.value) {
    toast.warning(t('instance.detail.actions.stopRequired'))
    return
  }
  openRebuildModal()
}

async function openRebuildModal(): Promise<void> {
  await Promise.all([loadAvailableImages(), loadSshKeys()])
  showRebuildModal.value = true
}

async function loadSshKeys(): Promise<void> {
  try {
    const response = await api.sshKeys.list()
    const keys = response.keys || []
    sshKeys.value = keys.map((k) => ({ id: k.id, name: k.name }))
  } catch (err: any) {
    console.error('Failed to load SSH keys:', err)
    toast.error(t('instance.detail.rebuild.loadKeysFailed'))
  }
}

async function doRebuild(data: { image: string; sshKeyId?: number; customInitCommandIds?: number[] }): Promise<void> {
  if (!data.image || !instance.value) {
    toast.error(t('instance.detail.actions.selectImage'))
    return
  }
  const current = currentInstance()
  rebuildLoading.value = true
  try {
    const response = await api.instances.rebuild(instance.value.id, {
      image: data.image,
      ...(data.sshKeyId ? { sshKeyId: data.sshKeyId } : {}),
      customInitCommandIds: data.customInitCommandIds
    })
    if (!current()) return
    toast.success(t('instance.detail.actions.taskQueued'))
    showRebuildModal.value = false
    startTaskPolling(response.taskId)
  } catch (err: any) {
    toast.error(translateError(err))
  } finally {
    rebuildLoading.value = false
  }
}

async function doRecreate(data: { image: string; sshKeyId: number; customInitCommandIds?: number[] }): Promise<void> {
  if (!data.image || !data.sshKeyId || !instance.value) {
    toast.error(t('instance.detail.actions.selectImageAndKey'))
    return
  }
  const current = currentInstance()
  recreateLoading.value = true
  try {
    const response = await api.instances.recreate(instance.value.id, {
      image: data.image,
      sshKeyId: data.sshKeyId,
      customInitCommandIds: data.customInitCommandIds
    })
    if (!current()) return
    toast.success(t('instance.detail.actions.taskQueued'))
    showRecreateModal.value = false
    startTaskPolling(response.taskId)
  } catch (err: any) {
    toast.error(translateError(err))
  } finally {
    recreateLoading.value = false
  }
}

// 端口映射 - addPort 函数已移至 handleAddPort

async function deletePort(portId: number): Promise<void> {
  if (!instance.value || !confirm(t('instance.detail.port.confirmDelete'))) return

  try {
    await (isAdminEntry ? (await adminApi()).default.instancePorts.delete(instance.value.id, portId) : api.instances.deletePort(instance.value.id, portId))
    // 立即从本地数据移除，提供即时反馈
    if ((instance.value as any).port_mappings) {
      (instance.value as any).port_mappings = (instance.value as any).port_mappings.filter(
        (m: any) => m.id !== portId
      )
    }
    toast.success(t('instance.detail.port.deleted'))
  } catch (err: any) {
    toast.error(t('instance.detail.port.deleteFailed') + ': ' + translateError(err))
    // 失败时重新加载以恢复正确状态
    await loadInstance()
  }
}

// 批量删除端口映射
const deletePortsLoading = ref<boolean>(false)

async function deletePorts(portIds: number[]): Promise<void> {
  if (!instance.value || portIds.length === 0) return
  if (!confirm(t('instance.detail.port.confirmBatchDelete', { count: portIds.length }))) return

  deletePortsLoading.value = true
  let successCount = 0
  let failCount = 0

  try {
    for (const portId of portIds) {
      try {
        await (isAdminEntry ? (await adminApi()).default.instancePorts.delete(instance.value.id, portId) : api.instances.deletePort(instance.value.id, portId))
        // 立即从本地数据移除
        if ((instance.value as any).port_mappings) {
          (instance.value as any).port_mappings = (instance.value as any).port_mappings.filter(
            (m: any) => m.id !== portId
          )
        }
        successCount++
      } catch {
        failCount++
      }
    }

    if (failCount === 0) {
      toast.success(t('instance.detail.port.batchDeleted', { count: successCount }))
    } else {
      toast.warning(t('instance.detail.port.batchDeletePartial', { success: successCount, fail: failCount }))
      // 部分失败时重新加载以确保状态一致
      await loadInstance()
    }
  } finally {
    deletePortsLoading.value = false
  }
}

// 快照操作现在由 SnapshotManager 组件处理

// 封停/解封操作（仅宿主机所有者可操作）
function handleSuspend(): void {
  if (!instance.value || !canSuspend.value) return
  suspendReason.value = ''
  showSuspendModal.value = true
}

async function confirmSuspend(): Promise<void> {
  if (!instance.value || !canSuspend.value) return

  suspendLoading.value = true
  try {
    await api.instances.suspend(instance.value.id, suspendReason.value.trim() || undefined)
    toast.success(t('instance.detail.actions.suspendSuccess'))
    showSuspendModal.value = false
    suspendReason.value = ''
    await loadInstance()
  } catch (err: any) {
    toast.error(translateError(err))
  } finally {
    suspendLoading.value = false
  }
}

async function handleUnsuspend(): Promise<void> {
  if (!instance.value || !canSuspend.value) return

  if (!confirm(t('instance.detail.actions.confirmUnsuspend', { name: instance.value.name }))) {
    return
  }

  suspendLoading.value = true
  try {
    await api.instances.unsuspend(instance.value.id)
    toast.success(t('instance.detail.actions.unsuspendSuccess'))
    await loadInstance()
  } catch (err: any) {
    toast.error(translateError(err))
  } finally {
    suspendLoading.value = false
  }
}

// 同步实例状态
async function handleSyncStatus(): Promise<void> {
  if (!instance.value) return

  syncStatusLoading.value = true
  try {
    const result = await api.instances.syncStatus(instance.value.id)
    const messages: string[] = []

    // 状态变更
    if (result.statusChanged) {
      messages.push(t('instance.detail.actions.syncStatusChanged', {
        from: result.from,
        to: result.to
      }))
    }

    // IPv4 变更
    if (result.ipv4Changed) {
      messages.push(t('instance.detail.actions.syncIpv4Changed', {
        from: result.oldIpv4 || 'N/A',
        to: result.newIpv4 || 'N/A'
      }))
    }

    if (messages.length > 0) {
      toast.success(messages.join('\n'))
      await loadInstance()
    } else {
      toast.info(t('instance.detail.actions.syncStatusNoChange'))
    }
  } catch (err: any) {
    toast.error(translateError(err))
  } finally {
    syncStatusLoading.value = false
  }
}

// 重新分配 IPv6
async function handleReassignIpv6(): Promise<void> {
  if (!instance.value) return

  // 检查网络模式
  if (instance.value.network_mode !== 'nat_ipv6') {
    toast.error(t('instance.detail.network.reassignIpv6NotSupported'))
    return
  }

  // 检查实例状态
  if (instance.value.status !== 'stopped') {
    toast.warning(t('instance.detail.network.reassignIpv6StopRequired'))
    return
  }

  // 确认操作
  if (!confirm(t('instance.detail.network.reassignIpv6Confirm') + '\n\n' + t('instance.detail.network.reassignIpv6ConfirmHint'))) {
    return
  }

  reassignIpv6Loading.value = true
  try {
    const result = await api.instances.reassignIpv6(instance.value.id)
    console.log('IPv6 reassigned:', result.oldIpv6, '->', result.newIpv6)
    toast.success(t('instance.detail.network.reassignIpv6Success'))
    // 重新加载实例以获取新的 IPv6
    await loadInstance()
  } catch (err: any) {
    toast.error(`${t('instance.detail.network.reassignIpv6Failed')}: ${translateError(err)}`)
  } finally {
    reassignIpv6Loading.value = false
  }
}


// 加载用户配额
async function loadUserQuota(): Promise<void> {
  if (!instance.value) return

  try {
    // 先尝试获取当前用户信息
    const meResponse = await api.auth.me()
    const currentUser = (meResponse as { user?: { id: number; role: string; quota?: UserQuota } }).user

    // 获取实例的用户ID（可能是userId或user_id）
    const instanceUserId = (instance.value as any).userId || instance.value.user_id

    // 如果是管理员或者是自己的实例，可以获取配额
    if (currentUser && (currentUser.role === 'admin' || currentUser.id === instanceUserId)) {
      if (currentUser.id === instanceUserId) {
        // 自己的实例，使用当前用户配额
        userQuota.value = currentUser.quota || null
      } else {
        // 管理员查看其他用户的实例，通过users API获取
        const userResponse = await api.users.get(instanceUserId)
        userQuota.value = ((userResponse as { user?: { quota?: UserQuota } }).user?.quota) || null
      }

      if (userQuota.value) {
        await calculateRemainingQuota()
      }
    }
  } catch (err) {
    console.error('Failed to load user quota:', err)
  }
}

// 检查是否有待处理的转移
// 注意：转移状态变化不频繁，不需要频繁检查
// 只在页面首次加载时检查，或在用户执行相关操作时检查
async function checkPendingTransfer(): Promise<boolean> {
  if (isAdminEntry || !instance.value) return false
  const current = currentInstance()
  const sequence = ++transferRequest
  const id = instance.value.id
  try {
    for (const type of ['sent', 'received'] as const) {
      let page = 1
      while (current() && sequence === transferRequest) {
        const response = await customerSelfServiceApi.transfers.list(type, { status: 'pending', page, pageSize: 100 })
        if (!current() || sequence !== transferRequest) return false
        if (response.transfers.some(item => item.instanceId === id)) {
          hasPendingTransfer.value = true
          return false
        }
        if (page >= (response.totalPages || 1) || !response.transfers.length) break
        page++
      }
    }
    if (!current() || sequence !== transferRequest) return false
    hasPendingTransfer.value = false
    return true
  } catch {
    if (current() && sequence === transferRequest) toast.error(t('instanceUX.transferError'))
    return false
  }
}

function openTransferRecord(transferId: number) {
  if (isAdminEntry) return
  hasPendingTransfer.value = true
  void router.push({ path: transfersPath(), query: { transferId: String(transferId) } })
}

// 检查是否有活跃的实例操作任务
async function checkActiveTask(): Promise<void> {
  if (!instance.value) return

  try {
    const current = currentInstance()
    const response = await api.instances.getActiveTask(instance.value.id)
    if (!current() || waitingForPower.value) return
    if (response.task && (response.task.status === 'PENDING' || response.task.status === 'PROCESSING')) {
      activeTask.value = response.task
      // 开始轮询
      startTaskPolling(response.task.id)
    }
  } catch (err) {
    console.error('Failed to check active task:', err)
  }
}

// 点击转移按钮时的处理：运行中提示需要先关机
function handleTransferBtnClick(): void {
  if (isAdminEntry) return
  if (isRunning.value) {
    toast.warning(t('instance.detail.actions.stopRequired'))
    return
  }
  handleTransferClick()
}

// 处理转移按钮点击：在打开转移弹窗前检查转移状态
async function handleTransferClick(): Promise<void> {
  if (isAdminEntry) return
  // 在执行转移操作前，先检查是否有待处理的转移
  if (await checkPendingTransfer() && !isOperationDisabled.value) {
    showTransferModal.value = true
  }
}

// 计算剩余额度
async function calculateRemainingQuota(): Promise<void> {
  if (!instance.value) return

  try {
    // 优先使用后端返回的实时剩余额度
    if ((instance.value as any).remainingQuota) {
      remainingQuota.value = {
        port: (instance.value as any).remainingQuota.port || 0,
        snapshot: (instance.value as any).remainingQuota.snapshot || 0
      }
      return
    }

    // 新配额系统：端口/快照配额是实例级别的（从套餐包继承）
    // 直接从实例数据获取配额和使用量
    const portLimit = (instance.value as any).portLimit || 0
    const portMappings = (instance.value as any).port_mappings || []
    const portUsed = portMappings.length

    const snapshotLimit = (instance.value as any).snapshotLimit || 0
    const snapshots = (instance.value as any).snapshots || []
    const snapshotUsed = snapshots.length

    remainingQuota.value = {
      port: Math.max(0, portLimit - portUsed),
      snapshot: Math.max(0, snapshotLimit - snapshotUsed)
    }
  } catch (err) {
    console.error('Failed to calculate remaining quota:', err)
  }
}

// 实例配额
async function saveInstanceQuota(): Promise<void> {
  if (!instance.value) return
  quotaSaving.value = true
  quotaError.value = ''

  try {
    // 处理输入值：null、undefined、NaN都转为null
    const portLimit = (instanceQuotaForm.value.portLimit === null ||
                       instanceQuotaForm.value.portLimit === undefined ||
                       isNaN(Number(instanceQuotaForm.value.portLimit)))
                      ? null
                      : Number(instanceQuotaForm.value.portLimit)

    const snapshotLimit = (instanceQuotaForm.value.snapshotLimit === null ||
                           instanceQuotaForm.value.snapshotLimit === undefined ||
                           isNaN(Number(instanceQuotaForm.value.snapshotLimit)))
                          ? null
                          : Number(instanceQuotaForm.value.snapshotLimit)

    // 验证：不能小于当前已使用量
    if (portLimit !== null && portLimit < portMappingsCount.value) {
      quotaError.value = t('instance.detail.quota.portExceedUsed', { used: portMappingsCount.value, input: portLimit })
      quotaSaving.value = false
      return
    }

    if (snapshotLimit !== null && snapshotLimit < snapshots.value.length) {
      quotaError.value = t('instance.detail.quota.snapshotExceedUsed', { used: snapshots.value.length, input: snapshotLimit })
      quotaSaving.value = false
      return
    }

    // 验证：端口数、快照数必须在 1-1000 范围内（null 表示不限制）
    if (portLimit !== null && (portLimit < 1 || portLimit > 1000)) {
      quotaError.value = t('instance.detail.quota.portOutOfRange')
      quotaSaving.value = false
      return
    }

    if (snapshotLimit !== null && (snapshotLimit < 1 || snapshotLimit > 1000)) {
      quotaError.value = t('instance.detail.quota.snapshotOutOfRange')
      quotaSaving.value = false
      return
    }

    const payload: UpdateInstanceRequest = {
      portLimit: portLimit ?? undefined,
      snapshotLimit: snapshotLimit ?? undefined
    }

    // 使用实例对象的 ID，而不是从路由参数获取（更可靠）
    if (!instance.value || !instance.value.id) {
      quotaError.value = t('instance.detail.invalidId')
      quotaSaving.value = false
      return
    }
    const instanceId = instance.value.id
    await api.instances.updateQuota(instanceId, payload)
    toast.success(t('instance.detail.quota.saved'))

    // 清除错误信息
    quotaError.value = ''

    // 并行重新加载所有相关数据
    await Promise.all([
      loadInstance(),
      loadSnapshotsForQuota(),
      loadUserQuota()
    ])
  } catch (err: any) {
    quotaError.value = translateError(err)
    toast.error(t('instance.detail.quota.saveFailed') + ': ' + translateError(err))
  } finally {
    quotaSaving.value = false
  }
}

// 实用函数
async function copyToClipboard(text: string, key?: string): Promise<void> {
  try {
    await navigator.clipboard.writeText(text)
    if (key) {
      copied.value = key
      setTimeout(() => copied.value = '', 2000)
    } else {
      toast.success(t('instance.detail.copy.success'))
    }
  } catch {
    toast.error(t('instance.detail.copy.failed'))
  }
}

async function handleAddPort(form: {
  protocol: 'tcp' | 'udp' | 'both'
  privatePort: string
  publicPort: string
  remark: string
  isRange?: boolean
  privatePortStart?: number
  privatePortEnd?: number
  publicPortStart?: number
  publicPortEnd?: number
}): Promise<void> {
  if (!form.privatePort || !instance.value) {
    portError.value = t('instance.detail.port.fillPrivatePort')
    return
  }
  portLoading.value = true
  portError.value = ''

  try {
    // 判断是否为范围输入
    if (form.isRange && form.privatePortStart !== undefined && form.privatePortEnd !== undefined) {
      // 批量端口映射
      const batchData: {
        protocol: 'tcp' | 'udp' | 'both'
        privatePortStart: number
        privatePortEnd: number
        publicPortStart?: number
        publicPortEnd?: number
        remark?: string
      } = {
        protocol: form.protocol,
        privatePortStart: form.privatePortStart,
        privatePortEnd: form.privatePortEnd
      }

      if (form.publicPortStart !== undefined && form.publicPortEnd !== undefined) {
        batchData.publicPortStart = form.publicPortStart
        batchData.publicPortEnd = form.publicPortEnd
      }

      if (form.remark?.trim()) {
        batchData.remark = form.remark.trim()
      }

      const response = await (isAdminEntry ? (await adminApi()).default.instancePorts.addBatch(instance.value.id, batchData) : api.instances.addPortBatch(instance.value.id, batchData))

      // 检查是否有冲突
      if ('conflicts' in response && response.conflicts) {
        // 保存原始数据用于重新提交
        pendingBatchPortData.value = batchData
        portConflicts.value = response.conflicts
        showPortConflictModal.value = true
        showAddPortModal.value = false
        return
      }

      // 成功
      if ('mappings' in response && response.mappings) {
        showAddPortModal.value = false
        toast.success(t('instance.detail.port.batchAdded', { count: response.count }))
        // 重新加载实例数据
        loadInstance().catch(() => {})
      }
    } else {
      // 单个端口映射（原有逻辑）
      if (form.protocol === 'both') {
        let sharedPublicPort: number | undefined = form.publicPort ? parseInt(form.publicPort) : undefined

        // 先创建 TCP 映射
        const tcpPayload: { protocol: 'tcp' | 'udp'; privatePort: number; publicPort?: number; remark?: string } = {
          protocol: 'tcp',
          privatePort: parseInt(form.privatePort)
        }
        if (sharedPublicPort) {
          tcpPayload.publicPort = sharedPublicPort
        }
        if (form.remark?.trim()) {
          tcpPayload.remark = form.remark.trim()
        }

        const tcpResponse = await (isAdminEntry ? (await adminApi()).default.instancePorts.add(instance.value!.id, tcpPayload) : api.instances.addPort(instance.value!.id, tcpPayload))
        // @ts-ignore - API response structure
        const tcpMapping = tcpResponse.mapping
        if (tcpMapping && instance.value) {
          if (!(instance.value as any).port_mappings) {
            (instance.value as any).port_mappings = []
          }
          (instance.value as any).port_mappings.push({
            id: tcpMapping.id,
            protocol: tcpMapping.protocol,
            publicPort: tcpMapping.publicPort,
            privatePort: tcpMapping.privatePort,
            remark: tcpMapping.remark
          })
          // 如果用户没有指定端口，使用 TCP 分配到的端口作为 UDP 的端口
          if (!sharedPublicPort) {
            sharedPublicPort = tcpMapping.publicPort
          }
        }

        // 再创建 UDP 映射，使用相同的公网端口
        const udpPayload: { protocol: 'tcp' | 'udp'; privatePort: number; publicPort?: number; remark?: string } = {
          protocol: 'udp',
          privatePort: parseInt(form.privatePort),
          publicPort: sharedPublicPort
        }
        if (form.remark?.trim()) {
          udpPayload.remark = form.remark.trim()
        }

        const udpResponse = await (isAdminEntry ? (await adminApi()).default.instancePorts.add(instance.value!.id, udpPayload) : api.instances.addPort(instance.value!.id, udpPayload))
        // @ts-ignore - API response structure
        const udpMapping = udpResponse.mapping
        if (udpMapping && instance.value) {
          (instance.value as any).port_mappings.push({
            id: udpMapping.id,
            protocol: udpMapping.protocol,
            publicPort: udpMapping.publicPort,
            privatePort: udpMapping.privatePort,
            remark: udpMapping.remark
          })
        }

        showAddPortModal.value = false
        toast.success(t('instance.detail.port.addedBoth'))
      } else {
        // 单协议：原逻辑
        const payload: { protocol: 'tcp' | 'udp'; privatePort: number; publicPort?: number; remark?: string } = {
          protocol: form.protocol,
          privatePort: parseInt(form.privatePort)
        }

        if (form.publicPort) {
          payload.publicPort = parseInt(form.publicPort)
        }

        if (form.remark?.trim()) {
          payload.remark = form.remark.trim()
        }

        const response = await (isAdminEntry ? (await adminApi()).default.instancePorts.add(instance.value.id, payload) : api.instances.addPort(instance.value.id, payload))
        // @ts-ignore - API response structure
        const newMapping = response.mapping
        if (newMapping && instance.value) {
          if (!(instance.value as any).port_mappings) {
            (instance.value as any).port_mappings = []
          }
          (instance.value as any).port_mappings.push({
            id: newMapping.id,
            protocol: newMapping.protocol,
            publicPort: newMapping.publicPort,
            privatePort: newMapping.privatePort,
            remark: newMapping.remark
          })
        }
        showAddPortModal.value = false
        toast.success(t('instance.detail.port.added'))
      }
      // 后台重新加载以确保数据同步
      loadInstance().catch(() => {})
    }
  } catch (err: any) {
    // 检查是否是端口冲突错误，如果是则显示冲突弹窗
    if ((err?.error === 'PORT_CONFLICT' || err?.message === 'PORT_CONFLICT') && err?.conflicts) {
      // 保存原始数据用于重新提交
      if (form.isRange && form.privatePortStart !== undefined && form.privatePortEnd !== undefined) {
        pendingBatchPortData.value = {
          protocol: form.protocol,
          privatePortStart: form.privatePortStart,
          privatePortEnd: form.privatePortEnd,
          publicPortStart: form.publicPortStart,
          publicPortEnd: form.publicPortEnd,
          remark: form.remark?.trim() || undefined
        }
      }
      portConflicts.value = err.conflicts
      showPortConflictModal.value = true
      showAddPortModal.value = false
      return
    }
    portError.value = err?.message || String(err)
  } finally {
    portLoading.value = false
  }
}

// 端口冲突解决后重新提交
async function handlePortConflictConfirm(resolvedPorts: Array<{ original: number; resolved: number }>): Promise<void> {
  if (!instance.value || !pendingBatchPortData.value) return

  portLoading.value = true

  try {
    const data = pendingBatchPortData.value
    const privatePortCount = data.privatePortEnd - data.privatePortStart + 1

    // 构建新的端口映射列表
    const portMappings: Array<{ privatePort: number; publicPort: number }> = []

    // 获取原始的公网端口列表
    const originalPublicPorts: number[] = []
    if (data.publicPortStart !== undefined && data.publicPortEnd !== undefined) {
      for (let i = 0; i < privatePortCount; i++) {
        originalPublicPorts.push(data.publicPortStart + i)
      }
    }

    // 替换冲突的端口
    const resolvedMap = new Map(resolvedPorts.map(r => [r.original, r.resolved]))

    for (let i = 0; i < privatePortCount; i++) {
      const privatePort = data.privatePortStart + i
      const originalPublic = originalPublicPorts[i]
      const resolvedPublic = resolvedMap.get(originalPublic) ?? originalPublic

      portMappings.push({
        privatePort,
        publicPort: resolvedPublic
      })
    }

    // 重新提交，带上修改后的端口映射
    const response = await (isAdminEntry ? (await adminApi()).default.instancePorts.addBatch(instance.value.id, {
      protocol: data.protocol,
      privatePortStart: data.privatePortStart,
      privatePortEnd: data.privatePortEnd,
      remark: data.remark,
      portMappings
    }) : api.instances.addPortBatch(instance.value.id, {
      protocol: data.protocol,
      privatePortStart: data.privatePortStart,
      privatePortEnd: data.privatePortEnd,
      remark: data.remark,
      portMappings
    }))

    if ('mappings' in response && response.mappings) {
      showPortConflictModal.value = false
      pendingBatchPortData.value = null
      portConflicts.value = []
      toast.success(t('instance.detail.port.batchAdded', { count: response.count }))
      loadInstance().catch(() => {})
    } else if ('conflicts' in response && response.conflicts) {
      // 仍有冲突
      portConflicts.value = response.conflicts
      toast.error(t('instance.detail.port.stillConflict'))
    }
  } catch (err: any) {
    toast.error(err?.message || String(err))
  } finally {
    portLoading.value = false
  }
}

function handlePortConflictCancel(): void {
  showPortConflictModal.value = false
  pendingBatchPortData.value = null
  portConflicts.value = []
}

function requestAddPort(): void {
  showAddPortModal.value = true
}

function requestReassignIpv6(): void {
  void handleReassignIpv6()
}

let pendingPasswordRequest: symbol | null = null

function clearInstancePassword(): void {
  pendingPasswordRequest = null
  showPassword.value = {}
  instancePassword.value = {}
}

watch(() => [route.params.id, activeTab.value, authStore.user?.id], clearInstancePassword, { flush: 'sync' })

async function togglePasswordVisibility(instanceId: number): Promise<void> {
  if (showPassword.value[instanceId]) {
    clearInstancePassword()
    return
  }
  if (pendingPasswordRequest) return

  const request = Symbol()
  pendingPasswordRequest = request
  try {
    const { rootPassword } = await api.instances.getPassword(instanceId)
    if (pendingPasswordRequest !== request) return
    if (!rootPassword) {
      toast.error(t('instance.detail.password.loadFailed'))
      return
    }
    instancePassword.value[instanceId] = rootPassword
    showPassword.value[instanceId] = true
  } catch (error) {
    if (pendingPasswordRequest === request) {
      toast.error(`${t('instance.detail.password.loadFailed')}: ${translateError(error)}`)
    }
  } finally {
    if (pendingPasswordRequest === request) pendingPasswordRequest = null
  }
}

// 计算剩余天数（向上取整，与后端保持一致）
function getRemainingDays(expiresAt: string | Date | null): number {
  if (!expiresAt) return 0
  const now = new Date()
  const expires = new Date(expiresAt)
  if (Number.isNaN(expires.getTime())) return 0
  const diff = expires.getTime() - now.getTime()
  return Math.max(0, Math.ceil(diff / (1000 * 60 * 60 * 24)))
}

function getRemainingDaysDisplay(days: number, expiresAt: string | Date | null): { text: string; className: string } {
  if (!expiresAt || Number.isNaN(new Date(expiresAt).getTime())) {
    return {
      text: t('instance.freeInstanceLabel'),
      className: themeStore.isDark ? 'text-green-400' : 'text-green-600'
    }
  }

  if (days <= 0) {
    return {
      text: t('instance.expiredLabel'),
      className: themeStore.isDark ? 'text-red-400' : 'text-red-600'
    }
  }

  if (days <= 3) {
    return {
      text: `${days} ${t('common.days')}`,
      className: themeStore.isDark ? 'text-red-400' : 'text-red-600'
    }
  }

  if (days <= 7) {
    return {
      text: `${days} ${t('common.days')}`,
      className: themeStore.isDark ? 'text-yellow-400' : 'text-yellow-600'
    }
  }

  return {
    text: `${days} ${t('common.days')}`,
    className: themeStore.isDark ? 'text-green-400' : 'text-green-600'
  }
}

// 获取续费价格（应用 AFF 折扣后的实际价格）
// 优先使用实例专属价格 billingPrice，如果没有则使用方案价格 planPrice
function getRenewPrice(inst: InstanceWithDetails | null): number {
  if (!inst) return 0
  const instAny = inst as any
  // 优先使用实例专属价格（管理员设置的价格）
  const originalPrice = instAny.billingPrice ?? instAny.planPrice
  if (originalPrice !== undefined && originalPrice !== null) {
    // 如果有 AFF 折扣率，应用折扣
    if (instAny.affDiscountRate && instAny.affDiscountRate > 0) {
      const discountAmount = originalPrice * instAny.affDiscountRate
      return Math.round((originalPrice - discountAmount) * 100) / 100
    }
    return originalPrice
  }
  return 0
}

// 检查实例是否有 AFF 折扣
function hasAffDiscount(inst: InstanceWithDetails | null): boolean {
  if (!inst) return false
  const instAny = inst as any
  return instAny.affDiscountRate && instAny.affDiscountRate > 0
}

function hasAffBinding(inst: InstanceWithDetails | null): boolean {
  if (!inst) return false
  const instAny = inst as any
  return instAny.hasAffBinding === true || hasAffDiscount(inst)
}

// 获取 AFF 折扣百分比文本
function getAffDiscountText(inst: InstanceWithDetails | null): string {
  if (!inst) return ''
  const instAny = inst as any
  if (instAny.affDiscountRate && instAny.affDiscountRate > 0) {
    return `-${(instAny.affDiscountRate * 100).toFixed(0)}%`
  }
  return ''
}

function isHostedInstanceForAff(inst: InstanceWithDetails | null): boolean {
  if (!inst) return false
  const instAny = inst as any
  const hostName = instAny.host?.name || ''
  return instAny.isHostedInstance === true || hostName.toLowerCase().startsWith('peer')
}

function canApplyAffCode(inst: InstanceWithDetails | null): boolean {
  if (!inst || isHostOwnerOnly.value) return false
  const instAny = inst as any
  return Boolean(instAny.packagePlanId && instAny.expires_at)
    && !hasAffBinding(inst)
    && !isHostedInstanceForAff(inst)
}

// 获取计费周期文本
function getBillingCycleText(cycle: number | null | undefined): string {
  if (!cycle) return '-'
  if (configStore.freeSiteMode) return getFreeSiteBillingCycleLabel(cycle)
  switch (cycle) {
    case 1: return t('instance.subscription.monthly')
    case 3: return t('instance.subscription.quarterly')
    case 6: return t('instance.subscription.semiAnnual')
    case 12: return t('instance.subscription.annual')
    default: return `${cycle} ${t('instance.subscription.months')}`
  }
}

// 获取计费周期简称（用于价格显示）
function getBillingCycleShort(cycle: number | null | undefined): string {
  if (!cycle) return ''
  if (configStore.freeSiteMode) return getFreeSiteBillingCycleShort(cycle)
  switch (cycle) {
    case 1: return t('instance.subscription.perMonth')
    case 3: return t('instance.subscription.perQuarter')
    case 6: return t('instance.subscription.perHalfYear')
    case 12: return t('instance.subscription.perYear')
    default: return `/${cycle}${t('instance.subscription.months')}`
  }
}

function handleInstanceBadgeUpdated(badgeId: string | null): void {
  if (!instance.value) return
  instance.value.iconBadgeId = badgeId
}

function formatShortDate(dateStr: string | null | undefined): string {
  if (!dateStr) return '-'
  const date = new Date(dateStr)
  if (Number.isNaN(date.getTime())) return '-'
  const year = date.getFullYear()
  const month = String(date.getMonth() + 1).padStart(2, '0')
  const day = String(date.getDate()).padStart(2, '0')
  return `${year}-${month}-${day}`
}

// 格式化函数现在在 @/utils/formatters 中
</script>

<template>
  <div class="kawaii-page space-y-6 animate-fade-in">
    <div v-if="loading">
      <SkeletonLoader type="detail" />
    </div>

    <template v-else-if="instance">
      <!-- Header -->
      <div class="page-header flex-col lg:flex-row gap-4 lg:gap-0">
        <div class="flex items-center gap-3 sm:gap-4 min-w-0 max-w-full">
          <RouterLink
            :to="getReturnPath()" :aria-label="t('common.back')"
            class="nimbus-back flex h-11 w-11 sm:h-12 sm:w-12 flex-shrink-0 items-center justify-center rounded-xl border border-themed bg-themed-surface text-themed-muted shadow-sm transition-all duration-200 hover:text-themed hover:bg-themed-hover"
          >
            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M15 19l-7-7 7-7" />
            </svg>
          </RouterLink>

          <div class="relative flex-shrink-0">
            <div class="nimbus-icon-glow absolute inset-0 rounded blur-xl" />
            <button
              v-if="!isAdminEntry"
              type="button"
              class="nimbus-icon-btn relative flex h-14 w-14 sm:h-16 sm:w-16 items-center justify-center rounded border border-themed bg-themed-surface shadow-sm transition-all duration-200 hover:bg-themed-hover focus:outline-none focus-visible:ring-2 focus-visible:ring-primary-500/60"
              :aria-label="$t('instance.badgeModal.open')"
              :title="$t('instance.badgeModal.open')"
              @click="showInstanceBadgeModal = true"
            >
              <InstanceDisplayIcon
                :badge-id="instance.iconBadgeId"
                :fallback-icon="getInstanceIconType(instance)"
                :alt="instance.name"
                :size="36"
              />
            </button>
            <div
              v-else
              class="relative flex h-14 w-14 sm:h-16 sm:w-16 items-center justify-center rounded border border-themed bg-themed-surface shadow-sm"
            >
              <InstanceDisplayIcon
                :badge-id="instance.iconBadgeId"
                :fallback-icon="getInstanceIconType(instance)"
                :alt="instance.name"
                :size="36"
              />
            </div>
            <div
              class="absolute -bottom-1 -right-1 rounded-full border border-themed bg-themed-surface px-1.5 py-0.5 font-mono text-[10px] font-semibold uppercase tracking-wide text-themed-muted shadow-sm"
            >
              {{ $t(`common.instanceType.${instance.instanceType}`) }}
            </div>
          </div>

          <div class="min-w-0">
            <div class="flex items-center gap-2 sm:gap-3 flex-wrap">
              <h1 class="page-title max-w-full break-all">{{ instance.name }}</h1>
              <span
                class="nimbus-status-pill inline-flex items-center gap-1.5 whitespace-nowrap rounded-full border px-2 py-1 text-xs font-medium"
                :data-tone="powerStatus.class"
                :class="{ 'is-dark': themeStore.isDark }"
                role="status"
              >
                <span class="nimbus-status-dot" aria-hidden="true" />
                {{ powerStatus.label }}
              </span>
            </div>
            <p class="page-description mt-0.5 font-mono tabular-nums [overflow-wrap:anywhere]">{{ formatImageName(instance.image, (instance as any).imageName) }} · <span class="uppercase">{{ (instance as any).host?.name || (instance as any).host || '-' }}</span></p>
          </div>
        </div>

        <div
          class="instance-detail-actions relative flex w-full min-w-0 max-w-full flex-wrap items-center gap-2 sm:w-auto lg:justify-end"
          :class="{ 'instance-user-actions': !isAdminEntry }"
        >
          <!-- Active Task Indicator -->
          <div
            v-if="activeTask"
            class="flex items-center gap-2 px-2 sm:px-3 py-1.5 rounded-lg text-xs sm:text-sm"
            :class="themeStore.isDark ? 'bg-blue-900/30 text-blue-400' : 'bg-blue-100 text-blue-700'"
          >
            <svg class="w-4 h-4 flex-shrink-0 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            <span class="hidden sm:inline">{{ $t(`instance.detail.task.${activeTask.taskType}`) }}</span>
          </div>
          <span v-if="taskQueryFailed || loadError" role="status" class="text-sm text-amber-700 dark:text-amber-300">{{ t('instanceUX.stale') }}</span>
          <!-- Transfer Lock Warning -->
          <div
            v-if="!isAdminEntry && hasPendingTransfer"
            class="flex items-center gap-2 px-2 sm:px-3 py-1.5 rounded-lg text-xs sm:text-sm"
            :class="themeStore.isDark ? 'bg-yellow-900/30 text-yellow-400' : 'bg-yellow-100 text-yellow-700'"
          >
            <svg class="w-4 h-4 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-3L13.732 4c-.77-1.333-2.694-1.333-3.464 0L3.34 16c-.77 1.333.192 3 1.732 3z" />
            </svg>
            <span class="hidden sm:inline">{{ $t('transfer.messages.instanceLocked') }}</span>
          </div>
          <!-- Suspended Warning -->
          <div
            v-if="isSuspended"
            class="flex items-center gap-2 px-2 sm:px-3 py-1.5 rounded-lg text-xs sm:text-sm"
            :class="themeStore.isDark ? 'bg-red-900/30 text-red-400' : 'bg-red-100 text-red-700'"
          >
            <svg class="w-4 h-4 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M18.364 18.364A9 9 0 005.636 5.636m12.728 12.728A9 9 0 015.636 5.636m12.728 12.728L5.636 5.636" />
            </svg>
            <span class="hidden sm:inline">{{ $t('instance.detail.info.suspended') }}</span>
          </div>
          <!-- Cloud-init Initializing -->
          <div
            v-if="isRunning && !cloudInitReady"
            class="instance-cloud-init-actions contents"
          >
            <button
              class="flex items-center gap-1.5 sm:gap-2 px-2 sm:px-3 py-1.5 rounded-lg text-xs sm:text-sm font-medium transition-all"
              :class="[
                themeStore.isDark ? 'bg-amber-500/15 text-amber-400 border border-amber-500/30' : 'bg-amber-50 text-amber-600 border border-amber-200',
                cloudInitChecking ? 'opacity-70 cursor-wait' : 'hover:opacity-80 cursor-pointer'
              ]"
              :disabled="cloudInitChecking || cloudInitManualCompleting"
              :title="cloudInitBannerTooltip"
              @click="checkCloudInitStatus"
            >
              <svg v-if="cloudInitChecking" class="w-4 h-4 flex-shrink-0 animate-spin" fill="none" viewBox="0 0 24 24">
                <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
              </svg>
              <svg v-else class="w-4 h-4 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 8v4l3 3m6-3a9 9 0 11-18 0 9 9 0 0118 0z" />
              </svg>
              <span class="sm:hidden">{{ cloudInitBannerShort }}</span>
              <span class="hidden sm:inline">{{ cloudInitBannerTitle }}</span>
              <span
                class="hidden sm:inline text-xs font-medium"
                :class="themeStore.isDark ? 'text-amber-300' : 'text-amber-700'"
              >
                · {{ cloudInitBannerRetryText }}
              </span>
            </button>
            <button
              v-if="canManualCompleteCloudInit"
              class="btn-secondary btn-sm sm:btn inline-flex"
              :disabled="cloudInitChecking || cloudInitManualCompleting"
              :title="$t('instance.detail.cloudInit.manualComplete')"
              @click="manualCompleteCloudInit"
            >
              <svg v-if="cloudInitManualCompleting" class="w-4 h-4 sm:hidden animate-spin" fill="none" viewBox="0 0 24 24">
                <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
              </svg>
              <Check v-else-if="!isAdminEntry" class="h-4 w-4 sm:hidden" aria-hidden="true" />
              <span class="sm:hidden">{{ $t('instance.detail.cloudInit.manualShort') }}</span>
              <span class="hidden sm:inline">{{ $t('instance.detail.cloudInit.manualComplete') }}</span>
            </button>
          </div>
          <!-- Terminal Button -->
          <button
            v-if="isRunning || isStopped"
            type="button"
            class="btn-secondary btn-sm sm:btn gap-1.5"
            :disabled="!isRunning || waitingForPower || !!loadError"
            :title="isRunning ? $t('terminal.title') : $t('terminal.requiresRunning')"
            @click="openTerminal"
          >
            <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 9l3 3-3 3m5 0h3M5 20h14a2 2 0 002-2V6a2 2 0 00-2-2H5a2 2 0 00-2 2v12a2 2 0 002 2z" />
            </svg>
            <span>{{ $t('terminal.title') }}</span>
          </button>
          <div class="instance-power-control contents">
            <Power v-if="!isAdminEntry" class="instance-power-icon hidden" aria-hidden="true" />
            <select
              v-model="powerAction"
              class="btn-secondary btn-sm sm:btn"
              :aria-label="$t('instance.detail.actions.powerMenu')"
              :disabled="isOperationDisabled || (!isRunning && !isStopped)"
              @change="handlePowerAction"
            >
              <option value="" disabled>{{ $t('instance.detail.actions.powerMenu') }}</option>
              <option value="start" :disabled="!isStopped">{{ $t('instance.actions.start') }}</option>
              <option v-if="canUsePowerOperations" value="stop" :disabled="!isRunning">{{ $t('instance.actions.stop') }}</option>
              <option v-if="canUsePowerOperations" value="restart" :disabled="!isRunning">{{ $t('instance.actions.restart') }}</option>
              <optgroup v-if="canUsePowerOperations" :label="t('instanceUX.powerForced')">
              <option v-if="canUsePowerOperations" value="forceStop" :disabled="!isRunning">{{ $t('instance.detail.actions.forceStop') }}</option>
              <option v-if="canUsePowerOperations" value="forceRestart" :disabled="!isRunning">{{ $t('instance.detail.actions.forceRestart') }}</option>
              </optgroup>
            </select>
            <ChevronDown v-if="!isAdminEntry" class="instance-power-chevron hidden" aria-hidden="true" />
          </div>
          <div
            ref="instanceActionsGroup"
            class="instance-more-actions ms-auto sm:contents"
            @focusout="handleInstanceActionsFocusOut"
            @keydown.esc="showInstanceActions && closeInstanceActions(true)"
          >
            <button
              ref="instanceActionsToggle"
              type="button"
              class="btn-secondary btn-sm sm:hidden"
              :aria-label="$te('instance.card.moreActions') ? $t('instance.card.moreActions') : $t('common.actions')"
              :aria-expanded="showInstanceActions"
              aria-controls="instance-secondary-actions"
              @click="showInstanceActions = !showInstanceActions"
            >
              <svg class="h-5 w-5" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                <circle cx="5" cy="12" r="1.5" />
                <circle cx="12" cy="12" r="1.5" />
                <circle cx="19" cy="12" r="1.5" />
              </svg>
              <span v-if="!isAdminEntry">{{ $te('instance.card.moreActions') ? $t('instance.card.moreActions') : $t('common.actions') }}</span>
            </button>
            <div
              id="instance-secondary-actions"
              class="instance-secondary-actions sm:contents"
              :class="{ 'is-open': showInstanceActions }"
              @click="showInstanceActions && closeInstanceActions(true)"
            >
          <RouterLink v-if="!isAdminEntry && configStore.ticketEnabled && instance.isInstanceOwner" class="btn-secondary btn-sm sm:btn"
            :to="{ path: ticketsPath(), query: { compose: '1', instanceId: String(instance.id) } }">{{ t('nav.tickets') }}</RouterLink>
          <button
            :disabled="isOperationDisabled"
            class="btn-secondary btn-sm sm:btn"
            @click="openRenameModal"
          >
            <Pencil v-if="!isAdminEntry" class="h-4 w-4 sm:hidden" aria-hidden="true" />
            <span>{{ $t('instance.actions.rename') }}</span>
          </button>
          <!-- 复制按钮（特殊颜色标记，只在停机时可用） -->
          <button
            v-if="isStopped && canClone"
            :disabled="isOperationDisabled"
            class="btn-sm sm:btn inline-flex rounded-lg"
            :class="themeStore.isDark ? 'bg-gray-700 hover:bg-gray-600 text-white' : 'bg-gray-800 hover:bg-gray-900 text-white'"
            :title="actionLoading === 'clone' ? '' : $t('instance.actions.clone')"
            @click="handleAction('clone')"
          >
            <svg v-if="actionLoading === 'clone'" class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            <svg v-else class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 16H6a2 2 0 01-2-2V6a2 2 0 012-2h8a2 2 0 012 2v2m-6 12h8a2 2 0 002-2v-8a2 2 0 00-2-2h-8a2 2 0 00-2 2v8a2 2 0 002 2z" />
            </svg>
            <span v-if="actionLoading !== 'clone'" class="ml-1">{{ $t('instance.actions.clone') }}</span>
          </button>
          <!-- 复制按钮（运行时显示但禁用，hover 提示） -->
          <button
            v-if="isRunning && canClone"
            disabled
            class="btn-sm sm:btn inline-flex rounded-lg opacity-50 cursor-not-allowed"
            :class="themeStore.isDark ? 'bg-gray-700/50 text-white' : 'bg-gray-800/50 text-white'"
            :title="$t('instance.detail.actions.stopRequiredHint')"
          >
            <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 16H6a2 2 0 01-2-2V6a2 2 0 012-2h8a2 2 0 012 2v2m-6 12h8a2 2 0 002-2v-8a2 2 0 00-2-2h-8a2 2 0 00-2 2v8a2 2 0 002 2z" />
            </svg>
            <span class="ml-1">{{ $t('instance.actions.clone') }}</span>
          </button>
          <!-- 重建按钮（始终可点击，运行时提示需要先关机） -->
          <button
            v-if="canRebuild"
            :disabled="isOperationDisabled"
            class="btn-secondary btn-sm sm:btn inline-flex"
            :title="$t('instance.detail.rebuild.title')"
            @click="handleRebuildClick"
          >
            <RotateCcw v-if="!isAdminEntry" class="h-4 w-4 sm:hidden" aria-hidden="true" />
            <span>{{ $t('instance.detail.rebuild.title') }}</span>
          </button>
          <!-- 同步状态按钮 -->
          <button
            v-if="canSyncStatus"
            :disabled="syncStatusLoading"
            class="btn-secondary btn-sm sm:btn inline-flex"
            :title="$t('instance.detail.actions.syncStatus')"
            @click="handleSyncStatus"
          >
            <svg v-if="syncStatusLoading" class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            <RefreshCw v-else-if="!isAdminEntry" class="h-4 w-4 sm:hidden" aria-hidden="true" />
            <span>{{ $t('instance.detail.actions.syncStatus') }}</span>
          </button>
          <button
            v-if="!isAdminEntry && canTransfer && !showPaidSubscriptionCard"
            :disabled="isOperationDisabled"
            class="btn-secondary btn-sm sm:btn inline-flex"
            :title="$t('transfer.actions.transfer')"
            @click="handleTransferBtnClick"
          >
            <Send class="h-4 w-4 sm:hidden" aria-hidden="true" />
            <span>{{ $t('transfer.actions.transfer') }}</span>
          </button>
          <!-- 封停按钮（仅宿主机所有者可见，实例未封停时） -->
          <button
            v-if="canSuspend && !isSuspended"
            :disabled="suspendLoading"
            class="btn-sm sm:btn inline-flex rounded-lg"
            :class="themeStore.isDark ? 'bg-warning hover:bg-warning/90 text-white' : 'bg-warning hover:bg-warning/90 text-white'"
            :title="$t('instance.detail.actions.suspend')"
            @click="handleSuspend"
          >
            <svg v-if="suspendLoading" class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            <svg v-else class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M18.364 18.364A9 9 0 005.636 5.636m12.728 12.728A9 9 0 015.636 5.636m12.728 12.728L5.636 5.636" />
            </svg>
            <span class="ml-1">{{ $t('instance.actions.suspend') }}</span>
          </button>
          <!-- 解封按钮（仅宿主机所有者可见，实例已封停时） -->
          <button
            v-if="canSuspend && isSuspended"
            :disabled="suspendLoading"
            class="btn-sm sm:btn inline-flex rounded-lg"
            :class="themeStore.isDark ? 'bg-green-600 hover:bg-green-700 text-white' : 'bg-green-500 hover:bg-green-600 text-white'"
            :title="$t('instance.detail.actions.unsuspend')"
            @click="handleUnsuspend"
          >
            <svg v-if="suspendLoading" class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            <svg v-else class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 12l2 2 4-4m6 2a9 9 0 11-18 0 9 9 0 0118 0z" />
            </svg>
            <span class="ml-1">{{ $t('instance.actions.unsuspend') }}</span>
          </button>
          <button v-if="canDeleteInstance" :disabled="isOperationDisabled" class="btn-danger btn-sm sm:btn" @click="handleAction('delete')">
            <svg v-if="actionLoading === 'delete'" class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            <template v-else>
              <Trash2 v-if="!isAdminEntry" class="h-4 w-4 sm:hidden" aria-hidden="true" />
              <span>{{ $t('common.delete') }}</span>
            </template>
          </button>
            </div>
          </div>
        </div>
      </div>

      <div class="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-xl border border-themed px-3 py-2 text-sm">
        <span class="font-mono">#{{ instance.id }}</span>
        <time v-if="lastChecked" :datetime="lastChecked.toISOString()">{{ t('instanceUX.lastChecked') }} · {{ lastChecked.toLocaleTimeString() }}</time>
        <span v-if="instance.expires_at">{{ t('instance.expireAt') }} · {{ new Date(instance.expires_at).toLocaleString() }}</span>
        <button v-if="addresses.length" type="button" class="min-h-11" :aria-pressed="!maskAddresses" @click="maskAddresses = !maskAddresses">
          {{ t(maskAddresses ? 'instanceUX.showIP' : 'instanceUX.hideIP') }}
        </button>
        <button v-for="(ip, index) in addresses" :key="index" type="button" class="min-h-11 max-w-full break-all text-left"
          @click="copyToClipboard(ip)">{{ t('common.copy') }} {{ ip.includes(':') ? 'IPv6' : 'IPv4' }} · {{ maskAddresses ? '••••' : ip }}</button>
      </div>
      <select class="input min-h-11 w-full lg:hidden" :aria-label="t('instanceUX.sections')" :value="activeTab"
        @change="setDetailTab(($event.target as HTMLSelectElement).value as TabType)">
        <option v-for="tab in visibleTabs" :key="tab.key" :value="tab.key">{{ t(tab.labelKey) }}</option>
      </select>
      <!-- Tab Navigation -->
      <div
        class="nimbus-tabs hidden lg:block -mt-1 overflow-x-auto border-b border-themed"
        :class="{ 'instance-user-tabs': !isAdminEntry }"
      >
        <div class="flex min-w-max gap-1 sm:gap-2">
          <button
            v-for="tab in visibleTabs"
            :key="tab.key"
            :class="[
              'nimbus-tab group relative -mb-px flex items-center gap-1.5 sm:gap-2 whitespace-nowrap border-b-2 px-3 sm:px-4 py-2.5 text-xs sm:text-sm font-medium transition-colors',
              activeTab === tab.key
                ? 'border-primary-500 text-themed font-semibold'
                : 'border-transparent text-themed-muted hover:text-themed'
            ]"
            :aria-pressed="activeTab === tab.key"
            @click="setDetailTab(tab.key)"
          >
            <svg class="w-4 h-4 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24" aria-hidden="true">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.6" :d="tab.icon" />
            </svg>
            <span :class="{ 'sr-only sm:not-sr-only': isAdminEntry && tab.key !== 'monitoring' }">{{ $t(tab.labelKey) }}</span>
          </button>
        </div>
      </div>

      <!-- Error State Banner -->
      <div
        v-if="instance && isError"
        class="nimbus-alert rounded-xl p-4 flex flex-col sm:flex-row items-start sm:items-center gap-3 sm:gap-4"
        :class="themeStore.isDark
          ? 'bg-red-500/10 border border-red-500/30'
          : 'bg-red-50 border border-red-200'"
      >
        <div class="flex items-start gap-3 flex-1 min-w-0">
          <svg
            class="w-5 h-5 flex-shrink-0 mt-0.5"
            :class="themeStore.isDark ? 'text-red-400' : 'text-red-600'"
            fill="none"
            stroke="currentColor"
            viewBox="0 0 24 24"
          >
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-2.5L13.732 4c-.77-.833-1.964-.833-2.732 0L4.082 16.5c-.77.833.192 2.5 1.732 2.5z" />
          </svg>
          <div class="min-w-0">
            <p
              class="text-sm font-medium"
              :class="themeStore.isDark ? 'text-red-400' : 'text-red-700'"
            >
              {{ $t('instance.errorBanner.title') }}
            </p>
            <p
              class="text-xs mt-0.5"
              :class="themeStore.isDark ? 'text-red-300/70' : 'text-red-600'"
            >
              {{ $t('instance.errorBanner.description') }}
            </p>
          </div>
        </div>
        <button
          class="flex-shrink-0 px-4 py-2 text-sm font-medium rounded-lg transition-colors w-full sm:w-auto text-center"
          :class="themeStore.isDark
            ? 'bg-red-600 hover:bg-red-700 text-white'
            : 'bg-red-600 hover:bg-red-700 text-white'"
          :disabled="errorDestroyLoading"
          @click="handleErrorDestroy"
        >
          <span v-if="errorDestroyLoading" class="inline-flex items-center gap-2">
            <svg class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            {{ $t('common.processing') }}
          </span>
          <span v-else>{{ $t('instance.errorBanner.destroyNow') }}</span>
        </button>
      </div>

      <!-- Tab Content -->
      <Transition name="tab" mode="out-in">
        <div :key="activeTab">
          <!-- Info Tab -->
          <div v-if="activeTab === 'info' && instance" class="space-y-4">
            <!-- Host Announcement Banner -->
            <div
              v-if="(instance as any).hostAnnouncement"
              class="relative overflow-hidden rounded-lg border px-4 py-3.5 sm:px-5 sm:py-4"
              :class="themeStore.isDark
                ? 'border-slate-700/80 bg-gray-900'
                : 'border-slate-200 bg-white shadow-sm'"
            >
              <div class="relative flex flex-col gap-3">
                <div class="flex flex-col gap-2.5 sm:flex-row sm:items-start sm:justify-between">
                  <div class="flex items-start gap-3 min-w-0">
                    <div
                      class="flex h-10 w-10 sm:h-11 sm:w-11 flex-shrink-0 items-center justify-center rounded-lg border shadow-sm"
                      :class="themeStore.isDark
                        ? 'border-slate-700 bg-gray-800 text-sky-300'
                        : 'border-slate-200 bg-white text-sky-600'"
                    >
                      <AnnouncementIcon class="h-7 w-7 sm:h-[30px] sm:w-[30px]" />
                    </div>

                    <div class="min-w-0">
                      <div class="flex flex-wrap items-center gap-2">
                        <h3
                          class="text-sm sm:text-[15px] font-semibold"
                          :class="themeStore.isDark ? 'text-slate-100' : 'text-slate-900'"
                        >
                          {{ $t('instance.hostAnnouncement') }}
                        </h3>
                      </div>
                      <p
                        class="mt-0.5 text-[11px] sm:text-xs uppercase tracking-[0.16em]"
                        :class="themeStore.isDark ? 'text-slate-400' : 'text-slate-500'"
                      >
                        {{ instanceHostName }}
                      </p>
                    </div>
                  </div>

                  <div
                    class="hidden sm:flex h-9 items-center rounded-full border px-3 text-[10px] font-medium uppercase tracking-[0.18em]"
                    :class="themeStore.isDark
                      ? 'border-slate-700 bg-slate-900/70 text-slate-300'
                      : 'border-slate-200 bg-white/80 text-slate-600'"
                  >
                    {{ instanceHostName }}
                  </div>
                </div>

                <p
                  class="text-sm leading-6 sm:text-[15px] sm:leading-7 whitespace-pre-wrap break-words"
                  :class="themeStore.isDark ? 'text-slate-200/92' : 'text-slate-700'"
                >
                  {{ (instance as any).hostAnnouncement }}
                </p>
              </div>
            </div>

            <!-- Paid Subscription Card (only for paid instances) -->
            <div
              v-if="showPaidSubscriptionCard"
              class="card p-4 sm:p-5"
            >
              <div class="flex flex-col gap-4">
                <div class="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
                  <div class="min-w-0 flex-1">
                    <div class="flex flex-wrap items-center gap-2">
                      <span
                        class="inline-flex rounded-full border px-2.5 py-0.5 text-[11px] font-medium"
                        :class="themeStore.isDark ? 'border-gray-800 bg-gray-900 text-gray-300' : 'border-gray-200 bg-gray-50 text-gray-600'"
                      >
                        {{ $t('instance.subscription.premium') }}
                      </span>
                      <span
                        class="inline-flex rounded-full px-2.5 py-0.5 text-[11px] font-medium"
                        :class="
                          subscriptionRemainingDays <= 0
                            ? (themeStore.isDark ? 'bg-red-500/10 text-red-400' : 'bg-red-50 text-red-600')
                            : subscriptionRemainingDays <= 7
                              ? (themeStore.isDark ? 'bg-amber-500/10 text-amber-400' : 'bg-amber-50 text-amber-700')
                              : (themeStore.isDark ? 'bg-green-500/10 text-green-400' : 'bg-green-50 text-green-700')
                        "
                      >
                        {{ subscriptionRemainingDisplay.text }}
                      </span>
                      <span
                        class="inline-flex rounded-full px-2.5 py-0.5 text-[11px] font-medium"
                        :class="subscriptionAutoRenewEnabled
                          ? (themeStore.isDark ? 'bg-emerald-500/10 text-emerald-400' : 'bg-emerald-50 text-emerald-700')
                          : (themeStore.isDark ? 'bg-gray-800 text-gray-400' : 'bg-gray-100 text-gray-600')"
                      >
                        {{ subscriptionAutoRenewEnabled ? $t('instance.subscription.autoRenewOn') : $t('instance.subscription.autoRenewOff') }}
                      </span>
                    </div>

                    <div class="mt-4 min-w-0">
                      <h3
                        class="text-lg sm:text-xl font-semibold truncate"
                        :class="themeStore.isDark ? 'text-white' : 'text-gray-900'"
                      >
                        {{ (instance as any).planName }}
                      </h3>
                      <p
                        class="mt-1 text-sm truncate"
                        :class="themeStore.isDark ? 'text-gray-400' : 'text-gray-600'"
                      >
                        {{ (instance as any).packageName }}
                      </p>
                    </div>
                  </div>

                  <div
                    class="rounded-xl border px-4 py-3 lg:min-w-[220px]"
                    :class="themeStore.isDark ? 'border-gray-800 bg-gray-950/80' : 'border-gray-200 bg-gray-50/80'"
                  >
                    <div class="flex items-start justify-between gap-3">
                      <div class="min-w-0">
                        <div class="text-[11px] uppercase tracking-[0.06em]" :class="themeStore.isDark ? 'text-gray-500' : 'text-gray-500'">
                          {{ configStore.freeSiteMode ? freeSiteCopy.renewPrice : $t('instance.subscription.renewPrice') }}
                        </div>
                        <div class="mt-1.5 flex items-end gap-1.5">
                          <span
                            class="text-3xl font-semibold leading-none tracking-tight tabular-nums"
                            :class="themeStore.isDark ? 'text-white' : 'text-gray-900'"
                          >
                            <span class="align-[0.14em] text-[0.62em] font-medium text-themed-muted">¥</span>{{ getRenewPrice(instance).toFixed(2) }}
                          </span>
                          <span
                            class="pb-0.5 text-xs"
                            :class="themeStore.isDark ? 'text-gray-500' : 'text-gray-500'"
                          >
                            {{ getBillingCycleShort((instance as any).billingCycle) }}
                          </span>
                        </div>
                      </div>

                      <span
                        v-if="hasAffDiscount(instance)"
                        class="inline-flex rounded-full px-2 py-0.5 text-[11px] font-medium"
                        :class="themeStore.isDark ? 'bg-emerald-500/10 text-emerald-400' : 'bg-emerald-50 text-emerald-700'"
                      >
                        {{ getAffDiscountText(instance) }}
                      </span>
                      <button
                        v-else-if="canApplyAffCode(instance)"
                        type="button"
                        class="inline-flex shrink-0 items-center rounded-full px-2 py-0.5 text-[11px] font-medium transition-colors"
                        :class="themeStore.isDark
                          ? 'bg-emerald-500/10 text-emerald-300 hover:bg-emerald-500/20'
                          : 'bg-emerald-50 text-emerald-700 hover:bg-emerald-100'"
                        @click="showApplyAffModal = true"
                      >
                        {{ $t('instance.subscription.applyAffShort') }}
                      </button>
                    </div>
                  </div>
                </div>

                <div class="grid grid-cols-2 gap-2.5 xl:grid-cols-4">
                  <div
                    class="min-h-[84px] rounded-xl border p-3"
                    :class="themeStore.isDark ? 'border-gray-800 bg-gray-950/60' : 'border-gray-200 bg-gray-50/80'"
                  >
                    <div class="text-[11px] uppercase tracking-[0.06em]" :class="themeStore.isDark ? 'text-gray-500' : 'text-gray-500'">
                      {{ $t('instance.subscription.expiresAt') }}
                    </div>
                    <div class="mt-1.5 text-sm font-medium tabular-nums" :class="themeStore.isDark ? 'text-white' : 'text-gray-900'">
                      {{ formatShortDate(instance.expires_at) }}
                    </div>
                  </div>

                  <div
                    class="min-h-[84px] rounded-xl border p-3"
                    :class="themeStore.isDark ? 'border-gray-800 bg-gray-950/60' : 'border-gray-200 bg-gray-50/80'"
                  >
                    <div class="text-[11px] uppercase tracking-[0.06em]" :class="themeStore.isDark ? 'text-gray-500' : 'text-gray-500'">
                      {{ $t('instance.subscription.expiresIn') }}
                    </div>
                    <div class="mt-1.5 text-sm font-medium tabular-nums" :class="subscriptionRemainingDisplay.className">
                      {{ subscriptionRemainingDisplay.text }}
                    </div>
                  </div>

                  <div
                    class="min-h-[84px] rounded-xl border p-3"
                    :class="themeStore.isDark ? 'border-gray-800 bg-gray-950/60' : 'border-gray-200 bg-gray-50/80'"
                  >
                    <div class="text-[11px] uppercase tracking-[0.06em]" :class="themeStore.isDark ? 'text-gray-500' : 'text-gray-500'">
                      {{ configStore.freeSiteMode ? freeSiteCopy.billingCycle : $t('instance.subscription.billingCycle') }}
                    </div>
                    <div class="mt-1.5 text-sm font-medium" :class="themeStore.isDark ? 'text-white' : 'text-gray-900'">
                      {{ getBillingCycleText((instance as any).billingCycle) }}
                    </div>
                  </div>

                  <div
                    class="min-h-[84px] rounded-xl border p-3"
                    :class="themeStore.isDark ? 'border-gray-800 bg-gray-950/60' : 'border-gray-200 bg-gray-50/80'"
                  >
                    <div class="text-[11px] uppercase tracking-[0.06em]" :class="themeStore.isDark ? 'text-gray-500' : 'text-gray-500'">
                      {{ $t('instance.subscription.autoRenew') }}
                    </div>
                    <div
                      class="mt-1.5 text-sm font-medium"
                      :class="subscriptionAutoRenewEnabled
                        ? (themeStore.isDark ? 'text-emerald-400' : 'text-emerald-700')
                        : (themeStore.isDark ? 'text-gray-200' : 'text-gray-900')"
                    >
                      {{ subscriptionAutoRenewEnabled ? $t('instance.subscription.autoRenewEnabled') : $t('instance.subscription.autoRenewDisabled') }}
                    </div>
                  </div>
                </div>

                <div
                  v-if="!isHostOwnerOnly"
                  class="border-t pt-4"
                  :class="themeStore.isDark ? 'border-gray-800' : 'border-gray-200'"
                >
                  <div class="flex flex-col gap-2.5 lg:flex-row lg:items-center lg:justify-between">
                    <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:flex-wrap">
	                      <button
	                        class="btn-secondary btn-sm w-full justify-center sm:w-auto sm:min-w-[110px]"
	                        :disabled="isOperationDisabled"
	                        :class="isOperationDisabled ? 'opacity-50 cursor-not-allowed' : ''"
	                        @click="showRenewModal = true"
	                      >
	                        {{ $t('instance.subscription.renew') }}
	                      </button>

	                      <button
	                        class="btn-secondary btn-sm w-full justify-center sm:w-auto sm:min-w-[110px]"
	                        :disabled="isOperationDisabled"
	                        :class="isOperationDisabled ? 'opacity-50 cursor-not-allowed' : ''"
	                        @click="showAutoRenewModal = true"
	                      >
	                        {{ $t('instance.subscription.autoRenew') }}
	                      </button>

	                      <button
	                        v-if="instance.package_id && (instance as any).planId"
	                        class="btn-secondary btn-sm w-full justify-center sm:w-auto sm:min-w-[110px]"
	                        :disabled="isOperationDisabled"
	                        :class="isOperationDisabled ? 'opacity-50 cursor-not-allowed' : ''"
	                        @click="showChangePlanModal = true"
	                      >
	                        {{ $t('billing.changePlan') }}
	                      </button>

                      <button
                        v-if="!isAdminEntry && canTransfer"
                        :disabled="isOperationDisabled"
                        class="btn-secondary btn-sm w-full justify-center sm:w-auto sm:min-w-[110px]"
                        @click="handleTransferBtnClick"
                      >
                        {{ $t('transfer.actions.transfer') }}
                      </button>
                    </div>

	                    <button
	                      :disabled="destroyButtonDisabled || isOperationDisabled"
	                      class="btn-danger btn-sm w-full lg:w-auto lg:min-w-[110px]"
	                      :class="(destroyButtonDisabled || isOperationDisabled) ? 'opacity-50 cursor-not-allowed' : ''"
	                      @click="showDestroyModal = true"
	                    >
                      {{ $t('instance.destroy.button') }}
                    </button>
                  </div>
                </div>
              </div>
            </div>

            <!-- Original Info Tab Content -->
            <InstanceInfoTab
              :mask-addresses="maskAddresses"
              :instance="instance"
              :stats="stats"
              :stats-loading="statsLoading"
              :traffic-data="trafficData"
              :traffic-loading="trafficLoading"
              :show-password="showPassword"
              :instance-password="instancePassword"
              :can-edit-config="instance.isHostOwner === true"
              :enable-resource-pool="!isAdminEntry && (instance as any).enableResourcePool === true"
              :monitoring-sample="instanceMonitoring.sample.value"
              :monitoring-status="instanceMonitoring.status.value"
              @toggle-password="togglePasswordVisibility"
              @change-password="showChangePassword = true"
              @copy="copyToClipboard"
              @edit-config="openConfigEditModal"
              @redeem="openRedeemModal"
            />
          </div>

          <InstanceMonitoringPanel
            v-if="activeTab === 'monitoring' && instance"
            :trend="instanceMonitoring.trend.value"
            :metrics="instanceMonitoring.sample.value?.metrics"
            :history-loading="instanceMonitoring.historyLoading.value"
            :history-error="instanceMonitoring.historyError.value"
            :monitoring-status="instanceMonitoring.status.value"
            :sampled-at="instanceMonitoring.sample.value?.sampledAt"
          />

          <!-- Network Tab -->
          <InstanceNetworkTab
            v-if="activeTab === 'network' && instance"
            :instance="instance"
            :copied="copied"
            :can-manage-ports="canManagePorts"
            :is-instance-owner="!isHostOwnerOnly"
            :reassign-ipv6-loading="reassignIpv6Loading"
            :last-ipv6-reassign-at="(instance as any).last_ipv6_reassign_at"
	            :delete-ports-loading="deletePortsLoading"
	            @copy="copyToClipboard"
	            @add-port="requestAddPort"
	            @delete-port="deletePort"
	            @delete-ports="deletePorts"
	            @reassign-ipv6="requestReassignIpv6"
	          />

          <!-- Sites Tab -->

          <!-- Traffic Tab -->
          <TrafficStats
            v-if="activeTab === 'traffic' && instance"
            :instance-id="instance.id"
          />

          <!-- Snapshots Tab -->
          <SnapshotManager
            v-if="activeTab === 'snapshots' && instance"
            :key="instance.id" @verify="verifyRecovery"
            :instance-id="instance.id"
	            :instance-name="instance.name"
	            :instance-status="instance.status"
	            :snapshot-limit="(instance as any).snapshot_limit"
	          />

          <BackupManager
            v-if="activeTab === 'backups' && instance && canViewBackups"
            :key="instance.id"
            :instance-id="instance.id"
            :instance-name="instance.name"
            :backup-limit="backupLimit"
            :can-manage-backups="canViewBackups"
            @verify="verifyRecovery"
          />

          <!-- Quota Tab -->
          <InstanceQuotaTab
            v-if="activeTab === 'quota' && instance"
            :instance="instance"
            :port-mappings-count="portMappingsCount"
            :snapshots="snapshots"
            :quota-form="instanceQuotaForm"
            :quota-saving="quotaSaving"
            :quota-error="quotaError"
            :remaining-quota="remainingQuota"
            @update:quota-form="instanceQuotaForm = $event"
            @save="saveInstanceQuota"
          />

          <!-- Config Tab -->
          <InstanceConfigTab
            v-if="activeTab === 'config' && instance"
            :instance-id="instance.id"
            :can-edit-config="instance.isHostOwner === true"
            :show-boot-settings="instance.isHostOwner === true"
            :instance-type="(instance as any).instanceType || 'container'"
            :instance-status="instance.status"
            :is-instance-owner="(instance as any).isInstanceOwner === true || authStore.isAdmin"
            @change-host-task="startTaskPolling"
          />

          <!-- Logs Tab -->
          <InstanceLogsTab
            v-if="activeTab === 'logs' && instance"
            :instance-id="instance.id"
            :instance-name="instance.name"
          />
        </div>
      </Transition>
    </template>

    <div v-else class="card p-12 text-center">
      <div class="mx-auto mb-4 flex h-16 w-16 items-center justify-center rounded-2xl border border-red-500/20 bg-red-500/10">
        <svg
          class="h-8 w-8"
          :class="themeStore.isDark ? 'text-red-400' : 'text-red-500'"
          fill="none"
          stroke="currentColor"
          viewBox="0 0 24 24"
        >
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M12 9v4m0 4h.01M10.29 3.86 1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z" />
        </svg>
      </div>
      <h3 class="mb-2 text-lg font-medium text-themed">{{ $t('common.loadFailed') }}</h3>
      <p class="mb-4 break-words text-themed-muted">{{ loadError || $t('instance.detail.loadFailed') }}</p>
      <div class="flex flex-wrap justify-center gap-3">
        <button class="btn-primary" @click="loadInstance()">{{ $t('common.retry') }}</button>
        <RouterLink :to="getReturnPath()" class="btn-secondary">{{ $t('common.back') }}</RouterLink>
      </div>
    </div>

    <!-- Modals -->
    <AddPortModal
      v-model:visible="showAddPortModal"
      :loading="portLoading"
      :error="portError"
      :port-range-start="(instance as any)?.port_range_start"
      :port-range-end="(instance as any)?.port_range_end"
      :port-quota-current="(instance as any)?.port_mappings?.length || 0"
      :port-quota-limit="(instance as any)?.port_limit || 0"
      :network-mode="(instance as any)?.network_mode"
      @submit="handleAddPort"
    />

    <PortConflictModal
      v-model:visible="showPortConflictModal"
      :loading="portLoading"
      :conflicts="portConflicts"
      :port-range-start="(instance as any)?.port_range_start"
      :port-range-end="(instance as any)?.port_range_end"
      @confirm="handlePortConflictConfirm"
      @cancel="handlePortConflictCancel"
    />

    <RebuildModal
      v-model:visible="showRebuildModal"
      :loading="rebuildLoading"
      :available-images="availableImages"
      :ssh-keys="sshKeys"
      @submit="doRebuild"
    />

    <RecreateModal
      v-model:visible="showRecreateModal"
      :loading="recreateLoading"
      :available-images="availableImages"
      :ssh-keys="sshKeys"
      @submit="doRecreate"
    />

    <!-- Transfer Modal -->
    <TransferModal
      v-if="!isAdminEntry && instance"
      :key="instance.id" :show="showTransferModal"
      :instance="{ id: instance.id, name: instance.name, cpu: instance.cpu, memory: instance.memory, disk: instance.disk, expiresAt: instance.expires_at, status: instance.status }"
      @close="showTransferModal = false"
      @success="openTransferRecord"
    />

    <!-- Config Edit Modal -->
    <ConfigEditModal
      v-if="instance"
      :show="showConfigEditModal"
      :instance="instance"
      :pkg="instancePackage"
      :user-quota="userQuota"
      :stats="stats"
      :loading="configEditLoading"
      @update:show="showConfigEditModal = $event"
      @confirm="handleConfigEdit"
    />

    <!-- Redeem Modal -->
    <Teleport to="body">
      <Transition name="modal">
        <div v-if="!isAdminEntry && showRedeemModal" class="modal-overlay">
          <div class="modal-backdrop" @click="showRedeemModal = false"></div>
          <div v-dialog-focus @keydown.esc.stop="showRedeemModal = false" :aria-busy="redeemLoading" class="modal-content max-w-md">
            <div class="modal-header">
              <h3 class="modal-title">{{ $t('instance.detail.info.redeemTitle') }}</h3>
              <button class="text-themed-muted hover:text-themed" :aria-label="$t('common.close')" @click="showRedeemModal = false">
                <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                </svg>
              </button>
            </div>
            <div class="modal-body space-y-4">
              <div>
                <label for="instance-detail-redeem-code-input" class="block text-sm text-themed-muted mb-1">{{ $t('checkin.enterCode') }}</label>
                <input id="instance-detail-redeem-code-input"
                  v-model="redeemCodeInput"
                  type="text"
                  class="input w-full"
                  :placeholder="$t('checkin.systemCodePlaceholder')"
                  @keyup.enter="handleRedeem"
                />
              </div>
              <div v-if="instance" class="p-3 rounded-lg" :class="themeStore.isDark ? 'bg-gray-800' : 'bg-gray-100'">
                <div class="flex items-center gap-2">
                  <span class="text-sm text-themed-muted">{{ $t('checkin.targetInstance') }}:</span>
                  <span class="text-sm font-medium text-themed">{{ instance.name }}</span>
                </div>
              </div>
              <div class="text-xs text-themed-muted p-3 rounded-lg bg-themed-secondary">
                <p>{{ $t('checkin.systemCodeHint') }}</p>
              </div>
            </div>
            <div class="modal-footer">
              <button class="btn" @click="showRedeemModal = false">{{ $t('common.cancel') }}</button>
              <button
                class="btn btn-primary"
                :disabled="redeemLoading || !redeemCodeInput.trim()"
                @click="handleRedeem"
              >
                <svg v-if="redeemLoading" class="w-4 h-4 mr-2 animate-spin" fill="none" viewBox="0 0 24 24">
                  <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                  <path class="opacity-75" fill="currentColor" d="m4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
                </svg>
                {{ $t('checkin.redeemButton') }}
              </button>
            </div>
          </div>
        </div>
      </Transition>
    </Teleport>

    <!-- Renew Modal -->
    <RenewModal
      v-if="!isAdminEntry && instance"
      v-model:show="showRenewModal"
      :instance-id="instance.id"
      :instance-name="instance.name"
      @success="handleRenewSuccess"
    />

    <!-- Apply AFF Code Modal -->
    <ApplyAffCodeModal
      v-if="!isAdminEntry && instance"
      v-model:show="showApplyAffModal"
      :instance-id="instance.id"
      :instance-name="instance.name"
      :renew-price="getRenewPrice(instance)"
      :billing-cycle-label="getBillingCycleShort((instance as any).billingCycle)"
      @success="handleApplyAffSuccess"
    />

    <!-- Change Plan Modal -->
    <ChangePlanModal
      v-if="!isAdminEntry && instance && instance.package_id && (instance as any).planId"
      v-model:show="showChangePlanModal"
      :instance-id="instance.id"
      :instance-name="instance.name"
      :package-id="instance.package_id"
      :current-plan-id="(instance as any).planId"
      :current-billing-price="(instance as any).billingPrice ?? null"
      :current-billing-cycle="(instance as any).billingCycle ?? null"
      :instance-type="(instance as any).instanceType || 'container'"
      @success="handleChangePlanSuccess"
    />

    <!-- Destroy Instance Modal -->
    <DestroyInstanceModal
      v-if="!isAdminEntry"
      v-model:visible="showDestroyModal"
      :loading="destroyLoading"
      :destroy-info="destroyInfo"
      @destroy="handleDestroy"
    />

    <!-- Rename Modal -->
    <Teleport to="body">
      <Transition name="modal">
        <div v-if="showRenameModal" class="modal-overlay">
          <div class="modal-backdrop" @click="showRenameModal = false"></div>
          <div v-dialog-focus @keydown.esc.stop="showRenameModal = false" :aria-busy="renameLoading" class="modal-content max-w-md">
            <div class="modal-header">
              <h3 class="modal-title">{{ $t('instance.renameModal.title') }}</h3>
              <button class="text-themed-muted hover:text-themed" :aria-label="$t('common.close')" @click="showRenameModal = false">
                <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                </svg>
              </button>
            </div>
            <div class="modal-body">
              <label for="instance-detail-new-instance-name" class="block text-sm text-themed-secondary mb-1.5">{{ $t('instance.renameModal.name') }}</label>
              <input id="instance-detail-new-instance-name"
                v-model="newInstanceName"
                type="text"
                class="input"
                :placeholder="$t('instance.renameModal.namePlaceholder')"
                @keyup.enter="doRename"
              />
            </div>
            <div class="modal-footer">
              <button class="btn-secondary" @click="showRenameModal = false">{{ $t('instance.renameModal.cancel') }}</button>
              <button :disabled="renameLoading || !newInstanceName.trim()" class="btn-primary" @click="doRename">
                {{ renameLoading ? $t('instance.renameModal.renaming') : $t('instance.renameModal.confirm') }}
              </button>
            </div>
          </div>
        </div>
      </Transition>
    </Teleport>

    <Teleport to="body">
      <div v-if="showChangePassword" class="modal-overlay">
        <div class="modal-backdrop" @click="showChangePassword = false"></div>
        <form v-dialog-focus @keydown.esc.stop="showChangePassword = false" :aria-busy="changePasswordLoading" class="modal-content max-w-md" @submit.prevent="changeRootPassword">
          <div class="modal-header">
            <h3 class="modal-title">{{ $t('instance.detail.password.change', 'Change password') }}</h3>
            <button type="button" class="text-themed-muted hover:text-themed" @click="showChangePassword = false">
              <span aria-hidden="true">×</span>
            </button>
          </div>
          <div class="modal-body space-y-3">
            <input
              v-model="newRootPassword"
              class="input w-full"
              type="password"
              minlength="12"
              maxlength="128"
              autocomplete="new-password"
              required
              :placeholder="$t('instance.detail.password.new', 'New password')"
            />
            <input
              v-model="confirmRootPassword"
              class="input w-full"
              type="password"
              minlength="12"
              maxlength="128"
              autocomplete="new-password"
              required
              :placeholder="$t('instance.detail.password.confirm', 'Confirm password')"
            />
          </div>
          <div class="modal-footer">
            <button type="button" class="btn-secondary" @click="showChangePassword = false">{{ $t('common.cancel') }}</button>
            <button type="submit" class="btn-primary" :disabled="changePasswordLoading">
              {{ changePasswordLoading ? $t('common.loading') : $t('common.confirm') }}
            </button>
          </div>
        </form>
      </div>
    </Teleport>

    <!-- Clone Confirm Modal -->
    <Teleport to="body">
      <Transition name="modal">
        <div v-if="showCloneModal" class="modal-overlay">
          <div class="modal-backdrop" @click="showCloneModal = false"></div>
          <div v-dialog-focus @keydown.esc.stop="showCloneModal = false" :aria-busy="cloneLoading" class="modal-content max-w-md">
            <div class="modal-header">
              <h3 class="modal-title">{{ $t('instance.detail.actions.clone') }}</h3>
              <button
                class="text-themed-muted hover:text-themed"
                :disabled="cloneLoading"
                :aria-label="$t('common.close')"
                @click="showCloneModal = false"
              >
                <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                </svg>
              </button>
            </div>
            <div class="modal-body">
              <p class="text-themed mb-4">{{ $t('instance.detail.actions.confirmClone', { name: instance?.name || '' }) }}</p>
              <div class="p-3 rounded-lg bg-blue-500/10 border border-blue-500/20 mb-4">
                <p class="text-sm text-blue-400">
                  {{ $t('instance.detail.actions.cloneNotice') }}
                </p>
              </div>
              <div v-if="cloneLoading" class="flex items-center justify-center py-4">
                <svg class="w-6 h-6 animate-spin text-primary" fill="none" viewBox="0 0 24 24">
                  <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                  <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
                </svg>
                <span class="ml-2 text-themed">{{ $t('instance.detail.actions.cloning') }}</span>
              </div>
            </div>
            <div class="modal-footer">
              <button
                class="btn-secondary"
                :disabled="cloneLoading"
                @click="showCloneModal = false"
              >
                {{ $t('common.cancel') }}
              </button>
              <button
                :disabled="cloneLoading"
                class="btn-primary"
                @click="doClone"
              >
                {{ cloneLoading ? $t('instance.detail.actions.cloning') : $t('common.confirm') }}
              </button>
            </div>
          </div>
        </div>
      </Transition>
    </Teleport>

    <!-- Suspend Confirm Modal -->
    <Teleport to="body">
      <Transition name="modal">
        <div v-if="showSuspendModal" class="modal-overlay">
          <div class="modal-backdrop" @click="showSuspendModal = false"></div>
          <div v-dialog-focus @keydown.esc.stop="showSuspendModal = false" :aria-busy="suspendLoading" class="modal-content max-w-md">
            <div class="modal-header">
              <h3 class="modal-title text-warning">{{ $t('instance.detail.actions.suspend') }}</h3>
              <button
                class="text-themed-muted hover:text-themed"
                :disabled="suspendLoading"
                :aria-label="$t('common.close')"
                @click="showSuspendModal = false"
              >
                <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                </svg>
              </button>
            </div>
            <div class="modal-body space-y-4">
              <p class="text-themed">{{ $t('instance.detail.actions.confirmSuspend', { name: instance?.name || '' }) }}</p>
              <div class="p-3 rounded-lg" :class="themeStore.isDark ? 'bg-warning/10 border border-warning/20' : 'bg-warning/10 border border-warning/30'">
                <p class="text-sm" :class="themeStore.isDark ? 'text-warning' : 'text-warning'">
                  {{ $t('instance.detail.actions.confirmSuspendNotice') }}
                </p>
              </div>
              <div>
                <label for="instance-detail-suspend-reason" class="block text-sm font-medium text-themed-secondary mb-1">{{ $t('instance.detail.actions.suspendReason') }}</label>
                <textarea id="instance-detail-suspend-reason"
                  v-model="suspendReason"
                  rows="3"
                  maxlength="500"
                  :placeholder="$t('instance.detail.actions.suspendReasonPlaceholder')"
                  class="input w-full resize-none"
                />
                <p class="mt-1 text-xs text-themed-muted">{{ suspendReason.length }}/500</p>
              </div>
            </div>
            <div class="modal-footer">
              <button
                class="btn-secondary"
                :disabled="suspendLoading"
                @click="showSuspendModal = false"
              >
                {{ $t('common.cancel') }}
              </button>
              <button
                :disabled="suspendLoading"
                class="text-white"
                :class="themeStore.isDark ? 'bg-warning hover:bg-warning/90 px-4 py-2 rounded-lg' : 'bg-warning hover:bg-warning/90 px-4 py-2 rounded-lg'"
                @click="confirmSuspend"
              >
                <svg v-if="suspendLoading" class="w-4 h-4 mr-1 inline animate-spin" fill="none" viewBox="0 0 24 24">
                  <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                  <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
                </svg>
                {{ suspendLoading ? $t('instance.detail.actions.suspending') : $t('instance.detail.actions.suspend') }}
              </button>
            </div>
          </div>
        </div>
      </Transition>
    </Teleport>

    <!-- Terminal Modal -->
    <TerminalModal
      :key="instance?.id"
      v-model:visible="showTerminalModal"
      v-model:force-disconnect="terminalForceDisconnect"
      :instance-id="instance?.id || null"
      :instance-name="instance?.name"
      :allow-manual-cloud-init-complete="hasCloudInitManualPermission"
      allow-minimize
      @update:connected="terminalConnected = $event"
      @update:session-active="terminalSessionActive = $event"
      @update:tab-count="terminalTabCount = $event"
      @cloud-init-manual-complete="handleTerminalCloudInitManualComplete"
    />

    <!-- 终端悬浮按钮 - 当终端会话存在但模态框关闭时显示 -->
    <Teleport to="body">
      <div
        v-if="terminalSessionActive && !showTerminalModal"
        class="terminal-restore-dock fixed z-40 flex items-center rounded-xl border shadow-xl select-none"
        :class="themeStore.isDark ? 'bg-neutral-900 border-neutral-700' : 'bg-white border-gray-200'"
      >
        <!-- 恢复按钮 -->
        <button
          type="button"
          class="flex min-h-11 min-w-0 items-center gap-2.5 rounded-l-xl px-3 py-2.5 transition-colors"
          :class="themeStore.isDark
            ? 'hover:bg-neutral-800 text-white'
            : 'hover:bg-gray-50 text-gray-900'"
          :title="$t('terminal.restore')"
          :aria-label="$t('terminal.restore')"
          @click="showTerminalModal = true"
        >
          <!-- 连接状态指示器：绿色闪烁=连接中，灰色=断开 -->
          <span class="relative flex h-2 w-2 shrink-0" aria-hidden="true">
            <span
              v-if="terminalConnected"
              class="animate-ping absolute inline-flex h-full w-full rounded-full bg-emerald-400 opacity-75"
            ></span>
            <span
              class="relative inline-flex rounded-full h-2 w-2"
              :class="terminalConnected ? 'bg-emerald-500' : 'bg-neutral-400'"
            ></span>
          </span>
          <svg class="w-4 h-4 shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24" aria-hidden="true">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M8 9l3 3-3 3m5 0h3M5 20h14a2 2 0 002-2V6a2 2 0 00-2-2H5a2 2 0 00-2 2v12a2 2 0 002 2z" />
          </svg>
          <span class="truncate text-sm font-medium">{{ $t('terminal.title') }}</span>
          <!-- 标签数量徽章 -->
          <span
            v-if="terminalTabCount > 1"
            class="inline-flex shrink-0 items-center justify-center min-w-[18px] h-[18px] px-1 text-[10px] font-medium rounded-full"
            :class="themeStore.isDark ? 'bg-neutral-700 text-neutral-300' : 'bg-gray-200 text-gray-600'"
          >
            {{ terminalTabCount }}
          </span>
        </button>
        <!-- 分割线 -->
        <div class="w-px h-6 shrink-0" :class="themeStore.isDark ? 'bg-neutral-700' : 'bg-gray-200'" aria-hidden="true" />
        <!-- 断开连接按钮 -->
        <button
          type="button"
          class="flex h-11 w-11 shrink-0 items-center justify-center rounded-r-xl transition-colors"
          :class="themeStore.isDark
            ? 'text-neutral-400 hover:text-red-400 hover:bg-neutral-800'
            : 'text-gray-400 hover:text-red-500 hover:bg-gray-50'"
          :title="$t('terminal.disconnect')"
          :aria-label="$t('terminal.disconnect')"
          @click="terminalForceDisconnect = true; terminalSessionActive = false; terminalTabCount = 0"
        >
          <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24" aria-hidden="true">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M6 18L18 6M6 6l12 12" />
          </svg>
        </button>
      </div>
    </Teleport>

    <!-- 自动续费设置弹窗 -->
    <Teleport to="body">
      <Transition name="modal">
        <div
          v-if="!isAdminEntry && showAutoRenewModal && instance"
          class="fixed inset-0 z-50 flex items-center justify-center p-4"
        >
          <!-- 背景遮罩 -->
          <div
            class="absolute inset-0 bg-black/50"
            @click="showAutoRenewModal = false"
          />
          <!-- 弹窗内容 -->
          <div
            class="relative w-full max-w-md rounded-xl shadow-xl overflow-hidden"
            :class="themeStore.isDark ? 'bg-neutral-800' : 'bg-white'"
          >
            <!-- 标题 -->
            <div
              class="px-6 py-4 border-b"
              :class="themeStore.isDark ? 'border-neutral-700' : 'border-gray-100'"
            >
              <h3
                class="text-lg font-semibold"
                :class="themeStore.isDark ? 'text-white' : 'text-gray-900'"
              >
                {{ $t('instance.subscription.autoRenew') }}
              </h3>
            </div>
            <!-- 内容 -->
            <div class="px-6 py-5">
              <!-- 当前状态 -->
              <div
                class="flex items-center justify-between p-4 rounded-lg mb-4"
                :class="themeStore.isDark ? 'bg-neutral-700/50' : 'bg-gray-50'"
              >
                <span :class="themeStore.isDark ? 'text-slate-300' : 'text-gray-600'">
                  {{ $t('instance.subscription.currentStatus') }}
                </span>
                <span
                  class="font-medium"
                  :class="(instance as any).autoRenew
                    ? (themeStore.isDark ? 'text-emerald-400' : 'text-emerald-600')
                    : (themeStore.isDark ? 'text-slate-400' : 'text-gray-500')"
                >
                  {{ (instance as any).autoRenew
                    ? $t('instance.subscription.autoRenewEnabled')
                    : $t('instance.subscription.autoRenewDisabled') }}
                </span>
              </div>
              <!-- 说明 -->
              <p
                class="text-sm mb-4"
                :class="themeStore.isDark ? 'text-slate-400' : 'text-gray-500'"
              >
                {{ $t('instance.subscription.autoRenewDesc', {
                  cycle: getBillingCycleText((instance as any).billingCycle),
                  price: getRenewPrice(instance).toFixed(2)
                }) }}
              </p>
              <!-- 提示 -->
              <div
                class="flex items-start gap-2 p-3 rounded-lg text-sm"
                :class="themeStore.isDark ? 'bg-blue-500/10 text-blue-400' : 'bg-blue-50 text-blue-600'"
              >
                <svg class="w-4 h-4 mt-0.5 flex-shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
                </svg>
                <span>{{ $t('instance.subscription.autoRenewHint') }}</span>
              </div>
            </div>
            <!-- 操作按钮 -->
            <div
              class="px-6 py-4 border-t flex gap-3"
              :class="themeStore.isDark ? 'border-neutral-700' : 'border-gray-100'"
            >
              <button
                class="flex-1 px-4 py-2 text-sm font-medium rounded-lg transition-colors"
                :class="themeStore.isDark
                  ? 'bg-neutral-700 text-white hover:bg-neutral-600'
                  : 'bg-gray-100 text-gray-700 hover:bg-gray-200'"
                @click="showAutoRenewModal = false"
              >
                {{ $t('common.cancel') }}
              </button>
              <button
                v-if="(instance as any).autoRenew"
                class="flex-1 px-4 py-2 text-sm font-medium rounded-lg transition-colors"
                :class="themeStore.isDark
                  ? 'bg-red-600 hover:bg-red-700 text-white'
                  : 'bg-red-500 hover:bg-red-600 text-white'"
                :disabled="autoRenewLoading"
                @click="handleSetAutoRenew(false)"
              >
                <span v-if="autoRenewLoading" class="flex items-center justify-center gap-2">
                  <svg class="w-4 h-4 animate-spin" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <circle cx="12" cy="12" r="10" stroke-width="4" class="opacity-25" />
                    <path d="M4 12a8 8 0 018-8" stroke-width="4" class="opacity-75" />
                  </svg>
                  {{ $t('common.processing') }}
                </span>
                <span v-else>{{ $t('instance.subscription.disableAutoRenew') }}</span>
              </button>
              <button
                v-else
                class="flex-1 px-4 py-2 text-sm font-medium rounded-lg transition-colors"
                :class="themeStore.isDark
                  ? 'bg-emerald-600 hover:bg-emerald-700 text-white'
                  : 'bg-emerald-500 hover:bg-emerald-600 text-white'"
                :disabled="autoRenewLoading"
                @click="handleSetAutoRenew(true)"
              >
                <span v-if="autoRenewLoading" class="flex items-center justify-center gap-2">
                  <svg class="w-4 h-4 animate-spin" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <circle cx="12" cy="12" r="10" stroke-width="4" class="opacity-25" />
                    <path d="M4 12a8 8 0 018-8" stroke-width="4" class="opacity-75" />
                  </svg>
                  {{ $t('common.processing') }}
                </span>
                <span v-else>{{ $t('instance.subscription.enableAutoRenew') }}</span>
              </button>
            </div>
          </div>
        </div>
      </Transition>
    </Teleport>

    <InstanceBadgeModal
      v-if="!isAdminEntry && instance"
      :visible="showInstanceBadgeModal"
      :instance-id="instance.id"
      :instance-name="instance.name"
      :badge-id="instance.iconBadgeId"
      :fallback-icon="getInstanceIconType(instance)"
      @close="showInstanceBadgeModal = false"
      @updated="handleInstanceBadgeUpdated"
    />
  </div>
</template>

<style scoped>
.terminal-restore-dock {
  right: calc(1rem + env(safe-area-inset-right, 0px));
  bottom: calc(1rem + env(safe-area-inset-bottom, 0px));
  max-width: calc(100% - 2rem - env(safe-area-inset-left, 0px) - env(safe-area-inset-right, 0px));
}

/* ============================================================
   Nimbus polish for the instance detail view.
   Motion is subtle and always disabled under reduced-motion.
   ============================================================ */

/* Back affordance + instance icon: gentle hover lift */
.nimbus-back,
.nimbus-icon-btn {
  will-change: transform;
}
.nimbus-back:hover,
.nimbus-icon-btn:hover {
  transform: translateY(-1px);
}
.nimbus-back:active,
.nimbus-icon-btn:active {
  transform: translateY(0);
}

/* Indigo ambient glow behind the instance icon */
.nimbus-icon-glow {
  background: radial-gradient(closest-side, rgba(79, 70, 229, 0.30), transparent 78%);
  opacity: 0.5;
  pointer-events: none;
}

.nimbus-status-pill {
  --status-light: #475569;
  --status-dark: #cbd5e1;
  color: var(--status-light);
  border-color: color-mix(in srgb, currentColor 25%, transparent);
  background: color-mix(in srgb, currentColor 10%, transparent);
  line-height: 1.1;
}
.nimbus-status-pill.is-dark {
  color: var(--status-dark);
}
.nimbus-status-pill[data-tone='badge-success'] {
  --status-light: #15803d;
  --status-dark: #86efac;
}
.nimbus-status-pill[data-tone='badge-warning'] {
  --status-light: #92400e;
  --status-dark: #fcd34d;
}
.nimbus-status-pill[data-tone='badge-error'] {
  --status-light: #b91c1c;
  --status-dark: #fca5a5;
}
.nimbus-status-dot {
  display: inline-block;
  width: 0.4rem;
  height: 0.4rem;
  border-radius: var(--radius-ui);
  flex-shrink: 0;
  background: currentColor;
}

/* Underline tab bar: hide the horizontal scrollbar, keep it swipeable */
.nimbus-tabs {
  scrollbar-width: none;
  -ms-overflow-style: none;
}
.nimbus-tabs::-webkit-scrollbar {
  display: none;
}
.nimbus-tab {
  transition: color 0.18s ease, border-color 0.18s ease;
}
.nimbus-tab:focus-visible {
  outline: none;
  border-top-left-radius: var(--radius-ui);
  border-top-right-radius: var(--radius-ui);
  box-shadow: inset 0 0 0 2px rgba(79, 70, 229, 0.45);
}

/* Error banner entrance */
.nimbus-alert {
  animation: nimbus-fade-in 0.28s ease both;
}

/* Tab content cross-fade (Vue <Transition name="tab" mode="out-in">) */
.tab-enter-active,
.tab-leave-active {
  transition: opacity 0.22s ease, transform 0.22s ease;
}
.tab-enter-from {
  opacity: 0;
  transform: translateY(6px);
}
.tab-leave-to {
  opacity: 0;
  transform: translateY(-4px);
}

@keyframes nimbus-fade-in {
  from {
    opacity: 0;
    transform: translateY(6px);
  }
  to {
    opacity: 1;
    transform: translateY(0);
  }
}

.instance-detail-actions > button,
.instance-power-control > select,
.instance-more-actions > button,
.instance-secondary-actions > button,
.instance-cloud-init-actions > button {
  min-height: 2.25rem;
  padding: 0.375rem 0.625rem;
  justify-content: center;
  font-size: 0.75rem;
}

.instance-power-control > select {
  padding-inline-end: 1.5rem;
}

@media (max-width: 639px) {
  .instance-detail-actions > button,
  .instance-power-control > select,
  .instance-more-actions > button,
  .instance-cloud-init-actions > button {
    min-height: 2.75rem;
  }

  .instance-more-actions > button {
    min-width: 2.75rem;
  }

  .instance-secondary-actions {
    position: absolute;
    z-index: 20;
    inset-block-start: calc(100% + 0.5rem);
    inset-inline-end: 0;
    display: none;
    width: min(14rem, 100%);
    flex-direction: column;
    gap: 0.25rem;
    padding: 0.375rem;
    border: 1px solid var(--kawaii-line);
    border-radius: var(--radius-ui);
    background: var(--kawaii-surface);
    box-shadow: var(--kawaii-shadow);
  }

  .instance-secondary-actions.is-open {
    display: flex;
  }

  .instance-secondary-actions > button {
    min-height: 2.5rem;
    justify-content: flex-start;
    text-align: start;
  }

  .instance-user-actions {
    align-items: stretch;
  }

  .instance-user-actions :is(.instance-power-control, button) {
    max-width: 100%;
    flex: 1 1 auto;
  }

  .instance-user-actions .instance-more-actions {
    display: contents;
  }

  .instance-user-actions .instance-secondary-actions {
    position: static;
    z-index: auto;
    width: 100%;
  }

  .instance-user-actions .instance-power-control {
    position: relative;
    display: flex;
    align-items: center;
    min-width: 0;
  }

  .instance-user-actions .instance-power-control > select {
    align-self: stretch;
    width: 100%;
    appearance: none;
    padding-inline: 2rem;
    text-align: center;
  }

  .instance-user-actions .instance-power-control > svg {
    position: absolute;
    display: block;
    width: 1rem;
    height: 1rem;
    pointer-events: none;
  }

  .instance-user-actions .instance-power-icon {
    inset-inline-start: 0.625rem;
  }

  .instance-user-actions .instance-power-chevron {
    inset-inline-end: 0.625rem;
  }

  .instance-user-actions .instance-power-control:has(select:disabled) > svg {
    opacity: 0.5;
  }

  .instance-user-actions button {
    gap: 0.375rem;
    white-space: normal;
    overflow-wrap: anywhere;
  }

  .instance-user-actions button > svg {
    width: 1rem;
    height: 1rem;
    flex: none;
  }

  .instance-user-actions .instance-secondary-actions > button {
    min-height: 2.75rem;
  }

  .instance-user-actions .instance-secondary-actions > button > span {
    margin-inline-start: 0;
  }

  .instance-user-tabs {
    overflow: visible;
  }

  .instance-user-tabs > div {
    display: grid;
    min-width: 0;
    grid-template-columns: repeat(auto-fit, minmax(min(100%, 8rem), 1fr));
  }

  .instance-user-tabs .nimbus-tab {
    min-height: 2.75rem;
    min-width: 0;
    margin-bottom: 0;
    justify-content: center;
    padding-inline: 0.5rem;
    text-align: center;
    white-space: normal;
    overflow-wrap: anywhere;
  }
}

@media (prefers-reduced-motion: reduce) {
  .nimbus-back,
  .nimbus-icon-btn,
  .nimbus-tab {
    transition: none;
  }
  .nimbus-back:hover,
  .nimbus-icon-btn:hover,
  .nimbus-back:active,
  .nimbus-icon-btn:active {
    transform: none;
  }
  .nimbus-alert {
    animation: none;
  }
  .tab-enter-active,
  .tab-leave-active {
    transition: none;
  }
  .tab-enter-from,
  .tab-leave-to {
    transform: none;
  }
}
</style>
