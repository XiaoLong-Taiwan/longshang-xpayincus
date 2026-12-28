import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { dirname, resolve } from 'node:path'
import { createRequire } from 'node:module'
import { runInNewContext } from 'node:vm'
import ts from 'typescript'
import { en, zhCN, zhTW } from '../../client/src/locales/reconciliation.js'

const __filename = fileURLToPath(import.meta.url)
const __dirname = dirname(__filename)
const root = resolve(__dirname, '..')
const repoRoot = resolve(root, '..')

const schema = readFileSync(resolve(root, 'prisma/schema.prisma'), 'utf8')
const migration = readFileSync(resolve(root, 'prisma/migrations/20260624214500_add_financial_reconciliation/migration.sql'), 'utf8')
const adminBillingRoute = readFileSync(resolve(root, 'src/routes/admin-billing.ts'), 'utf8')
const adminApi = readFileSync(resolve(repoRoot, 'client/src/api/admin.ts'), 'utf8')
const userApi = readFileSync(resolve(repoRoot, 'client/src/api/index.ts'), 'utf8')
const billingView = readFileSync(resolve(repoRoot, 'client/src/views/admin/BillingView.vue'), 'utf8')
const exportRoute = adminBillingRoute.slice(
  adminBillingRoute.indexOf("'/api/admin/billing/reconciliation/export'"),
  adminBillingRoute.indexOf('// ==================== 管理员封停/解封 ====================')
)

assert.ok(schema.includes('enum FinancialReconciliationStatus'), 'schema must define reconciliation status enum')
assert.ok(schema.includes('normal') && schema.includes('discrepancy') && schema.includes('confirmed') && schema.includes('ignored'), 'reconciliation statuses must cover lifecycle')
assert.ok(schema.includes('enum FinancialReconciliationItemType'), 'schema must define reconciliation item types')
assert.ok(schema.includes('model FinancialReconciliationRun'), 'schema must define daily reconciliation run')
assert.ok(schema.includes('model FinancialReconciliationItem'), 'schema must define reconciliation item')
assert.ok(schema.includes('@@unique([date])'), 'one reconciliation run per business date is required')
assert.ok(schema.includes('@@unique([runId, itemKey])'), 'reconciliation items must be idempotent per run')
assert.ok(schema.includes('amount          Decimal?'), 'reconciliation item amount must use Decimal')

assert.ok(migration.includes('CREATE TYPE "FinancialReconciliationStatus"'), 'migration must create status enum')
assert.ok(migration.includes('CREATE TABLE "financial_reconciliation_runs"'), 'migration must create run table')
assert.ok(migration.includes('CREATE TABLE "financial_reconciliation_items"'), 'migration must create item table')
assert.ok(migration.includes('financial_reconciliation_runs_date_key'), 'migration must enforce one run per date')
assert.ok(migration.includes('financial_reconciliation_items_run_id_item_key_key'), 'migration must enforce idempotent items')
assert.ok(migration.includes('ON DELETE CASCADE'), 'items should be removed with their run')
assert.ok(migration.includes('ON DELETE SET NULL'), 'handler/user references should preserve reconciliation history')

assert.ok(adminBillingRoute.includes("'/api/admin/billing/reconciliation'"), 'view reconciliation route missing')
assert.ok(adminBillingRoute.includes("'/api/admin/billing/reconciliation/run'"), 'run reconciliation route missing')
assert.ok(adminBillingRoute.includes("'/api/admin/billing/reconciliation/items/:id'"), 'item handling route missing')
assert.ok(adminBillingRoute.includes("'/api/admin/billing/reconciliation/export'"), 'CSV export route missing')
assert.ok(adminBillingRoute.includes('onRequest: [app.authenticate, app.requireAdmin]'), 'reconciliation admin routes must keep the admin guard')
assert.ok(adminBillingRoute.includes('canViewFinancialReconciliation'), 'read permission entrypoint missing')
assert.ok(adminBillingRoute.includes('canManageFinancialReconciliation'), 'write permission entrypoint missing')
assert.ok(adminBillingRoute.includes('FINANCE_READONLY'), 'write routes must preserve read-only finance boundary')
assert.ok(adminBillingRoute.includes('financialReconciliationRun.upsert'), 'rerun must upsert the daily run')
assert.ok(adminBillingRoute.includes('financialReconciliationItem.upsert'), 'rerun must upsert stable difference items')
assert.ok(adminBillingRoute.includes('itemKey'), 'difference detection must use stable item keys')
assert.ok(adminBillingRoute.includes("status: 'discrepancy'") && adminBillingRoute.includes('deleteMany'), 'rerun must avoid duplicate stale open differences')
assert.ok(adminBillingRoute.includes('recharge_missing_balance_log'), 'must detect completed recharge without balance log')
assert.ok(adminBillingRoute.includes('orphan_balance_log'), 'must detect balance log without business source')
assert.ok(adminBillingRoute.includes('delivered_instance_missing_billing'), 'must detect delivered paid instance without billing')
assert.ok(adminBillingRoute.includes('approved_adjustment_missing_balance_log'), 'must detect approved adjustment without balance log')
assert.ok(exportRoute.includes('maskExportIdentifier'), 'CSV export must mask sensitive identifiers')
assert.ok(exportRoute.includes('text/csv; charset=utf-8'), 'CSV export must return csv content type')
assert.ok(!exportRoute.includes('callbackData') && !exportRoute.includes('providerConfigSnapshot'), 'reconciliation export must not select raw callback or provider snapshots')
assert.ok(!exportRoute.includes('adminPassword') && !exportRoute.includes('token'), 'reconciliation export must not expose passwords or tokens')

assert.ok(adminApi.includes('FinancialReconciliationRun'), 'admin API must expose typed reconciliation run')
assert.ok(adminApi.includes('getFinancialReconciliation'), 'admin API must expose reconciliation read')
assert.ok(adminApi.includes('runFinancialReconciliation'), 'admin API must expose reconciliation run')
assert.ok(adminApi.includes('updateFinancialReconciliationItem'), 'admin API must expose item handling')
assert.ok(adminApi.includes('exportFinancialReconciliationCsv'), 'admin API must download CSV with auth')
assert.ok(adminApi.includes("responseType: 'blob'"), 'CSV download must use authenticated blob request')
assert.ok(!userApi.includes('reconciliation'), 'user API must not expose financial reconciliation')

assert.ok(billingView.includes("'reconciliation'"), 'admin billing UI must include reconciliation tab')
assert.ok(billingView.includes("t('reconciliation.title')") && zhCN.title === '日对账工作台', 'admin UI must render a localized workspace')
assert.ok(billingView.includes('runFinancialReconciliation'), 'admin UI must run reconciliation')
assert.ok(billingView.includes('saveReconciliationItem'), 'admin UI must handle difference status')
assert.ok(billingView.includes('exportFinancialReconciliation'), 'admin UI must expose CSV export')
assert.ok(billingView.includes("t('reconciliation.redaction')") && zhCN.redaction.includes('导出内容已脱敏'), 'admin UI must state export redaction boundary')
assert.ok(billingView.includes('v-else-if="reconciliationError"') && billingView.includes("t('common.retry')"))
assert.ok(billingView.includes('v-for="item in reconciliationItems"') && billingView.includes(':total="reconciliation.items.length"'))
for (const messages of [en, zhCN, zhTW]) {
  for (const category of ['statuses', 'summary', 'types', 'sources', 'exports'] as const) {
    assert.deepEqual(Object.keys(messages[category]).sort(), Object.keys(zhCN[category]).sort())
    assert.ok(Object.values(messages[category]).every(Boolean))
  }
  assert.ok(messages.redaction && messages.loadFailed && messages.runFailed && messages.saveFailed)
}

// Run the real reactive handlers against controllable requests, including a slow response for an old date.
const requireClient = createRequire(new URL('../../client/package.json', import.meta.url))
const { ref, computed } = requireClient('vue')
const state = billingView.slice(billingView.indexOf('const reconciliationDate ='), billingView.indexOf('// 操作弹窗'))
const handlers = billingView.slice(billingView.indexOf('function reconciliationItemChanged('), billingView.indexOf('async function syncRechargeRecord('))
const fixture = ts.transpile(state + '\n' + handlers + `
  ;({ load: loadFinancialReconciliation, run: runFinancialReconciliation, save: saveReconciliationItem,
      download: exportFinancialReconciliation, data: reconciliation, date: reconciliationDate,
      loading: reconciliationLoading, error: reconciliationError, drafts: reconciliationDrafts,
      page: reconciliationPage, visible: reconciliationItems })
`, { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.None })
const reads: Array<{ date?: string; resolve: (data: unknown) => void; reject: () => void }> = []
const downloads: string[] = []
const notices: string[] = []
let writes = 0
let runs = 0
let failSave = false
const runFor = (date: string) => ({
  date, status: 'discrepancy',
  items: Array.from({ length: 12 }, (_, i) => ({ id: i + 1, note: null, status: 'discrepancy' }))
})
const admin = {
  getFinancialReconciliation: ({ date }: { date?: string }) => new Promise((resolve, reject) => reads.push({ date, resolve, reject })),
  runFinancialReconciliation: async (date: string) => { runs++; return { run: runFor(date) } },
  updateFinancialReconciliationItem: async (id: number, item: object) => {
    writes++
    if (failSave) throw new Error('private diagnostic')
    return { item: { id, ...item }, runStatus: 'discrepancy' }
  },
  exportFinancialReconciliationCsv: async () => new Blob()
}
const ui = runInNewContext(fixture, {
  ref, computed, api: { admin }, t: (key: string) => key,
  toast: { error: (key: string) => notices.push(key), success: (key: string) => notices.push(key) },
  URL, document: { body: { appendChild() {} }, createElement: () => ({
    download: '', click() { downloads.push(this.download) }, remove() {}
  }) }
})
const day = '2026-12-01'
const initial = ui.load()
assert.equal(reads[0].date, undefined, 'the server selects the default business date')
reads[0].resolve({ date: day, run: runFor(day) })
await initial
assert.equal(ui.date.value, day)
assert.equal(ui.visible.value.length, 10)
ui.page.value = 2
assert.equal(ui.visible.value.length, 2)
ui.drafts.value[1].status = 'confirmed'
ui.drafts.value[2].note = 'unsubmitted'
const save = ui.save(ui.data.value.items[0])
const duplicateSave = ui.save(ui.data.value.items[0])
const changeDuringSave = ui.load('2026-12-03')
assert.equal(reads.length, 1)
await Promise.all([save, duplicateSave, changeDuringSave])
assert.equal(writes, 1, 'reject duplicate saves')
assert.equal(ui.date.value, day, 'do not change the date during a mutation')
assert.equal(ui.data.value.items[0].status, 'confirmed')
assert.equal(ui.drafts.value[2].note, 'unsubmitted', 'saving one row must preserve all other drafts')
failSave = true
await ui.save(ui.data.value.items[1])
assert.equal(ui.drafts.value[2].note, 'unsubmitted')
assert.equal(notices.at(-1), 'reconciliation.saveFailed')
await Promise.all([ui.run(), ui.run()])
assert.equal(runs, 1)
assert.equal(ui.drafts.value[2].note, 'unsubmitted')
await Promise.all([ui.download('orders'), ui.download('orders')])
assert.deepEqual(downloads, [`xpayincus-reconciliation-${day}-orders.csv`])

const slow = ui.load('2026-12-02')
assert.equal(ui.data.value, null)
const latest = ui.load('2026-12-03')
await ui.load('2026-12-03')
assert.equal(reads.length, 3)
reads[2].reject()
await latest
reads[1].resolve({ date: reads[1].date, run: runFor(reads[1].date!) })
await slow
assert.equal(ui.data.value, null, 'an old response cannot replace a failed query for a different date')
assert.equal(ui.error.value, 'loadFailed')
assert.equal(ui.loading.value, false)
const retry = ui.load()
assert.equal(reads[3].date, '2026-12-03')
reads[3].resolve({ date: reads[3].date, run: null })
await retry
assert.equal(ui.error.value, null, 'a completed empty query is distinct from a failure')
await ui.load('')
await ui.run()
assert.equal(reads.length, 4)
assert.equal(runs, 1, 'an empty date must not submit the default business date')

console.log('financial reconciliation guards passed')
