<script setup lang="ts">
import { computed, ref, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useThemeStore } from '@/stores/theme'
import { useToast } from '@/stores/toast'
import TurnstileWidget from '@/components/TurnstileWidget.vue'
import { focusTurnstileSection, readTurnstileToken } from '@/utils/turnstile'
import { translateError } from '@/utils/errorHandler'
import api from '@/api'
import { Check, KeyRound, LoaderCircle, Mail } from 'lucide-vue-next'
import { useMediaQuery } from '@vueuse/core'
import PublicAuthShell from '@/components/public/PublicAuthShell.vue'
import PasswordField from '@/components/profile/PasswordField.vue'
import { loginPath } from '@/utils/app-paths'

const router = useRouter()
const { t } = useI18n()
const themeStore = useThemeStore()
const toast = useToast()
const compactChallenge = useMediaQuery('(max-width: 365px)')

const email = ref<string>('')
const code = ref<string>('')
const password = ref<string>('')
const confirmPassword = ref<string>('')
const loading = ref<boolean>(false)
const sendingCode = ref<boolean>(false)
const error = ref<string>('')
const success = ref<string>('')
const step = ref<'email' | 'verify'>('email')

// Turnstile 验证
const turnstileEnabled = ref<boolean>(false)
const turnstileSiteKey = ref<string>('')
const turnstileToken = ref<string>('')
const turnstileRef = ref<InstanceType<typeof TurnstileWidget> | null>(null)
const turnstileSectionRef = ref<HTMLElement | null>(null)
const isTurnstileChallengeAvailable = computed<boolean>(() => turnstileEnabled.value && Boolean(turnstileSiteKey.value))

onMounted(async (): Promise<void> => {
  try {
    const configResponse = await api.systemConfig.getPublic()
    turnstileEnabled.value = configResponse.turnstileEnabled || false
    turnstileSiteKey.value = configResponse.turnstileSiteKey || ''
  } catch (e) {
    console.error('Failed to load config:', e)
  }
})

function onTurnstileExpire() {
  turnstileToken.value = ''
}

function getForgotPasswordTurnstileToken(): string | null | undefined {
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

async function sendVerificationCode(): Promise<void> {
  if (!email.value || !email.value.includes('@')) {
    error.value = t('auth.invalidEmail')
    return
  }

  const verificationToken = getForgotPasswordTurnstileToken()
  if (verificationToken === null) return

  sendingCode.value = true
  error.value = ''
  success.value = ''

  try {
    await api.auth.sendForgotPasswordCode(email.value, verificationToken || undefined)
    success.value = t('auth.forgotPassword.codeSent')
    step.value = 'verify'
    // Reset turnstile
    if (turnstileRef.value) {
      turnstileRef.value.reset?.()
    }
    turnstileToken.value = ''
  } catch (err: any) {
    error.value = translateError(err)
    // Reset turnstile on error
    if (turnstileRef.value) {
      turnstileRef.value.reset?.()
    }
    turnstileToken.value = ''
  } finally {
    sendingCode.value = false
  }
}

async function resetPassword(): Promise<void> {
  if (!code.value || code.value.length !== 6) {
    error.value = t('auth.invalidCode')
    return
  }

  if (password.value !== confirmPassword.value) {
    error.value = t('auth.passwordMismatch')
    return
  }

  if (password.value.length < 8) {
    error.value = t('auth.passwordTooShort')
    return
  }

  if (!/[A-Z]/.test(password.value)) {
    error.value = t('auth.passwordNeedsUppercase')
    return
  }

  if (!/[a-z]/.test(password.value)) {
    error.value = t('auth.passwordNeedsLowercase')
    return
  }

  if (!/[0-9]/.test(password.value)) {
    error.value = t('auth.passwordNeedsNumber')
    return
  }

  const verificationToken = getForgotPasswordTurnstileToken()
  if (verificationToken === null) return

  loading.value = true
  error.value = ''
  success.value = ''

  try {
    const response = await api.auth.resetPassword(
      email.value,
      code.value,
      password.value,
      verificationToken || undefined
    )
    
    toast.success(t('auth.forgotPassword.resetSuccess'))
    
    // 如果取消了2FA，显示提示
    if (response.twoFactorDisabled) {
      toast.info(t('auth.forgotPassword.twoFactorDisabled'))
    }
    
    // 跳转到登录页面
    setTimeout(() => {
      router.push(loginPath())
    }, 2000)
  } catch (err: any) {
    error.value = translateError(err)
    // Reset turnstile on error
    if (turnstileRef.value) {
      turnstileRef.value.reset?.()
    }
    turnstileToken.value = ''
  } finally {
    loading.value = false
  }
}

function backToEmail() {
  step.value = 'email'
  code.value = ''
  password.value = ''
  confirmPassword.value = ''
  error.value = ''
  success.value = ''
  if (turnstileRef.value) {
    turnstileRef.value.reset?.()
  }
  turnstileToken.value = ''
}
</script>

<template>
  <PublicAuthShell kind="forgot" :title="$t('auth.forgotPassword.title')">
    <template #subtitle>
      <p>{{ $t('auth.forgotPassword.subtitle') }}</p>
      <p>
        {{ $t('auth.rememberPassword') }}
        <RouterLink :to="loginPath()" class="auth-link">{{ $t('auth.login') }}</RouterLink>
      </p>
    </template>

    <ol class="mb-6 flex items-center gap-2 text-sm text-themed-muted">
      <li class="reset-step" :aria-current="step === 'email' ? 'step' : undefined">
        <span class="reset-number">
          <Check v-if="step === 'verify'" :size="14" aria-hidden="true" />
          <template v-else>1</template>
        </span>
        {{ $t('auth.email') }}
      </li>
      <li role="presentation" class="grow border-t border-themed"></li>
      <li class="reset-step" :aria-current="step === 'verify' ? 'step' : undefined">
        <span class="reset-number">2</span>
        {{ $t('auth.verificationCode') }}
      </li>
    </ol>

    <!-- 步骤1：输入邮箱 -->
    <form v-if="step === 'email'" class="space-y-4" @submit.prevent="sendVerificationCode">
      <div>
        <label for="forgot-email" class="auth-label">{{ $t('auth.email') }}</label>
        <input
          id="forgot-email" :aria-describedby="error ? 'forgot-error' : undefined" v-model="email"
          type="email"
          class="input"
          :placeholder="$t('auth.emailPlaceholder')"
          autocomplete="email"
          required
        />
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
      <div v-if="error" id="forgot-error" class="auth-alert" role="alert">
        <svg aria-hidden="true" class="mt-0.5 h-4 w-4 shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8" d="M12 9v3.75m0 3.75h.008M10.34 3.94l-8.52 14.06A1.875 1.875 0 003.424 20.9h17.152a1.875 1.875 0 001.604-2.9L13.66 3.94a1.875 1.875 0 00-3.32 0z" />
        </svg>
        <span>{{ error }}</span>
      </div>

      <!-- 成功提示 -->
      <div v-if="success" class="auth-note" role="status">
        {{ success }}
      </div>

      <button
        type="submit"
        :disabled="sendingCode"
        class="btn-primary auth-control"
      >
        <LoaderCircle v-if="sendingCode" :size="16" class="animate-spin" aria-hidden="true" />
        <Mail v-else :size="16" aria-hidden="true" />
        {{ sendingCode ? $t('common.sending') : $t('auth.forgotPassword.sendCode') }}
      </button>

      <button
        type="button"
        class="btn-ghost auth-control"
        @click="router.push(loginPath())"
      >
        {{ $t('common.back') }}
      </button>
    </form>

    <!-- 步骤2：验证码验证 -->
    <form v-else class="space-y-4" @submit.prevent="resetPassword">
      <div>
        <label for="forgot-target" class="auth-label">{{ $t('auth.email') }}</label>
        <input
          id="forgot-target" :value="email"
          type="email"
          class="input"
          disabled
        />
      </div>

      <div>
        <label for="forgot-code" class="auth-label">{{ $t('auth.verificationCode') }}</label>
        <input
          id="forgot-code" inputmode="numeric" :aria-describedby="error ? 'forgot-error forgot-code-hint' : 'forgot-code-hint'" v-model="code"
          type="text"
          maxlength="6"
          class="input font-mono tracking-[0.3em]"
          :placeholder="$t('auth.verificationCodePlaceholder')"
          autocomplete="one-time-code"
          required
        />
        <p id="forgot-code-hint" class="auth-hint">
          {{ $t('auth.forgotPassword.codeHint') }}
        </p>
      </div>

      <div>
        <label for="forgot-password" class="auth-label">{{ $t('auth.newPassword') }}</label>
        <PasswordField
          id="forgot-password" :aria-describedby="error ? 'forgot-error' : undefined" v-model="password"
          :placeholder="$t('auth.passwordHint')"
          autocomplete="new-password"
          required
        />
      </div>

      <div>
        <label for="forgot-confirm" class="auth-label">{{ $t('auth.confirmPassword') }}</label>
        <PasswordField
          id="forgot-confirm" :aria-describedby="error ? 'forgot-error' : undefined" v-model="confirmPassword"
          :placeholder="$t('auth.confirmPasswordPlaceholder')"
          autocomplete="new-password"
          required
        />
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
      <div v-if="error" id="forgot-error" class="auth-alert" role="alert">
        <svg aria-hidden="true" class="mt-0.5 h-4 w-4 shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8" d="M12 9v3.75m0 3.75h.008M10.34 3.94l-8.52 14.06A1.875 1.875 0 003.424 20.9h17.152a1.875 1.875 0 001.604-2.9L13.66 3.94a1.875 1.875 0 00-3.32 0z" />
        </svg>
        <span>{{ error }}</span>
      </div>

      <!-- 成功提示 -->
      <div v-if="success" class="auth-note" role="status">
        {{ success }}
      </div>

      <button
        type="submit"
        :disabled="loading"
        class="btn-primary auth-control"
      >
        <LoaderCircle v-if="loading" :size="16" class="animate-spin" aria-hidden="true" />
        <KeyRound v-else :size="16" aria-hidden="true" />
        {{ loading ? $t('common.processing') : $t('auth.forgotPassword.resetPassword') }}
      </button>

      <button
        type="button"
        class="btn-ghost auth-control"
        @click="backToEmail"
      >
        {{ $t('common.back') }}
      </button>
    </form>
  </PublicAuthShell>
</template>

<style scoped>
.reset-step {
  display: flex;
  align-items: center;
  gap: 0.5rem;
}

.reset-number {
  flex-shrink: 0;
  display: grid;
  place-items: center;
  width: 1.75rem;
  height: 1.75rem;
  border-radius: var(--radius);
  background: var(--muted);
}

.reset-step[aria-current] {
  color: var(--foreground);
  font-weight: 500;
}

.reset-step[aria-current] .reset-number {
  background: var(--primary);
  color: var(--primary-foreground);
}
</style>
