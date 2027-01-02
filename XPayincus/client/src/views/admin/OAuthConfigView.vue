<script setup lang="ts">
import { ref, onMounted, computed } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api/admin'
import { useToast } from '@/stores/toast'
import { useThemeStore } from '@/stores/theme'
import type { AdminOAuthAuthorization, OAuthClientApp, OAuthConfig, PublicApiScope, PublicApiScopeMetadata, UpdateOAuthConfigRequest } from '@/types/api'
import { CUSTOMER_BASE_URL } from '@/utils/runtime-config'

const { t } = useI18n()
const toast = useToast()
const themeStore = useThemeStore()

const loading = ref<boolean>(true)
const customerBaseUrl = ref<string | null>(null)
interface ProviderConfig {
  clientId: string
  clientSecret: string
  enabled: boolean
  configured: boolean
}
type ProviderType = 'github' | 'google' | 'discord'
const configs = ref<Record<ProviderType, ProviderConfig>>({
  discord: { clientId: '', clientSecret: '', enabled: false, configured: false },
  github: { clientId: '', clientSecret: '', enabled: false, configured: false },
  google: { clientId: '', clientSecret: '', enabled: false, configured: false }
})

// Edit modal
const showModal = ref<boolean>(false)
const editProvider = ref<ProviderType | ''>('')
const form = ref<UpdateOAuthConfigRequest>({ clientId: '', clientSecret: '', enabled: false })
const formLoading = ref<boolean>(false)
const oauthApps = ref<OAuthClientApp[]>([])
const oauthAppsLoading = ref(false)
const oauthAuthorizations = ref<AdminOAuthAuthorization[]>([])
const oauthAuthorizationsLoading = ref(false)
const oauthAuthorizationFilters = ref<{
  appId: number | null
  user: string
  status: 'all' | 'active' | 'revoked' | 'disabled'
  page: number
  pageSize: number
}>({
  appId: null,
  user: '',
  status: 'all',
  page: 1,
  pageSize: 20
})
const oauthAuthorizationTotal = ref(0)
const oauthAuthorizationTotalPages = ref(1)
const oauthAppSaving = ref(false)
const oauthAppSecret = ref('')
const availableOAuthScopes = ref<PublicApiScopeMetadata[]>([])
const oauthAppForm = ref<{
  id: number | null
  name: string
  redirectUris: string
  scopes: PublicApiScope[]
  enabled: boolean
}>({
  id: null,
  name: '',
  redirectUris: '',
  scopes: ['profile:read'],
  enabled: true
})

onMounted(async (): Promise<void> => {
  await Promise.all([loadConfigs(), loadOAuthScopes(), loadOAuthApps(), loadOAuthAuthorizations()])
})

async function loadOAuthScopes(): Promise<void> {
  try {
    const response = await api.oauthApps.listScopes()
    availableOAuthScopes.value = response.scopes
  } catch (err: any) {
    toast.error(t('admin.oauth.messages.loadScopesFailed') + ': ' + (err?.message || String(err)))
  }
}

async function loadConfigs(): Promise<void> {
  loading.value = true
  customerBaseUrl.value = null
  try {
    const response = await api.oauth.getConfigs()
    const data: { configs: OAuthConfig[] } = response
    customerBaseUrl.value = response.customerBaseUrl === undefined
      ? CUSTOMER_BASE_URL || null
      : response.customerBaseUrl
    
    // Reset configs
    configs.value = {
      discord: { clientId: '', clientSecret: '', enabled: false, configured: false },
      github: { clientId: '', clientSecret: '', enabled: false, configured: false },
      google: { clientId: '', clientSecret: '', enabled: false, configured: false }
    }
    
    // Map response to configs
    for (const config of data.configs || []) {
      const provider = config.provider as ProviderType
      if (provider && configs.value[provider]) {
        configs.value[provider] = {
          clientId: config.clientId,
          clientSecret: config.clientSecretMasked || '',
          enabled: config.enabled,
          configured: true
        }
      }
    }
  } finally {
    loading.value = false
  }
}

async function loadOAuthApps(): Promise<void> {
  oauthAppsLoading.value = true
  try {
    const response = await api.oauthApps.list()
    oauthApps.value = response.apps
  } catch (err: any) {
    toast.error(t('admin.oauth.messages.loadAppsFailed') + ': ' + (err?.message || String(err)))
  } finally {
    oauthAppsLoading.value = false
  }
}

async function loadOAuthAuthorizations(): Promise<void> {
  oauthAuthorizationsLoading.value = true
  try {
    const response = await api.oauthApps.listAuthorizations({
      appId: oauthAuthorizationFilters.value.appId || undefined,
      user: oauthAuthorizationFilters.value.user.trim() || undefined,
      status: oauthAuthorizationFilters.value.status,
      page: oauthAuthorizationFilters.value.page,
      pageSize: oauthAuthorizationFilters.value.pageSize
    })
    oauthAuthorizations.value = response.authorizations
    oauthAuthorizationTotal.value = response.total
    oauthAuthorizationTotalPages.value = response.totalPages
  } catch (err: any) {
    toast.error(t('admin.oauth.messages.loadAuthorizationsFailed') + ': ' + (err?.message || String(err)))
  } finally {
    oauthAuthorizationsLoading.value = false
  }
}

function applyOAuthAuthorizationFilters(): void {
  oauthAuthorizationFilters.value.page = 1
  void loadOAuthAuthorizations()
}

async function revokeOAuthAuthorization(authorization: AdminOAuthAuthorization): Promise<void> {
  if (!confirm(t('admin.oauth.messages.revokeConfirm', { user: authorization.user.username, app: authorization.app.name }))) return
  try {
    await api.oauthApps.revokeAuthorization(authorization.id)
    toast.success(t('admin.oauth.messages.revoked'))
    await loadOAuthAuthorizations()
  } catch (err: any) {
    toast.error(t('admin.oauth.messages.revokeFailed') + ': ' + (err?.message || String(err)))
  }
}

function formatOAuthAuthorizationStatus(authorization: AdminOAuthAuthorization): string {
  if (authorization.revokedAt) return t('admin.oauth.authorizationStatus.revoked')
  if (!authorization.app.enabled) return t('admin.oauth.authorizationStatus.appDisabled')
  return t('admin.oauth.authorizationStatus.active')
}

function setOAuthAuthorizationPage(page: number): void {
  oauthAuthorizationFilters.value.page = Math.min(Math.max(1, page), oauthAuthorizationTotalPages.value)
  void loadOAuthAuthorizations()
}

function resetOAuthAppForm(): void {
  oauthAppForm.value = {
    id: null,
    name: '',
    redirectUris: '',
    scopes: ['profile:read'],
    enabled: true
  }
}

function editOAuthApp(app: OAuthClientApp): void {
  oauthAppForm.value = {
    id: app.id,
    name: app.name,
    redirectUris: app.redirectUris.join('\n'),
    scopes: app.scopes.length ? [...app.scopes] : ['profile:read'],
    enabled: app.enabled
  }
  oauthAppSecret.value = ''
}

function parseRedirectUrisInput(value: string): string[] {
  return Array.from(new Set(value.split(/\r?\n/).map(item => item.trim()).filter(Boolean)))
}

async function saveOAuthApp(): Promise<void> {
  const redirectUris = parseRedirectUrisInput(oauthAppForm.value.redirectUris)
  if (!oauthAppForm.value.name.trim()) {
    toast.error(t('admin.oauth.messages.appNameRequired'))
    return
  }
  if (redirectUris.length === 0) {
    toast.error(t('admin.oauth.messages.redirectUriRequired'))
    return
  }
  if (oauthAppForm.value.scopes.length === 0) {
    toast.error(t('admin.oauth.messages.scopeRequired'))
    return
  }
  oauthAppSaving.value = true
  try {
    const payload = {
      name: oauthAppForm.value.name.trim(),
      redirectUris,
      scopes: oauthAppForm.value.scopes,
      enabled: oauthAppForm.value.enabled
    }
    if (oauthAppForm.value.id) {
      await api.oauthApps.update(oauthAppForm.value.id, payload)
      toast.success(t('admin.oauth.messages.appUpdated'))
    } else {
      const response = await api.oauthApps.create(payload)
      oauthAppSecret.value = response.clientSecret
      toast.success(t('admin.oauth.messages.appCreated'))
    }
    resetOAuthAppForm()
    await Promise.all([loadOAuthApps(), loadOAuthAuthorizations()])
  } catch (err: any) {
    toast.error(t('admin.oauth.messages.saveAppFailed') + ': ' + (err?.message || String(err)))
  } finally {
    oauthAppSaving.value = false
  }
}

async function rotateOAuthAppSecret(app: OAuthClientApp): Promise<void> {
  if (!confirm(t('admin.oauth.messages.rotateConfirm', { name: app.name }))) return
  try {
    const response = await api.oauthApps.rotateSecret(app.id)
    oauthAppSecret.value = response.clientSecret
    toast.success(t('admin.oauth.messages.secretRotated'))
    await Promise.all([loadOAuthApps(), loadOAuthAuthorizations()])
  } catch (err: any) {
    toast.error(t('admin.oauth.messages.rotateFailed') + ': ' + (err?.message || String(err)))
  }
}

async function deleteOAuthApp(app: OAuthClientApp): Promise<void> {
  if (!confirm(t('admin.oauth.messages.deleteConfirm', { name: app.name }))) return
  try {
    await api.oauthApps.delete(app.id)
    toast.success(t('admin.oauth.messages.appDeleted'))
    if (oauthAppForm.value.id === app.id) resetOAuthAppForm()
    await Promise.all([loadOAuthApps(), loadOAuthAuthorizations()])
  } catch (err: any) {
    toast.error(t('admin.oauth.messages.deleteFailed') + ': ' + (err?.message || String(err)))
  }
}

function openEdit(provider: ProviderType): void {
  editProvider.value = provider
  const config = configs.value[provider]
  form.value = {
    clientId: config.clientId || '',
    clientSecret: '',  // Always empty for security
    enabled: config.enabled
  }
  showModal.value = true
}

async function saveConfig(): Promise<void> {
  if (!form.value.clientId) {
    toast.error(t('admin.oauth.clientId'))
    return
  }
  
  if (!editProvider.value) return
  
  // If already configured but no new secret provided, use a placeholder check
  const isUpdate = configs.value[editProvider.value].configured
  if (!isUpdate && !form.value.clientSecret) {
    toast.error(t('admin.oauth.clientSecret'))
    return
  }
  
  formLoading.value = true
  try {
    const payload: UpdateOAuthConfigRequest = {
      clientId: form.value.clientId,
      enabled: form.value.enabled
    }
    if (form.value.clientSecret) {
      payload.clientSecret = form.value.clientSecret
    }

    await api.oauth.updateConfig(editProvider.value, payload)
    
    toast.success(t('admin.oauth.saveSuccess'))
    showModal.value = false
    await loadConfigs()
  } catch (err: any) {
    toast.error(t('admin.oauth.saveFailed') + ': ' + (err?.message || String(err)))
  } finally {
    formLoading.value = false
  }
}

async function deleteConfig(provider: ProviderType): Promise<void> {
  if (!confirm(t('admin.oauth.messages.deleteConfigConfirm', { provider: provider.toUpperCase() }))) return
  
  try {
    await api.oauth.deleteConfig(provider)
    toast.success(t('common.success'))
    await loadConfigs()
  } catch (err: any) {
    toast.error(err?.message || String(err))
  }
}

// Provider info with reactive icons based on theme
interface ProviderInfo {
  name: string
  icon: string
  docsUrl: string
  callbackPath: string
}

const providerInfo = computed<Record<ProviderType, ProviderInfo>>(() => {
  const isDark = themeStore.isDark
  return {
    discord: {
      name: 'Discord',
      icon: '<svg class="w-6 h-6" fill="currentColor" viewBox="0 0 24 24"><path d="M20 4.5a19 19 0 0 0-4.8-1.5l-.6 1.2a17 17 0 0 0-5.2 0L8.8 3A19 19 0 0 0 4 4.5C1 9 0 13.4.5 17.7a19 19 0 0 0 5.9 3l1.2-2a12 12 0 0 1-1.9-.9l.5-.4a14 14 0 0 0 11.6 0l.5.4-1.9.9 1.2 2a19 19 0 0 0 5.9-3C24 12.7 22.6 8.3 20 4.5ZM8 15c-1.1 0-2-1-2-2.2s.9-2.2 2-2.2 2 1 2 2.2S9.1 15 8 15Zm8 0c-1.1 0-2-1-2-2.2s.9-2.2 2-2.2 2 1 2 2.2-.9 2.2-2 2.2Z"/></svg>',
      docsUrl: 'https://discord.com/developers/applications',
      callbackPath: '/oauth/callback/discord'
    },
    github: {
      name: 'GitHub',
      icon: `<svg class="w-6 h-6" fill="${isDark ? '#ededed' : '#18181b'}" viewBox="0 0 24 24"><path fill-rule="evenodd" d="M12 2C6.477 2 2 6.484 2 12.017c0 4.425 2.865 8.18 6.839 9.504.5.092.682-.217.682-.483 0-.237-.008-.868-.013-1.703-2.782.605-3.369-1.343-3.369-1.343-.454-1.158-1.11-1.466-1.11-1.466-.908-.62.069-.608.069-.608 1.003.07 1.531 1.032 1.531 1.032.892 1.53 2.341 1.088 2.91.832.092-.647.35-1.088.636-1.338-2.22-.253-4.555-1.113-4.555-4.951 0-1.093.39-1.988 1.029-2.688-.103-.253-.446-1.272.098-2.65 0 0 .84-.27 2.75 1.026A9.564 9.564 0 0112 6.844c.85.004 1.705.115 2.504.337 1.909-1.296 2.747-1.027 2.747-1.027.546 1.379.202 2.398.1 2.651.64.7 1.028 1.595 1.028 2.688 0 3.848-2.339 4.695-4.566 4.943.359.309.678.92.678 1.855 0 1.338-.012 2.419-.012 2.747 0 .268.18.58.688.482A10.019 10.019 0 0022 12.017C22 6.484 17.522 2 12 2z" clip-rule="evenodd"></path></svg>`,
      docsUrl: 'https://github.com/settings/developers',
      callbackPath: '/oauth/callback/github'
    },
    google: {
      name: 'Google',
      // Google 图标保持原色，但需要根据主题调整背景
      icon: `<svg class="w-6 h-6" viewBox="0 0 24 24"><path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"></path><path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"></path><path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z"></path><path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z"></path></svg>`,
      docsUrl: 'https://console.cloud.google.com/apis/credentials',
      callbackPath: '/oauth/callback/google'
    }
  }
})

// function getProviderInfo(provider: ProviderType | ''): ProviderInfo | undefined {
//   if (!provider) return undefined
//   return providerInfo.value[provider as ProviderType]
// }

function getCallbackUrl(path?: string): string {
  if (!path || !customerBaseUrl.value) return ''
  try {
    const baseUrl = new URL(customerBaseUrl.value)
    if (baseUrl.protocol !== 'http:' && baseUrl.protocol !== 'https:') return ''
    return new URL(`/api${path}`, baseUrl.origin).toString()
  } catch {
    return ''
  }
}

function formatScopeRisk(risk: PublicApiScopeMetadata['risk']): string {
  return t(`admin.oauth.risk.${risk}`)
}

function formatScopeAccess(access: PublicApiScopeMetadata['access']): string {
  return t(`admin.oauth.access.${access}`)
}
</script>

<template>
  <div class="kawaii-page nimbus-view space-y-6 animate-fade-in">
    <header class="flex flex-col gap-4 border-b border-themed pb-5 sm:flex-row sm:items-start sm:justify-between">
      <div class="flex items-start gap-3">
        <span class="hidden h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-primary-500/10 text-primary-500 sm:flex">
          <svg class="h-5 w-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8" d="M15.75 5.25a3 3 0 013 3m3 0a6 6 0 01-7.029 5.912c-.563-.097-1.159.026-1.563.43L10.5 17.25H8.25v2.25H6v2.25H2.25v-2.909c0-.464.184-.909.513-1.237l6.706-6.706c.404-.404.527-1 .43-1.563A6 6 0 1121.75 8.25z" />
          </svg>
        </span>
        <div>
          <h1 class="text-xl font-semibold text-themed sm:text-2xl">{{ t('admin.oauth.title') }}</h1>
          <p class="mt-1 text-sm text-themed-muted">{{ t('admin.oauth.description') }}</p>
        </div>
      </div>
    </header>

    <!-- Loading -->
    <div v-if="loading" class="grid grid-cols-1 md:grid-cols-2 gap-6">
      <div v-for="i in 3" :key="i" class="nimbus-card rounded-xl border border-themed bg-themed-surface p-6 animate-pulse">
        <div class="h-8 bg-themed-secondary rounded w-1/3 mb-4"></div>
        <div class="h-4 bg-themed-secondary rounded w-2/3 mb-2"></div>
        <div class="h-4 bg-themed-secondary rounded w-1/2"></div>
      </div>
    </div>

    <!-- Provider Cards -->
    <div v-else class="grid grid-cols-1 md:grid-cols-2 gap-6">
      <div
        v-for="(config, provider) in configs"
        :key="provider"
        class="nimbus-card rounded-xl border border-themed bg-themed-surface p-6"
      >
        <div class="flex items-center justify-between mb-4">
          <div class="flex items-center gap-3">
            <div
              class="w-12 h-12 rounded-xl flex items-center justify-center"
              :class="[
                config.configured
                  ? 'bg-themed-secondary'
                  : (themeStore.isDark ? 'bg-gray-800' : 'bg-gray-200'),
                provider === 'google' && !themeStore.isDark && 'bg-white'
              ]"
              v-html="providerInfo[provider]?.icon"
            ></div>
            <div>
              <h3 class="text-themed font-medium">{{ providerInfo[provider]?.name }}</h3>
              <span
                :class="[
                  'text-xs',
                  config.configured
                    ? (config.enabled ? 'text-success' : 'text-warning')
                    : 'text-themed-muted'
                ]"
              >
                {{ config.configured ? (config.enabled ? t('admin.oauth.enabled') : t('admin.oauth.disabled')) : '-' }}
              </span>
            </div>
          </div>

          <div class="flex gap-2">
            <button class="btn-secondary btn-sm" @click="openEdit(provider)">
              {{ config.configured ? t('admin.oauth.edit') : t('common.create') }}
            </button>
            <button
              v-if="config.configured"
              class="btn-ghost btn-sm text-error"
              @click="deleteConfig(provider)"
            >
              {{ t('common.delete') }}
            </button>
          </div>
        </div>

        <div v-if="config.configured" class="space-y-2 text-sm">
          <div class="flex justify-between">
            <span class="text-themed-secondary">{{ t('admin.oauth.clientId') }}</span>
            <span class="text-themed font-mono text-xs">{{ config.clientId }}</span>
          </div>
          <div class="flex justify-between">
            <span class="text-themed-secondary">{{ t('admin.oauth.clientSecret') }}</span>
            <span class="text-themed font-mono text-xs">{{ config.clientSecret }}</span>
          </div>
        </div>

        <div v-else class="text-sm text-themed-muted">
          <p>
            {{ t('admin.oauth.notConfigured') }}
            <a
              :href="providerInfo[provider]?.docsUrl"
              target="_blank"
              class="text-accent hover:underline"
            >
              {{ providerInfo[provider]?.name }} {{ t('admin.oauth.developerConsole') }}
            </a>
            {{ t('admin.oauth.createOAuthApp') }}
          </p>
        </div>

        <!-- Callback URL Info -->
        <div class="mt-4 rounded-lg bg-themed-tertiary p-3">
          <div class="mb-1 text-2xs font-medium uppercase tracking-[0.06em] text-themed-faint">{{ t('admin.oauth.callbackUrl') }}</div>
          <code class="block break-all font-mono text-xs text-themed">
            {{ getCallbackUrl(providerInfo[provider]?.callbackPath) }}
          </code>
        </div>
      </div>
    </div>

    <!-- Usage Guide -->
    <div class="nimbus-card rounded-xl border border-themed bg-themed-surface p-6">
      <h3 class="mb-4 font-medium text-themed">{{ t('admin.oauth.usageGuide') }}</h3>
      <div class="space-y-3 text-sm text-themed-secondary">
        <p>{{ t('admin.oauth.step1') }}</p>
        <p>{{ t('admin.oauth.step2') }}</p>
        <p>{{ t('admin.oauth.step3') }}</p>
        <p>{{ t('admin.oauth.step4') }}</p>
        <p>{{ t('auth.oauthCredentialsHint') }}</p>
        <p class="text-warning">{{ t('admin.oauth.warning') }}</p>
      </div>
    </div>

    <div class="nimbus-card overflow-hidden rounded-xl border border-themed bg-themed-surface">
      <div class="flex flex-col gap-3 border-b border-themed px-6 py-4 md:flex-row md:items-center md:justify-between">
        <div>
          <h3 class="font-semibold text-themed">{{ t('admin.oauth.app.title') }}</h3>
          <p class="mt-1 text-sm text-themed-muted">{{ t('admin.oauth.app.description') }}</p>
        </div>
        <button class="btn-secondary shrink-0" :disabled="oauthAppsLoading" @click="loadOAuthApps">
          <span v-if="oauthAppsLoading" class="loading-spinner h-4 w-4"></span>
          {{ oauthAppsLoading ? t('admin.oauth.loading') : t('admin.oauth.app.refresh') }}
        </button>
      </div>

      <div class="px-6 pt-5">
        <div v-if="oauthAppSecret" class="flex gap-3 rounded-xl border border-amber-500/30 bg-amber-500/10 p-4 text-sm text-amber-700 dark:text-amber-300">
          <svg class="mt-0.5 h-5 w-5 shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8" d="M12 9v3.75m9-.75a9 9 0 11-18 0 9 9 0 0118 0zm-9 3.75h.008v.008H12v-.008z" />
          </svg>
          <div class="min-w-0 flex-1">
            <div class="font-medium">{{ t('admin.oauth.secretOnce') }}</div>
            <code class="mt-2 block break-all rounded-lg bg-themed-surface/70 p-2 font-mono text-xs text-themed">{{ oauthAppSecret }}</code>
          </div>
        </div>
      </div>

      <form class="grid min-w-0 gap-4 p-6 xl:grid-cols-[minmax(360px,1fr)_minmax(360px,480px)]" @submit.prevent="saveOAuthApp">
        <div class="grid min-w-0 gap-4 md:grid-cols-2">
          <div>
            <label for="oauth-config-oauth-app-form-name" class="mb-1.5 block text-sm text-themed-secondary">{{ t('admin.oauth.app.name') }}</label>
            <input id="oauth-config-oauth-app-form-name" v-model="oauthAppForm.name" class="input" type="text" :placeholder="t('admin.oauth.app.namePlaceholder')" />
          </div>
          <div>
            <label class="mb-1.5 block text-sm text-themed-secondary">{{ t('admin.oauth.app.status') }}</label>
            <label class="flex h-10 items-center gap-2 text-sm text-themed">
              <input v-model="oauthAppForm.enabled" type="checkbox" class="h-4 w-4 rounded text-accent" />
              {{ t('admin.oauth.app.enable') }}
            </label>
          </div>
          <div class="md:col-span-2">
            <label for="oauth-config-oauth-app-form-redirect-uris" class="mb-1.5 block text-sm text-themed-secondary">{{ t('admin.oauth.app.redirectUris') }}</label>
            <textarea id="oauth-config-oauth-app-form-redirect-uris" v-model="oauthAppForm.redirectUris" class="input min-h-[86px]" :placeholder="t('admin.oauth.app.redirectUrisPlaceholder')"></textarea>
          </div>
        </div>

        <div class="min-w-0 rounded-xl border border-themed p-4">
          <div class="text-sm font-medium text-themed">{{ t('admin.oauth.app.scopes') }}</div>
          <div class="mt-3 grid gap-2 text-sm text-themed">
            <label v-for="scope in availableOAuthScopes" :key="scope.scope" class="flex min-w-0 items-start gap-2 rounded-lg border border-themed px-3 py-2 transition-colors hover:bg-themed-hover">
              <input v-model="oauthAppForm.scopes" type="checkbox" :value="scope.scope" class="mt-1 h-4 w-4 rounded text-accent" />
              <span class="min-w-0 flex-1">
                <span class="flex flex-wrap items-center gap-2">
                  <span class="rounded bg-themed-tertiary px-1.5 py-0.5 font-mono text-xs text-themed">{{ scope.scope }}</span>
                  <span class="rounded-full bg-themed-secondary px-1.5 py-0.5 text-2xs text-themed-muted">{{ formatScopeRisk(scope.risk) }}</span>
                  <span class="rounded-full bg-themed-secondary px-1.5 py-0.5 text-2xs text-themed-muted">{{ formatScopeAccess(scope.access) }}</span>
                </span>
                <span class="mt-1 block text-xs font-medium text-themed">{{ scope.title }}</span>
                <span class="mt-1 block break-words text-xs text-themed-muted">{{ scope.description }}</span>
                <span class="mt-1 block break-all font-mono text-2xs text-themed-muted">{{ scope.resources.join(', ') }}</span>
              </span>
            </label>
          </div>
          <div class="mt-4 flex gap-2">
            <button type="submit" class="btn-primary" :disabled="oauthAppSaving">
              <span v-if="oauthAppSaving" class="loading-spinner h-4 w-4"></span>
              {{ oauthAppSaving ? t('admin.oauth.saving') : (oauthAppForm.id ? t('admin.oauth.app.update') : t('admin.oauth.app.create')) }}
            </button>
            <button type="button" class="btn-secondary" @click="resetOAuthAppForm">{{ t('admin.oauth.app.clear') }}</button>
          </div>
        </div>
      </form>

      <div class="mt-6 space-y-3 lg:hidden">
        <div class="space-y-3 px-6 pb-6">
          <div v-if="oauthApps.length === 0" class="rounded-xl border border-dashed border-themed p-6 text-center text-sm text-themed-muted">
            {{ t('admin.oauth.app.empty') }}
          </div>
          <div v-for="appItem in oauthApps" :key="appItem.id" class="rounded-xl border border-themed bg-themed-secondary p-4 text-sm">
            <div class="flex items-start justify-between gap-3">
              <div class="min-w-0">
                <div class="font-medium text-themed">{{ appItem.name }}</div>
                <div class="mt-1 break-all font-mono text-xs text-themed-muted">{{ appItem.clientId }}</div>
              </div>
              <span class="shrink-0 rounded-full border px-2 py-0.5 text-2xs font-medium" :class="appItem.enabled ? 'border-success/30 text-success' : 'border-warning/30 text-warning'">{{ appItem.enabled ? t('admin.oauth.enabled') : t('admin.oauth.disabled') }}</span>
            </div>
            <div class="mt-3 space-y-2 text-xs text-themed-muted">
              <div>
                <div class="mb-1 font-medium text-themed">{{ t('admin.oauth.app.redirectUri') }}</div>
                <div v-for="uri in appItem.redirectUris" :key="uri" class="break-all font-mono">{{ uri }}</div>
              </div>
              <div>
                <div class="mb-1 font-medium text-themed">{{ t('admin.oauth.app.scope') }}</div>
                <div class="flex flex-wrap gap-1">
                  <span v-for="scope in appItem.scopes" :key="scope" class="rounded-full bg-themed px-2 py-0.5 font-mono text-2xs text-themed">
                    {{ scope }}
                  </span>
                </div>
              </div>
            </div>
            <div class="mt-3 flex flex-wrap gap-2">
              <button class="btn-secondary btn-sm" @click="editOAuthApp(appItem)">{{ t('admin.oauth.app.edit') }}</button>
              <button class="btn-secondary btn-sm" @click="rotateOAuthAppSecret(appItem)">{{ t('admin.oauth.app.rotate') }}</button>
              <button class="btn-ghost btn-sm text-error" @click="deleteOAuthApp(appItem)">{{ t('admin.oauth.app.delete') }}</button>
            </div>
          </div>
        </div>
      </div>
      <div class="mt-6 hidden overflow-hidden lg:block">
        <table class="w-full table-fixed text-sm">
          <thead>
            <tr class="border-b border-themed text-left text-2xs font-medium uppercase tracking-[0.06em] text-themed-faint">
              <th class="w-[20%] py-3 pr-4 pl-6">{{ t('admin.oauth.app.name') }}</th>
              <th class="w-[24%] py-3 pr-4">{{ t('admin.oauth.app.redirectUri') }}</th>
              <th class="w-[25%] py-3 pr-4">{{ t('admin.oauth.app.scope') }}</th>
              <th class="w-[9%] py-3 pr-4">{{ t('admin.oauth.app.status') }}</th>
              <th class="w-[22%] py-3 pr-6">{{ t('admin.oauth.app.actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="appItem in oauthApps" :key="appItem.id" class="border-b border-themed transition-colors last:border-0 hover:bg-themed-hover">
              <td class="py-3 pr-4 pl-6">
                <div class="font-medium text-themed">{{ appItem.name }}</div>
                <div class="break-all font-mono text-xs text-themed-muted">{{ appItem.clientId }}</div>
              </td>
              <td class="py-3 pr-4 font-mono text-xs text-themed-muted">
                <div v-for="uri in appItem.redirectUris" :key="uri" class="break-all">{{ uri }}</div>
              </td>
              <td class="py-3 pr-4">
                <div class="flex flex-wrap gap-1">
                  <span v-for="scope in appItem.scopes" :key="scope" class="rounded-full bg-themed-secondary px-2 py-0.5 font-mono text-2xs text-themed">
                    {{ scope }}
                  </span>
                </div>
              </td>
              <td class="py-3 pr-4">
                <span class="inline-flex rounded-full border px-2 py-0.5 text-2xs font-medium" :class="appItem.enabled ? 'border-success/30 text-success' : 'border-warning/30 text-warning'">{{ appItem.enabled ? t('admin.oauth.enabled') : t('admin.oauth.disabled') }}</span>
              </td>
              <td class="py-3 pr-6">
                <div class="flex flex-wrap gap-2">
                  <button class="btn-secondary btn-sm" @click="editOAuthApp(appItem)">{{ t('admin.oauth.app.edit') }}</button>
                  <button class="btn-secondary btn-sm" @click="rotateOAuthAppSecret(appItem)">{{ t('admin.oauth.app.rotate') }}</button>
                  <button class="btn-ghost btn-sm text-error" @click="deleteOAuthApp(appItem)">{{ t('admin.oauth.app.delete') }}</button>
                </div>
              </td>
            </tr>
            <tr v-if="oauthApps.length === 0">
              <td colspan="5" class="py-8 text-center text-themed-muted">{{ t('admin.oauth.app.empty') }}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>

    <div class="nimbus-card overflow-hidden rounded-xl border border-themed bg-themed-surface">
      <div class="flex flex-col gap-3 border-b border-themed px-6 py-4 md:flex-row md:items-center md:justify-between">
        <div>
          <h3 class="font-semibold text-themed">{{ t('admin.oauth.audit.title') }}</h3>
          <p class="mt-1 text-sm text-themed-muted">{{ t('admin.oauth.audit.description') }}</p>
        </div>
        <button class="btn-secondary shrink-0" :disabled="oauthAuthorizationsLoading" @click="loadOAuthAuthorizations">
          <span v-if="oauthAuthorizationsLoading" class="loading-spinner h-4 w-4"></span>
          {{ oauthAuthorizationsLoading ? t('admin.oauth.loading') : t('admin.oauth.audit.refresh') }}
        </button>
      </div>

      <div class="grid gap-3 px-6 pt-5 md:grid-cols-[220px_minmax(0,1fr)_180px_auto]">
        <select v-model="oauthAuthorizationFilters.appId" class="input">
          <option :value="null">{{ t('admin.oauth.audit.allApps') }}</option>
          <option v-for="appItem in oauthApps" :key="appItem.id" :value="appItem.id">{{ appItem.name }}</option>
        </select>
        <input
          v-model="oauthAuthorizationFilters.user"
          class="input"
          type="search"
          :placeholder="t('admin.oauth.audit.userSearchPlaceholder')"
          @keyup.enter="applyOAuthAuthorizationFilters"
        />
        <select v-model="oauthAuthorizationFilters.status" class="input">
          <option value="all">{{ t('admin.oauth.audit.allStatuses') }}</option>
          <option value="active">{{ t('admin.oauth.audit.active') }}</option>
          <option value="revoked">{{ t('admin.oauth.audit.revoked') }}</option>
          <option value="disabled">{{ t('admin.oauth.audit.disabled') }}</option>
        </select>
        <button class="btn-primary" @click="applyOAuthAuthorizationFilters">{{ t('admin.oauth.audit.filter') }}</button>
      </div>

      <div class="mt-6 space-y-3 lg:hidden">
        <div class="space-y-3 px-6">
          <div v-if="oauthAuthorizations.length === 0" class="rounded-xl border border-dashed border-themed p-6 text-center text-sm text-themed-muted">
            {{ t('admin.oauth.audit.empty') }}
          </div>
          <div
            v-for="authorization in oauthAuthorizations"
            :key="authorization.id"
            class="rounded-xl border border-themed bg-themed-secondary p-4 text-sm"
          >
            <div class="flex items-start justify-between gap-3">
              <div class="min-w-0">
                <div class="font-medium text-themed">{{ authorization.user.username }}</div>
                <div class="mt-1 break-all text-xs text-themed-muted">#{{ authorization.user.id }} · {{ authorization.user.email || t('admin.oauth.audit.noEmail') }}</div>
              </div>
              <span class="shrink-0 rounded-full border px-2 py-0.5 text-2xs font-medium" :class="authorization.active ? 'border-success/30 text-success' : 'border-warning/30 text-warning'">
                {{ formatOAuthAuthorizationStatus(authorization) }}
              </span>
            </div>
            <div class="mt-3 grid gap-2 text-xs text-themed-muted sm:grid-cols-2">
              <div class="rounded-lg bg-themed p-2">
                <div class="text-themed-muted">{{ t('admin.oauth.audit.app') }}</div>
                <div class="mt-1 font-medium text-themed">{{ authorization.app.name }}</div>
                <div class="mt-1 break-all font-mono">{{ authorization.app.clientId }}</div>
              </div>
              <div class="rounded-lg bg-themed p-2">
                <div class="text-themed-muted">{{ t('admin.oauth.audit.activeTokens') }}</div>
                <div class="mt-1 font-mono tabular-nums text-themed">{{ t('admin.oauth.audit.access') }}: {{ authorization.tokenStats.activeAccessTokens }}</div>
                <div class="mt-1 font-mono tabular-nums text-themed">{{ t('admin.oauth.audit.refreshToken') }}: {{ authorization.tokenStats.activeRefreshTokens }}</div>
              </div>
              <div class="rounded-lg bg-themed p-2 sm:col-span-2">
                <div class="text-themed-muted">{{ t('admin.oauth.audit.scope') }}</div>
                <div class="mt-1 flex flex-wrap gap-1">
                  <span v-for="scope in authorization.scopes" :key="scope" class="rounded-full bg-themed-secondary px-2 py-0.5 font-mono text-2xs text-themed">
                    {{ scope }}
                  </span>
                </div>
              </div>
              <div class="rounded-lg bg-themed p-2 sm:col-span-2">
                <div class="text-themed-muted">{{ t('admin.oauth.audit.lastAuthorized') }}</div>
                <div class="mt-1 text-themed">{{ new Date(authorization.lastAuthorizedAt).toLocaleString() }}</div>
                <div v-if="authorization.revokedAt" class="mt-1 text-themed-muted">{{ t('admin.oauth.audit.revokedAt') }}：{{ new Date(authorization.revokedAt).toLocaleString() }}</div>
              </div>
            </div>
            <button
              class="btn-ghost btn-sm mt-3 text-error"
              :disabled="Boolean(authorization.revokedAt)"
              @click="revokeOAuthAuthorization(authorization)"
            >
              {{ t('admin.oauth.audit.revoke') }}
            </button>
          </div>
        </div>
      </div>
      <div class="mt-6 hidden overflow-hidden lg:block">
        <table class="w-full table-fixed text-sm">
          <thead>
            <tr class="border-b border-themed text-left text-2xs font-medium uppercase tracking-[0.06em] text-themed-faint">
              <th class="w-[16%] py-3 pr-4 pl-6">{{ t('admin.oauth.audit.user') }}</th>
              <th class="w-[16%] py-3 pr-4">{{ t('admin.oauth.audit.app') }}</th>
              <th class="w-[19%] py-3 pr-4">{{ t('admin.oauth.audit.scope') }}</th>
              <th class="w-[12%] py-3 pr-4">{{ t('admin.oauth.audit.status') }}</th>
              <th class="w-[12%] py-3 pr-4">{{ t('admin.oauth.audit.activeTokens') }}</th>
              <th class="w-[15%] py-3 pr-4">{{ t('admin.oauth.audit.lastAuthorized') }}</th>
              <th class="w-[10%] py-3 pr-6">{{ t('admin.oauth.app.actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="authorization in oauthAuthorizations" :key="authorization.id" class="border-b border-themed transition-colors last:border-0 hover:bg-themed-hover">
              <td class="py-3 pr-4 pl-6">
                <div class="font-medium text-themed">{{ authorization.user.username }}</div>
                <div class="break-all text-xs text-themed-muted">#{{ authorization.user.id }} · {{ authorization.user.email || t('admin.oauth.audit.noEmail') }}</div>
              </td>
              <td class="py-3 pr-4">
                <div class="font-medium text-themed">{{ authorization.app.name }}</div>
                <div class="break-all font-mono text-xs text-themed-muted">{{ authorization.app.clientId }}</div>
              </td>
              <td class="py-3 pr-4">
                <div class="flex flex-wrap gap-1">
                  <span v-for="scope in authorization.scopes" :key="scope" class="rounded-full bg-themed-secondary px-2 py-0.5 font-mono text-2xs text-themed">
                    {{ scope }}
                  </span>
                </div>
              </td>
              <td class="py-3 pr-4">
                <span class="inline-flex rounded-full border px-2 py-0.5 text-2xs font-medium" :class="authorization.active ? 'border-success/30 text-success' : 'border-warning/30 text-warning'">
                  {{ formatOAuthAuthorizationStatus(authorization) }}
                </span>
                <div v-if="authorization.revokedAt" class="mt-1 text-xs text-themed-muted">{{ new Date(authorization.revokedAt).toLocaleString() }}</div>
              </td>
              <td class="py-3 pr-4 font-mono tabular-nums text-themed">
                <div>{{ t('admin.oauth.audit.access') }}: {{ authorization.tokenStats.activeAccessTokens }}</div>
                <div>{{ t('admin.oauth.audit.refreshToken') }}: {{ authorization.tokenStats.activeRefreshTokens }}</div>
              </td>
              <td class="py-3 pr-4 text-themed-muted">{{ new Date(authorization.lastAuthorizedAt).toLocaleString() }}</td>
              <td class="py-3 pr-6">
                <button
                  class="btn-ghost btn-sm text-error"
                  :disabled="Boolean(authorization.revokedAt)"
                  @click="revokeOAuthAuthorization(authorization)"
                >
                  {{ t('admin.oauth.audit.revoke') }}
                </button>
              </td>
            </tr>
            <tr v-if="oauthAuthorizations.length === 0">
              <td colspan="7" class="py-8 text-center text-themed-muted">{{ t('admin.oauth.audit.empty') }}</td>
            </tr>
          </tbody>
        </table>
      </div>

      <div class="flex flex-col gap-3 border-t border-themed px-6 py-4 text-sm text-themed-muted md:flex-row md:items-center md:justify-between">
        <div>{{ t('admin.oauth.audit.countSummary', { count: oauthAuthorizationTotal, page: oauthAuthorizationFilters.page, pages: oauthAuthorizationTotalPages }) }}</div>
        <div class="flex gap-2">
          <button class="btn-secondary btn-sm" :disabled="oauthAuthorizationFilters.page <= 1" @click="setOAuthAuthorizationPage(oauthAuthorizationFilters.page - 1)">{{ t('admin.oauth.audit.previous') }}</button>
          <button class="btn-secondary btn-sm" :disabled="oauthAuthorizationFilters.page >= oauthAuthorizationTotalPages" @click="setOAuthAuthorizationPage(oauthAuthorizationFilters.page + 1)">{{ t('admin.oauth.audit.next') }}</button>
        </div>
      </div>
    </div>

    <!-- Edit Modal -->
    <Teleport to="body">
      <Transition name="modal">
        <div v-if="showModal" class="modal-overlay">
          <div class="modal-backdrop" @click="showModal = false"></div>

          <div v-dialog-focus :aria-busy="formLoading" class="modal-content" @keydown.esc.stop="showModal = false">
            <div class="modal-header">
              <div class="flex min-w-0 items-center gap-3">
                <div
                  class="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg"
                  :class="[
                    'bg-themed-secondary',
                    editProvider === 'google' && !themeStore.isDark && 'bg-white'
                  ]"
                  v-html="editProvider ? providerInfo[editProvider]?.icon : ''"
                ></div>
                <h3 class="modal-title truncate">
                  {{ t('admin.oauth.configure') }} {{ editProvider ? providerInfo[editProvider]?.name : '' }}
                </h3>
              </div>
              <button class="btn-ghost btn-sm -mr-2 p-1.5" :aria-label="$t('common.close')" @click="showModal = false">
                <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8" d="M6 18L18 6M6 6l12 12" />
                </svg>
              </button>
            </div>

            <form @submit.prevent="saveConfig">
              <div class="modal-body">
                <div>
                  <label for="oauth-config-client-id" class="block text-sm text-themed-secondary mb-1.5">{{ t('admin.oauth.clientId') }} *</label>
                  <input
                    id="oauth-config-client-id"
                    v-model="form.clientId"
                    type="text"
                    class="input"
                    :placeholder="t('admin.oauth.enterClientId')"
                  />
                </div>

                <div>
                  <label for="oauth-config-client-secret" class="block text-sm text-themed-secondary mb-1.5">
                    {{ t('admin.oauth.clientSecret') }} {{ editProvider && configs[editProvider]?.configured ? t('admin.oauth.leaveEmptyUnchanged') : '*' }}
                  </label>
                  <input
                    id="oauth-config-client-secret"
                    v-model="form.clientSecret"
                    type="password"
                    class="input"
                    :placeholder="t('admin.oauth.enterClientSecret')"
                  />
                </div>

                <label class="flex items-center gap-3 cursor-pointer">
                  <input
                    v-model="form.enabled"
                    type="checkbox"
                    :class="[
                      'w-4 h-4 rounded text-accent',
                      themeStore.isDark ? 'border-gray-600 bg-gray-800 focus:ring-offset-gray-900' : 'border-gray-300 bg-white focus:ring-offset-white'
                    ]"
                  />
                  <div>
                    <div class="text-sm text-themed">{{ t('admin.oauth.enableLogin') }}</div>
                    <div class="text-xs text-themed-muted">{{ t('admin.oauth.enableLoginHint') }}</div>
                  </div>
                </label>
              </div>

              <div class="modal-footer">
                <button type="button" class="btn-secondary" @click="showModal = false">{{ t('common.cancel') }}</button>
                <button type="submit" :disabled="formLoading" class="btn-primary">
                  <span v-if="formLoading" class="loading-spinner h-4 w-4"></span>
                  {{ formLoading ? t('admin.oauth.saving') : t('admin.oauth.save') }}
                </button>
              </div>
            </form>
          </div>
        </div>
      </Transition>
    </Teleport>
  </div>
</template>

<style scoped>
.nimbus-card {
  transition: border-color 0.15s ease, box-shadow 0.15s ease;
}

@media (prefers-reduced-motion: reduce) {
  .nimbus-view *,
  .nimbus-view *::before,
  .nimbus-view *::after {
    transition-duration: 0.001ms !important;
    animation-duration: 0.001ms !important;
  }
}
</style>
