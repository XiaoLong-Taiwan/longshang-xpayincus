import assert from 'node:assert/strict'
import { mkdtemp, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import Fastify from 'fastify'

const root = await mkdtemp(join(tmpdir(), 'panel-update-routes-'))
const savedEnv = new Map([
  'DATABASE_URL', 'INCUDAL_CONTAINER_DEPLOYMENT', 'INCUDAL_APP_DIR',
  'SYSTEM_UPDATE_RELEASE_REPOSITORY', 'SYSTEM_UPDATE_ALLOWED_ADMIN_IDS'
].map(key => [key, process.env[key]]))
const originalFetch = globalThis.fetch
const globalPrisma = globalThis as unknown as { prisma: unknown }
const oldPrisma = globalPrisma.prisma
const tasks = Array.from({ length: 38 }, (_, index) => ({
  id: 38 - index,
  startedByUserId: 3, createdAt: new Date(), updatedAt: new Date(),
  targetVersion: 'v1.0.12', fromVersion: 'v1.0.11',
  status: index === 0 ? 'running' : 'success'
}))
const app = Fastify()
let managed = false
let releaseFailure = false
try {
  Object.assign(process.env, {
    DATABASE_URL: 'postgresql://fixture:fixture@127.0.0.1:1/fixture',
    INCUDAL_CONTAINER_DEPLOYMENT: 'true', INCUDAL_APP_DIR: root,
    SYSTEM_UPDATE_RELEASE_REPOSITORY: 'fixture/panel', SYSTEM_UPDATE_ALLOWED_ADMIN_IDS: '3'
  })
  await writeFile(join(root, 'version.json'), JSON.stringify({ version: 'v1.0.11' }))
  globalThis.fetch = (async () => releaseFailure
    ? new Response(null, { status: 503 })
    : Response.json([{ tag_name: 'v1.0.12' }])) as typeof fetch
  globalPrisma.prisma = {
    systemConfig: { findUnique: async () => null },
    systemUpdateTask: {
      count: async () => tasks.length,
      findFirst: async () => ({ id: tasks[0].id }),
      findMany: async ({ skip, take }: { skip: number, take: number }) => tasks.slice(skip, skip + take),
      findUnique: async () => tasks[0]
    },
    log: { create: async () => ({}) },
    $disconnect: async () => {}
  }
  const { default: routes } = await import('../src/routes/system-update.js')
  app.decorate('authenticateAdmin', async request => {
    request.user = { id: managed ? 3 : 4, username: 'manager', role: 'admin' } as typeof request.user
  })
  await app.register(routes)

  const latest = (await app.inject('/check')).json()
  assert.equal(latest.updateMode, 'compose')
  assert.equal(latest.repositoryAvailable, false)
  assert.equal(latest.canManageUpdates, false)
  assert.equal(latest.releaseStatus, 'newer')
  assert.equal(latest.latest.version, 'v1.0.12')
  assert.match(latest.repositoryError, /bash panel\.sh update/)
  releaseFailure = true
  const failed = (await app.inject('/check')).json()
  assert.equal(failed.releaseStatus, 'failed')
  assert.equal(failed.updateMode, 'compose')

  const first = (await app.inject('/tasks')).json()
  assert.equal(first.tasks.length, 30)
  assert.equal(first.canManageUpdates, false)
  assert.equal(first.containerDeployment, true)
  assert.equal((await app.inject('/tasks/38/logs')).statusCode, 403)
  assert.equal((await app.inject('/tasks?pageSize=101')).statusCode, 400)
  assert.equal((await app.inject('/tasks?page=0')).statusCode, 400)
  managed = true
  const page = (await app.inject('/tasks?page=6&pageSize=7')).json()
  assert.equal(page.total, 38)
  assert.equal(page.canManageUpdates, true)
  assert.equal(page.activeTaskId, 38)
  assert.deepEqual(page.tasks.map((task: { id: number }) => task.id), [3, 2, 1])
  assert.equal((await app.inject('/tasks/38/logs')).statusCode, 200)
  for (const url of ['/start', '/tasks/38/rollback']) {
    const response = await app.inject({ method: 'POST', url, payload: { targetVersion: 'v1.0.12' } })
    assert.equal(response.statusCode, 409)
    assert.equal(response.json().code, 'CONTAINER_OTA_UNSUPPORTED')
  }
  console.log('Panel checks, Compose policy, task pagination and update log access passed')
} finally {
  await app.close()
  const { closePrismaDatabase } = await import('../src/db/prisma.js')
  await closePrismaDatabase()
  globalThis.fetch = originalFetch
  globalPrisma.prisma = oldPrisma
  for (const [key, value] of savedEnv) {
    if (value === undefined) delete process.env[key]
    else process.env[key] = value
  }
  await rm(root, { recursive: true, force: true })
}
