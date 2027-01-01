import { onMounted, onUnmounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api'
import { orderStatusLabel } from '@/utils/orderStatus'
import { useToast } from '@/stores/toast'

type PaymentResult = Awaited<ReturnType<typeof api.billing.repayRechargeOrder>>
  | Awaited<ReturnType<typeof api.billing.createRechargeOrder>>
type Action = 'repay' | 'cancel' | 'verify'

interface ManualPaymentInfo {
  orderNo: string
  payableAmount: number
  actualAmount: number | null
  providerName?: string
  instructions: string
}

export function isOrderExpired(expiredAt: string | null) {
  return !!expiredAt && new Date(expiredAt).getTime() <= Date.now()
}

export function useRechargePayment(refresh: (orderNo: string) => Promise<void>) {
  const { t } = useI18n()
  const toast = useToast()
  const manualPaymentInfo = ref<ManualPaymentInfo | null>(null)
  const busyOrderNo = ref<string | null>(null)
  const receipt = ref<{ orderNo: string; message: string; status: string; checkedAt: number; amount?: number } | null>(null)
  const action = ref<Action | null>(null)
  let active = true
  const checkingReturn = ref(false)
  const returnedOrderNo = ref<string>()
  const returnFailed = ref(false)

  // Only the originating history entry needs the public order reference. Never retain a payment URL or instructions.
  function rememberOrder(orderNo?: string) {
    returnedOrderNo.value = orderNo
    try {
      window.history.replaceState({ ...window.history.state, checkoutOrderNo: orderNo }, '')
    } catch { /* Some browsers disable history state. Explicit status checks remain available. */ }
  }

  async function resume(callbackOrder?: unknown) {
    const orderNo = callbackOrder ?? returnedOrderNo.value ?? window.history.state?.checkoutOrderNo
    if (!active || busyOrderNo.value || checkingReturn.value || typeof orderNo !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(orderNo)) return
    checkingReturn.value = true
    returnFailed.value = false
    returnedOrderNo.value = orderNo
    try {
      // Confirm ownership before displaying a reference recovered from the browser.
      const { order } = await api.billing.getRechargeOrder(orderNo)
      if (!active || order.orderNo !== orderNo) return
      rememberOrder(orderNo)
      await run('verify', orderNo, undefined, order.payableAmount)
    } catch {
      if (active) returnFailed.value = true
    } finally {
      checkingReturn.value = false
    }
  }

  function onPageShow(event: PageTransitionEvent) {
    if (event.persisted) void resume()
  }
  onMounted(() => window.addEventListener('pageshow', onPageShow))
  onUnmounted(() => {
    active = false
    window.removeEventListener('pageshow', onPageShow)
  })

  function statusLabel(status: string) {
    return orderStatusLabel(status, t)
  }

  function presentPayment(res: PaymentResult, providerName?: string) {
    if (!active) return
    receipt.value = null
    if (res.manualPayment?.instructions) {
      manualPaymentInfo.value = {
        orderNo: res.order.orderNo,
        payableAmount: res.order.payableAmount,
        actualAmount: res.order.actualAmount,
        instructions: res.manualPayment.instructions,
        providerName
      }
      return
    }
    if (res.payUrl) {
      try {
        const url = new URL(res.payUrl)
        if (['https:', 'http:'].includes(url.protocol) && !url.username && !url.password) {
          rememberOrder(res.order.orderNo)
          toast.info(t('wallet.redirecting'))
          window.location.assign(url.href)
          return
        }
      } catch { /* Fall through to the same error as a missing payment URL. */ }
    }
    toast.error(t('wallet.noPayUrl'))
  }

  function closeManualPayment() {
    manualPaymentInfo.value = null
  }

  async function run(kind: Action, orderNo: string, providerName?: string, payableAmount?: number) {
    if (busyOrderNo.value || !active) return
    const previous = receipt.value?.orderNo === orderNo ? receipt.value : null
    const knownAmount = payableAmount ?? previous?.amount ?? (manualPaymentInfo.value?.orderNo === orderNo ? manualPaymentInfo.value.payableAmount : undefined)
    if (kind !== 'verify' && (checkingReturn.value || previous?.status === 'unknown' || (returnFailed.value && orderNo === returnedOrderNo.value))) return
    if (kind === 'cancel' && !window.confirm(t('operations.cancelConfirm'))) return
    busyOrderNo.value = orderNo
    action.value = kind
    try {
      if (kind === 'repay') {
        presentPayment(await api.billing.repayRechargeOrder(orderNo), providerName)
      } else if (kind === 'cancel') {
        await api.billing.cancelRechargeOrder(orderNo)
        if (active) {
          if (previous) receipt.value = { orderNo, amount: knownAmount, message: t('wallet.orderCancelled'), status: 'cancelled', checkedAt: Date.now() }
          if (returnedOrderNo.value === orderNo) rememberOrder()
          toast.success(t('wallet.orderCancelled'))
        }
      } else {
        const result = await api.billing.verifyRechargeOrder(orderNo)
        if (!active) return
        if (returnedOrderNo.value === orderNo) returnFailed.value = false
        const message = result.verified && result.status === 'completed' ? t('wallet.rechargeSuccess')
          : result.message?.includes('不匹配') ? t('wallet.amountMismatch')
          : result.status === 'pending' || result.status === 'paid' ? t('billingUX.waiting')
          : ['cancelled', 'refunded', 'failed'].includes(result.status) ? statusLabel(result.status)
          : t('billingUX.verifyUnknown')
        receipt.value = { orderNo, message, status: result.status, checkedAt: Date.now(),
          amount: result.order?.payableAmount ?? knownAmount }
        if (['completed', 'cancelled', 'failed', 'refunded'].includes(result.status) && returnedOrderNo.value === orderNo) rememberOrder()
        if (result.status !== 'pending' && manualPaymentInfo.value?.orderNo === orderNo) {
          manualPaymentInfo.value = null
        }
        if (result.verified && result.status === 'completed') toast.success(message)
        else if (result.message?.includes('不匹配') || result.status === 'failed') toast.error(message)
        else toast.info(message)
      }
    } catch (err) {
      if (active) {
        receipt.value = { orderNo, message: t('billingUX.verifyUnknown'), status: 'unknown', checkedAt: Date.now(),
          amount: knownAmount }
      }
      const message = kind === 'repay' ? t('wallet.repayFailed')
        : kind === 'cancel' ? t('wallet.cancelFailed') : t('wallet.verifyFailed')
      const detail = (err as { message?: string })?.message
      if (active) toast.error(detail ? `${message} · ${detail}` : message)
    } finally {
      // A timeout or conflict can still mean the order has already changed.
      try {
        if (active) await refresh(orderNo)
      } finally {
        busyOrderNo.value = null
        action.value = null
      }
    }
  }

  return reactive({ resume, checkingReturn, returnFailed, returnedOrderNo, receipt, action, busyOrderNo, manualPaymentInfo, presentPayment, closeManualPayment, run, statusLabel })
}

export type RechargePayment = ReturnType<typeof useRechargePayment>
