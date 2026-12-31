// Which side this account sees, and the name to show: asked once signed in,
// before anything of either side is drawn (docs/architecture.md 4.3).

import { readAll } from './liveData.js'

// -> { role, name }, { over: reason } when this account can't stay signed in (the
// reasons of session.js), or { failed: true }.
export async function askWho(api) {
  try {
    const [role, profile] = await readAll([api.myRole(), api.myProfile()])
    if (!profile) return { over: null }
    if (role !== 'student' && role !== 'counselor') return { failed: true }
    return { role, name: profile.full_name }
  } catch (error) {
    if (error?.code === 'not_school_account') return { over: 'notSchool' }
    if (error?.kind === 'signedOut') return { over: 'expired' }
    // The account was deleted, its bookings too. Signing in again makes a new one.
    if (error?.code === 'no_profile') return { over: null }
    return { failed: true }
  }
}
