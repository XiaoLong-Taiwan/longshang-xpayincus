// These are navigation preferences only. All data access still goes through
// the authenticated admin router and each endpoint's existing authorization.
export function prefersOperations(id: number) {
  try { return localStorage.getItem('admin-home:' + id) === 'operations' } catch { return false }
}

export function saveOperationsPreference(id: number, enabled: boolean) {
  try {
    if (enabled) localStorage.setItem('admin-home:' + id, 'operations')
    else localStorage.removeItem('admin-home:' + id)
    return true
  } catch {
    return false
  }
}
