// Run against the actual Vite bundles. Only synthetic users and same-origin fixtures are used.
// UI_MODULES points to a directory containing node_modules/playwright-core.
import assert from 'node:assert/strict'
import { readFile, stat } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { dirname, resolve, sep } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const dist = process.env.UI_DIST || resolve(root, 'dist')
const require = createRequire(resolve(process.env.UI_MODULES || root, 'package.json'))
const { chromium } = require('playwright-core')
const testBrowser = await chromium.launch({
  executablePath: process.env.UI_CHROME || '/usr/bin/google-chrome',
  args: ['--disable-dev-shm-usage', '--no-sandbox', '--disable-gpu'], headless: true, timeout: 120000
})
const sizes = [
  [320,568],[360,800],[375,667],[390,844],[412,915],[430,932],[568,320],[667,375],[844,390],
  [480,900],[600,960],[639,900],[640,900],[720,960],[767,1024],[768,1024],[820,1180],[834,1194],
  [912,1368],[1023,768],[1024,768],[1180,820],[1279,720],[1280,720],[1366,768],[1440,900],
  [1535,864],[1536,864],[1920,1080],[2560,1440],[640,400],[320,256]
]
const version = JSON.parse(await readFile(resolve(root, 'package.json'))).version
const product = {
  id: 10, name: 'TaipeiLab01', description: null, cpu_max: 200, memory_max: 2048, disk_max: 10240,
  monthly_traffic_limit: null, network_mode: 'nat', instance_type: 'vm', host_ids: [1],
  privileged: 0, nested: 0, sourceType: 'official', soldOut: false, isPaid: true,
  plans: [{ id: 11, name: 'Demo Plan', cpu: 100, price: '1200', memory: 1024, disk: 10240,
    portLimit: 8, snapshotLimit: 0, backupLimit: 0, swapSize: 0, trafficLimit: '1073741824',
    trafficLimitSpeed: '1Mbit', billingCycle: 12, setupFee: 0, slaGuarantee: null, isSoldOut: false, monthlyPrice: 100 }]
}
const fixed = '2026-01-01T12:00:00.000Z'
const region = { code: 'TW', name: 'Taipei', packageIds: [10], hostCount: 1 }
const overview = {
  meta: { timezone: 'Asia/Taipei', dailyDays: 30, monthlyMonths: 12 },
  users: { total: 120, dailyNewUsers: [{ label: '01/01', value: 3 }], monthlyNewUsers: [] },
  instances: { total: 136, active: 130, paid: 121, free: 15, dailyCreatedInstances: [], monthlyCreatedInstances: [] },
  billing: {
    totals: { recharge: 62000, consume: 1800, aff: 34, destroyFee: 0 },
    dailyRecharge: [], monthlyRecharge: [], dailyConsume: [], monthlyConsume: [], dailyAff: [], monthlyAff: [],
    dailyDestroyFee: [], monthlyDestroyFee: []
  },
  operations: {
    revenue: { today: 13200, yesterday: 9600, last7Days: 77800, last30Days: 244000 },
    orders: { todayTotal: 10, todaySuccess: 9, todayFailed: 0, todayPending: 1, needsAttention: 0 },
    users: { newToday: 3, activeToday: 42, paidTotal: 100 },
    instances: { newToday: 4, running: 130, abnormal: 0, expiringSoon: 3 },
    delivery: { pendingTasks: 0, failedTasks24h: 0 },
    infrastructure: { hostsTotal: 12, hostsOnline: 12, agentsOnline: 12, agentsStale: 0 },
    support: { openTickets: 0, unreadInboxMessages: 0, failedNotifications24h: 0, failedEmails24h: 0 },
    risks: []
  }
}
const commonSizes = [[320,568],[568,320],[768,1024],[1440,900]]
const views = []
async function open(role, path, locale, theme) {
  const entry = role === 'admin' || role === 'admin-visitor' ? 'admin' : 'user'
  const origin = `https://${entry}.example.invalid`
  const context = await testBrowser.newContext({ serviceWorkers: 'block', locale, reducedMotion: 'reduce', viewport: { width: 390, height: 844 } })
  const page = await context.newPage()
  page.setDefaultTimeout(Number(process.env.UI_TIMEOUT || 30000))
  const state = { page, requests: [], writes: [], failures: [], errors: [], role, path, context }
  views.push(state)
  const user = { id: 12, username: 'operator-with-long-name-for-layout-testing', email: '', role, quota: { hostLimit: 0 } }
  await page.addInitScript(({ role, locale, theme }) => {
    if (role === 'admin' || role === 'user') localStorage.setItem('token', 'fixture-session')
    localStorage.setItem('locale', locale)
    localStorage.setItem('theme', theme)
  }, { role, locale, theme })
  page.on('pageerror', error => state.errors.push(error.message))
  page.on('console', message => {
    if (message.type() === 'error' && /(?:TypeError|ReferenceError|SyntaxError|Vue应用错误)/.test(message.text())) state.errors.push(message.text())
  })
  await page.route('**/*', async route => {
    const req = route.request()
    const url = new URL(req.url())
    if (url.origin !== origin) return route.abort()
    if (url.pathname.startsWith('/api/')) {
      const name = url.pathname.slice(4).replace(/\/$/, '')
      state.requests.push({ name, query: Object.fromEntries(url.searchParams) })
      if (req.method() !== 'GET') state.writes.push({ method: req.method(), name, keys: req.postDataJSON()?.configs?.map(item => item.key) })
      if (state.failures.includes(name)) return route.fulfill({ status: 503, json: { error: 'Temporary failure' } })
      const pageNumber = Number(url.searchParams.get('page') || 1)
      const pageSize = Number(url.searchParams.get('pageSize') || 20)
      const data = {
        '/system-config/public': { brandName: 'XPayincus tests', brandSubtitle: 'Interface test', registrationEnabled: true, ticketEnabled: true },
        '/auth/me': { user },
        '/packages/public': { packages: [product] },
        '/packages/public/regions': { regions: [region] },
        '/help/category-config': { categories: [] },
        '/help/categories': { categories: [] },
        '/help': { articles: [{ id: 1, title: 'Choose a server', slug: 'choose', category: 'guide', updated_at: fixed }], total: 1, totalPages: 1 },
        '/users/12': { user },
        '/ssh-keys': { keys: [] },
        '/vip-benefits/me': { orderDiscountPercent: 0 },
        '/packages/hosting-zones': { zones: [] },
        '/packages': { packages: [{ ...product, active: 1, quotaInfo: {} }] },
        '/packages/regions': { regions: [region] },
        '/packages/10/plans': { plans: [{ ...product.plans[0], isActive: true, price: 1200 }] },
        '/instances/available-hosts': { hosts: [] },
        '/admin/statistics/overview': overview,
        '/tickets/my-hosts': { tickets: [], total: 0 },
        '/admin/system-update/tasks': { tasks: [], total: 0, activeTaskId: null, containerDeployment: false },
        '/admin/panel-backups': { task: { status: 'idle' }, backups: [] },
        '/inbox/unread-count': { count: 0 },
        '/inbox': { messages: [], total: 0, page: 1, pageSize: 20 },
        '/instances': { instances: [], total: 0 },
        '/vip-levels/me': { userVipLevel: 0 },
        '/entertainment/points': { points: 0 },
        '/operations/renewal-forecast': { days: 7, balance: 12345, total: 0, shortfall: 0, items: [] },
        '/operations/tasks': { items: [], total: 0 },
        '/balance/me': { balance: { balance: 12345, totalRecharge: 12345, totalConsume: 0, frozen: 0 } },
        '/orders': { orders: [], total: 0 },
        '/logs': { logs: [], total: 0, totalPages: 0 },
        '/logs/modules': { modules: ['orders'] },
        '/system-config': { configs: [{ key: 'brand_name', value: 'Demo brand' }, { key: 'footer_contact_email', value: 'first@example.invalid' }] },
        '/hosting/admin/withdrawals': {
          page: pageNumber, total: 101, pageSize, withdrawals: [{ id: (pageNumber - 1) * pageSize + 1, username: 'owner-' + pageNumber,
            amount: 1000, target: 'usdt', status: 'pending', createdAt: fixed, updatedAt: fixed }]
        }
      }
      return route.fulfill({ json: data[name] || { items: [], total: 0, count: 0, definitions: [] } })
    }
    const dir = resolve(dist, entry)
    const file = req.isNavigationRequest() ? resolve(dir, 'index.html') : resolve(dir, '.' + url.pathname)
    if (!file.startsWith(dir + sep) || !(await stat(file).catch(() => null))?.isFile()) return route.fulfill({ status: 404, body: '' })
    return route.fulfill({ path: file })
  })
  state.go = () => page.goto(origin + path, { waitUntil: 'domcontentloaded' })
  return state
}
async function layout(state, widths) {
  const { page } = state
  for (const [width, height] of widths) {
    await page.setViewportSize({ width, height })
    const overflow = await page.evaluate(async () => {
      await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))
      return [document.documentElement, ...document.querySelectorAll('main, .kawaii-workspace')].filter(
        el => el.clientWidth > 0 && el.scrollWidth > el.clientWidth + 2
      ).map(el => [el.tagName, el.className, el.scrollWidth, el.clientWidth])
    })
    assert.deepEqual(overflow, [], `${state.path} overflows at ${width}x${height}: ${JSON.stringify(overflow)}`)
  }
  console.log(`v${version} ${state.role} ${state.path} ${widths.length} viewports OK`)
}
// Exercise the actual cascade after loading a route, including teleported controls.
async function checkTheme(page, theme) {
  await page.waitForFunction(expected => document.documentElement.classList.contains(expected), theme)
  const dark = theme === 'dark'
  const actual = await page.evaluate(() => {
    const root = document.documentElement
    const controls = document.createElement('div')
    controls.style.cssText = 'position:fixed;visibility:hidden;top:0;left:0'
    controls.innerHTML = '<div class="card"><button class="btn-primary">Go</button><button class="btn-secondary btn-sm">Go</button><button class="btn-ghost btn-xs">Go</button><button class="btn-primary btn-lg">Go</button><input class="input"></div>'
    document.body.appendChild(controls)
    const card = controls.firstChild
    const primary = getComputedStyle(card.firstChild)
    const modalWidths = ['', 'max-w-sm', 'max-w-2xl'].map(size => {
      const dialog = document.createElement('div')
      dialog.className = 'modal-content ' + size
      controls.appendChild(dialog)
      return getComputedStyle(dialog).maxWidth
    })
    const result = {
      modalWidths,
      scheme: getComputedStyle(root).colorScheme,
      chrome: document.querySelector('meta[name="theme-color"]').content,
      background: getComputedStyle(document.body).backgroundColor,
      surface: getComputedStyle(card).backgroundColor,
      foreground: primary.color, primary: primary.backgroundColor,
      radius: primary.borderTopLeftRadius,
      heights: Array.from(card.children, el => el.offsetHeight)
    }
    controls.remove()
    return result
  })
  assert.deepEqual(actual, {
    modalWidths: ['448px', '384px', '672px'],
    scheme: theme, chrome: dark ? '#111111' : '#f5f5f5',
    background: dark ? 'rgb(17, 17, 17)' : 'rgb(245, 245, 245)',
    surface: dark ? 'rgb(25, 25, 25)' : 'rgb(255, 255, 255)',
    foreground: dark ? 'rgb(22, 22, 22)' : 'rgb(255, 255, 255)',
    primary: dark ? 'rgb(147, 180, 245)' : 'rgb(29, 72, 192)',
    radius: '8px', heights: [32, 28, 24, 36, 32]
  })
}

async function checkPreferences(page) {
  const toggle = page.locator('.theme-selector:visible > button').first()
  const choices = page.locator('.theme-selector:visible [role="menuitemradio"]')
  await toggle.click()
  await choices.first().waitFor()
  assert.equal(await choices.count(), 3)
  await page.keyboard.press('Escape')
  assert(await toggle.evaluate(el => document.activeElement === el))
  await toggle.click()
  await choices.nth(1).click()
  await checkTheme(page, 'dark')
  assert.equal(await page.evaluate(() => localStorage.getItem('theme')), 'dark')
  await page.emulateMedia({ colorScheme: 'light' })
  await checkTheme(page, 'dark')
  await toggle.click()
  await page.keyboard.press('End')
  await page.keyboard.press('Enter')
  await checkTheme(page, 'light')
  await page.emulateMedia({ colorScheme: 'dark' })
  await checkTheme(page, 'dark')
  await page.emulateMedia({ colorScheme: 'light' })
  await checkTheme(page, 'light')
  assert.equal(await page.evaluate(() => localStorage.getItem('theme')), 'system')
}

async function checkOtherTab(page) {
  const other = await page.context().newPage()
  try {
    await other.route('**/*', route => route.fulfill({ contentType: 'text/html', body: '<!DOCTYPE html><title>Preferences</title>' }))
    await other.goto(new URL('/preferences', page.url()).href)
    await other.evaluate(() => {
      localStorage.setItem('theme', 'dark')
      localStorage.setItem('locale', 'en')
    })
    await checkTheme(page, 'dark')
    await page.waitForFunction(() => document.documentElement.lang === 'en')
    await other.evaluate(() => {
      localStorage.removeItem('theme')
      localStorage.removeItem('locale')
    })
    await checkTheme(page, 'light')
    await page.waitForFunction(() => document.documentElement.lang === 'zh-TW')
  } finally {
    await other.close()
  }
}

async function checkLogin(page) {
  const password = page.locator('#login-password')
  await page.locator('label[for="login-username"]').click()
  assert(await page.locator('#login-username').evaluate(el => document.activeElement === el))
  assert(await password.evaluate(el => parseFloat(getComputedStyle(el).fontSize) >= 16))
  for (const selector of ['#login-username', '#login-password', 'form button[type="submit"]']) {
    assert.equal(await page.locator(selector).first().evaluate(el => el.offsetHeight), 50, selector)
  }
  const reveal = page.locator('button[aria-controls="login-password"]')
  await reveal.click()
  assert.equal(await password.getAttribute('type'), 'text')
  await reveal.click()
  assert.equal(await password.getAttribute('type'), 'password')
}

async function finish(state) {
  assert.deepEqual(state.errors, [])
  assert.doesNotMatch(await state.page.locator('body').innerText(), /\b(?:NaN|undefined)\b/)
  if (state.path !== '/admin/settings/brand') assert.deepEqual(state.writes, [], 'Unexpected write on navigation or reconnect')
  await state.context.close()
}

try {
  if (process.env.UI_ENTRY !== 'admin') {
    const home = await open('visitor', '/', 'zh-TW', 'light')
    home.failures.push('/packages/public')
    await home.go()
    await home.page.locator('.hero-panel button').first().waitFor()
    home.failures.length = 0
    await home.page.locator('.hero-panel button').first().click()
    await home.page.getByText(product.name, { exact: false }).first().waitFor()
    await checkTheme(home.page, 'light')
    await checkPreferences(home.page)
    await checkOtherTab(home.page)
    await home.page.setViewportSize({ width: 320, height: 568 })
    const menu = home.page.locator('button[aria-controls="public-navigation"]')
    await menu.click()
    await home.page.locator('#public-navigation[open]').waitFor()
    const language = home.page.locator('#public-navigation .language-selector > button')
    await language.click()
    await home.page.locator('#public-navigation [role=menu]').waitFor()
    await home.page.keyboard.press('Shift+Tab')
    assert(await language.evaluate(el => document.activeElement === el))
    await home.page.keyboard.press('Escape')
    assert.equal(await language.getAttribute('aria-expanded'), 'false')
    assert(await home.page.locator('#public-navigation[open]').isVisible())
    await home.page.keyboard.press('Escape')
    await home.page.locator('#public-navigation').waitFor({ state: 'hidden' })
    await home.page.locator('.scroll-hint').click()
    assert(await home.page.locator('#store-offers').evaluate(el => document.activeElement === el))
    await layout(home, sizes)
    assert(!home.requests.some(r => ['/balance/me','/auth/me'].includes(r.name)))
    await finish(home)

    const market = await open('visitor', '/market?minCpu=100&stock=1', 'en', 'dark')
    await market.go()
    await market.page.getByText(product.name, { exact: false }).first().waitFor()
    await layout(market, [[320,568],[767,900],[768,1024],[1280,720]])
    await finish(market)

    const help = await open('visitor', '/help', 'en', 'light')
    await help.go()
    await help.page.locator('.help-article-card').waitFor()
    await layout(help, commonSizes)
    await finish(help)

    const login = await open('visitor', '/login', 'zh-CN', 'light')
    await login.go()
    await checkLogin(login.page)
    await layout(login, [[320,568],[568,320],[820,1180],[1440,900]])
    await finish(login)

    for (const [path, field] of [['/register', '#register-username'], ['/forgot-password', '#forgot-email']]) {
      const form = await open('visitor', path, 'en', 'dark')
      await form.go()
      await form.page.locator(field).waitFor()
      await layout(form, [[320,568],[568,320],[768,1024],[1280,720]])
      await finish(form)
    }

    const dash = await open('user', '/dashboard', 'zh-TW', 'dark')
    dash.failures.push('/balance/me')
    await dash.go()
    const p = dash.page
    const alert = p.locator('main [role=alert]').first()
    await alert.waitFor()
    assert((await p.locator('.nimbus-metric-value').allTextContents()).some(s => s.trim() === '—'))
    dash.failures.length = 0
    await alert.locator('button').click()
    await alert.waitFor({ state: 'hidden' })
    assert.equal(dash.requests.filter(r => r.name === '/balance/me').length >= 2, true)
    // The external avatar provider is offline in this fixture.
    const account = p.locator('.account-trigger')
    await account.locator('span[role=img]').waitFor()
    assert.equal(await account.innerText(), 'O')
    await account.click()
    await p.locator('#account-options .account-logout').focus()
    await p.keyboard.press('Tab')
    await p.locator('#account-options').waitFor({ state: 'hidden' })
    const drawer = p.locator('button[aria-controls="console-side-nav"]:visible').first()
    await drawer.click()
    await p.locator('#console-side-nav[aria-modal="true"]').waitFor()
    await p.keyboard.press('Escape')
    await p.locator('#console-side-nav[aria-modal]').waitFor({ state: 'hidden' })
    await drawer.click()
    await p.setViewportSize({ width: 768, height: 1024 })
    await p.locator('#console-side-nav[aria-modal]').waitFor({ state: 'hidden' })
    await p.keyboard.press('Control+k')
    await p.locator('#nav-search-title').waitFor()
    await p.keyboard.press('Escape')
    await p.locator('#nav-search-title').waitFor({ state: 'hidden' })
    await checkTheme(p, 'dark')
    await layout(dash, sizes)
    await p.setViewportSize({ width: 568, height: 320 })
    await p.locator('button[aria-controls="notification-panel"]').click()
    await p.locator('#notification-panel').waitFor()
    const box = await p.locator('#notification-panel').boundingBox()
    assert(box && box.y >= 0 && box.y + box.height <= 322 && box.x >= 0 && box.x + box.width <= 570, 'Notification panel exceeds the viewport')
    await p.keyboard.press('Escape')
    if (!process.env.UI_LEGACY) {
      await dash.context.setOffline(true)
      await p.locator('.connection-notice').waitFor()
      await dash.context.setOffline(false)
      await p.evaluate(() => window.dispatchEvent(new Event('vite:preloadError', { cancelable: true })))
      await p.locator('.connection-notice .btn-primary').waitFor()
    }
    await finish(dash)

    for (const [path, selector] of [
      ['/instances', '.card.p-12 a[href="/instances/create"]'],
      ['/wallet', '#wallet-panel-balance .tabular-nums']
    ]) {
      const view = await open('user', path, 'zh-TW', 'dark')
      await view.go()
      await view.page.locator(selector).first().waitFor()
      await layout(view, commonSizes)
      await finish(view)
    }

    const purchase = await open('user', '/instances/create', 'zh-TW', 'light')
    await purchase.go()
    const next = purchase.page.locator('.purchase-stepper .btn-primary')
    await next.waitFor()
    const counts = await purchase.page.locator('.region-option .text-xs').allTextContents()
    assert.equal(counts.length, 2)
    assert(counts.every(count => count.includes('1')))
    await layout(purchase, commonSizes)
    await next.click()
    const plan = purchase.page.locator('[role=button][aria-pressed]').filter({ hasText: 'Demo Plan' })
    const hosts = purchase.page.waitForResponse(response => {
      const url = new URL(response.url())
      return url.pathname.endsWith('/instances/available-hosts') && url.searchParams.get('planId') === '11'
    })
    await plan.click()
    await hosts
    assert.equal(await plan.getAttribute('aria-pressed'), 'true')
    assert(await next.isDisabled(), 'Purchase must stop when no hosts are available')
    await layout(purchase, commonSizes)
    await finish(purchase)

    const orders = await open('user', '/orders?type=recharge&status=pending', 'en', 'light')
    await orders.go()
    await orders.page.locator('main').waitFor()
    await layout(orders, [[320,568],[768,1024],[1366,768]])
    assert(orders.requests.some(r => r.name === '/orders' && r.query.status === 'pending' && r.query.type === 'recharge'))
    await finish(orders)
  }
  if (process.env.UI_ENTRY !== 'user') {
    const adminLogin = await open('admin-visitor', '/admin/login', 'zh-TW', 'dark')
    await adminLogin.go()
    await checkLogin(adminLogin.page)
    await checkPreferences(adminLogin.page)
    await layout(adminLogin, [[320,568],[568,320],[768,1024],[1440,900]])
    await finish(adminLogin)

    for (const path of ['/admin/operations', '/admin/statistics']) {
      const view = await open('admin', path, 'en', 'dark')
      await view.go()
      await view.page.locator('main .nimbus-metric').first().waitFor()
      await layout(view, commonSizes)
      assert(!await view.page.locator('main [role=alert]').count(), path)
      await finish(view)
    }

    const logs = await open('admin', '/admin/logs?orderNo=DEMO-123', 'en', 'light')
    await logs.go()
    await logs.page.locator('#logs-search').waitFor()
    assert.equal(await logs.page.locator('#logs-search').inputValue(), 'DEMO-123')
    await logs.page.locator('#logs-search').fill('private search')
    await logs.page.locator('#logs-search').press('Enter')
    await layout(logs, [[320,568],[768,1024],[1440,900]])
    assert(!logs.page.url().includes('private'))
    assert(logs.requests.some(r => r.name === '/logs' && r.query.search === 'DEMO-123'))
    assert((await logs.page.locator('meta[name=robots]').getAttribute('content')).includes('noindex'))
    await finish(logs)

    const withdrawals = await open('admin', '/admin/hosting/withdrawals?status=pending', 'zh-TW', 'dark')
    await withdrawals.go()
    await withdrawals.page.getByText('owner-1', { exact: true }).first().waitFor()
    await withdrawals.page.locator('main nav input[inputmode=numeric]').fill('6')
    await withdrawals.page.locator('main nav input[inputmode=numeric]').press('Enter')
    await withdrawals.page.getByText('owner-6', { exact: true }).first().waitFor()
    assert(withdrawals.requests.some(r => r.name.endsWith('/withdrawals') && r.query.status === 'pending' && r.query.page === '6'))
    await layout(withdrawals, [[320,568],[768,1024],[1280,720]])
    const review = withdrawals.page.locator('main article fieldset button').first()
    await review.click()
    const confirmation = withdrawals.page.getByRole('alertdialog')
    await confirmation.waitFor()
    assert(await confirmation.locator('button[autofocus]').evaluate(button => document.activeElement === button))
    assert(await withdrawals.page.locator('#app').evaluate(el => el.inert))
    await withdrawals.page.keyboard.press('Escape')
    await confirmation.waitFor({ state: 'hidden' })
    assert(await review.evaluate(button => document.activeElement === button))
    assert(!await withdrawals.page.locator('#app').evaluate(el => el.inert))
    await finish(withdrawals)

    const settings = await open('admin', '/admin/settings/brand', 'zh-TW', 'light')
    await settings.go()
    const page = settings.page
    const brand = page.locator('#system-config-brand-name')
    const contact = page.locator('#system-config-footer-contact-email')
    await brand.fill('Unsaved brand')
    await contact.fill('changed@example.invalid')
    await contact.locator('xpath=ancestor::*[contains(concat(" ",normalize-space(@class)," ")," card ")][1]').locator('button.btn-primary').click()
    await page.locator('main [role=status]').filter({ hasText: '1 項未儲存' }).first().waitFor()
    assert.equal(await brand.inputValue(), 'Unsaved brand')
    assert.deepEqual(settings.writes, [{ method: 'PUT', name: '/system-config', keys: ['footer_contact_email'] }])
    page.once('dialog', dialog => dialog.dismiss())
    const mailSettingsLink = page.locator('#console-side-nav a[href="/admin/settings/mail"]')
    if (!await mailSettingsLink.isVisible()) {
      await page.locator('button[aria-controls="console-side-nav"]:visible').first().click()
      await mailSettingsLink.waitFor()
    }
    await mailSettingsLink.click()
    assert.equal(await brand.inputValue(), 'Unsaved brand')
    await layout(settings, [[320,568],[767,1024],[768,1024],[1024,768],[1920,1080]])
    await finish(settings)
  }
} catch (error) {
  const last = views.at(-1)
  if (last && !last.page.isClosed()) {
    console.error(last.path, last.errors, last.requests.map(r => r.name), (await last.page.locator('body').innerText()).slice(0, 480))
  }
  throw error
} finally {
  await testBrowser.close()
}
