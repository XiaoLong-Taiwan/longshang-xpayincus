import { onUnmounted, reactive, ref } from 'vue'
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
  onUnmounted(() => { active = false })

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
          toast.info(t('wallet.redirecting'))
          window.location.assign(url.href)
          return
        }
      } catch { /* Fall through to the same error as a missing payment URL. */ }
    }
    toast.error(t('wallet.noPayUrl'))
  }

  async function run(kind: Action, orderNo: string, providerName?: string) {
    if (busyOrderNo.value || !active) return
    if (kind === 'cancel' && !window.confirm(t('operations.cancelConfirm'))) return
    busyOrderNo.value = orderNo
    action.value = kind
    try {
      if (kind === 'repay') {
        presentPayment(await api.billing.repayRechargeOrder(orderNo), providerName)
      } else if (kind === 'cancel') {
        await api.billing.cancelRechargeOrder(orderNo)
        if (active) toast.success(t('wallet.orderCancelled'))
      } else {
        const result = await api.billing.verifyRechargeOrder(orderNo)
        if (!active) return
        const message = result.verified && result.status === 'completed' ? t('wallet.rechargeSuccess')
          : result.message?.includes('不匹配') ? t('wallet.amountMismatch')
          : result.status === 'pending' || result.status === 'paid' ? t('billingUX.waiting')
          : ['cancelled', 'refunded', 'failed'].includes(result.status) ? statusLabel(result.status)
          : t('billingUX.verifyUnknown')
        receipt.value = { orderNo, message, status: result.status, checkedAt: Date.now(),
          amount: result.order?.payableAmount ?? manualPaymentInfo.value?.payableAmount }
        if (result.status !== 'pending' && manualPaymentInfo.value?.orderNo === orderNo) {
          manualPaymentInfo.value = null
        }
        if (result.verified && result.status === 'completed') toast.success(message)
        else if (result.message?.includes('不匹配') || result.status === 'failed') toast.error(message)
        else toast.info(message)
      }
    } catch (err) {
      if (active && kind === 'verify') {
        receipt.value = { orderNo, message: t('billingUX.verifyUnknown'), status: 'unknown', checkedAt: Date.now(),
          amount: manualPaymentInfo.value?.payableAmount }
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

  return reactive({ receipt, action, busyOrderNo, manualPaymentInfo, presentPayment, run, statusLabel })
}

export type RechargePayment = ReturnType<typeof useRechargePayment>
