<script setup lang="ts">
import { ref, computed, watch, useId } from 'vue'
import { useI18n } from 'vue-i18n'
import { useThemeStore } from '@/stores/theme'
import { useAuthStore } from '@/stores/auth'
import { onClickOutside } from '@vueuse/core'
import { availableFlagCountryCodes, getLocalizedCountryName } from '@/utils/countryDisplay'
import { buildHostApiUrl, extractHostAddressFromUrl, validateIdentifier, validateName, validateHostAddress, validateIpAddress } from '@/utils/validation'
import api from '@/api'
import adminApi from '@/api/admin'
import type { HostMonitoringSettings } from '@/types/api'
import { useToast } from '@/stores/toast'
import FlagIcon from '@/components/FlagIcon.vue'
import FormChangeSummary from '@/components/FormChangeSummary.vue'
import { useConfirmDiscard, useFormChanges } from '@/composables/useFormChanges'

const fieldPrefix = useId()

const { t, locale } = useI18n()
const themeStore = useThemeStore()
const authStore = useAuthStore()
const toast = useToast()

const isAdmin = computed(() => authStore.user?.role === 'admin')

// 节点名称前缀，仅普通用户需要
const hostNamePrefix = computed(() => `PEER${authStore.user?.id}-`)

interface Host {
  id: number
  name: string
  url: string
  location?: string
  countryCode: string
  cpuAllowanceMax?: number
  memoryMax?: number
  instanceType?: 'container' | 'vm' | 'both'
  ipv6ParentInterface?: string
  ipv6Subnet?: string
  ipv6Mode?: number
  ipv6CapabilityAvailable?: boolean
  agent?: { id: number; status: string } | null
  transferEnabled?: boolean
  trafficResetDay?: number
  notifyPurchase?: boolean
  notifyRenew?: boolean
  notifyDestroy?: boolean
  enableResourcePool?: boolean
  announcement?: string | null
  probeUrl?: string | null
  natConfig?: {
    publicIp: string | null
    publicIpv6?: string | null
    bindIp?: string | null
    bindIpv6?: string | null
    portRangeStart: number | null
    portRangeEnd: number | null
  }
}

interface Props {
  host: Host
}

interface Emits {
  (e: 'saved'): void
}

const props = defineProps<Props>()
const emit = defineEmits<Emits>()

const canEditMonitoring = computed(() => import.meta.env.VITE_APP_ENTRY === 'admin' && isAdmin.value)
const monitoringForm = ref<HostMonitoringSettings | null>(null)
const monitoringLoadFailed = ref(false)
const monitoringSaving = ref(false)
const monitoringRetry = ref(0)
const { changes: monitoringChanges, markSaved: markMonitoringSaved } = useFormChanges(() => ({
  monitoringVisible: monitoringForm.value?.monitoringVisible,
  monitoringDisplayName: monitoringForm.value?.monitoringDisplayName,
  monitoringCategory: monitoringForm.value?.monitoringCategory
}), key => t(`admin.hosts.${key}`))

watch([canEditMonitoring, () => props.host.id, monitoringRetry], async ([allowed, hostId], _, onCleanup) => {
  monitoringForm.value = null
  markMonitoringSaved()
  monitoringLoadFailed.value = false
  if (!allowed) return

  let stale = false
  onCleanup(() => { stale = true })
  try {
    const settings = await adminApi.hosts.getMonitoringSettings(hostId)
    if (!stale) {
      monitoringForm.value = settings
      markMonitoringSaved()
    }
  } catch {
    if (!stale) monitoringLoadFailed.value = true
  }
}, { immediate: true })

async function saveMonitoringSettings() {
  const form = monitoringForm.value
  if (!canEditMonitoring.value || !form || monitoringSaving.value) return

  monitoringSaving.value = true
  try {
    const settings = await adminApi.hosts.updateMonitoringSettings(props.host.id, {
      monitoringVisible: form.monitoringVisible,
      monitoringDisplayName: form.monitoringDisplayName?.trim() || null,
      monitoringCategory: form.monitoringCategory?.trim() || null
    })
    if (monitoringForm.value === form) {
      monitoringForm.value = settings
      markMonitoringSaved()
      toast.success(t('admin.hosts.monitoringSettingsSaved'))
    }
  } catch {
    if (monitoringForm.value === form) toast.error(t('admin.hosts.monitoringSettingsSaveFailed'))
  } finally {
    monitoringSaving.value = false
  }
}

const saving = ref(false)
const agentManagedHost = computed(() => (props.host.url || '').startsWith('agent://'))

const form = ref({
  name: '',
  nameSuffix: '',
  hostAddress: '',
  apiPort: 8443,
  location: '',
  countryCode: 'us',
  cpuAllowanceMax: 0,
  memoryMax: 0,
  instanceType: 'container' as 'container' | 'vm' | 'both',
  ipv6ParentInterface: '',
  ipv6Subnet: '',
  ipv6Mode: 3 as 1 | 3,
  ipv6CapabilityAvailable: false,
  transferEnabled: true,
  trafficResetDay: 1,
  notifyPurchase: true,
  notifyRenew: true,
  notifyDestroy: false,
  enableResourcePool: true,
  announcement: '',
  probeUrl: '',
  natConfig: {
    publicIp: '',
    publicIpv6: '',
    bindIp: '',
    bindIpv6: '',
    portRangeStart: 10000 as number | null,
    portRangeEnd: 65535 as number | null
  }
})

const configForm = ref<HTMLFormElement>()
const fieldLabels: Record<string, string> = {
  name: 'hostName', nameSuffix: 'hostName', location: 'hostDesc', hostAddress: 'ipAddress',
  countryCode: 'country', ipv6Mode: 'hostIpv6Mode', instanceType: 'instanceTypeLabel',
  publicIp: 'natPublicIp', publicIpv6: 'natPublicIpv6', bindIp: 'natBindIpv4', bindIpv6: 'natBindIpv6'
}
function readHostFields() {
  const { natConfig, ipv6CapabilityAvailable: _capability, ...fields } = form.value
  return { ...fields, ...natConfig }
}
const { changes, markSaved } = useFormChanges(
  readHostFields, key => t(`admin.hosts.${fieldLabels[key] ?? key}`), ['probeUrl']
)
useConfirmDiscard(() => changes.value.length > 0 || monitoringChanges.value.length > 0)
const scope = computed(() => t('opsUX.hostChangeScope', { name: props.host.name, id: props.host.id }))

function reportError(message: string, field: string) {
  toast.error(message)
  const input = configForm.value?.querySelector<HTMLElement>(`[data-field="${field}"]`)
  input?.focus({ preventScroll: true })
  input?.scrollIntoView({ block: 'center' })
}

const showCountryDropdown = ref(false)
const countrySearch = ref('')
const countryDropdownRef = ref<HTMLElement | null>(null)
onClickOutside(countryDropdownRef, () => closeCountryDropdown())

const countries = computed(() => {
  return availableFlagCountryCodes
    .map(code => ({
      code,
      name: getLocalizedCountryName(code, locale.value, (key, fallback) => t(key, fallback))
    }))
    .sort((left, right) => left.name.localeCompare(right.name, locale.value))
})

const selectedCountry = computed(() => {
  return countries.value.find(country => country.code === form.value.countryCode) || {
    code: form.value.countryCode,
    name: getLocalizedCountryName(form.value.countryCode, locale.value, (key, fallback) => t(key, fallback))
  }
})

const filteredCountries = computed(() => {
  const keyword = countrySearch.value.trim().toLowerCase()
  if (!keyword) return countries.value

  return countries.value.filter(country =>
    country.name.toLowerCase().includes(keyword) ||
    country.code.toLowerCase().includes(keyword)
  )
})

function toggleCountryDropdown() {
  showCountryDropdown.value = !showCountryDropdown.value
  if (!showCountryDropdown.value) {
    countrySearch.value = ''
  }
}

function closeCountryDropdown() {
  showCountryDropdown.value = false
  countrySearch.value = ''
}

function selectCountry(code: string) {
  form.value.countryCode = code
  closeCountryDropdown()
}

const requiresIpv6ParentInterface = computed(() => {
  return Boolean(form.value.ipv6Subnet.trim() || props.host.ipv6Subnet?.trim())
})

// 从 URL 提取端口
function extractPortFromUrl(url: string): number {
  try {
    if (!/^https?:\/\//i.test(url)) return 8443
    const port = new URL(url).port
    return port ? parseInt(port, 10) : 8443
  } catch {
    return 8443
  }
}

watch(() => props.host, async (newHost, previousHost) => {
  if (previousHost?.id === newHost.id && changes.value.length) return
  if (newHost) {
    const hostName = newHost.name || ''
    // 从节点名称中提取后缀
    let nameSuffix = ''
    if (!isAdmin.value && hostName.startsWith(hostNamePrefix.value)) {
      nameSuffix = hostName.slice(hostNamePrefix.value.length)
    }
    
    form.value = {
      name: hostName,
      nameSuffix: nameSuffix,
      hostAddress: agentManagedHost.value ? '' : extractHostAddressFromUrl(newHost.url || ''),
      apiPort: agentManagedHost.value ? 8443 : extractPortFromUrl(newHost.url || ''),
      location: newHost.location || '',
      countryCode: newHost.countryCode || 'us',
      cpuAllowanceMax: newHost.cpuAllowanceMax || 0,
      memoryMax: newHost.memoryMax || 0,
      instanceType: newHost.instanceType || 'container',
      ipv6ParentInterface: newHost.ipv6ParentInterface || '',
      ipv6Subnet: newHost.ipv6Subnet || '',
      ipv6Mode: newHost.ipv6Mode === 1 ? 1 : 3,
      ipv6CapabilityAvailable: Boolean(newHost.ipv6Subnet && newHost.ipv6ParentInterface),
      transferEnabled: newHost.transferEnabled !== undefined ? newHost.transferEnabled : true,
      trafficResetDay: newHost.trafficResetDay || 1,
      notifyPurchase: newHost.notifyPurchase !== undefined ? newHost.notifyPurchase : true,
      notifyRenew: newHost.notifyRenew !== undefined ? newHost.notifyRenew : true,
      notifyDestroy: newHost.notifyDestroy !== undefined ? newHost.notifyDestroy : false,
      enableResourcePool: newHost.enableResourcePool !== undefined ? newHost.enableResourcePool : true,
      announcement: newHost.announcement || '',
      probeUrl: newHost.probeUrl || '',
      natConfig: {
        publicIp: newHost.natConfig?.publicIp || '',
        publicIpv6: newHost.natConfig?.publicIpv6 || '',
        bindIp: newHost.natConfig?.bindIp || '',
        bindIpv6: newHost.natConfig?.bindIpv6 || '',
        portRangeStart: newHost.natConfig?.portRangeStart ?? 10000,
        portRangeEnd: newHost.natConfig?.portRangeEnd ?? 65535
      }
    }
    const target = form.value
    const baseline = readHostFields()
    markSaved(baseline)
    try {
      const agentStatus = await api.hosts.getAgentStatus(newHost.id)
      if (target !== form.value || saving.value) return
      const hostReport = agentStatus.agent?.lastReport?.host
      const addresses = (hostReport?.network?.interfaces || []).flatMap((networkInterface: any) =>
        (networkInterface.addresses || []).map((item: any) => item.address).filter((address: unknown): address is string => typeof address === 'string')
      )
      const ipv4 = addresses.find((address: string) => !address.includes(':') && address !== '127.0.0.1')
      const ipv6 = addresses.find((address: string) => address.includes(':') && address !== '::1')
      for (const key of ['publicIp', 'bindIp', 'publicIpv6', 'bindIpv6'] as const) {
        const address = key.endsWith('v6') ? ipv6 : ipv4
        if (address && !baseline[key] && !target.natConfig[key]) {
          baseline[key] = address
          target.natConfig[key] = address
        }
      }
      markSaved({ ...baseline })
      form.value.ipv6CapabilityAvailable = Boolean(
        hostReport?.routedIpv6 &&
        hostReport.ipv6Prefixes?.some(prefix => {
          if (typeof prefix !== 'string') return false
          const [address, prefixLength, ...extra] = prefix.trim().split('/')
          const length = Number(prefixLength)
          return extra.length === 0 && address.includes(':') && Number.isInteger(length) && length >= 1 && length <= 64
        })
      )
    } catch {
      if (target !== form.value) return
      form.value.ipv6CapabilityAvailable = Boolean(newHost.ipv6Subnet && newHost.ipv6ParentInterface)
    }
  }
}, { immediate: true })


async function saveConfig() {
  // 根据用户角色确定节点名称
  let fullName: string
  if (isAdmin.value) {
    // 管理员直接使用完整名称
    if (!form.value.name.trim()) {
      return reportError(t('admin.hosts.hostNameRequired'), 'name')
    }
    fullName = form.value.name
  } else {
    // 普通用户使用前缀 + 后缀，前缀不可修改
    if (!form.value.nameSuffix.trim()) {
      return reportError(t('resources.hosts.nameSuffixRequired'), 'nameSuffix')
    }
    fullName = hostNamePrefix.value + form.value.nameSuffix
  }
  
  // 验证完整名称
  const nameValidation = validateIdentifier(fullName, t('admin.hosts.hostName'), 2, 64)
  if (!nameValidation.valid) {
    return reportError(nameValidation.message || t('admin.hosts.hostNameHint'), isAdmin.value ? 'name' : 'nameSuffix')
  }

  const agentManaged = agentManagedHost.value
  if (!agentManaged && !form.value.hostAddress) {
    return reportError(t('admin.hosts.ipAddressRequired'), 'hostAddress')
  }
  if (!agentManaged) {
    const ipValidation = validateHostAddress(form.value.hostAddress, t('admin.hosts.ipAddress'))
    if (!ipValidation.valid) {
      return reportError(ipValidation.message || '', 'hostAddress')
    }
  }

  // 验证描述
  if (form.value.location) {
    const locationValidation = validateName(form.value.location, t('admin.hosts.hostDesc'), 1, 100)
    if (!locationValidation.valid) {
      return reportError(locationValidation.message || '', 'location')
    }
  }

  if (form.value.ipv6Mode === 1 && requiresIpv6ParentInterface.value && !form.value.ipv6ParentInterface.trim()) {
    return reportError(t('admin.hosts.ipv6ParentInterfaceRequired'), 'ipv6ParentInterface')
  }

  // 验证 NAT 网卡 IP，支持 IPv4 / IPv6
  if (form.value.natConfig?.publicIp) {
    const natIpValidation = validateIpAddress(form.value.natConfig.publicIp, t('admin.hosts.natPublicIp'))
    if (!natIpValidation.valid) {
      return reportError(natIpValidation.message || '', 'publicIp')
    }
  }
  if (form.value.natConfig?.publicIpv6) {
    const publicIpv6Validation = validateIpAddress(form.value.natConfig.publicIpv6, t('admin.hosts.natPublicIpv6'))
    if (!publicIpv6Validation.valid || !(publicIpv6Validation.sanitized || form.value.natConfig.publicIpv6).includes(':')) {
      return reportError(t('admin.hosts.natPublicIpv6Invalid'), 'publicIpv6')
    }
  }
  if (form.value.natConfig?.bindIp) {
    const bindIpValidation = validateIpAddress(form.value.natConfig.bindIp, t('admin.hosts.natBindIpv4'))
    if (!bindIpValidation.valid) {
      return reportError(bindIpValidation.message || '', 'bindIp')
    }
  }
  if (form.value.natConfig?.bindIpv6) {
    const bindIpv6Validation = validateIpAddress(form.value.natConfig.bindIpv6, t('admin.hosts.natBindIpv6'))
    if (!bindIpv6Validation.valid || !(bindIpv6Validation.sanitized || form.value.natConfig.bindIpv6).includes(':')) {
      return reportError(t('admin.hosts.natBindIpv6Invalid'), 'bindIpv6')
    }
  }

  // 验证端口范围：结束端口不能小于起始端口
  if (form.value.natConfig?.portRangeStart != null && form.value.natConfig?.portRangeEnd != null) {
    if (form.value.natConfig.portRangeEnd < form.value.natConfig.portRangeStart) {
      return reportError(t('admin.hosts.portRangeEndMustBeGreater'), 'portRangeEnd')
    }
  }

  const target = form.value
  const submitted = readHostFields()
  saving.value = true
  try {
    const url = agentManaged ? undefined : buildHostApiUrl(form.value.hostAddress, form.value.apiPort || 8443)
    
    const result = await api.hosts.update(props.host.id, {
      name: fullName,
      ...(url ? { url } : {}),
      location: form.value.location || undefined,
      countryCode: form.value.countryCode,
      cpuAllowanceMax: form.value.cpuAllowanceMax,
      memoryMax: form.value.memoryMax || undefined,
      instanceType: form.value.instanceType,
      ipv6Mode: form.value.ipv6Mode,
      ipv6ParentInterface: form.value.ipv6ParentInterface.trim() || undefined,
      ipv6Subnet: form.value.ipv6Subnet.trim() || undefined,
      transferEnabled: form.value.transferEnabled,
      trafficResetDay: form.value.trafficResetDay,
      notifyPurchase: form.value.notifyPurchase,
      notifyRenew: form.value.notifyRenew,
      notifyDestroy: form.value.notifyDestroy,
      enableResourcePool: form.value.enableResourcePool,
      announcement: form.value.announcement || null,
      probeUrl: form.value.probeUrl || null,
      natConfig: (form.value.natConfig.publicIp || form.value.natConfig.publicIpv6 || form.value.natConfig.bindIp || form.value.natConfig.bindIpv6 || form.value.natConfig.portRangeStart || form.value.natConfig.portRangeEnd) ? form.value.natConfig : undefined
    })
    
    if (target !== form.value) return
    markSaved(submitted)
    // 检查节点类型变更带来的套餐警告
    const response = result as { warnings?: Array<{ code: string; message: string; packages: Array<{ id: number; name: string; instanceType: string }> }> }
    if (response.warnings && response.warnings.length > 0) {
      const warning = response.warnings[0]
      if (warning.code === 'INCOMPATIBLE_PACKAGES') {
        const packageNames = warning.packages.map(p => p.name).join(', ')
        toast.warning(`${t('admin.hosts.typeChangeWarning') || '警告'}: ${warning.message}\n套餐: ${packageNames}`, 8000)
      }
    }
    
    toast.success(t('admin.hosts.hostUpdated'))
    emit('saved')
  } catch (err: any) {
    if (target !== form.value) return
    const errorCode = err?.code
    const errorMessage = errorCode ? t(`errors.${errorCode}`) : (err?.message || String(err))
    const details = err?.details ? ` (${err.details})` : ''
    toast.error(errorMessage + details)
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <div class="card p-6">
    <form ref="configForm" class="space-y-6" @submit.prevent="saveConfig">
      <!-- 基本信息 -->
      <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
        <div>
          <label class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.hostName') }}</label>
          <!-- 管理员输入完整节点名称 -->
          <template v-if="isAdmin">
            <input 
              v-model="form.name" data-field="name"
              type="text" 
              class="input" 
              placeholder="node-01" 
              required 
              pattern="^[a-zA-Z0-9_-]+$" 
              @input="form.name = form.name.replace(/[^a-zA-Z0-9_-]/g, '')" 
            />
            <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.hostNameHint') }}</p>
          </template>
          <!-- 普通用户输入节点名称后缀 -->
          <template v-else>
            <div class="flex">
              <span class="inline-flex items-center px-3 text-sm border border-r-0 rounded-l-lg" :class="themeStore.isDark ? 'bg-gray-800 border-gray-700 text-gray-400' : 'bg-gray-100 border-gray-300 text-gray-500'">{{ hostNamePrefix }}</span>
              <input 
                v-model="form.nameSuffix" data-field="nameSuffix"
                type="text" 
                class="input rounded-l-none flex-1" 
                placeholder="myhost" 
                required 
                pattern="^[a-zA-Z0-9_-]+$" 
                @input="form.nameSuffix = form.nameSuffix.replace(/[^a-zA-Z0-9_-]/g, '')" 
              />
            </div>
            <p class="text-xs text-themed-muted mt-1">{{ t('resources.hosts.nameHint') }}</p>
          </template>
        </div>
        <div>
          <label :for="fieldPrefix + '-location'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.hostDesc') }}</label>
          <input :id="fieldPrefix + '-location'" v-model="form.location" data-field="location" type="text" class="input" placeholder="Hong Kong DC1" />
        </div>
      </div>

      <div class="grid grid-cols-1 md:grid-cols-[1fr_120px] gap-4">
        <div>
          <label :for="fieldPrefix + '-host-address'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.ipAddress') }}</label>
          <div class="flex gap-2">
            <input :id="fieldPrefix + '-host-address'" v-model="form.hostAddress" data-field="hostAddress" type="text" class="input flex-1" placeholder="10.0.0.1 / 2001:db8::1 / node.example.com" :required="!agentManagedHost" />
          </div>
          <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.ipAddressHint') }}</p>
        </div>
        <div>
          <label :for="fieldPrefix + '-api-port'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.apiPort') }}</label>
          <input :id="fieldPrefix + '-api-port'" v-model.number="form.apiPort" type="number" min="1" max="65535" class="input" placeholder="8443" :required="!agentManagedHost" />
          <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.apiPortHint') }}</p>
        </div>
      </div>

      <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
        <!-- 国家选择 -->
        <div ref="countryDropdownRef" class="relative">
          <label class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.country') }}</label>
          <button type="button" class="input w-full flex items-center justify-between" @click="toggleCountryDropdown">
            <span class="flex items-center gap-2"><FlagIcon :code="form.countryCode" size="sm" />{{ selectedCountry?.name }}</span>
            <svg class="w-4 h-4 icon-themed" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 9l-7 7-7-7" /></svg>
          </button>
          <div v-if="showCountryDropdown" class="absolute z-50 w-full mt-1 overflow-hidden rounded-lg border shadow-xl" :class="themeStore.isDark ? 'bg-gray-900 border-gray-700' : 'bg-white border-gray-200'">
            <div class="p-2 border-b" :class="themeStore.isDark ? 'border-gray-700' : 'border-gray-100'">
              <input
                v-model="countrySearch"
                type="search"
                class="input h-9 text-sm"
                :placeholder="t('common.searchPlaceholder')"
                autocomplete="off"
                autofocus
                @keydown.enter.prevent.stop
                @keydown.stop
              />
            </div>
            <div class="max-h-60 overflow-auto py-1">
              <button
                v-for="c in filteredCountries"
                :key="c.code"
                type="button"
                class="w-full flex items-center gap-2 px-3 py-2 text-sm text-left transition-colors"
                :class="[
                  themeStore.isDark ? 'hover:bg-gray-800' : 'hover:bg-gray-100',
                  form.countryCode === c.code ? (themeStore.isDark ? 'bg-gray-800 text-white' : 'bg-gray-100 text-gray-900') : ''
                ]"
                @click="selectCountry(c.code)"
              >
                <FlagIcon :code="c.code" size="sm" />{{ c.name }}
              </button>
              <div v-if="filteredCountries.length === 0" class="px-3 py-6 text-center text-sm text-themed-muted">
                {{ t('common.noSearchResults') }}
              </div>
            </div>
          </div>
        </div>
        
        <div>
          <label :for="fieldPrefix + '-ipv6mode'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.hostIpv6Mode') }}</label>
          <select :id="fieldPrefix + '-ipv6mode'" v-model.number="form.ipv6Mode" class="input">
            <option :value="3">{{ t('admin.hosts.hostIpv6Disabled') }}</option>
            <option :value="1" :disabled="!form.ipv6CapabilityAvailable">{{ t('admin.hosts.hostIpv6Routed') }}</option>
          </select>
          <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.hostIpv6CapabilityLimit') }}</p>
        </div>
        <!-- IPv6 父接口 -->
        <div>
          <label :for="fieldPrefix + '-ipv6parent-interface'" class="block text-xs text-themed-muted mb-1.5">
            {{ t('admin.hosts.ipv6ParentInterface') }}
            <span v-if="requiresIpv6ParentInterface" class="text-red-500">*</span>
          </label>
          <input :id="fieldPrefix + '-ipv6parent-interface'" v-model="form.ipv6ParentInterface" data-field="ipv6ParentInterface" type="text" class="input" placeholder="eth0" />
          <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.ipv6ParentInterfaceHint') }}</p>
        </div>
      </div>

      <!-- IPv6 子网 -->
      <div>
        <label :for="fieldPrefix + '-ipv6subnet'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.ipv6Subnet') }}</label>
        <input :id="fieldPrefix + '-ipv6subnet'" v-model="form.ipv6Subnet" type="text" class="input" placeholder="2001:db8::/48" />
        <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.ipv6SubnetHint') }}</p>
      </div>

      <!-- 资源限制 -->
      <div class="border-t border-themed pt-6">
        <h3 class="text-sm font-medium text-themed mb-4">{{ t('admin.hosts.resourceLimits') }}</h3>
        <div class="grid grid-cols-1 md:grid-cols-3 gap-4">
          <div>
            <label :for="fieldPrefix + '-cpu-allowance-max'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.cpuAllowanceMax') }}</label>
            <input :id="fieldPrefix + '-cpu-allowance-max'" v-model.number="form.cpuAllowanceMax" type="number" class="input" placeholder="0" :min="0" step="1" />
          </div>
          <div>
            <label :for="fieldPrefix + '-memory-max'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.memoryMax') }} (MB)</label>
            <input :id="fieldPrefix + '-memory-max'" v-model.number="form.memoryMax" type="number" class="input" placeholder="0" :min="0" step="64" />
          </div>
          <div>
            <label :for="fieldPrefix + '-instance-type'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.instanceTypeLabel') }}</label>
            <select :id="fieldPrefix + '-instance-type'" v-model="form.instanceType" class="input">
              <option value="container">{{ t('admin.hosts.typeContainer') }}</option>
              <option value="vm">{{ t('admin.hosts.typeVm') }}</option>
              <option value="both">{{ t('admin.hosts.typeBoth') }}</option>
            </select>
          </div>
        </div>
      </div>

      <!-- NAT 配置 -->
      <div class="border-t border-themed pt-6">
        <h3 class="text-sm font-medium text-themed mb-4">{{ t('admin.hosts.natConfig') }}</h3>
        <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
          <div>
            <label :for="fieldPrefix + '-nat-config-public-ip'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.natPublicIpv4') }}</label>
            <input :id="fieldPrefix + '-nat-config-public-ip'" v-model="form.natConfig.publicIp" data-field="publicIp" type="text" class="input" :placeholder="t('admin.hosts.natPublicIpv4Placeholder')" />
            <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.natPublicIpv4Desc') }}</p>
          </div>
          <div>
            <label :for="fieldPrefix + '-nat-config-public-ipv6'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.natPublicIpv6') }}</label>
            <input :id="fieldPrefix + '-nat-config-public-ipv6'" v-model="form.natConfig.publicIpv6" data-field="publicIpv6" type="text" class="input" :placeholder="t('admin.hosts.natPublicIpv6Placeholder')" />
            <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.natPublicIpv6Desc') }}</p>
          </div>
        </div>
        <div class="grid grid-cols-1 md:grid-cols-2 gap-4 mt-4">
          <div>
            <label :for="fieldPrefix + '-nat-config-bind-ip'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.natBindIpv4') }}</label>
            <input :id="fieldPrefix + '-nat-config-bind-ip'" v-model="form.natConfig.bindIp" data-field="bindIp" type="text" class="input" :placeholder="t('admin.hosts.natBindIpv4Placeholder')" />
            <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.natBindIpv4Desc') }}</p>
          </div>
          <div>
            <label :for="fieldPrefix + '-nat-config-bind-ipv6'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.natBindIpv6') }}</label>
            <input :id="fieldPrefix + '-nat-config-bind-ipv6'" v-model="form.natConfig.bindIpv6" data-field="bindIpv6" type="text" class="input" :placeholder="t('admin.hosts.natBindIpv6Placeholder')" />
            <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.natBindIpv6Desc') }}</p>
          </div>
        </div>
        <div class="grid grid-cols-1 md:grid-cols-2 gap-4 mt-4">
          <div>
            <label :for="fieldPrefix + '-nat-config-port-range-start'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.portRangeStart') }}</label>
            <input :id="fieldPrefix + '-nat-config-port-range-start'" v-model.number="form.natConfig.portRangeStart" type="number" class="input" placeholder="10000" />
          </div>
          <div>
            <label :for="fieldPrefix + '-nat-config-port-range-end'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.portRangeEnd') }}</label>
            <input :id="fieldPrefix + '-nat-config-port-range-end'" v-model.number="form.natConfig.portRangeEnd" data-field="portRangeEnd" type="number" class="input" placeholder="65535" />
          </div>
        </div>
      </div>

      <!-- 转移控制 -->
      <div class="border-t border-themed pt-6">
        <h3 class="text-sm font-medium text-themed mb-4">{{ t('admin.hosts.transferControl') }}</h3>
        <div class="flex items-center justify-between">
          <div>
            <p class="text-sm text-themed">{{ t('admin.hosts.transferEnabled') }}</p>
            <p class="text-xs text-themed-muted mt-0.5">{{ t('admin.hosts.transferEnabledHint') }}</p>
          </div>
          <button
            type="button"
            class="relative inline-flex h-6 w-11 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-blue-500 focus:ring-offset-2"
            :class="form.transferEnabled ? 'bg-blue-600' : (themeStore.isDark ? 'bg-gray-600' : 'bg-gray-300')"
            @click="form.transferEnabled = !form.transferEnabled"
          >
            <span
              class="pointer-events-none inline-block h-5 w-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ease-in-out"
              :class="form.transferEnabled ? 'translate-x-5' : 'translate-x-0'"
            />
          </button>
        </div>
      </div>

      <!-- 节点通知 -->
      <div v-if="!isAdmin" class="border-t border-themed pt-6">
        <h3 class="text-sm font-medium text-themed mb-2">{{ t('admin.hosts.notificationSettings') }}</h3>
        <p class="text-xs text-themed-muted mb-4">{{ t('admin.hosts.notificationSettingsHint') }}</p>
        <div class="space-y-4">
          <div class="flex items-center justify-between gap-4">
            <div>
              <p class="text-sm text-themed">{{ t('admin.hosts.notifyPurchase') }}</p>
              <p class="text-xs text-themed-muted mt-0.5">{{ t('admin.hosts.notifyPurchaseHint') }}</p>
            </div>
            <button
              type="button"
              class="relative inline-flex h-6 w-11 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-blue-500 focus:ring-offset-2"
              :class="form.notifyPurchase ? 'bg-blue-600' : (themeStore.isDark ? 'bg-gray-600' : 'bg-gray-300')"
              @click="form.notifyPurchase = !form.notifyPurchase"
            >
              <span
                class="pointer-events-none inline-block h-5 w-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ease-in-out"
                :class="form.notifyPurchase ? 'translate-x-5' : 'translate-x-0'"
              />
            </button>
          </div>

          <div class="flex items-center justify-between gap-4">
            <div>
              <p class="text-sm text-themed">{{ t('admin.hosts.notifyRenew') }}</p>
              <p class="text-xs text-themed-muted mt-0.5">{{ t('admin.hosts.notifyRenewHint') }}</p>
            </div>
            <button
              type="button"
              class="relative inline-flex h-6 w-11 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-blue-500 focus:ring-offset-2"
              :class="form.notifyRenew ? 'bg-blue-600' : (themeStore.isDark ? 'bg-gray-600' : 'bg-gray-300')"
              @click="form.notifyRenew = !form.notifyRenew"
            >
              <span
                class="pointer-events-none inline-block h-5 w-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ease-in-out"
                :class="form.notifyRenew ? 'translate-x-5' : 'translate-x-0'"
              />
            </button>
          </div>

          <div class="flex items-center justify-between gap-4">
            <div>
              <p class="text-sm text-themed">{{ t('admin.hosts.notifyDestroy') }}</p>
              <p class="text-xs text-themed-muted mt-0.5">{{ t('admin.hosts.notifyDestroyHint') }}</p>
            </div>
            <button
              type="button"
              class="relative inline-flex h-6 w-11 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-blue-500 focus:ring-offset-2"
              :class="form.notifyDestroy ? 'bg-blue-600' : (themeStore.isDark ? 'bg-gray-600' : 'bg-gray-300')"
              @click="form.notifyDestroy = !form.notifyDestroy"
            >
              <span
                class="pointer-events-none inline-block h-5 w-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ease-in-out"
                :class="form.notifyDestroy ? 'translate-x-5' : 'translate-x-0'"
              />
            </button>
          </div>
        </div>
      </div>

      <!-- 额外配置 -->
      <div class="border-t border-themed pt-6">
        <h3 class="text-sm font-medium text-themed mb-4">{{ t('admin.hosts.extraConfig') }}</h3>
        <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
          <div>
            <label :for="fieldPrefix + '-traffic-reset-day'" class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.trafficResetDay') }}</label>
            <input :id="fieldPrefix + '-traffic-reset-day'" v-model.number="form.trafficResetDay" type="number" class="input" :min="1" :max="28" placeholder="1" />
            <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.trafficResetDayHint') }}</p>
          </div>
          <div>
            <label class="block text-xs text-themed-muted mb-1.5">{{ t('admin.hosts.enableResourcePool') }}</label>
            <div class="flex items-center justify-between mt-2">
              <p class="text-xs text-themed-muted">{{ t('admin.hosts.enableResourcePoolHint') }}</p>
              <button
                type="button"
                class="relative inline-flex h-6 w-11 flex-shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none focus:ring-2 focus:ring-blue-500 focus:ring-offset-2"
                :class="form.enableResourcePool ? 'bg-blue-600' : (themeStore.isDark ? 'bg-gray-600' : 'bg-gray-300')"
                @click="form.enableResourcePool = !form.enableResourcePool"
              >
                <span
                  class="pointer-events-none inline-block h-5 w-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ease-in-out"
                  :class="form.enableResourcePool ? 'translate-x-5' : 'translate-x-0'"
                />
              </button>
            </div>
          </div>
        </div>
      </div>

      <!-- 节点公告 -->
      <div class="border-t border-themed pt-6">
        <h3 class="text-sm font-medium text-themed mb-4">{{ t('admin.hosts.announcement') }}</h3>
        <div>
          <textarea 
            v-model="form.announcement" 
            class="input min-h-[100px] resize-y" 
            :placeholder="t('admin.hosts.announcementPlaceholder')"
            rows="3"
            maxlength="1000"
          />
          <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.announcementHint') }}</p>
        </div>
      </div>

      <!-- 探针地址 -->
      <div class="border-t border-themed pt-6">
        <h3 class="text-sm font-medium text-themed mb-4">{{ t('admin.hosts.probeUrl') }}</h3>
        <div>
          <input 
            v-model="form.probeUrl" 
            type="url" 
            class="input" 
            :placeholder="t('admin.hosts.probeUrlPlaceholder')"
            maxlength="500"
          />
          <p class="text-xs text-themed-muted mt-1">{{ t('admin.hosts.probeUrlHint') }}</p>
        </div>
      </div>

      <FormChangeSummary :changes="changes">{{ scope }}</FormChangeSummary>
      <!-- 按钮 -->
      <div class="flex items-center justify-end gap-3 pt-4 border-t border-themed">
        <button type="submit" class="btn-primary" :disabled="saving || !form.name || (!agentManagedHost && !form.hostAddress)">
          <svg v-if="saving" class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24"><circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle><path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path></svg>
          {{ t('common.save') }}
        </button>
      </div>
    </form>

    <section v-if="canEditMonitoring" class="mt-6 border-t border-themed pt-6">
      <h3 class="text-sm font-medium text-themed">{{ t('admin.hosts.monitoringSettings') }}</h3>
      <p class="mt-1 text-xs text-themed-muted">{{ t('admin.hosts.monitoringSettingsHint') }}</p>
      <form v-if="monitoringForm" class="mt-4" @submit.prevent="saveMonitoringSettings">
        <fieldset class="space-y-4" :disabled="monitoringSaving">
          <label class="flex items-center gap-2 text-sm text-themed">
            <input v-model="monitoringForm.monitoringVisible" type="checkbox" />
            {{ t('admin.hosts.monitoringVisible') }}
          </label>
          <div class="grid grid-cols-1 gap-4 md:grid-cols-2">
            <label class="block text-xs text-themed-muted">
              {{ t('admin.hosts.monitoringDisplayName') }}
              <input v-model="monitoringForm.monitoringDisplayName" type="text" maxlength="64" class="input mt-1" />
              <span class="mt-1 block">{{ t('admin.hosts.monitoringDisplayNameHint') }}</span>
            </label>
            <label class="block text-xs text-themed-muted">
              {{ t('admin.hosts.monitoringCategory') }}
              <input v-model="monitoringForm.monitoringCategory" type="text" maxlength="32" class="input mt-1" />
              <span class="mt-1 block">{{ t('admin.hosts.monitoringCategoryHint') }}</span>
            </label>
          </div>
          <FormChangeSummary :changes="monitoringChanges">{{ scope }}</FormChangeSummary>
          <div class="flex justify-end">
            <button type="submit" class="btn-primary" :disabled="monitoringSaving">
              {{ t(monitoringSaving ? 'common.saving' : 'common.save') }}
            </button>
          </div>
        </fieldset>
      </form>
      <div v-else-if="monitoringLoadFailed" class="mt-4 flex flex-wrap items-center gap-3">
        <p class="text-sm text-error" role="alert">{{ t('admin.hosts.monitoringSettingsLoadFailed') }}</p>
        <button type="button" class="btn-secondary" @click="monitoringRetry++">{{ t('common.retry') }}</button>
      </div>
      <p v-else class="mt-4 text-sm text-themed-muted" role="status">{{ t('common.loading') }}</p>
    </section>
  </div>
</template>
