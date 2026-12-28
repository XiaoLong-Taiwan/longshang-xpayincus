import { Prisma, type BillingRecordType, type PrismaClient, type RechargeStatus } from '@prisma/client'
import { PassThrough } from 'node:stream'
import { pipeline } from 'node:stream/promises'

interface UserOrderFilters {
  userId: number
  type?: 'recharge' | 'instance_billing'
  status?: RechargeStatus | BillingRecordType
  keyword?: string
  instanceQuery?: string
  createdFrom?: Date
  createdTo?: Date
}

export interface UserOrderKey {
  sourceType: 'recharge' | 'instance_billing'
  sourceId: number
}

interface OrderExportRow extends UserOrderKey {
  orderNo: string
  rawStatus: string
  amount: string
  instanceName: string | null
  createdAt: Date
}

// Both the page and export read this projection. Never join administrator cases,
// approval records or payment configuration into the customer-facing result.
export function userOrderQuery(filters: UserOrderFilters): Prisma.Sql {
  const { userId, type, status, keyword, instanceQuery, createdFrom, createdTo } = filters
  // Prisma stores DateTime as UTC timestamp without time zone.
  const dateFilter = Prisma.sql`
    ${createdFrom ? Prisma.sql`AND o.created_at >= ${createdFrom.toISOString()}::timestamp` : Prisma.empty}
    ${createdTo ? Prisma.sql`AND o.created_at <= ${createdTo.toISOString()}::timestamp` : Prisma.empty}
  `
  const rechargeFilter = Prisma.sql`
    ${type === 'instance_billing' || instanceQuery ? Prisma.sql`AND FALSE` : Prisma.empty}
    ${status ? Prisma.sql`AND o.status::text = ${status}` : Prisma.empty}
    ${keyword ? Prisma.sql`AND (strpos(lower(o.order_no), lower(${keyword})) > 0
      OR strpos(lower(o.trade_no), lower(${keyword})) > 0)` : Prisma.empty}
  `
  // Across all types, billing refunds count as refunded, other bills as completed.
  const billingStatus = status === 'completed' ? Prisma.sql`AND o.type::text <> 'refund'`
    : status ? Prisma.sql`AND o.type::text = ${status === 'refunded' ? 'refund' : status}` : Prisma.empty
  const billingFilter = Prisma.sql`
    ${type === 'recharge' ? Prisma.sql`AND FALSE` : Prisma.empty}
    ${billingStatus}
    ${keyword ? Prisma.sql`AND (strpos('bill-' || o.id::text, lower(${keyword})) > 0
      OR strpos(lower(o.remark), lower(${keyword})) > 0
      OR strpos(lower(i.name), lower(${keyword})) > 0)` : Prisma.empty}
    ${instanceQuery ? Prisma.sql`AND (strpos(i.id::text, ${instanceQuery}) > 0
      OR strpos(lower(i.name), lower(${instanceQuery})) > 0)` : Prisma.empty}
  `
  return Prisma.sql`
    SELECT 'recharge' AS "sourceType", o.id AS "sourceId", o.order_no AS "orderNo",
      o.status::text AS "rawStatus", o.amount::text AS amount, NULL::text AS "instanceName",
      o.created_at AS "createdAt"
    FROM recharge_records o
    WHERE o.user_id = ${userId} ${dateFilter} ${rechargeFilter}
    UNION ALL
    SELECT 'instance_billing', o.id, 'BILL-' || o.id, o.type::text, o.amount::text, i.name, o.created_at
    FROM instance_billing_records o JOIN instances i ON i.id = o.instance_id
    WHERE o.user_id = ${userId} ${dateFilter} ${billingFilter}
  `
}

export const userOrderSort = Prisma.sql`ORDER BY "createdAt" DESC, "sourceType" DESC, "sourceId" DESC`

const csvHeaders = {
  'zh-TW': ['訂單編號', '類型', '狀態', '金額', '關聯實例', '建立時間 (UTC)'],
  'zh-CN': ['订单编号', '类型', '状态', '金额', '关联实例', '创建时间 (UTC)'],
  en: ['Order number', 'Type', 'Status', 'Amount', 'Instance', 'Created (UTC)']
}

export function orderCsvLine(values: Array<string | null>): string {
  return values.map(value => {
    const text = value ?? ''
    const safe = /^\s*[=+@-]|^[\t\r\n]/.test(text) ? `'${text}` : text
    return `"${safe.replace(/"/g, '""')}"`
  }).join(',') + '\r\n'
}

// A transaction-local PostgreSQL cursor keeps a single snapshot even while new
// orders arrive. Stream in bounded batches and propagate a cancelled download.
export function streamOrderCsv(db: PrismaClient, rows: Prisma.Sql, locale?: string) {
  const header = csvHeaders[locale === 'zh-TW' || locale === 'zh-CN' ? locale : 'en']
  const output = new PassThrough()
  void db.$transaction(async tx => {
    await tx.$executeRaw`DECLARE user_order_export NO SCROLL CURSOR FOR ${rows} ${userOrderSort}`
    await pipeline(async function * () {
      yield '\uFEFF' + orderCsvLine(header)
      while (!output.destroyed) {
        const batch = await tx.$queryRaw<OrderExportRow[]>`FETCH FORWARD 500 FROM user_order_export`
        if (!batch.length) break
        yield batch.map(row => orderCsvLine([
          row.orderNo, row.sourceType, row.rawStatus, row.amount, row.instanceName, row.createdAt.toISOString()
        ])).join('')
      }
    }, output, { end: false })
  }, { isolationLevel: Prisma.TransactionIsolationLevel.RepeatableRead, timeout: 120_000 })
    .then(() => output.end(), error => output.destroy(error))
  return output
}
