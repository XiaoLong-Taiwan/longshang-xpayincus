export const rechargeStatuses = ['pending', 'paid', 'completed', 'failed', 'cancelled', 'refunded']
export const billingTypes = ['newPurchase', 'renew', 'upgrade', 'downgrade', 'refund', 'transfer_fee']

export function orderStatusLabel(status: string, t: (key: string) => string): string {
  return rechargeStatuses.includes(status) ? t(`orderCenter.${status}`) : status
}

export function statusClass(status: string): string {
  if (status === 'completed') return 'bg-green-50 text-green-700 border-green-200 dark:bg-green-900/30 dark:text-green-300 dark:border-green-800'
  if (status === 'pending' || status === 'paid') return 'bg-amber-50 text-amber-700 border-amber-200 dark:bg-amber-900/30 dark:text-amber-300 dark:border-amber-800'
  if (status === 'failed') return 'bg-rose-50 text-rose-700 border-rose-200 dark:bg-rose-500/10 dark:text-rose-300 dark:border-rose-500/20'
  return 'bg-gray-100 text-gray-700 border-gray-200 dark:bg-gray-800 dark:text-gray-300 dark:border-gray-700'
}
