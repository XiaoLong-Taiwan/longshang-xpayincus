<script setup lang="ts">
import { computed, ref, onMounted, onUnmounted, watch } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useThemeStore } from '@/stores/theme'
import { validateIdentifier, containsDangerousChars } from '@/utils/validation'
import { translateError } from '@/utils/errorHandler'
import { focusTurnstileSection, readTurnstileToken } from '@/utils/turnstile'
import TurnstileWidget from '@/components/TurnstileWidget.vue'
import TermsOfServiceModal from '@/components/TermsOfServiceModal.vue'
import api from '@/api'
import { CircleCheck, LoaderCircle, TriangleAlert, UserPlus } from 'lucide-vue-next'
import { useMediaQuery } from '@vueuse/core'
import PublicAuthShell from '@/components/public/PublicAuthShell.vue'
import PasswordField from '@/components/profile/PasswordField.vue'
import { dashboardPath, loginPath } from '@/utils/app-paths'

const isAdminEntry = import.meta.env.VITE_APP_ENTRY === 'admin'

const router = useRouter()
const route = useRoute()
const { t } = useI18n()
const authStore = useAuthStore()
const themeStore = useThemeStore()
const compactChallenge = useMediaQuery('(max-width: 365px)')

interface RegisterForm {
  username: string
  email: string
  password: string
  confirmPassword: string
  inviteCode: string
  emailCode: string
}

const form = ref<RegisterForm>({
  username: '',
  email: '',
  password: '',
  confirmPassword: '',
  inviteCode: (route.params.code as string) || '',
  emailCode: ''
})

const loading = ref<boolean>(false)
const error = ref<string>('')
const success = ref<boolean>(false)
const registrationEnabled = ref<boolean>(true)
const requireInviteCode = ref<boolean>(true)
const configLoading = ref<boolean>(true)

// Email verification
const emailVerificationEnabled = ref<boolean>(false)
const sendingCode = ref<boolean>(false)
const codeSent = ref<boolean>(false)
const codeCountdown = ref<number>(0)
let countdownTimer: ReturnType<typeof setInterval> | null = null

// 组件卸载时清理定时器
onUnmounted(() => {
  if (countdownTimer) {
    clearInterval(countdownTimer)
    countdownTimer = null
  }
})

// Email domain whitelist
const emailDomainWhitelistEnabled = ref<boolean>(false)
const allowedEmailDomains = ref<string[]>([])
const emailUsername = ref<string>('')
const selectedEmailDomain = ref<string>('')

// 当白名单模式时，自动组合邮箱地址
watch([emailUsername, selectedEmailDomain], () => {
  if (emailDomainWhitelistEnabled.value && allowedEmailDomains.value.length > 0) {
    if (emailUsername.value && selectedEmailDomain.value) {
      form.value.email = `${emailUsername.value}@${selectedEmailDomain.value}`
    } else {
      form.value.email = ''
    }
  }
})

// Turnstile
const turnstileEnabled = ref<boolean>(false)
const turnstileSiteKey = ref<string>('')
const turnstileToken = ref<string>('')
const turnstileRef = ref<InstanceType<typeof TurnstileWidget> | null>(null)
const turnstileSectionRef = ref<HTMLElement | null>(null)
void turnstileRef.value // 模板中通过 ref 使用
const isTurnstileChallengeAvailable = computed<boolean>(() => turnstileEnabled.value && Boolean(turnstileSiteKey.value))

// Terms of Service
const agreedToTerms = ref<boolean>(false)
const showTermsModal = ref<boolean>(false)

// Email confirmation modal
const showEmailConfirmModal = ref<boolean>(false)

function onTurnstileExpire() {
  turnstileToken.value = ''
}

function resetTurnstileChallenge(): void {
  if (!isTurnstileChallengeAvailable.value) return
  turnstileToken.value = ''
  turnstileRef.value?.reset?.()
}

function getRegisterTurnstileToken(): string | null | undefined {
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

// Show email confirmation before sending code
function handleSendCodeClick(): void {
  if (!registrationEnabled.value) {
    error.value = t('auth.registrationClosedMessage')
    return
  }

  if (!form.value.email) {
    error.value = t('auth.invalidEmail')
    return
  }

  // Validate email format
  const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/
  if (!emailRegex.test(form.value.email)) {
    error.value = t('auth.invalidEmail')
    return
  }

  // Check Turnstile if enabled
  if (getRegisterTurnstileToken() === null) return

  // Show confirmation modal
  showEmailConfirmModal.value = true
}

// Confirm and send verification code
function confirmSendCode(): void {
  showEmailConfirmModal.value = false
  sendVerificationCode()
}

// 加载系统配置
onMounted(async () => {
  try {
    const config = await api.systemConfig.getPublic()
    registrationEnabled.value = config.registrationEnabled ?? true
    requireInviteCode.value = config.requireInviteCode
    turnstileEnabled.value = config.turnstileEnabled || false
    turnstileSiteKey.value = config.turnstileSiteKey || ''
    emailVerificationEnabled.value = config.emailVerificationEnabled || false
    emailDomainWhitelistEnabled.value = config.emailDomainWhitelistEnabled || false
    allowedEmailDomains.value = config.allowedEmailDomains || []
    // 设置默认选中的域名
    if (allowedEmailDomains.value.length > 0) {
      selectedEmailDomain.value = allowedEmailDomains.value[0]
    }
  } catch {
    // 默认需要邀请码
    requireInviteCode.value = true
  } finally {
    configLoading.value = false
  }
})

// Send verification code (called after confirmation)
async function sendVerificationCode(): Promise<void> {
  if (!registrationEnabled.value) {
    error.value = t('auth.registrationClosedMessage')
    return
  }

  const verificationToken = getRegisterTurnstileToken()
  if (verificationToken === null) return

  sendingCode.value = true
  error.value = ''

  try {
    await api.auth.sendVerificationCode(
      form.value.email,
      verificationToken || undefined
    )
    codeSent.value = true
    // Start countdown
    codeCountdown.value = 60
    countdownTimer = setInterval(() => {
      codeCountdown.value--
      if (codeCountdown.value <= 0) {
        if (countdownTimer) {
          clearInterval(countdownTimer)
          countdownTimer = null
        }
      }
    }, 1000)
    // Token can only be used once. Keep the form and refresh only the challenge.
    resetTurnstileChallenge()
  } catch (err: any) {
    error.value = translateError(err)
    resetTurnstileChallenge()
  } finally {
    sendingCode.value = false
  }
}

async function handleRegister(): Promise<void> {
  if (!registrationEnabled.value) {
    error.value = t('auth.registrationClosedMessage')
    return
  }

  if (!form.value.username || !form.value.password || !form.value.email) {
    error.value = t('auth.fillAllRequired')
    return
  }

  // 如果需要邀请码但未填写
  if (requireInviteCode.value && !form.value.inviteCode) {
    error.value = t('auth.fillAllRequired')
    return
  }

  // 如果需要邮件验证码但未填写
  if (emailVerificationEnabled.value && !form.value.emailCode) {
    error.value = t('auth.emailCodeRequired')
    return
  }

  // 验证用户名（防止危险字符）
  const fieldName = t('auth.username')
  const usernameValidation = validateIdentifier(form.value.username, fieldName, 3, 32)
  if (!usernameValidation.valid) {
    error.value = usernameValidation.message || t('auth.fillAllRequired')
    return
  }

  // 验证邮箱格式
  const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/
  if (!emailRegex.test(form.value.email)) {
    error.value = t('auth.invalidEmail')
    return
  }

  // 检查邮箱是否包含危险字符
  const emailWithoutAllowed = form.value.email.replace(/@/g, '').replace(/\./g, '')
  if (containsDangerousChars(emailWithoutAllowed)) {
    error.value = t('auth.emailContainsIllegal')
    return
  }

  if (form.value.password !== form.value.confirmPassword) {
    error.value = t('auth.passwordMismatch')
    return
  }

  if (form.value.password.length < 8) {
    error.value = t('auth.passwordTooShort')
    return
  }

  // 密码复杂度检查
  if (!/[A-Z]/.test(form.value.password)) {
    error.value = t('auth.passwordNeedsUppercase')
    return
  }
  if (!/[a-z]/.test(form.value.password)) {
    error.value = t('auth.passwordNeedsLowercase')
    return
  }
  if (!/[0-9]/.test(form.value.password)) {
    error.value = t('auth.passwordNeedsNumber')
    return
  }

  // 检查 Turnstile 验证
  const verificationToken = getRegisterTurnstileToken()
  if (verificationToken === null) return

  // 检查是否同意服务条款
  if (!agreedToTerms.value) {
    error.value = t('auth.tos.mustAgree')
    return
  }

  loading.value = true
  error.value = ''

  try {
    const response = await api.auth.register({
      username: form.value.username,
      email: form.value.email,
      password: form.value.password,
      inviteCode: form.value.inviteCode,
      turnstileToken: verificationToken || undefined,
      emailCode: emailVerificationEnabled.value ? form.value.emailCode : undefined
    })
    localStorage.setItem('token', response.token)
    authStore.syncToken()
    await authStore.fetchCurrentUser()
    // Clean up countdown timer
    if (countdownTimer) {
      clearInterval(countdownTimer)
      countdownTimer = null
    }
    if (isAdminEntry || authStore.isAdmin) {
      await authStore.logout()
      success.value = false
      error.value = '该入口不支持管理员注册'
      return
    }

    success.value = true
    await router.replace(dashboardPath())
  } catch (err: any) {
    error.value = translateError(err)
    resetTurnstileChallenge()
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <PublicAuthShell kind="register" :title="$t('auth.register')">
    <template #subtitle>
      {{ $t('auth.hasAccount') }}
      <RouterLink :to="loginPath()" class="auth-link">{{ $t('auth.login') }}</RouterLink>
    </template>

    <div v-if="success" class="flex items-center gap-3 text-[var(--success)]" role="status">
      <CircleCheck :size="24" aria-hidden="true" />
      {{ $t('auth.registerSuccess') }}
    </div>
    <div v-else-if="configLoading" class="flex items-center gap-3 text-themed-muted" role="status">
      <LoaderCircle class="animate-spin" :size="20" aria-hidden="true" />
      {{ $t('common.loading') }}
    </div>
    <div v-else-if="!registrationEnabled" class="space-y-4">
      <h2 class="flex items-center gap-2 text-base font-semibold">
        <TriangleAlert :size="20" class="text-[var(--warning)]" aria-hidden="true" />
        {{ $t('auth.registrationClosedTitle') }}
      </h2>
      <p class="text-sm leading-6 text-themed-muted">{{ $t('auth.registrationClosedMessage') }}</p>
      <button type="button" class="btn-primary auth-control" @click="router.push(loginPath())">
        {{ $t('auth.backToLogin') }}
      </button>
    </div>
    <form v-else class="space-y-4" @submit.prevent="handleRegister">
      <div v-if="requireInviteCode">
        <label for="register-invite" class="auth-label">
          {{ $t('auth.inviteCode') }} <span class="text-[var(--destructive)]" aria-hidden="true">*</span>
        </label>
        <input id="register-invite" :aria-describedby="error ? 'register-error' : undefined" v-model="form.inviteCode" type="text" class="input font-mono" :placeholder="$t('auth.inviteCodePlaceholder')" />
      </div>

      <div>
        <label for="register-username" class="auth-label">
          {{ $t('auth.username') }} <span class="text-[var(--destructive)]" aria-hidden="true">*</span>
        </label>
        <input id="register-username" autocomplete="username" :aria-describedby="error ? 'register-error' : undefined" v-model="form.username" type="text" class="input" :placeholder="$t('auth.usernameHint')" />
      </div>

      <div>
        <label for="register-email" class="auth-label">
          {{ $t('auth.email') }} <span class="text-[var(--destructive)]" aria-hidden="true">*</span>
        </label>
        <!-- 邮箱白名单模式：左边输入用户名，右边选择域名 -->
        <div v-if="emailDomainWhitelistEnabled && allowedEmailDomains.length > 0" class="flex items-center gap-2">
          <input
            id="register-email" :aria-describedby="error ? 'register-error' : undefined" v-model="emailUsername"
            type="text"
            class="input min-w-0 flex-1"
            :placeholder="$t('auth.emailUsernamePlaceholder')"
          />
          <div class="shrink-0 text-themed-muted">@</div>
          <select :aria-label="$t('serviceUX.emailDomain')" v-model="selectedEmailDomain" class="input w-32 max-w-[45%] shrink-0 sm:w-auto sm:min-w-[140px]">
            <option v-for="domain in allowedEmailDomains" :key="domain" :value="domain">
              {{ domain }}
            </option>
          </select>
        </div>
        <!-- 普通模式：完整邮箱输入 -->
        <input v-else id="register-email" autocomplete="email" :aria-describedby="error ? 'register-error' : undefined" v-model="form.email" type="email" class="input" placeholder="your@email.com" />
      </div>

      <!-- Email Verification Code -->
      <div v-if="emailVerificationEnabled">
        <label for="register-code" class="auth-label">
          {{ $t('auth.emailCode') }} <span class="text-[var(--destructive)]" aria-hidden="true">*</span>
        </label>
        <div class="grid grid-cols-1 gap-2">
          <input
            id="register-code" inputmode="numeric" autocomplete="one-time-code" :aria-describedby="[error && 'register-error', codeSent && 'register-code-hint'].filter(Boolean).join(' ') || undefined" v-model="form.emailCode"
            type="text"
            class="input font-mono tracking-[0.3em]"
            maxlength="6"
            :placeholder="$t('auth.emailCodePlaceholder')"
          />
          <button
            type="button"
            class="btn-secondary auth-control"
            :disabled="sendingCode || codeCountdown > 0 || !form.email"
            :title="!form.email ? $t('auth.enterEmailFirst') : ''"
            @click="handleSendCodeClick"
          >
            <template v-if="sendingCode">
              {{ $t('auth.sendingCode') }}
            </template>
            <template v-else-if="codeCountdown > 0">
              {{ codeCountdown }}s
            </template>
            <template v-else>
              {{ $t('auth.sendCode') }}
            </template>
          </button>
        </div>
        <p v-if="codeSent" id="register-code-hint" class="mt-1.5 text-sm text-[var(--success)]">
          {{ $t('auth.codeSentHint') }}
        </p>
      </div>

      <div>
        <label for="register-password" class="auth-label">
          {{ $t('auth.password') }} <span class="text-[var(--destructive)]" aria-hidden="true">*</span>
        </label>
        <PasswordField id="register-password" autocomplete="new-password" :aria-describedby="error ? 'register-error' : undefined" v-model="form.password" :placeholder="$t('auth.passwordHint')" />
      </div>

      <div>
        <label for="register-confirm" class="auth-label">
          {{ $t('auth.confirmPassword') }} <span class="text-[var(--destructive)]" aria-hidden="true">*</span>
        </label>
        <PasswordField id="register-confirm" autocomplete="new-password" :aria-describedby="error ? 'register-error' : undefined" v-model="form.confirmPassword" :placeholder="$t('auth.confirmPasswordPlaceholder')" />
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

      <!-- 服务条款 -->
      <div class="flex items-start gap-2.5">
        <input
          id="agree-terms"
          v-model="agreedToTerms"
          type="checkbox"
          class="mt-1 h-4 w-4 shrink-0 rounded border-[var(--input)] text-[var(--primary)] focus:ring-[var(--ring)]"
        />
        <label for="agree-terms" class="text-sm text-themed-muted leading-relaxed">
          {{ $t('auth.tos.agreePrefix') }}
          <button
            type="button"
            class="auth-link"
            @click="showTermsModal = true"
          >
            {{ $t('auth.tos.termsLink') }}
          </button>
        </label>
      </div>

      <div v-if="error" id="register-error" class="auth-alert" role="alert">
        <svg aria-hidden="true" class="mt-0.5 h-4 w-4 shrink-0" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8" d="M12 9v3.75m0 3.75h.008M10.34 3.94l-8.52 14.06A1.875 1.875 0 003.424 20.9h17.152a1.875 1.875 0 001.604-2.9L13.66 3.94a1.875 1.875 0 00-3.32 0z" />
        </svg>
        <span>{{ error }}</span>
      </div>

      <button
        type="submit"
        :disabled="loading || (emailVerificationEnabled && !form.emailCode) || !agreedToTerms"
        class="btn-primary auth-control"
      >
        <LoaderCircle v-if="loading" :size="16" class="animate-spin" aria-hidden="true" />
        <UserPlus v-else :size="16" aria-hidden="true" />
        {{ loading ? $t('auth.creatingAccount') : $t('auth.createAccount') }}
      </button>
    </form>

    <!-- 服务条款弹窗 -->
    <TermsOfServiceModal
      :show="showTermsModal"
      @close="showTermsModal = false"
    />

    <!-- 邮箱确认弹窗 -->
    <Teleport to="body">
      <Transition name="modal">
        <div v-if="showEmailConfirmModal" class="modal-overlay">
          <div class="modal-backdrop" @click="showEmailConfirmModal = false" />
          <div v-dialog-focus @keydown.esc.stop="showEmailConfirmModal = false" class="modal-content max-w-sm">
            <div class="modal-header">
              <h3 class="modal-title">{{ $t('auth.confirmEmail') }}</h3>
              <button
                type="button"
                class="p-1 rounded transition-colors hover:bg-themed-hover"
                :aria-label="$t('common.close')"
                @click="showEmailConfirmModal = false"
              >
                <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
                </svg>
              </button>
            </div>
            <div class="modal-body text-center">
              <p class="text-sm mb-4" :class="'text-themed-muted'">
                {{ $t('auth.confirmEmailMessage') }}
              </p>
              <p class="text-lg font-medium break-all">
                <span class="text-themed">{{ emailUsername || form.email.split('@')[0] }}</span>
                <span class="text-red-500 font-bold">@{{ selectedEmailDomain || form.email.split('@')[1] }}</span>
              </p>
            </div>
            <div class="modal-footer">
              <button
                type="button"
                class="btn-secondary"
                @click="showEmailConfirmModal = false"
              >
                {{ $t('common.cancel') }}
              </button>
              <button
                type="button"
                class="btn-primary"
                @click="confirmSendCode"
              >
                {{ $t('auth.confirmAndSend') }}
              </button>
            </div>
          </div>
        </div>
      </Transition>
    </Teleport>
  </PublicAuthShell>
</template>
