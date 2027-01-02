import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
const read = (path: string) => readFileSync(resolve(root, path), 'utf8').replace(/\r\n/g, '\n')

const panel = read('deploy/compose/panel.sh')
const downloader = read('deploy/compose/download.sh')
const reset = read('server/scripts/reset-admin-password.ts')

assert.ok(panel.includes('admin-rescue') && panel.includes('rescue-admin'), 'panel.sh must expose a rescue command and compatibility alias')
assert.ok(panel.includes("exec 8<>/dev/tty") && panel.includes('RECOVER-ADMIN'), 'rescue must require a controlling terminal and explicit confirmation')
assert.ok(panel.includes('read -r -s password') && panel.includes('read -r -s confirmation'), 'rescue passwords must be read without terminal echo')
assert.ok(panel.includes('RESET_ADMIN_DISABLE_2FA=1') && panel.includes('RESET_ADMIN_REQUIRE_EXISTING=1') && panel.includes('RESET_ADMIN_REQUIRE_ADMIN_ROLE=1'), 'rescue must target an existing admin and disable 2FA through the reset script')
assert.ok(panel.includes('RESET_ADMIN_USERNAME') && panel.includes('RESET_ADMIN_PRESERVE_EMAIL=1'), 'rescue must target an existing account and preserve its email')
assert.ok(panel.includes('RESET_ADMIN_PASSWORD_STDIN=1') && panel.includes('printf \'%s\\n\' "$password" |'), 'password must be sent through stdin instead of argv')
assert.ok(!panel.includes('-e RESET_ADMIN_PASSWORD=') && !panel.includes('RESET_ADMIN_PASSWORD="$password"'), 'password must not be placed in docker exec arguments')
assert.ok(panel.includes('api sh -eu -c') && panel.includes('gosu node node --import tsx scripts/reset-admin-password.ts'), 'rescue must work with the published API image')
assert.ok(panel.includes('grep -Fq RESET_ADMIN_PASSWORD_STDIN scripts/reset-admin-password.ts') && panel.includes('grep -Fq RESET_ADMIN_REQUIRE_ADMIN_ROLE scripts/reset-admin-password.ts'), 'rescue must reject an API image without the guarded script')
assert.ok(panel.includes('cat /run/secrets/postgres_password') && panel.includes('cat /run/secrets/jwt_secret') && panel.includes('cat /run/secrets/cookie_secret') && panel.includes('cat /run/secrets/encryption_key'), 'rescue must load runtime secrets inside the API container')
assert.ok(panel.includes('export DATABASE_URL=') && panel.includes('export JWT_SECRET=') && panel.includes('ENCRYPTION_KEY='), 'rescue must configure runtime database and signing secrets')

assert.ok(downloader.includes('[11] 管理員救援') && downloader.includes('bash "$directory/panel.sh" admin-rescue'), 'dashboard menu must expose the rescue action')

assert.ok(reset.includes("import { readFileSync } from 'node:fs'") && reset.includes('RESET_ADMIN_PASSWORD_STDIN'), 'reset script must support stdin password input')
assert.ok(reset.includes('RESET_ADMIN_REQUIRE_EXISTING') && reset.includes('RESET_ADMIN_REQUIRE_ADMIN_ROLE') && reset.includes('RESET_ADMIN_PRESERVE_EMAIL'), 'reset script must support safe existing-admin rescue options')
assert.ok(reset.includes('existing.role !== \'admin\''), 'reset script must reject non-admin accounts in rescue mode')
assert.ok(reset.includes('RESET_ADMIN_DISABLE_2FA') && reset.includes('revokeAllUserRefreshTokens(userId)') && reset.includes('invalidateUserAccessTokens(userId)'), 'rescue must disable 2FA and revoke sessions')
assert.ok(!reset.includes('console.log(password)'), 'reset script must never print plaintext passwords')

console.log('admin rescue guards passed')
