import assert from 'node:assert/strict'
import Fastify from 'fastify'
import jwt from '@fastify/jwt'
import rateLimit from '@fastify/rate-limit'
import { giftCardExpiryIso } from '../../client/src/utils/giftCardExpiry.js'

const savedEnvironment = {
  NODE_ENV: process.env.NODE_ENV,
  DATABASE_URL: process.env.DATABASE_URL,
  XPAYINCUS_GIFT_CARD_ADMIN_IDS: process.env.XPAYINCUS_GIFT_CARD_ADMIN_IDS
}
process.env.NODE_ENV = 'production'
process.env.DATABASE_URL = 'postgresql://fixture:fixture@127.0.0.1:1/fixture'
delete process.env.XPAYINCUS_GIFT_CARD_ADMIN_IDS

let databaseAllowlist: string | null = null
const createdCards: Array<Record<string, unknown>> = []
const logs: Array<Record<string, unknown>> = []
function createCard(data: Record<string, unknown>) {
  const card = { ...data, id: createdCards.length + 1, status: 'active', createdAt: new Date() }
  createdCards.push(card)
  return card
}

const fixture = {
  systemConfig: { findUnique: async () => ({ value: databaseAllowlist }) },
  giftCard: {
    create: async ({ data }: { data: Record<string, unknown> }) => createCard(data),
    createManyAndReturn: async ({ data }: { data: Record<string, unknown>[] }) => data.map(createCard).reverse()
  },
  log: { create: async ({ data }: { data: Record<string, unknown> }) => { logs.push(data) } },
  $transaction: async (operation: (tx: unknown) => Promise<unknown>) => operation(fixture),
  $disconnect: async () => {}
}
const globalPrisma = globalThis as unknown as { prisma: unknown }
const previousPrisma = globalPrisma.prisma
globalPrisma.prisma = fixture

const { default: giftCardsRoutes } = await import('../src/routes/gift-cards.js')
const { invalidateAllConfigCache } = await import('../src/lib/config-cache.js')
const { closePrismaDatabase } = await import('../src/db/prisma.js')

async function createApp() {
  const app = Fastify()
  await app.register(jwt, { secret: 'gift-card-route-regression-test-secret' })
  await app.register(rateLimit, { global: false })
  app.decorate('authenticate', async (request, reply) => {
    try {
      await request.jwtVerify()
    } catch {
      return reply.code(401).send({ code: 'UNAUTHORIZED' })
    }
  })
  app.decorate('requireAdmin', async (request, reply) => {
    if (request.user.role !== 'admin') {
      return reply.code(403).send({ code: 'ADMIN_REQUIRED' })
    }
  })
  await app.register(giftCardsRoutes, { prefix: '/api/gift-cards' })
  await app.ready()
  return app
}

const app = await createApp()
const adminToken = app.jwt.sign({ id: 7, role: 'admin', twoFactorEnabled: false })
const userToken = app.jwt.sign({ id: 8, role: 'user', twoFactorEnabled: true })
const headers = { authorization: `Bearer ${adminToken}` }
const generateUrl = '/api/gift-cards/admin/generate'
const batchUrl = '/api/gift-cards/admin/batch'

try {
  for (const url of [generateUrl, batchUrl]) {
    const payload = { faceValue: 10, count: 2 }
    assert.equal((await app.inject({ method: 'POST', url, payload })).statusCode, 401)
    assert.equal((await app.inject({
      method: 'POST', url, payload, headers: { authorization: `Bearer ${userToken}` }
    })).statusCode, 403)
    const response = await app.inject({ method: 'POST', url, payload, headers })
    assert.equal(response.statusCode, 201, response.body)
    const cards = url === generateUrl ? [response.json().giftCard] : response.json().codes
    assert.equal(cards.length, url === generateUrl ? 1 : 2)
    for (const card of cards) {
      assert.match(card.code, /^gc-[A-Za-z0-9_-]{24}$/)
      assert.equal(card.faceValue, 10)
      assert.equal(card.balanceValue, 10)
    }
  }
  assert.ok(createdCards.every(card => card.createdById === 7 && card.ownerId === null))
  assert.equal(logs.length, 2)

  process.env.XPAYINCUS_GIFT_CARD_ADMIN_IDS = '9'
  for (const url of [generateUrl, batchUrl]) {
    assert.equal((await app.inject({
      method: 'POST', url, payload: { faceValue: 10, count: 2 }, headers
    })).statusCode, 403)
  }
  databaseAllowlist = '7'
  invalidateAllConfigCache()
  assert.equal((await app.inject({
    method: 'POST', url: generateUrl, payload: { faceValue: 10 }, headers
  })).statusCode, 201)
  databaseAllowlist = 'invalid'
  delete process.env.XPAYINCUS_GIFT_CARD_ADMIN_IDS
  invalidateAllConfigCache()
  assert.equal((await app.inject({
    method: 'POST', url: generateUrl, payload: { faceValue: 10 }, headers
  })).statusCode, 403)

  databaseAllowlist = ' '
  process.env.XPAYINCUS_GIFT_CARD_ADMIN_IDS = ' '
  invalidateAllConfigCache()
  const cardsBeforeValidation = createdCards.length
  for (const [url, payload] of [
    [generateUrl, { faceValue: 0 }],
    [generateUrl, { faceValue: 10, balanceValue: 11 }],
    [batchUrl, { faceValue: 10001, count: 1 }],
    [batchUrl, { faceValue: 1, count: 501 }],
    [batchUrl, { faceValue: 10000, count: 11 }]
  ] as const) {
    const response = await app.inject({ method: 'POST', url, payload, headers })
    assert.equal(response.statusCode, 400, response.body)
  }
  assert.equal(createdCards.length, cardsBeforeValidation)

  const previousTZ = process.env.TZ
  const expiryApp = await createApp()
  try {
    process.env.TZ = 'Asia/Taipei'
    const expiresAt = giftCardExpiryIso('2031-08-23T13:45')
    assert.equal(expiresAt, '2031-08-23T05:45:00.000Z')
    assert.equal(giftCardExpiryIso(''), null)
    assert.equal(giftCardExpiryIso('2031-02-29T13:45'), undefined)
    process.env.TZ = 'America/New_York'
    assert.equal(giftCardExpiryIso('2031-03-09T02:30'), undefined)
    process.env.TZ = 'UTC'
    for (const url of [generateUrl, batchUrl]) {
      for (const value of [expiresAt, '2031-08-23T13:45:00+08:00']) {
        const before = createdCards.length
        const response = await expiryApp.inject({
          method: 'POST', url, headers, payload: { faceValue: 1, count: 2, expiresAt: value }
        })
        assert.equal(response.statusCode, 201, response.body)
        const result = createdCards.slice(before)
        assert.equal(result.length, url === generateUrl ? 1 : 2)
        assert.ok(result.every(card => (card.expiresAt as Date).toISOString() === expiresAt))
      }
      for (const value of ['2031-08-23T13:45', '2031-02-29T00:00:00Z', 'X'.repeat(65)]) {
        const response = await expiryApp.inject({
          method: 'POST', url, headers, payload: { faceValue: 1, count: 2, expiresAt: value }
        })
        assert.equal(response.statusCode, 400, response.body)
      }
    }
  } finally {
    if (previousTZ === undefined) delete process.env.TZ
    else process.env.TZ = previousTZ
    await expiryApp.close()
  }

  const limitedApp = await createApp()
  try {
    for (const [url, max] of [[generateUrl, 30], [batchUrl, 5]] as const) {
      for (let index = 0; index < max; index++) {
        assert.equal((await limitedApp.inject({
          method: 'POST', url, payload: { faceValue: 1, count: 1 }, headers
        })).statusCode, 201)
      }
      assert.equal((await limitedApp.inject({
        method: 'POST', url, payload: { faceValue: 1, count: 1 }, headers
      })).statusCode, 429)
    }
  } finally {
    await limitedApp.close()
  }
  console.log('gift card admin route tests passed with production defaults, no 2FA, optional allowlists, validation and rate limits')
} finally {
  await app.close()
  await closePrismaDatabase()
  globalPrisma.prisma = previousPrisma
  invalidateAllConfigCache()
  for (const [key, value] of Object.entries(savedEnvironment)) {
    if (value === undefined) delete process.env[key]
    else process.env[key] = value
  }
}
