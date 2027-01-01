<script setup lang="ts">
import { ref, onMounted, onUnmounted, computed } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useThemeStore } from '@/stores/theme'
import TurnstileWidget from '@/components/TurnstileWidget.vue'
import { getSafeRedirectUrl } from '@/utils/validation'
import { focusTurnstileSection, readTurnstileToken } from '@/utils/turnstile'
import api from '@/api'
import { LoaderCircle, LogIn } from 'lucide-vue-next'
import { useMediaQuery } from '@vueuse/core'
import PublicAuthShell from '@/components/public/PublicAuthShell.vue'
import PasswordField from '@/components/profile/PasswordField.vue'
import { buildApiUrl } from '@/utils/api-url'
import { forgotPasswordPath, registerPath } from '@/utils/app-paths'
import { getDemoLoginAccount } from '@/utils/demo-login'
import { translateError } from '@/utils/errorHandler'

const router = useRouter()
const route = useRoute()
const { t } = useI18n()
const authStore = useAuthStore()
const themeStore = useThemeStore()
const compactChallenge = useMediaQuery('(max-width: 365px)')

const username = ref<string>('')
const password = ref<string>('')
const totpCode = ref<string>('')
const recoveryCode = ref<string>('')
const useRecoveryCode = ref<boolean>(false)
const loading = ref<boolean>(false)
const error = ref<string>('')
const emailFallbackVisible = ref<boolean>(false)
const emailCodeSent = ref<boolean>(false)
const emailChallenge = ref<string>('')
const emailCode = ref<string>('')
const emailSending = ref<boolean>(false)
const emailCooldown = ref<number>(0)
let emailCooldownTimer: number | null = null

// Turnstile 验证
const turnstileEnabled = ref<boolean>(false)
const turnstileSiteKey = ref<string>('')
const turnstileToken = ref<string>('')
const turnstileRef = ref<InstanceType<typeof TurnstileWidget> | null>(null)
const turnstileSectionRef = ref<HTMLElement | null>(null)
void turnstileRef.value // 模板中通过 ref 使用
const footerContactEmail = ref<string | null>(null)
const registrationEnabled = ref<boolean>(true)
const isTurnstileChallengeAvailable = computed<boolean>(() => turnstileEnabled.value && Boolean(turnstileSiteKey.value))

const contactEmailHref = computed(() => {
  const email = footerContactEmail.value?.trim()
  if (!email) return null
  return email.startsWith('mailto:') ? email : `mailto:${email}`
})
const demoAccount = computed(() => getDemoLoginAccount('user'))

// OAuth 提供商
const oauthProviders = ref<string[]>([])

function normalizeTotpCode(value: string): string {
  return value
    .replace(/[０-９]/g, char => String.fromCharCode(char.charCodeAt(0) - 0xff10 + 0x30))
    .replace(/\D/g, '')
    .slice(0, 6)
}

function normalizeRecoveryCode(value: string): string {
  return value
    .replace(/[Ａ-Ｚａ-ｚ０-９]/g, char => String.fromCharCode(char.charCodeAt(0) - 0xfee0))
    .trim()
    .toUpperCase()
    .replace(/[\s-‐‑‒–—―]/g, '')
}

function normalizeEmailCode(value: string): string {
  return normalizeTotpCode(value)
}

function isTwoFactorError(err: any): boolean {
  const code = err?.code || err?.response?.data?.code
  return code === 'TWO_FA_REQUIRED' || code === 'INVALID_2FA_CODE'
}

function stopEmailCooldown(): void {
  if (emailCooldownTimer !== null) {
    window.clearInterval(emailCooldownTimer)
    emailCooldownTimer = null
  }
}

function startEmailCooldown(seconds = 60): void {
  stopEmailCooldown()
  emailCooldown.value = seconds
  emailCooldownTimer = window.setInterval(() => {
    emailCooldown.value = Math.max(0, emailCooldown.value - 1)
    if (emailCooldown.value === 0) stopEmailCooldown()
  }, 1000)
}

async function requestEmailCode(): Promise<void> {
  if (!username.value || !password.value) {
    error.value = t('auth.enterUsernameOrEmailPassword')
    return
  }
  if (emailSending.value || emailCooldown.value > 0) return
  const verificationToken = getLoginTurnstileToken()
  if (verificationToken === null) return

  emailSending.value = true
  error.value = ''
  try {
    const result = await api.auth.request2FAEmailCode(username.value.trim(), password.value, verificationToken || undefined)
    emailChallenge.value = result.challenge
    emailCode.value = ''
    emailCodeSent.value = true
    // Turnstile tokens are single-use. Requesting the email challenge consumes
    // the token, so force a fresh challenge before the subsequent login call.
    turnstileRef.value?.reset?.()
    turnstileToken.value = ''
    startEmailCooldown()
  } catch (err: any) {
    error.value = translateError(err)
    if (turnstileRef.value) turnstileRef.value.reset?.()
    turnstileToken.value = ''
  } finally {
    emailSending.value = false
  }
}

onUnmounted(stopEmailCooldown)

onMounted(async (): Promise<void> => {
  // 加载 Turnstile 配置和 OAuth 提供商
  try {
    const [configResponse, oauthResponse] = await Promise.all([
      api.systemConfig.getPublic(),
      api.oauth.getProviders()
    ])
    
    registrationEnabled.value = configResponse.registrationEnabled ?? true
    turnstileEnabled.value = configResponse.turnstileEnabled || false
    turnstileSiteKey.value = configResponse.turnstileSiteKey || ''
    footerContactEmail.value = configResponse.footerContactEmail || null
    oauthProviders.value = (oauthResponse as { providers?: string[] }).providers || []
  } catch (e) {
    console.error('Failed to load config:', e)
  }

  if (route.query.adminOnly === '1') {
    error.value = '管理员账号请使用独立管理后台登录'
  }
  
  // 检查 OAuth 回调错误
  checkOAuthErrors()
})

function onTurnstileExpire() {
  turnstileToken.value = ''
}

function getLoginTurnstileToken(): string | null | undefined {
  if (!isTurnstileChallengeAvailable.value) return undefined

  const token = readTurnstileToken(turnstileRef.value, turnstileToken.value)
  if (token) {
    turnstileToken.value = token
    return token
  }

  focusTurnstileSection(turnstileSectionRef.value)
  error.value = t('auth.turnstileRequired')
  return null
}

function checkOAuthErrors(): void {
  const urlError = route.query.error as string | undefined
  const provider = route.query.provider as string | undefined
  
  if (urlError) {
    const errorMessages: Record<string, string> = {
      'not_bound': t('auth.oauthNotBound', { provider: (provider || '').toUpperCase() }),
      'user_not_found': t('auth.oauthUserNotFound'),
      'account_banned': t('auth.oauthAccountBanned'),
      'provider_disabled': t('auth.oauthProviderDisabled'),
      'token_error': t('auth.oauthTokenError'),
      'invalid_provider': t('auth.oauthInvalidProvider'),
      'access_denied': t('auth.oauthAccessDenied'),
      'invalid_state': t('auth.oauthStateExpired'),
      'state_expired': t('auth.oauthStateExpired'),
      'missing_code': t('auth.oauthError'),
      'oauth_error': t('auth.oauthError')
    }
    error.value = errorMessages[urlError] || t('auth.loginFailed') + ': ' + urlError
    
    // 清除 URL 参数
    router.replace({ query: {} })
  }
}

async function handleLogin(): Promise<void> {
  if (!username.value || !password.value) {
    error.value = t('auth.enterUsernameOrEmailPassword')
    return
  }

  // 检查 Turnstile 验证
  const verificationToken = getLoginTurnstileToken()
  if (verificationToken === null) return

  loading.value = true
  error.value = ''

  try {
    // 始终发送2FA代码（如果有），后端会根据用户是否启用2FA来决定是否验证
    totpCode.value = normalizeTotpCode(totpCode.value)
    recoveryCode.value = normalizeRecoveryCode(recoveryCode.value)
    emailCode.value = normalizeEmailCode(emailCode.value)
    await authStore.login(
      username.value,
      password.value,
      !useRecoveryCode.value && totpCode.value ? totpCode.value : undefined,
      useRecoveryCode.value && recoveryCode.value ? recoveryCode.value : undefined,
      verificationToken || undefined,
      emailChallenge.value && emailCode.value ? emailChallenge.value : undefined,
      emailChallenge.value && emailCode.value ? emailCode.value : undefined
    )
    
    if (authStore.isAdmin) {
      await authStore.logout()
      error.value = '管理员账号请使用独立管理后台登录'
      return
    }

    // 安全改进：验证 redirect 参数防止开放重定向漏洞
    const safeRedirect = getSafeRedirectUrl(route.query.redirect as string, '/dashboard')
    await router.replace(safeRedirect)
  } catch (err: any) {
    error.value = translateError(err)
    if (isTwoFactorError(err)) emailFallbackVisible.value = true
    // 如果验证码错误，清空验证码让用户重新输入
    if (useRecoveryCode.value) {
      recoveryCode.value = ''
    } else {
      totpCode.value = ''
    }
    // Reset turnstile on any error (token can only be used once)
    if (turnstileRef.value) {
      turnstileRef.value.reset?.()
    }
    turnstileToken.value = ''
  } finally {
    loading.value = false
  }
}

async function loginWithDemoAccount(): Promise<void> {
  const account = demoAccount.value
  if (!account) return
  username.value = account.username
  password.value = account.password
  totpCode.value = ''
  recoveryCode.value = ''
  useRecoveryCode.value = false
  await handleLogin()
}

function loginWithOAuth(provider: string): void {
  // 安全改进：验证 redirect 参数防止开放重定向漏洞
  const safeRedirect = getSafeRedirectUrl(route.query.redirect as string, '/dashboard')
  window.location.href = buildApiUrl(`/oauth/authorize/${provider}?mode=login&redirect=${encodeURIComponent(safeRedirect)}`)
}

interface ProviderInfo {
  name: string
  icon: string
}

function getProviderInfo(provider: string): ProviderInfo {
  const info: Record<string, ProviderInfo> = {
    discord: {
      name: 'Discord',
      icon: '<svg class="w-5 h-5" fill="currentColor" viewBox="0 0 24 24"><path d="M20 4.5a19 19 0 0 0-4.8-1.5l-.6 1.2a17 17 0 0 0-5.2 0L8.8 3A19 19 0 0 0 4 4.5C1 9 0 13.4.5 17.7a19 19 0 0 0 5.9 3l1.2-2a12 12 0 0 1-1.9-.9l.5-.4a14 14 0 0 0 11.6 0l.5.4-1.9.9 1.2 2a19 19 0 0 0 5.9-3C24 12.7 22.6 8.3 20 4.5ZM8 15c-1.1 0-2-1-2-2.2s.9-2.2 2-2.2 2 1 2 2.2S9.1 15 8 15Zm8 0c-1.1 0-2-1-2-2.2s.9-2.2 2-2.2 2 1 2 2.2-.9 2.2-2 2.2Z"/></svg>'
    },
    github: {
      name: 'GitHub',
      icon: `<svg class="w-5 h-5" fill="currentColor" viewBox="0 0 24 24"><path fill-rule="evenodd" d="M12 2C6.477 2 2 6.484 2 12.017c0 4.425 2.865 8.18 6.839 9.504.5.092.682-.217.682-.483 0-.237-.008-.868-.013-1.703-2.782.605-3.369-1.343-3.369-1.343-.454-1.158-1.11-1.466-1.11-1.466-.908-.62.069-.608.069-.608 1.003.07 1.531 1.032 1.531 1.032.892 1.53 2.341 1.088 2.91.832.092-.647.35-1.088.636-1.338-2.22-.253-4.555-1.113-4.555-4.951 0-1.093.39-1.988 1.029-2.688-.103-.253-.446-1.272.098-2.65 0 0 .84-.27 2.75 1.026A9.564 9.564 0 0112 6.844c.85.004 1.705.115 2.504.337 1.909-1.296 2.747-1.027 2.747-1.027.546 1.379.202 2.398.1 2.651.64.7 1.028 1.595 1.028 2.688 0 3.848-2.339 4.695-4.566 4.943.359.309.678.92.678 1.855 0 1.338-.012 2.419-.012 2.747 0 .268.18.58.688.482A10.019 10.019 0 0022 12.017C22 6.484 17.522 2 12 2z" clip-rule="evenodd"></path></svg>`
    },
    google: {
      name: 'Google',
      icon: `<svg class="w-5 h-5" viewBox="0 0 24 24"><path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"></path><path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"></path><path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z"></path><path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z"></path></svg>`
    }
  }
  return info[provider] || { name: provider, icon: '' }
}
</script>

<template>
  <PublicAuthShell kind="login" :title="$t('auth.login')" :contact-email-href="contactEmailHref">
    <template #subtitle>
      <p v-if="registrationEnabled">
        {{ $t('auth.noAccount') }}
        <RouterLink :to="registerPath()" class="auth-link">{{ $t('auth.register') }}</RouterLink>
      </p>
      <p v-else>{{ $t('auth.registrationClosedShort') }}</p>
    </template>

    <form class="space-y-4" @submit.prevent="handleLogin">
      <div>
        <label for="login-username" class="auth-label">{{ $t('auth.usernameOrEmail') }}</label>
        <input
          id="login-username"
          :aria-describedby="error ? 'login-error' : undefined"
          v-model="username"
          type="text"
          class="input"
          :placeholder="$t('auth.usernameOrEmailPlaceholder')"
          autocomplete="username"
        />
      </div>

      <div>
        <div class="auth-label justify-between">
          <label for="login-password">{{ $t('auth.password') }}</label>
          <RouterLink :to="forgotPasswordPath()" class="text-themed-muted hover:underline">
            {{ $t('auth.forgotPasswordLink') }}
          </RouterLink>
        </div>
        <PasswordField
          id="login-password"
          :aria-describedby="error ? 'login-error' : undefined"
          v-model="password"
          :placeholder="$t('auth.passwordPlaceholder')"
          autocomplete="current-password"
        />
      </div>

      <!-- 2FA 验证码输入（始终显示，可选） -->
      <div>
        <!-- TOTP 验证码 -->
        <div v-if="!useRecoveryCode">
          <label for="login-totpCode" class="auth-label">
            <span>{{ $t('auth.twoFactorCode') }}</span>
            <span class="rounded-md bg-themed-secondary px-2 text-xs font-normal leading-5 text-themed-muted">{{ $t('auth.twoFactorOptional') }}</span>
          </label>
          <input
            id="login-totpCode" inputmode="numeric"
            :aria-describedby="error ? 'login-error login-totpCode-hint' : 'login-totpCode-hint'"
            v-model="totpCode"
            type="text"
            maxlength="6"
            class="input font-mono tracking-[0.3em]"
            :placeholder="$t('auth.twoFactorCodePlaceholder')"
            autocomplete="one-time-code"
            @input="totpCode = normalizeTotpCode(totpCode)"
          />
          <p id="login-totpCode-hint" class="auth-hint">
            {{ $t('auth.twoFactorOptionalHint') }}
          </p>
        </div>
        <!-- 恢复码 -->
        <div v-else>
          <label for="login-recoveryCode" class="auth-label">{{ $t('auth.recoveryCode') }}</label>
          <input
            id="login-recoveryCode"
            :aria-describedby="error ? 'login-error login-recoveryCode-hint' : 'login-recoveryCode-hint'"
            v-model="recoveryCode"
            type="text"
            class="input font-mono"
            :placeholder="$t('auth.recoveryCodePlaceholder')"
            @input="recoveryCode = normalizeRecoveryCode(recoveryCode)"
          />
          <p id="login-recoveryCode-hint" class="auth-hint">
            {{ $t('auth.recoveryCodeHint') }}
          </p>
        </div>
        <!-- 切换按钮 -->
        <button
          type="button"
          class="auth-link mt-2 text-left"
          @click="useRecoveryCode = !useRecoveryCode; totpCode = ''; recoveryCode = ''"
        >
          {{ useRecoveryCode ? $t('auth.useTotpCode') : $t('auth.useRecoveryCode') }}
        </button>
        <div v-if="emailFallbackVisible" class="mt-3 rounded-md border border-themed bg-themed-secondary p-3">
          <p class="text-sm font-medium">{{ $t('auth.email2faTitle') }}</p>
          <p class="mt-1 text-xs text-themed-muted">{{ $t('auth.email2faHint') }}</p>
          <div class="mt-2 flex flex-wrap items-center gap-2">
            <button
              type="button" class="btn-secondary btn-sm"
              :disabled="emailSending || emailCooldown > 0 || !username || !password"
              @click="requestEmailCode"
            >
              {{ emailSending ? $t('auth.email2faSending') : emailCooldown > 0 ? $t('auth.email2faResendIn', { seconds: emailCooldown }) : emailCodeSent ? $t('auth.email2faResend') : $t('auth.email2faSend') }}
            </button>
            <span v-if="emailCodeSent" class="text-xs text-themed-muted">{{ $t('auth.email2faCodeSent') }}</span>
          </div>
          <div v-if="emailCodeSent" class="mt-3">
            <label for="login-emailCode" class="auth-label">{{ $t('auth.email2faCode') }}</label>
            <input
              id="login-emailCode" v-model="emailCode" inputmode="numeric" autocomplete="one-time-code"
              type="text" maxlength="6" class="input font-mono tracking-[0.3em]"
              :placeholder="$t('auth.email2faCodePlaceholder')"
              @input="emailCode = normalizeEmailCode(emailCode)"
            />
            <p class="auth-hint">{{ $t('auth.email2faCodeHint') }}</p>
          </div>
        </div>
      </div>

      <!-- Turnstile 验证 -->
      <div
        v-if="isTurnstileChallengeAvailable"
        ref="turnstileSectionRef"
        tabindex="-1"
        class="auth-challenge"
      >
        <TurnstileWidget
          ref="turnstileRef"
          v-model="turnstileToken"
          :size="compactChallenge ? 'compact' : 'normal'"
          :site-key="turnstileSiteKey"
          :theme="themeStore.isDark ? 'dark' : 'light'"
          @expire="onTurnstileExpire"
        />
      </div>

      <!-- 错误提示 -->
      <div v-if="error" id="login-error" class="auth-alert" role="alert">
        <svg aria-hidden="true" class="mt-0.5 h-4 w-4 shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8" d="M12 9v3.75m0 3.75h.008M10.34 3.94l-8.52 14.06A1.875 1.875 0 003.424 20.9h17.152a1.875 1.875 0 001.604-2.9L13.66 3.94a1.875 1.875 0 00-3.32 0z" />
        </svg>
        <span>{{ error }}</span>
      </div>

      <button
        type="submit"
        :disabled="loading"
        class="btn-primary auth-control"
      >
        <LoaderCircle v-if="loading" :size="16" class="animate-spin" aria-hidden="true" />
        <LogIn v-else :size="16" aria-hidden="true" />
        {{ loading ? $t('auth.loggingIn') : $t('auth.login') }}
      </button>

      <div v-if="demoAccount" class="rounded-md border border-themed bg-themed-secondary p-3">
        <div class="mb-2 flex flex-wrap items-center justify-between gap-2 text-sm font-medium">
          {{ demoAccount.label }}
          <button type="button" :disabled="loading" class="btn-primary btn-sm" @click="loginWithDemoAccount">
            {{ $t('auth.login') }}
          </button>
        </div>
        <dl class="grid grid-cols-[auto_minmax(0,1fr)] gap-x-3 gap-y-1 text-xs">
          <dt class="text-themed-muted">{{ $t('auth.username') }}</dt>
          <dd class="font-mono">{{ demoAccount.username }}</dd>
          <dt class="text-themed-muted">{{ $t('auth.email') }}</dt>
          <dd class="font-mono">{{ demoAccount.email }}</dd>
          <dt class="text-themed-muted">{{ $t('auth.password') }}</dt>
          <dd class="font-mono">{{ demoAccount.password }}</dd>
        </dl>
      </div>
    </form>

    <div v-if="oauthProviders.length" class="mt-6">
      <div class="auth-divider">{{ $t('auth.orUse') }}</div>
      <div class="mt-4 grid grid-cols-1 gap-2">
        <button
          v-for="provider in oauthProviders"
          :key="provider"
          type="button"
          class="btn-secondary auth-control"
          @click="loginWithOAuth(provider)"
        >
          <span aria-hidden="true" class="shrink-0" v-html="getProviderInfo(provider).icon"></span>
          <span class="min-w-0">{{ getProviderInfo(provider).name }}</span>
        </button>
      </div>
      <p class="mt-3 text-center text-xs text-themed-muted">{{ $t('auth.oauthBindHint') }}</p>
    </div>
  </PublicAuthShell>
</template>
