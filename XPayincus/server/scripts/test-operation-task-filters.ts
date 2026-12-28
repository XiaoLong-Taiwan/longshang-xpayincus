// Run with the CI PostgreSQL service. All fixtures are connection-local and rolled back.
import assert from 'node:assert/strict'
import Fastify from 'fastify'
import { Client } from 'pg'
import type { Prisma } from '@prisma/client'

if (!process.env.DATABASE_URL) throw new Error('An isolated test database is required')
const db = new Client({ connectionString: process.env.DATABASE_URL })
await db.connect()
const app = Fastify()
try {
  await db.query(`
    BEGIN;
    SET LOCAL search_path = pg_temp;
    CREATE TEMP TABLE instances (id int, user_id int, name text, status text, created_at timestamp DEFAULT now(), updated_at timestamp DEFAULT now());
    CREATE TEMP TABLE instance_tasks (
      id int, instance_id int, user_id int, task_type text, status text, new_instance_id int,
      progress text, error text, created_at timestamp DEFAULT now(), started_at timestamp, finished_at timestamp
    );
    CREATE TEMP TABLE restore_tasks (LIKE instance_tasks INCLUDING DEFAULTS);
    CREATE TEMP TABLE provisioning_jobs (
      id int, instance_id int, status text, phase text, error text, error_code text, error_detail text,
      error_request_id text, error_retryable boolean, created_at timestamp DEFAULT now(), updated_at timestamp DEFAULT now()
    );
    INSERT INTO instances (id, user_id, name, status) VALUES
      (1,1,'Alpha','running'),(2,2,'Private','running'),(3,1,'New','creating'),(4,1,'Pending','creating');
    INSERT INTO instance_tasks (id,instance_id,user_id,task_type,status) VALUES
      (1,1,1,'restart','COMPLETED'),(2,2,2,'stop','FAILED'),(3,2,1,'start','COMPLETED'),(4,1,2,'start','COMPLETED');
    INSERT INTO restore_tasks (id,instance_id,user_id,status) VALUES (5,1,1,'FAILED');
    INSERT INTO provisioning_jobs (id,instance_id,status,error_request_id) VALUES
      (6,3,'review_required','req-123'),(7,2,'review_required','req-private');
  `)
  const tx = {
    $queryRaw: async (sql: Prisma.Sql) => (await db.query(sql.text, sql.values)).rows,
    provisioningJob: {
      findMany: async ({ where }: { where: { instanceId: { in: number[] } } }) =>
        (await db.query('SELECT instance_id AS "instanceId", status FROM provisioning_jobs WHERE instance_id = ANY($1)', [where.instanceId.in])).rows
    }
  }
  Object.assign(globalThis, { prisma: { $transaction: (run: (connection: typeof tx) => unknown) => run(tx) } })
  const { default: routes } = await import('../src/routes/operations.js')
  app.decorate('authenticate', async (request, reply) => {
    const account = request.headers['x-test-user']
    if (!account) return reply.code(401).send({})
    Object.assign(request, { user: { id: 1, role: account } })
  })
  app.decorate('authenticateUser', async (_request, reply) => reply.code(403).send({}))
  await app.register(routes)
  const query = async (params = '', role = 'user', code = 200) => {
    const result = await app.inject({ method: 'GET', url: '/tasks?' + params, headers: { 'x-test-user': role } })
    assert.equal(result.statusCode, code, result.body)
    return result.json()
  }
  await query('', '', 401)
  await query('source=other', 'user', 400)
  await query('status=failed', 'user', 400)
  await query('search=%00', 'user', 400)
  assert.equal((await query()).total, 4)
  assert.equal((await query('search=private')).total, 0)
  assert.equal((await query('search=ALPHA')).total, 2)
  assert.equal((await query('search=1')).total, 2)
  assert.equal((await query('search=%25')).total, 0)
  assert.equal((await query('source=instance-create')).items[0].instanceId, 4)
  assert.equal((await query('kind=restart&status=COMPLETED')).items[0].id, 'instance-task:1')
  assert.equal((await query('search=restore-task%3A5')).items[0].kind, 'restore')
  const review = await query('status=REVIEW_REQUIRED&source=provisioning-job&search=req-123')
  assert.equal(review.total, 1)
  assert.equal(review.items[0].canRetry, false)
  assert.equal(review.items[0].status, 'REVIEW_REQUIRED')
  assert.equal((await query('status=FAILED')).total, 1)
  const all = await query('status=REVIEW_REQUIRED&pageSize=1', 'admin')
  assert.equal(all.total, 2)
  assert.equal(all.items[0].canRetry, true)
  const next = await query('status=REVIEW_REQUIRED&pageSize=1&page=2', 'admin')
  assert.notEqual(next.items[0].id, all.items[0].id)
  assert.deepEqual(await query('status=REVIEW_REQUIRED&pageSize=1&page=3', 'admin'), { items: [], total: 2 })
  console.log('Scoped task filtering, review state, pagination and source lookup passed')
} finally {
  await app.close()
  await db.query('ROLLBACK')
  await db.end()
}
