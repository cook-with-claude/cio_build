// Who is signed in on this device (docs/foundation.md 4). No React here: see
// useSession.js.
//
// The browser's storage decides, never the library's events: they can be missed
// (a tab asleep while another one signs out), repeated (at each return to the
// tab), or say « nobody » when only the network is gone. Each one is only a
// signal to read the storage again.
//
//   { status: 'starting' }
//   { status: 'signedOut', reason, busy }
//   { status: 'signedIn', account, visit }   visit: a new number each time
//
// reason: null, 'left' (they signed out), 'expired', 'notSchool', 'testers',
// 'failed' or 'offline'. busy: Google is opening.

import { createApi } from '../lib/api.js'
import { readReturn } from '../lib/signInReturn.js'

// The library's errors that say nothing about the session: no network, or
// another tab renewed it first.
const TRANSIENT = ['AuthRetryableFetchError', 'AuthRefreshDiscardedError']
const isTransient = (error) => TRANSIENT.includes(error?.name)

const browserEnv = {
  href: () => window.location.href,
  origin: () => window.location.origin,
  cleanAddress: () => window.history.replaceState(null, '', '/'),
  isOnline: () => navigator.onLine,
  setTimeout: (callback, ms) => globalThis.setTimeout(callback, ms),
  // The moments when another tab, or the same page kept by the browser, may have
  // changed who is signed in.
  onWake(callback) {
    window.addEventListener('storage', callback)
    window.addEventListener('pageshow', callback)
    document.addEventListener('visibilitychange', callback)
  },
}

// `makeClient(storage)` is called once, by start(): the client reads the address
// bar as soon as it exists. `storage`: sessionStorageOn().
export function createSession({ makeClient, storage, env = browserEnv, leavingMs = 15000 }) {
  let client = null
  let state = { status: 'starting' }
  let ready = false // the return from Google has been dealt with
  let visits = 0
  let leaving = 0 // number of the last departure for Google
  let shown = null // the stored visit on screen (storage.read().visit)
  let staysOut = false // this page no longer opens what is stored: see start() and end()
  const listeners = new Set()

  function set(next) {
    state = next
    listeners.forEach((listener) => listener())
  }
  const signedOut = (reason, busy = false) => set({ status: 'signedOut', reason, busy })

  // Follows the storage. `reason`: why nobody is signed in, when it is known.
  function check(reason) {
    if (!ready) return
    const kept = storage.read()
    if (kept && !staysOut) {
      if (state.status === 'signedIn' && shown === kept.visit) return
      shown = kept.visit
      set({ status: 'signedIn', account: kept.account, visit: (visits += 1) })
    } else if (state.status !== 'signedOut') {
      signedOut(reason ?? (state.status === 'signedIn' ? 'expired' : null))
    }
  }

  // Signs out this device: at once and whatever the network does, then the server
  // is told (the other tabs see the storage change). Never auth.signOut(): it waits
  // for a renewal still running, then signs out whoever is there by then.
  async function end(reason) {
    const kept = storage.read()
    // Another tab has just signed someone in, and this one hadn't heard yet.
    if (kept && kept.visit !== shown) return check()
    // Never « vous avez quitté » when the browser refused to erase; nor open it again.
    staysOut = !storage.erase()
    if (staysOut) storage.stayOut()
    signedOut(staysOut ? null : reason)
    if (kept) await client.auth.admin.signOut(kept.token, 'local').catch(() => {})
  }

  // The token of this visit's account for one request. null: this visit is over,
  // or someone else is signed in. Throws when only the network is missing.
  // `stale`: the server has just refused this one, so it is renewed.
  async function accessToken({ account, visit }, { stale, isRetry } = {}) {
    const isOver = () => {
      // The same account signed in again in another tab is a new visit too, even if
      // this tab hasn't heard of it.
      const kept = storage.read()
      if (kept && kept.visit !== shown) check()
      return state.status !== 'signedIn' || state.visit !== visit
    }
    if (isOver()) return null
    const before = storage.read()?.token
    let { data, error } = await client.auth.getSession()
    if (isOver()) return null
    if (stale && data.session?.access_token === stale) {
      ;({ data, error } = await client.auth.refreshSession())
      if (isOver()) return null
    }
    const { session } = data
    // Renewing takes whatever is stored: another tab may have changed account.
    if (session && session.user?.id !== account) {
      check()
      return null
    }
    if (session) return session.access_token
    const kept = storage.read()
    if (kept?.account !== account) {
      check()
      return null
    }
    if (kept.token !== before) return kept.token // another tab renewed it first
    if (isTransient(error)) throw error
    if (error && !storage.isRefused()) {
      // The answer to someone else's renewal: ask for our own.
      if (isRetry) throw error
      return accessToken({ account, visit }, { stale, isRetry: true })
    }
    // Refused, though the library may keep a session it thinks still valid: on a
    // shared phone, the next one would open the app as this student.
    end('expired')
    return null
  }

  return {
    subscribe(listener) {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },
    getSnapshot: () => state,

    async start() {
      if (client) return
      const back = readReturn(env.href())
      // Only a sign-in started here is worth waiting for, and may name a reason:
      // anyone can write a link. The others (storage blocked, or emptied by another
      // tab) still get an answer.
      const isOurs = back && storage.hasLeft()
      // Only a code can become a session: a refusal must not cancel the sign-in of
      // another tab, still on its way.
      if (isOurs && back.hasCode) storage.arrive()
      if (isOurs) storage.stayOut() // until it succeeds, a reload meanwhile included
      else {
        storage.forgetLeaving() // a departure given up
        if (back) env.cleanAddress()
      }
      staysOut = isOurs || storage.isOut()
      client = makeClient(storage)
      // The client has read the code by now. It works once: a reload while the server is
      // slow must not send it again.
      if (isOurs) env.cleanAddress()
      client.auth.onAuthStateChange(() => check())
      env.onWake((event) => {
        // Back from Google's page with the browser's arrow: the button works again.
        if (event?.type === 'pageshow' && event.persisted) {
          storage.forgetLeaving()
          // Like a page just opened: they may have signed in from this tab since.
          staysOut = storage.isOut()
          if (state.busy) signedOut(state.reason)
        }
        check()
      })
      if (!isOurs) {
        ready = true
        check(back ? 'failed' : null)
        return
      }
      await client.auth.initialize()
      storage.forgetLeaving()
      ready = true
      // If it failed: say so, and never open the account of whoever signs in from
      // another tab, before or after.
      staysOut = !storage.arrived()
      check(staysOut ? back.reason : null)
    },

    async signIn() {
      if (state.status !== 'signedOut' || state.busy) return
      if (!env.isOnline()) return signedOut('offline')
      storage.forgetLeaving() // the codes of a departure that never left
      const mine = (leaving += 1)
      signedOut(null, true)
      const giveUp = (reason) => mine === leaving && state.busy && signedOut(reason)
      env.setTimeout(() => giveUp(null), leavingMs)
      const { error } = await client.auth
        .signInWithOAuth({
          provider: 'google',
          options: {
            redirectTo: `${env.origin()}/`,
            // Always ask: on a shared phone, Google would reopen the last account.
            queryParams: { prompt: 'select_account' },
          },
        })
        .catch((failure) => ({ error: failure }))
      if (error) giveUp('failed')
    },

    // Back to the plain sign-in screen.
    dismiss() {
      if (state.status !== 'signedOut' || state.busy) return
      if (state.reason === 'offline' && !env.isOnline()) return
      signedOut(null)
    },

    // `visit`: ends only this one, so a late answer never signs out the next.
    end: async (reason, visit) => {
      if (state.status === 'signedIn' && (visit === undefined || visit === state.visit)) await end(reason)
    },

    // One api per visit: an old button can't act for the next student.
    apiFor: (visit) => createApi(client, { accessToken: (options) => accessToken(visit, options) }),
  }
}
