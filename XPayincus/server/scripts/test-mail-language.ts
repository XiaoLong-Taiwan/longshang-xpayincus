import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'
import ts from 'typescript'
import * as language from '../src/lib/mail-language.js'

const { mailLocale } = language
assert.equal(mailLocale('zh-Hant-TW'), 'zh-TW')
assert.equal(mailLocale('en;q=0.2,zh-HK;q=0.9'), 'zh-TW')
assert.equal(mailLocale('zh-Hans-SG'), 'zh-CN')
assert.equal(mailLocale('zh-TW;q=0,en-US'), 'en')
assert.equal(mailLocale('unsupported'), 'zh-CN')
assert.equal(mailLocale(), 'zh-CN')

type Letter = { subject: string; text: string; html: string }
const sent: Letter[] = []
const config: Record<string, string> = { brand_name: 'Demo & Co', smtp_from_email: 'demo@example.invalid' }
const imports: Record<string, unknown> = {
  'nodemailer': { createTransport: () => ({ sendMail: (letter: Letter) => { sent.push(letter); return { accepted: ['reader@example.invalid'], rejected: [], pending: [] } } }) },
  '../db/system-config.js': {
    getSystemConfig: (key: string) => config[key] || 'fixture',
    getSystemConfigBoolean: () => true,
    getSystemConfigNumber: () => 587
  },
  './security.js': {},
  './mail-language.js': language
}
const code = ts.transpileModule(readFileSync(new URL('../src/lib/mailer.ts', import.meta.url), 'utf8'), {
  compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, esModuleInterop: true }
}).outputText
const mailer = {} as typeof import('../src/lib/mailer.js')
runInNewContext(code, { exports: mailer, require: (name: string) => imports[name], console })

for (const [locale, codeLabel, alert] of [
  ['zh-CN', '验证码', '登录详情'],
  ['zh-TW', '驗證碼', '登入詳情'],
  ['en', 'Verification code', 'Sign-in details']
] as const) {
  for (const purpose of ['register', 'reset_password', 'change_email', 'two_factor_login'] as const) {
    const result = await mailer.sendVerificationEmail('reader@example.invalid', '123456', 10, purpose, locale)
    assert(result.success)
    const verification = sent.pop()!
    assert(verification.html.includes('<html lang="' + locale + '"'))
    assert(verification.subject.includes(codeLabel))
    assert(verification.text.includes(codeLabel))
    assert(verification.text.includes('123456'))
    assert(verification.html.includes('Demo &amp; Co'))
  }
  await mailer.sendOperationVerificationEmail('reader@example.invalid', {
    username: 'Demo', operationName: 'Example', code: '123456', expiresInMinutes: 10
  }, locale)
  const operation = sent.pop()!
  assert(operation.html.includes('<html lang="' + locale + '"'))
  assert(operation.text.includes('Example'))
  assert(operation.text.includes(codeLabel))
  await mailer.sendLoginAlertEmail('reader@example.invalid', {
    username: '<demo>', userAgent: 'device'.repeat(16), ip: '2001:db8:ffff:ffff:ffff:ffff:ffff:ffff',
    loginTime: new Date(0), isNewDevice: true, isNewIp: true
  }, locale)
  const login = sent.pop()!
  assert(login.html.includes('<html lang="' + locale + '"'))
  assert(login.html.includes('&lt;demo&gt;'))
  assert(login.html.includes(alert))
  assert(login.text.includes(alert))
  assert(login.html.includes('mail-label'))
  assert(login.html.includes('mail-value'))
  assert(login.html.includes('overflow-wrap: anywhere'))
}
console.log('Mail language, plain text, escaped HTML and mobile layout checks passed with a mock transport.')
