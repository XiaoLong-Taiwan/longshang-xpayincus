<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { Check, KeyRound, LoaderCircle, LockKeyhole, TriangleAlert } from 'lucide-vue-next'
import api from '@/api'
import type { OAuthProviderConsentResponse, PublicApiScopeMetadata } from '@/types/api'
import { dashboardPath } from '@/utils/app-paths'

const { t } = useI18n()
const route = useRoute()
const router = useRouter()

const loading = ref(true)
const submitting = ref(false)
const error = ref('')
const errorHint = ref('')
const consent = ref<OAuthProviderConsentResponse | null>(null)
const scopeCatalog = ref<PublicApiScopeMetadata[]>([])

const requestParams = computed(() => {
  const clientId = String(route.query.client_id || route.query.clientId || '')
  const redirectUri = String(route.query.redirect_uri || route.query.redirectUri || '')
  const scope = String(route.query.scope || 'profile:read')
  const state = typeof route.query.state === 'string' ? route.query.state : null
  return {
    response_type: 'code',
    client_id: clientId,
    redirect_uri: redirectUri,
    scope,
    state
  }
})

const requestedScopes = computed(() => consent.value?.requestedScopes || [])
const scopeMetadataByScope = computed(() => {
  const map = new Map<string, PublicApiScopeMetadata>()
  for (const item of scopeCatalog.value) map.set(item.scope, item)
  for (const item of consent.value?.scopeMetadata || []) map.set(item.scope, item)
  return map
})

function redirectTo(url: string) {
  window.location.href = url
}

function describeConsentError(err: unknown): { message: string; hint: string } {
  const apiError = err as { code?: unknown; message?: unknown }
  const message = typeof apiError?.message === 'string' ? apiError.message : String(err)
  if (
    apiError?.code === 'OAUTH_CONSENT_FAILED' &&
    /disabled or missing|invalid client_id|invalid redirect_uri/i.test(message)
  ) {
    return {
      message: t('auth.consent.unavailable', '授权应用不可用'),
      hint: t('auth.consent.invalidApp')
    }
  }
  return {
    message: message || t('auth.consent.loadFailed'),
    hint: t('auth.consent.invalidLink')
  }
}

function buildDeniedRedirect(): string | null {
  const redirectUri = consent.value?.request.redirectUri || requestParams.value.redirect_uri
  if (!redirectUri) return null
  const target = new URL(redirectUri)
  target.searchParams.set('error', 'access_denied')
  target.searchParams.set('error_description', 'The user denied the authorization request')
  const state = consent.value?.request.state || requestParams.value.state
  if (state) target.searchParams.set('state', state)
  return target.toString()
}

async function loadConsent() {
  loading.value = true
  error.value = ''
  errorHint.value = ''
  try {
    if (!requestParams.value.client_id || !requestParams.value.redirect_uri) {
      throw new Error(t('auth.consent.missingParams'))
    }
    const response = await api.oauthProvider.getConsent(requestParams.value)
    consent.value = response
    scopeCatalog.value = response.scopeMetadata
    if (!response.consentRequired) {
      await approve()
    }
  } catch (err: any) {
    const friendlyError = describeConsentError(err)
    error.value = friendlyError.message
    errorHint.value = friendlyError.hint
  } finally {
    loading.value = false
  }
}

async function loadScopeCatalog() {
  try {
    const response = await api.oauthProvider.listScopes()
    scopeCatalog.value = response.scopes
  } catch {
    scopeCatalog.value = []
  }
}

async function approve() {
  if (submitting.value) return
  submitting.value = true
  error.value = ''
  errorHint.value = ''
  try {
    const params = requestParams.value
    const response = await api.oauthProvider.confirm({
      responseType: 'code',
      clientId: params.client_id,
      redirectUri: params.redirect_uri,
      scope: params.scope,
      state: params.state,
      confirmed: true
    })
    redirectTo(response.redirectTo)
  } catch (err: any) {
    const friendlyError = describeConsentError(err)
    error.value = friendlyError.message
    errorHint.value = friendlyError.hint
  } finally {
    submitting.value = false
  }
}

function deny() {
  const deniedRedirect = buildDeniedRedirect()
  if (deniedRedirect) {
    redirectTo(deniedRedirect)
    return
  }
  router.push(dashboardPath())
}

onMounted(() => {
  void loadScopeCatalog()
  void loadConsent()
})
</script>

<template>
  <section class="consent-panel card mx-auto w-full min-w-0 max-w-[500px] px-4 py-6 sm:p-10" :aria-busy="loading || submitting">
    <div v-if="loading" class="space-y-3" role="status">
      <span class="sr-only">{{ t('common.loading') }}</span>
      <div class="h-12 w-12 animate-pulse rounded-md skeleton-bg"></div>
      <div class="h-5 w-40 animate-pulse rounded-md skeleton-bg"></div>
      <div class="h-4 w-full animate-pulse rounded-md skeleton-bg-soft"></div>
      <div class="h-4 w-4/5 animate-pulse rounded-md skeleton-bg-soft"></div>
    </div>

    <div v-else-if="error" class="space-y-4" role="alert">
      <h1 class="consent-heading">
        <span class="consent-icon consent-warning"><TriangleAlert :size="22" aria-hidden="true" /></span>
        {{ t('auth.consent.failed') }}
      </h1>
      <p class="text-sm text-[var(--destructive)]">{{ error }}</p>
      <p v-if="errorHint" class="text-sm leading-6 text-themed-muted">{{ errorHint }}</p>
      <button type="button" class="btn-secondary w-full" @click="router.push(dashboardPath())">
        {{ t('auth.consent.back') }}
      </button>
    </div>

    <div v-else-if="consent" class="space-y-6">
      <div>
        <h1 class="consent-heading">
          <span class="consent-icon"><KeyRound :size="22" aria-hidden="true" /></span>
          {{ t('auth.consent.title', { name: consent.app.name }) }}
        </h1>
        <p class="mt-3 break-all font-mono text-xs leading-5 text-themed-muted">{{ consent.request.redirectUri }}</p>
      </div>

      <div class="space-y-3">
        <h2 class="text-sm font-medium">{{ t('auth.consent.permissions') }}</h2>
        <ul class="divide-y divide-[var(--border)] rounded-md border border-themed">
          <li v-for="scope in requestedScopes" :key="scope" class="flex items-start gap-3 p-3">
            <Check v-if="consent.existingScopes.includes(scope)" class="mt-0.5 shrink-0 text-[var(--success)]" :size="16" aria-hidden="true" />
            <LockKeyhole v-else class="mt-0.5 shrink-0 text-themed-muted" :size="16" aria-hidden="true" />
            <div class="min-w-0 flex-1 space-y-1">
              <div class="flex flex-wrap items-center gap-2 text-sm font-medium">
                {{ scopeMetadataByScope.get(scope)?.title || scope }}
                <span v-if="consent.existingScopes.includes(scope)" class="rounded-md bg-themed-secondary px-2 text-xs leading-5 text-[var(--success)]">
                  {{ t('auth.consent.approved') }}
                </span>
              </div>
              <p class="text-sm text-themed-muted">{{ scopeMetadataByScope.get(scope)?.description || t('auth.consent.scope') }}</p>
              <p v-if="scopeMetadataByScope.get(scope)?.resources.length" class="font-mono text-xs text-themed-muted">
                {{ scopeMetadataByScope.get(scope)?.resources.join(', ') }}
              </p>
            </div>
          </li>
        </ul>
      </div>

      <div class="grid grid-cols-2 gap-3">
        <button type="button" class="btn-secondary" :disabled="submitting" @click="deny">
          {{ t('auth.consent.deny') }}
        </button>
        <button type="button" class="btn-primary" :disabled="submitting" @click="approve">
          <LoaderCircle v-if="submitting" :size="16" class="animate-spin" aria-hidden="true" />
          {{ submitting ? t('common.processing') : t('auth.consent.allow') }}
        </button>
      </div>
    </div>
  </section>
</template>

<style scoped>
.consent-panel {
  margin-block: clamp(0.5rem, 7vh, 5rem);
  overflow-wrap: anywhere;
}

.consent-heading {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  font-size: 1.5rem;
  line-height: 1.25;
  font-weight: 600;
  letter-spacing: -0.025em;
}

.consent-icon {
  flex-shrink: 0;
  display: grid;
  place-items: center;
  width: 3rem;
  height: 3rem;
  border-radius: var(--radius);
  background: color-mix(in srgb, var(--primary) 10%, transparent);
  color: var(--primary);
}

.consent-warning {
  color: var(--warning);
  background: color-mix(in srgb, var(--warning) 10%, transparent);
}

.consent-panel :is(.btn-primary, .btn-secondary) {
  min-height: 50px;
  font-size: 1rem;
  white-space: normal;
}
</style>
