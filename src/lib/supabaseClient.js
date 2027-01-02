// The one Supabase client of the live app, and what it may keep in the browser
// (docs/foundation.md 4). auth-js 2.121.0 was read for this: read it again
// before changing its version.

import { createClient } from '@supabase/supabase-js'

export const SESSION_KEY = 'cio-session'

// The page that came back from Google last, while its session is on the way.
const ARRIVING = `${SESSION_KEY}-arriving`

// The last visit someone ended on this device (its number only). Two tabs can write
// at the same instant, and a browser can refuse to erase: whatever comes back of that
// visit is never opened.
const ENDED = `${SESSION_KEY}-ended`

// In the tab's own storage: it has left for Google. Until a sign-in of its own succeeds,
// this tab never opens the account of another one, whatever brings it back here.
const OUT = `${SESSION_KEY}-out`

// The library's own names all start with SESSION_KEY: the session, and the
// one-time codes of the sign-ins that have left for Google.
const isOurs = (key) => key?.startsWith(SESSION_KEY)
const isLeaving = (key) => isOurs(key) && key.endsWith('-code-verifier')

// For a browser that blocks all storage: the page opens, but nobody can sign in (the
// code of the sign-in is lost on the way to Google) and it says « n’a pas abouti ».
export function memoryStorage() {
  const items = new Map()
  return {
    getItem: (key) => items.get(key) ?? null,
    setItem: (key, value) => void items.set(key, String(value)),
    removeItem: (key) => void items.delete(key),
    key: (i) => [...items.keys()][i] ?? null,
    get length() {
      return items.size
    },
  }
}

// The library's storage. `base` (localStorage) is shared by all the tabs, so another
// student may have signed in or out there a moment ago: each write compares with
// what it holds just before, never with what this tab remembers.
//   - a renewal only replaces the session it renewed, and a refused one only erases
//     the session it was for;
//   - a sign-in is only kept while its page is the last one back from Google, and
//     nobody has signed in or out since;
//   - signing out (erase) leaves nothing that either of them could replace.
// `tab` (sessionStorage) holds the codes of this tab's departure for Google: two
// tabs leaving at once would take each other's.
export function sessionStorageOn(base, tab) {
  let renewal = null // { from, to }: the last renewal's keys
  let refused = null // the last renewal key the server refused
  let arrival = null // this page's own mark under ARRIVING
  let isArrived = false
  let isOutHere = false // when the tab's storage refuses to keep OUT
  const keysIn = (storage) => Array.from({ length: storage.length }, (_, i) => storage.key(i))
  const removeAll = (storage, isOne) => keysIn(storage).filter(isOne).forEach((key) => storage.removeItem(key))
  const stored = () => {
    try {
      const kept = JSON.parse(base.getItem(SESSION_KEY))
      return kept?.visit && kept.visit !== base.getItem(ENDED) ? kept : null
    } catch {
      return null
    }
  }

  // What is there but can't be opened: a visit that has ended.
  try {
    if (base.getItem(SESSION_KEY) !== null && !stored()) base.removeItem(SESSION_KEY)
  } catch {
    // Blocked: it isn't opened either way.
  }

  function keepSession(session) {
    const before = stored()
    if (renewal && session.refresh_token === renewal.to) {
      if (before?.refresh_token !== renewal.from) return
      base.setItem(SESSION_KEY, JSON.stringify({ ...session, visit: before.visit }))
    } else if (arrival && base.getItem(ARRIVING) === arrival) {
      base.setItem(SESSION_KEY, JSON.stringify({ ...session, visit: arrival }))
      isArrived = true
      try {
        // It has taken their place. (Not its own: the library saves it twice.)
        if (before && before.visit !== arrival) base.setItem(ENDED, before.visit)
        base.removeItem(ARRIVING)
      } catch {
        // Full or blocked: signed in all the same.
      }
    }
  }

  return {
    getItem(key) {
      if (key === SESSION_KEY && !stored()) return null
      return (isLeaving(key) ? tab : base).getItem(key)
    },
    setItem(key, value) {
      if (key === SESSION_KEY) keepSession(JSON.parse(value))
      else (isLeaving(key) ? tab : base).setItem(key, value)
    },
    // The codes are removed by forgetLeaving() only: the library also does it when an
    // old session ends, and would take those of the next student, who is leaving.
    // The session, only if it is the one just refused (or can't be read): the library
    // erases whatever is there, the next student's included.
    removeItem(key) {
      if (isLeaving(key)) return
      const kept = key === SESSION_KEY && stored()?.refresh_token
      if (!kept || kept === refused) base.removeItem(key)
    },
    renewed: (from, to) => void (renewal = { from, to }),
    refused: (key) => void (refused = key),
    // Was it this session's own renewal that the server refused? The library gives
    // everyone who waits the answer of the renewal under way, the last student's too.
    isRefused: () => Boolean(refused) && stored()?.refresh_token === refused,

    // { token, account, visit }, or null when nobody is signed in on this device.
    // `visit`: a new one at each sign-in, the same account's too; renewals keep it.
    read() {
      const kept = stored()
      return kept?.access_token && kept.user?.id
        ? { token: kept.access_token, account: kept.user.id, visit: kept.visit }
        : null
    },
    // Did this tab leave for Google, and not finish?
    hasLeft() {
      try {
        return keysIn(tab).some(isLeaving)
      } catch {
        return false
      }
    },
    forgetLeaving() {
      try {
        removeAll(tab, isLeaving)
      } catch {
        // Blocked since: the app must open all the same.
      }
    },
    stayOut() {
      try {
        tab.setItem(OUT, '1')
      } catch {
        isOutHere = true
      }
    },
    isOut() {
      try {
        return isOutHere || tab.getItem(OUT) !== null
      } catch {
        return false
      }
    },

    // Around the exchange of Google's code. arrived(): was its session kept?
    arrive() {
      arrival = `${Date.now()}-${Math.random()}`
      try {
        base.setItem(ARRIVING, arrival)
      } catch {
        // Full or blocked: the session couldn't be kept either.
      }
    },
    arrived() {
      try {
        if (isArrived) {
          isOutHere = false
          tab.removeItem(OUT)
        }
        if (base.getItem(ARRIVING) === arrival) base.removeItem(ARRIVING)
      } catch {
        // Blocked since: the next sign-in or sign-out replaces the mark.
      }
      arrival = null
      return isArrived
    },

    // false when the browser refused, and the session may still be there.
    erase() {
      const visit = stored()?.visit
      try {
        if (visit) base.setItem(ENDED, visit)
      } catch {
        // Full: erasing is what counts.
      }
      try {
        removeAll(base, (key) => isOurs(key) && key !== ENDED)
        removeAll(tab, isOurs)
        return true
      } catch {
        try {
          base.setItem(SESSION_KEY, 'null') // the keys, at least
        } catch {
          // ENDED and OUT are what is left.
        }
        return false
      }
    },
  }
}

const isTokenCall = (url) => new URL(url).pathname.endsWith('/auth/v1/token')
const isRenewal = (url) => new URL(url).searchParams.get('grant_type') === 'refresh_token'

// What the library is given of a new session, so it can neither keep nor send to
// the other tabs anything more: no Google key, no name, address or photo (the
// one-hour key itself still holds the name and address). `expires_at` is worked
// out again on this phone's clock, which the library compares it with: a phone
// one hour fast would otherwise renew at every call.
const sessionOnly = ({ access_token, refresh_token, token_type, expires_in, user }, now) => ({
  access_token,
  refresh_token,
  token_type,
  expires_in,
  expires_at: Math.floor(now / 1000) + expires_in,
  user: { id: user.id },
})

// What the sign-in server answers when a renewal key is over for good: a code under
// `code` or `error_code`, depending on the version asked for. Anything else, a
// filter's own JSON included, says nothing about the session.
const REFUSALS = [
  'refresh_token_not_found',
  'refresh_token_already_used',
  'session_not_found',
  'session_expired',
  'user_not_found',
  'user_banned',
]
const isRefusal = (status, body) =>
  [400, 401, 403].includes(status) && [body?.code, body?.error_code].some((code) => REFUSALS.includes(code))

// Cut short or changed on the way, a session would be taken for a refusal.
const isSession = (body) =>
  [body?.access_token, body?.refresh_token, body?.user?.id].every((text) => text && typeof text === 'string') &&
  Number.isFinite(body.expires_in) &&
  body.expires_in > 0

const sentKey = (init) => {
  try {
    return JSON.parse(init.body).refresh_token
  } catch {
    return undefined
  }
}

// fetch for the whole client. The library signs the student out when a renewal
// is refused, so what isn't a refusal by the sign-in server must look like a lost
// network, which it waits out: « too many requests » (the whole school may share
// one address), a filter's page, an error of the host. Both are given up after a while:
// the screen waits for them, and the next student's requests would too. Sending an
// unanswered renewal again is safe: the server then gives the key it had made.
// `onRenewed(from, to)`: the renewal keys, before and after. `onRefused(key)`.
export function clientFetch(send, { now = Date.now, random = Math.random, waitMs = 15000, onRenewed, onRefused } = {}) {
  let quietUntil = 0
  return async (input, init) => {
    const url = typeof input === 'string' ? input : (input.url ?? String(input))
    if (!isTokenCall(url)) return send(input, init)
    const renewal = isRenewal(url)
    if (renewal && now() < quietUntil) throw new TypeError('too many requests')
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(), waitMs)
    let response
    let body
    try {
      response = await send(input, { ...init, signal: controller.signal })
      body = await response
        .clone()
        .json()
        .catch(() => null)
    } finally {
      clearTimeout(timer)
    }
    if (renewal && response.status === 429) {
      quietUntil = now() + 30000 + random() * 60000 // not all the phones at once
      throw new TypeError('too many requests')
    }
    if (!response.ok || !isSession(body)) {
      if (response.ok || (renewal && !isRefusal(response.status, body))) throw new TypeError('not the sign-in server')
      if (renewal) onRefused?.(sentKey(init))
      return response
    }
    if (renewal) onRenewed?.(sentKey(init), body.refresh_token)
    return new Response(JSON.stringify(sessionOnly(body, now())), {
      status: response.status,
      headers: { 'Content-Type': 'application/json' },
    })
  }
}

export function createSupabaseClient({ url, key, storage, fetch = (...args) => globalThis.fetch(...args) }) {
  return createClient(url, key, {
    auth: {
      // The library's default would put the keys themselves in the address bar.
      flowType: 'pkce',
      detectSessionInUrl: true,
      persistSession: true,
      autoRefreshToken: true,
      storageKey: SESSION_KEY,
      storage,
    },
    global: { fetch: clientFetch(fetch, { onRenewed: storage.renewed, onRefused: storage.refused }) },
  })
}
