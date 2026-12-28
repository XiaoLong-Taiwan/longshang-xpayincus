import { shallowRef } from 'vue'

// A single request is visible in each entry. Never queue a second destructive action.
export const confirmation = shallowRef<{ description: string; resolve: (choice: boolean) => void }>()

export function confirmAction(description: string) {
  if (confirmation.value) return Promise.resolve(false)
  return new Promise<boolean>(resolve => { confirmation.value = { description, resolve } })
}

export function finishConfirmation(accepted: boolean) {
  const current = confirmation.value
  confirmation.value = undefined
  current?.resolve(accepted)
}
