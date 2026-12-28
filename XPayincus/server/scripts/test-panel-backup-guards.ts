import assert from 'node:assert/strict'
import { mkdtempSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { tmpdir } from 'node:os'
import { spawnSync } from 'node:child_process'
import { createDecipheriv, randomBytes, scryptSync } from 'node:crypto'
import { gunzipSync } from 'node:zlib'
import { createRequire } from 'node:module'
import { runInNewContext } from 'node:vm'
import ts from 'typescript'
import { en, zhTW, zhCN } from '../../client/src/locales/panelBackup.js'
import { buildPanelBackupTarArgs } from '../src/services/panel-backup.js'

const service = readFileSync(resolve(process.cwd(), 'src/services/panel-backup.ts'), 'utf8')
const routes = readFileSync(resolve(process.cwd(), 'src/routes/admin-panel-backups.ts'), 'utf8')
const compose = readFileSync(resolve(process.cwd(), '../deploy/compose/compose.yaml'), 'utf8')
const page = readFileSync(resolve(process.cwd(), '../client/src/views/admin/PanelBackupsView.vue'), 'utf8')
const entrypoint = readFileSync(resolve(process.cwd(), '../deploy/compose/api-entrypoint.sh'), 'utf8')
const dockerfile = readFileSync(resolve(process.cwd(), '../deploy/compose/Dockerfile'), 'utf8')

assert.ok(service.includes("createCipheriv('aes-256-gcm'") && service.includes('scrypt-32768-8-1'))
assert.ok(service.includes('mode: 0o600') && service.includes('chmod(BACKUP_DIRECTORY, 0o700)'))
assert.ok(service.includes('RETENTION_COUNT = 7') && service.includes('activeBackup'))
assert.ok(service.includes("'--format=custom'") && service.includes('finally') && service.includes('database.dump'))
assert.ok(service.includes('createGzip()') && service.includes('pipeline(tarStream, createGzip(), cipher, output'))
assert.ok(service.includes("'--no-owner'") && service.includes("'--no-acl'"))
assert.ok(service.includes("'postgres_password', 'jwt_secret', 'cookie_secret', 'encryption_key', 'admin_password'"))
assert.ok(service.includes("'/opt/incudal/server/certs'"))
assert.ok(routes.includes('app.requireAdmin') && routes.includes("claimOperationVerificationRequirement(user.id, 'backup_panel')"))
assert.ok(routes.includes("'Cache-Control', 'no-store, private'") && routes.includes('expiresIn: 60'))
assert.ok(compose.includes('source: ./.env') && compose.includes('target: /deployment/.env') && compose.includes('read_only: true'))
assert.ok(compose.includes('./backups:/opt/incudal/backups') && !compose.includes('/var/run/docker.sock'))
assert.ok(page.includes('operation-type="backup_panel"') && page.includes('passphraseConfirm') && page.includes("t('panelBackup.description')"))
assert.ok(zhTW.description.includes('不包含 Incus VM'))
for (const messages of [en, zhTW, zhCN]) {
  assert.ok(messages.description.includes('Incus VM') && messages.retention.includes('60'))
  assert.ok(messages.loadFailed && messages.statuses.failed && messages.statuses.running && messages.statuses.success)
  assert.ok(messages.preparation.includes('python3-cryptography') && messages.preparation.includes('PostgreSQL 16'))
}
assert.ok(page.includes('v-dialog-focus') && page.includes('@keydown.esc') && page.includes('@submit.prevent="createBackup"'))
assert.ok(page.includes('xpb.py.sha256') && page.includes('PANEL_BACKUP.md') && page.includes('releases/download/${releaseTag}'))
for (const action of ['verify', 'rehearse', 'extract']) assert.ok(page.includes(`python3 xpb.py ${action} backup.xpb`))
assert.ok(!service.includes('docker.sock') && !service.includes('data/postgres'))
assert.ok(entrypoint.includes('/opt/incudal/backups /run/incudal-backup /run/incudal-backup/secrets'))
assert.ok(entrypoint.includes('install -m 600 -o node -g node "/run/secrets/$secret_name" "/run/incudal-backup/secrets/$secret_name"'))
assert.ok(entrypoint.includes('install -m 600 -o node -g node /deployment/.env /run/incudal-backup/.env'))
assert.ok(dockerfile.includes('postgresql-client-16') && dockerfile.includes('signed-by=') && dockerfile.includes('pg_dump --version'))

const temporary = mkdtempSync(join(tmpdir(), 'panel-backup-tar-'))
const deployment = process.env.INCUDAL_CONTAINER_DEPLOYMENT
const secretsDirectory = process.env.PANEL_SECRETS_DIRECTORY
try {
  process.env.INCUDAL_CONTAINER_DEPLOYMENT = 'false'
  process.env.PANEL_SECRETS_DIRECTORY = join(temporary, 'secrets')
  mkdirSync(process.env.PANEL_SECRETS_DIRECTORY)
  mkdirSync(join(temporary, 'certs'))
  const dumpName = '.panel-backup-20261108T000000Z-123456abcdef.dump'
  writeFileSync(join(temporary, dumpName), 'database fixture')
  const secrets = ['postgres_password', 'jwt_secret', 'cookie_secret', 'encryption_key', 'admin_password']
  for (const name of secrets) writeFileSync(join(temporary, 'secrets', name), `fixture ${name}`)
  writeFileSync(join(temporary, '.env'), 'fixture environment')
  writeFileSync(join(temporary, 'certs', 'client.key'), 'fixture key')
  writeFileSync(join(temporary, 'certs', 'jwt_secret'), 'fixture cert with secret name')
  const args = buildPanelBackupTarArgs(temporary, dumpName)
  args.push('-C', temporary, '.env', 'certs/client.key', 'certs/jwt_secret')
  const tar = process.env.BACKUP_TEST_TAR || 'tar'
  const archive = spawnSync(tar, args, { maxBuffer: 1024 * 1024 })
  assert.equal(archive.status, 0, archive.stderr.toString())
  const listing = spawnSync(tar, ['-tf', '-'], { input: archive.stdout, encoding: 'utf8' })
  assert.equal(listing.status, 0, listing.stderr)
  assert.deepEqual(listing.stdout.trim().split(/\r?\n/), ['database.dump', ...secrets.map(name => `secrets/${name}`), '.env', 'certs/client.key', 'certs/jwt_secret'])
  for (const [name, content] of [['database.dump', 'database fixture'], ['.env', 'fixture environment'], ['certs/client.key', 'fixture key'], ...secrets.map(name => [`secrets/${name}`, `fixture ${name}`])]) {
    const extracted = spawnSync(tar, ['-xOf', '-', name!], { input: archive.stdout, encoding: 'utf8' })
    assert.equal(extracted.status, 0, extracted.stderr)
    assert.equal(extracted.stdout, content)
  }

  // A tiny tar can finish before asynchronous key derivation. Verify a real
  // producer round-trip, with pg_dump replaced by a deterministic local fixture.
  const smallDump = 'PGDMP-small-panel-fixture'
  writeFileSync(join(temporary, 'pg_dump'), `#!/bin/sh\nprintf %s '${smallDump}'\n`, { mode: 0o700 })
  const output = join(temporary, 'backups')
  const passphrase = randomBytes(24).toString('hex')
  const produced = spawnSync(process.execPath, ['--import', 'tsx', '--input-type=module', '-e', `
    import { readFileSync } from 'node:fs'
    import { setTimeout } from 'node:timers/promises'
    import { startPanelBackup, getPanelBackupTask } from './src/services/panel-backup.ts'
    startPanelBackup(readFileSync(0, 'utf8'))
    while (getPanelBackupTask().status === 'running') await setTimeout(20)
    if (getPanelBackupTask().status !== 'success') process.exitCode = 1
  `], {
    input: passphrase,
    timeout: 90000,
    env: {
      ...process.env, PATH: `${temporary}:${process.env.PATH}`, PANEL_BACKUP_DIRECTORY: output,
      DATABASE_URL: 'postgresql://fixture@unused.invalid:1/backup_test'
    }
  })
  assert.equal(produced.status, 0, produced.stderr.toString())
  const published = readdirSync(output)
  assert.equal(published.length, 1, 'remove temporary dump and partial files')
  assert.match(published[0]!, /\.xpb$/)
  const data = readFileSync(join(output, published[0]!))
  assert.equal(data.subarray(0, 4).toString(), 'XPB1')
  const offset = 8 + data.readUInt32BE(4)
  const header = JSON.parse(data.subarray(8, offset).toString())
  const key = scryptSync(passphrase, Buffer.from(header.salt, 'base64'), 32, { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 })
  const decrypt = createDecipheriv('aes-256-gcm', key, Buffer.from(header.iv, 'base64'))
  decrypt.setAAD(Buffer.from('xpayincus-panel-backup-v1'))
  decrypt.setAuthTag(data.subarray(-16))
  const decrypted = Buffer.concat([decrypt.update(data.subarray(offset, -16)), decrypt.final()])
  const restored = spawnSync(tar, ['-xOf', '-', 'database.dump'], { input: gunzipSync(decrypted), encoding: 'utf8' })
  assert.equal(restored.status, 0, restored.stderr)
  assert.equal(restored.stdout, smallDump, 'the encrypted backup must include the full custom dump')
} finally {
  rmSync(temporary, { recursive: true, force: true })
  if (deployment === undefined) delete process.env.INCUDAL_CONTAINER_DEPLOYMENT
  else process.env.INCUDAL_CONTAINER_DEPLOYMENT = deployment
  if (secretsDirectory === undefined) delete process.env.PANEL_SECRETS_DIRECTORY
  else process.env.PANEL_SECRETS_DIRECTORY = secretsDirectory
}

// Exercise the actual Vue handlers with manually completed requests. A poll issued
// before the create request must never replace a newer task or restart its timer.
const requireClient = createRequire(new URL('../../client/package.json', import.meta.url))
const { computed, ref } = requireClient('vue')
const setup = page.split('<script setup lang="ts">')[1]!.split('</script>')[0]!.replace(/^import .*$/gm, '')
const fixture = ts.transpile(setup + `
  ;({ refresh, startCreate, onVerified, createBackup, clearPassphrase, downloadBackup, taskStatus,
      passphrase, passphraseConfirm, showVerification, showPassphrase, loadError, backups, canStart })
`, { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.None })
const requests: Array<{ resolve: (data: unknown) => void; reject: () => void }> = []
const archive = { id: '20261201T000000Z-012345abcdef', status: 'success', createdAt: new Date().toISOString(), size: 128 }
const timers = new Set<number>()
let nextTimer = 1
let unmount: () => void
let creates = 0
let tokens = 0
const password = randomBytes(24).toString('hex')
const ticket = randomBytes(32).toString('base64url')
const files: string[] = []
const notices: string[] = []
const panelBackups = {
  list: () => new Promise((resolve, reject) => requests.push({ resolve, reject })),
  create: async (value: string) => { assert.equal(value, password); creates++ },
  createDownloadToken: async (id: string) => { assert.equal(id, archive.id); tokens++; return { token: ticket } },
  download: async (token: string) => { assert.equal(token, ticket); return new Blob() }
}
const ui = runInNewContext(fixture, {
  computed, ref, api: { admin: { panelBackups } }, clientPackage: requireClient('./package.json'),
  useI18n: () => ({ t: (key: string) => key }), onMounted() {}, onUnmounted(cb: () => void) { unmount = cb },
  useToast: () => ({ success: (key: string) => notices.push(key), error: (key: string) => notices.push(key) }),
  window: {
    setTimeout() { timers.add(nextTimer); return nextTimer++ },
    clearTimeout(id: number) { timers.delete(id) }
  },
  URL, document: { body: { appendChild() {} }, createElement: () => ({
    download: '', click() { files.push(this.download) }, remove() {}
  }) }
})
const initial = ui.refresh()
await ui.refresh()
assert.equal(requests.length, 1)
requests[0].resolve({ backups: [], task: { status: 'idle' } })
await initial
assert.equal(timers.size, 1)
const oldPoll = ui.refresh()
ui.passphrase.value = password
ui.passphraseConfirm.value = password
await ui.createBackup()
assert.equal(creates, 0, 'passphrase alone cannot bypass verification')
ui.startCreate()
assert.equal(ui.showVerification.value, true)
ui.onVerified()
ui.passphraseConfirm.value = 'mismatch'
await ui.createBackup()
assert.equal(creates, 0)
ui.passphraseConfirm.value = password
await Promise.all([ui.createBackup(), ui.createBackup()])
assert.equal(creates, 1)
assert.equal(ui.passphrase.value, '')
assert.equal(ui.passphraseConfirm.value, '')
assert.equal(ui.showPassphrase.value, false)
requests[1].resolve({ backups: [], task: { status: 'idle' } })
await oldPoll
assert.equal(ui.taskStatus.value, 'running')
assert.equal(ui.canStart.value, false)
assert.equal(timers.size, 0, 'superseded response must not restart polling')
requests[2].resolve({ backups: [], task: { status: 'success', backup: archive } })
await new Promise(resolve => setImmediate(resolve))
assert.equal(ui.taskStatus.value, 'success')
assert.equal(ui.backups.value[0].id, archive.id)
await Promise.all([ui.downloadBackup(archive), ui.downloadBackup(archive)])
assert.equal(tokens, 1)
assert.deepEqual(files, [`panel-backup-${archive.id}.xpb`])
const failed = ui.refresh()
requests[3].reject()
await failed
assert.ok(ui.loadError.value && !ui.canStart.value)
assert.equal(ui.backups.value[0].id, archive.id, 'retain the last known list after a failed refresh')
const retry = ui.refresh()
requests[4].resolve({ backups: [archive], task: { status: 'success' } })
await retry
assert.equal(ui.loadError.value, false)
ui.startCreate()
ui.onVerified()
ui.passphrase.value = password
ui.clearPassphrase()
assert.equal(ui.passphrase.value, '')
assert.equal(ui.showPassphrase.value, false)
const pending = ui.refresh()
unmount!()
requests[5].resolve({ backups: [], task: { status: 'failed' } })
await pending
assert.equal(timers.size, 0)
assert.equal(ui.taskStatus.value, 'success')
assert.ok(notices.every(key => key.startsWith('panelBackup.')))

console.log('panel backup guard tests passed')
