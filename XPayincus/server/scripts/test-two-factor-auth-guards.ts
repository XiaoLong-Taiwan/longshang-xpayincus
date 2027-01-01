import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import assert from 'node:assert/strict'

const __filename = fileURLToPath(import.meta.url)
const __dirname = dirname(__filename)
const repoRoot = resolve(__dirname, '../..')

function readRepoFile(path: string): string {
  return readFileSync(resolve(repoRoot, path), 'utf8').replace(/\r\n/g, '\n')
}

function sectionBetween(source: string, startMarker: string, endMarker: string): string {
  const start = source.indexOf(startMarker)
  assert.notEqual(start, -1, `missing start marker: ${startMarker}`)
  const end = source.indexOf(endMarker, start + startMarker.length)
  assert.notEqual(end, -1, `missing end marker after ${startMarker}: ${endMarker}`)
  return source.slice(start, end)
}

const securitySource = readRepoFile('server/src/lib/security.ts')
const emailVerificationSource = readRepoFile('server/src/db/email-verification.ts')
const authSource = readRepoFile('server/src/routes/auth.ts')
const rateLimitSource = readRepoFile('server/src/config/rate-limit.ts')
const userApiSource = readRepoFile('client/src/api/index.ts')
const adminApiSource = readRepoFile('client/src/api/admin.ts')
const userLoginSource = readRepoFile('client/src/views/LoginView.vue')
const adminLoginSource = readRepoFile('client/src/views/admin/AdminLoginView.vue')

assert.ok(
  securitySource.includes('window: 1') &&
    securitySource.includes('window: TWO_FACTOR_CONFIG.window') &&
    securitySource.includes('export function normalizeTwoFactorCode') &&
    securitySource.includes('export function normalizeRecoveryCode'),
  'TOTP must allow one clock step and expose canonical code normalizers'
)

assert.ok(
  securitySource.includes('export function decryptTwoFactorData') &&
    securitySource.includes('return decryptSensitiveDataStrict(value)') &&
    securitySource.includes("if (!value.includes(':'))"),
  '2FA secrets must use strict authenticated decryption while preserving legacy plaintext compatibility'
)

const verifyTotpSource = sectionBetween(securitySource, 'export function verify2FAToken', '/**\n * 生成备用恢复码')
assert.ok(
  verifyTotpSource.includes('normalizeTwoFactorCode(token)') &&
    verifyTotpSource.includes('if (!normalizedToken || !secret) return false'),
  'TOTP verification must normalize pasted codes and reject malformed input'
)

assert.ok(
  emailVerificationSource.includes("'two_factor_login'") &&
    emailVerificationSource.includes('normalizeVerificationCode') &&
    emailVerificationSource.includes('deleteMany({') &&
    emailVerificationSource.includes('return claimed.count === 1'),
  'email 2FA codes must have a dedicated purpose, tolerate formatted input, and be atomically consumed'
)

assert.ok(
  authSource.includes("'/2fa/email/request'") &&
    authSource.includes('emailChallenge') &&
    authSource.includes('emailCode') &&
    authSource.includes("createVerificationCode(user.email, 'two_factor_login')") &&
    authSource.includes("verifyCode(challenge.email, normalizedEmailCode, 'two_factor_login')"),
  'auth routes must issue and verify a dedicated two_factor_login email code'
)

const emailRequestSource = sectionBetween(authSource, "'/2fa/email/request'", "  // 用户登录 (支持 2FA)")
assert.ok(
  emailRequestSource.includes('bcrypt.compare') &&
    emailRequestSource.includes('is2FAEnabled') &&
    emailRequestSource.includes('isSmtpEnabled') &&
    emailRequestSource.includes('request.ip') &&
    emailRequestSource.includes('requestUserAgent(request)'),
  'email fallback requests must re-check credentials, 2FA status, SMTP, and bind the challenge to request context'
)
assert.ok(
  emailRequestSource.includes('expiresAt') &&
    authSource.includes('TWO_FACTOR_EMAIL_MAX_ATTEMPTS') &&
    emailRequestSource.includes('challenge'),
  'email fallback challenges must expire and enforce an attempt limit'
)

const loginSource = sectionBetween(authSource, "'/login'", "  // 发送邮件验证码")
assert.ok(
  loginSource.includes('emailChallenge') &&
    loginSource.includes('emailCode') &&
    loginSource.includes('verifyCode') &&
    loginSource.includes('two_factor_login'),
  'login must accept an email challenge and verify it before creating a session'
)
const sessionCreationIndex = loginSource.indexOf('generateRefreshToken')
const emailVerificationIndex = loginSource.indexOf("two_factor_login")
assert.ok(
  emailVerificationIndex >= 0 && sessionCreationIndex >= 0 && emailVerificationIndex < sessionCreationIndex,
  'email 2FA verification must happen before refresh/access tokens are created'
)

assert.ok(
  rateLimitSource.includes("path: '/api/auth/2fa/*'") &&
    rateLimitSource.includes('max: 10'),
  '2FA endpoints must remain covered by a dedicated rate limit'
)

for (const [name, source] of [['customer', userApiSource], ['admin', adminApiSource]] as const) {
  assert.ok(
    source.includes("requestUrl.startsWith('/auth/2fa/email/request')") &&
      source.includes("request2FAEmailCode") &&
      source.includes('emailChallenge') &&
      source.includes('emailCode'),
    `${name} API must support the email 2FA challenge without triggering token refresh`
  )
}

for (const [name, source] of [['customer', userLoginSource], ['admin', adminLoginSource]] as const) {
  assert.ok(
    source.includes('normalizeTotpCode') &&
      source.includes('normalizeRecoveryCode') &&
      source.includes('emailFallbackVisible') &&
      source.includes('requestEmailCode') &&
      source.includes('emailChallenge') &&
      source.includes('emailCode'),
    `${name} login must normalize 2FA input and expose the email fallback only in the 2FA flow`
  )
}

console.log('two-factor authentication guards passed')
