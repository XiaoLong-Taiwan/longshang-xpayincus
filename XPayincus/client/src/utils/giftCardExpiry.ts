/**
 * datetime-local represents the operator's wall clock. An empty field means no
 * expiry. Reject invalid dates and spring-forward gaps instead of shifting them.
 */
export function giftCardExpiryIso(value: string): string | null | undefined {
  if (!value) return null
  if (!/^\d{4}-\d\d-\d\dT\d\d:\d\d$/.test(value)) return undefined
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return undefined
  const local = [date.getFullYear(), date.getMonth() + 1, date.getDate(), date.getHours(), date.getMinutes()]
  if (value.split(/[-T:]/).some((part, i) => Number(part) !== local[i])) return undefined
  return date.toISOString()
}
