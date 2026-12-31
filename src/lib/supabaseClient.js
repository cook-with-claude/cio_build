// The one Supabase client of the live app, and what it may keep in the browser
// (docs/foundation.md 4). auth-js 2.121.0 was read for this: read it again
// before changing its version.

import { createClient } from '@supabase/supabase-js'

export const SESSION_KEY = 'cio-session'

// The library's own names all start with SESSION_KEY: the session, and the
// one-time codes of the sign-ins that have left for Google.
const isOurs = (key) => key.startsWith(SESSION_KEY)
const isLeaving = (key) => key.endsWith('-code-verifier')

// For a browser that blocks storage: the page opens, but nobody can sign in (the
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

// localStorage for the library, plus what signing out needs. After erase(), a
// renewal that was on its way can't write the session back (until open()).
export function sessionStorageOn(base) {
  let closed = false
  const keys = () => Array.from({ length: base.length }, (_, i) => base.key(i)).filter(isOurs)
  const removeAll = (wanted) => keys().filter(wanted).forEach((key) => base.removeItem(key))
  return {
    getItem: (key) => base.getItem(key),
    setItem(key, value) {
      if (closed && key === SESSION_KEY) return
      base.setItem(key, value)
    },
    removeItem: (key) => base.removeItem(key),

    // { token, account }, or null when nobody is signed in on this device.
    read() {
      try {
        const kept = JSON.parse(base.getItem(SESSION_KEY))
        return kept?.access_token && kept.user?.id ? { token: kept.access_token, account: kept.user.id } : null
      } catch {
        return null
      }
    },
    // Did this browser leave for Google, and not finish?
    hasLeft: () => keys().some(isLeaving),
    forgetLeaving: () => removeAll(isLeaving),
    open: () => void (closed = false),
    close: () => void (closed = true),
    erase() {
      closed = true
      removeAll(() => true)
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
  user: { id: user?.id },
})

// The sign-in server's own refusal always has a code: a text under `code` or
// `error_code`, depending on the version asked for.
const isRefusal = (status, body) =>
  [400, 401, 403].includes(status) && [body?.code, body?.error_code].some((code) => typeof code === 'string')

// fetch for the whole client. The library signs the student out when a renewal
// is refused, so what isn't a refusal by the sign-in server must look like a lost
// network, which it waits out: « too many requests » (the whole school may share
// one address), a filter's page, an error of the host. The return from Google
// (`exchange`) is given up after a while: the screen waits for it.
export function clientFetch(send, { now = Date.now, random = Math.random, exchangeMs = 15000 } = {}) {
  let quietUntil = 0
  return async (input, init) => {
    const url = typeof input === 'string' ? input : (input.url ?? String(input))
    if (!isTokenCall(url)) return send(input, init)
    const renewal = isRenewal(url)
    if (renewal && now() < quietUntil) throw new TypeError('too many requests')
    const controller = new AbortController()
    const timer = renewal ? null : setTimeout(() => controller.abort(), exchangeMs)
    let response
    let body
    try {
      response = await send(input, renewal ? init : { ...init, signal: controller.signal })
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
    if (!response.ok || !body?.access_token) {
      if (response.ok || (renewal && !isRefusal(response.status, body))) throw new TypeError('not the sign-in server')
      return response
    }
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
    global: { fetch: clientFetch(fetch) },
  })
}
