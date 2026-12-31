// Which side this account sees, and the name to show: asked once signed in,
// before anything of either side is drawn (docs/architecture.md 4.3).

import { readAll } from './liveData.js'

// -> { role, name }, { over: reason } when this account can't stay signed in, or
// { failed: true }.
export async function askWho(api) {
  try {
    const [role, profile] = await readAll([api.myRole(), api.myProfile()])
    if (!profile) return { over: 'expired' }
    if (role !== 'student' && role !== 'counselor') return { failed: true }
    return { role, name: profile.full_name }
  } catch (error) {
    if (error?.code === 'not_school_account') return { over: 'notSchool' }
    // no_profile: the account was deleted. Signing in again makes a new one.
    if (error?.kind === 'signedOut' || error?.code === 'no_profile') return { over: 'expired' }
    return { failed: true }
  }
}
