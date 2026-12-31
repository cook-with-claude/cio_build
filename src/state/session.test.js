import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'
import { createSupabaseClient, memoryStorage, SESSION_KEY, sessionStorageOn } from '../lib/supabaseClient.js'
import { createSession } from './session.js'

// The real sign-in library, on a fake browser and a fake server.
const APP = 'https://app.test'
const settled = async () => {
  for (let i = 0; i < 20; i += 1) await new Promise(setImmediate)
}
const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
const keyOf = (account, n) => `${btoa('{"alg":"HS256"}')}.${btoa(JSON.stringify({ sub: account, n, exp: 9999999999 }))}.c2ln`

let went // where the page was sent
function openPage(href) {
  went = null
  const location = { href, origin: APP, assign: (to) => (went = to) }
  globalThis.window = {
    location,
    history: { state: null, replaceState: (_, __, to) => (location.href = new URL(to, APP).href) },
    addEventListener() {},
    removeEventListener() {},
  }
}

// One client per page in real life: here the library warns about the others, and
// its channel between tabs would mix up the tests.
delete globalThis.BroadcastChannel

beforeEach((t) => {
  t.mock.method(console, 'warn', () => {})
  globalThis.document = { visibilityState: 'hidden' } // the library's own timer stays off
  openPage(`${APP}/`)
})
afterEach(() => {
  delete globalThis.window
  delete globalThis.document
})

// `answers`: { renewal, exchange, logout }, functions that return a Response.
function fakeServer(answers = {}) {
  const calls = []
  let n = 0
  const session = (account) => ({
    access_token: keyOf(account, (n += 1)),
    refresh_token: `renew-${account}-${n}`,
    token_type: 'bearer',
    expires_in: 3600,
    provider_token: 'google-key',
    user: { id: account, email: 'eleve.test1@example.test', user_metadata: { full_name: 'Élève Test 1' } },
  })
  const server = {
    calls,
    answers,
    session,
    async fetch(input, init) {
      const url = new URL(input)
      const grant = url.searchParams.get('grant_type')
      const kind = { refresh_token: 'renewal', pkce: 'exchange' }[grant] ?? `logout ${url.searchParams.get('scope')}`
      calls.push({ kind, token: new Headers(init.headers).get('Authorization') })
      const fallback = { renewal: () => json(200, session('A')), exchange: () => json(200, session('A')), logout: () => new Response(null, { status: 204 }) }
      return (answers[kind.split(' ')[0]] ?? fallback[kind.split(' ')[0]])(init.signal)
    },
  }
  return server
}

// One browser tab. `base`: the storage, shared by the tabs of one browser.
async function openTab({ href, server = fakeServer(), base = memoryStorage(), online = () => true } = {}) {
  if (href) openPage(href)
  const storage = sessionStorageOn(base)
  const timers = []
  let wake
  const page = globalThis.window
  const session = createSession({
    storage,
    makeClient: (own) => createSupabaseClient({ url: 'https://db.test', key: 'sb_publishable_test', storage: own, fetch: server.fetch }),
    env: {
      href: () => page.location.href,
      origin: () => APP,
      cleanAddress: () => page.history.replaceState(null, '', '/'),
      isOnline: online,
      setTimeout: (callback) => timers.push(callback),
      onWake: (callback) => (wake = callback),
    },
  })
  const seen = []
  session.subscribe(() => seen.push(session.getSnapshot()))
  await session.start()
  await settled()
  return { session, server, base, seen, timers, page, wake: (type = 'storage', persisted = false) => wake({ type, persisted }), now: () => session.getSnapshot() }
}

const NOW = () => Math.floor(Date.now() / 1000)
// A browser where `account` signed in earlier. `left`: seconds before the key ends.
function browserOf(account, { left = 3600, token = keyOf(account, 0) } = {}) {
  const base = memoryStorage()
  signInto(base, account, { left, token })
  return base
}
function signInto(base, account, { left = 3600, token = keyOf(account, 0) } = {}) {
  base.setItem(SESSION_KEY, JSON.stringify({ access_token: token, refresh_token: `r-${account}`, token_type: 'bearer', expires_in: 3600, expires_at: NOW() + left, user: { id: account } }))
}
const keysOf = (base) => Array.from({ length: base.length }, (_, i) => base.key(i))

// The requests of the visit on screen.
const apiOf = ({ session, now }) => session.apiFor({ account: now().account, visit: now().visit })

test('nobody signed in: the sign-in screen, and the server is asked nothing', async () => {
  const tab = await openTab()
  assert.deepEqual(tab.now(), { status: 'signedOut', reason: null, busy: false })
  assert.deepEqual(tab.server.calls, [])
})

test('signed in earlier: still signed in', async () => {
  const tab = await openTab({ base: browserOf('A') })
  assert.deepEqual(tab.now(), { status: 'signedIn', account: 'A', visit: 1 })
})

test('signing in goes to Google, always asks which account, and one tap is enough', async () => {
  const tab = await openTab()
  await Promise.all([tab.session.signIn(), tab.session.signIn()])
  assert.deepEqual(tab.now(), { status: 'signedOut', reason: null, busy: true })
  const to = new URL(went)
  assert.equal(to.pathname, '/auth/v1/authorize')
  assert.equal(to.searchParams.get('provider'), 'google')
  assert.equal(to.searchParams.get('prompt'), 'select_account')
  assert.equal(to.searchParams.get('code_challenge_method'), 's256')
  assert.ok(to.searchParams.get('redirect_to').startsWith(`${APP}/`))
  tab.wake('pageshow') // the page has only just opened
  assert.equal(tab.now().busy, true)
  tab.wake('pageshow', true) // back with the browser's arrow
  assert.equal(tab.now().busy, false)
  assert.deepEqual(keysOf(tab.base), []) // a written link can't pass for the return
})

test('Google never opens: the button works again after a while', async () => {
  const tab = await openTab()
  await tab.session.signIn()
  tab.timers[0]()
  assert.deepEqual(tab.now(), { status: 'signedOut', reason: null, busy: false })
})

test('signing in without a network says so, and stays here', async () => {
  let isOnline = false
  const tab = await openTab({ online: () => isOnline })
  await tab.session.signIn()
  assert.equal(tab.now().reason, 'offline')
  assert.equal(went, null)
  tab.session.dismiss()
  assert.equal(tab.now().reason, 'offline') // still no network
  isOnline = true
  tab.session.dismiss()
  assert.equal(tab.now().reason, null)
})

test('signing in fails before leaving: said at once', async () => {
  const base = memoryStorage()
  const tab = await openTab({ base })
  base.setItem = () => {
    throw new Error('full')
  }
  await tab.session.signIn()
  assert.deepEqual(tab.now(), { status: 'signedOut', reason: 'failed', busy: false })
})

test('start() twice (StrictMode) makes one client and reads the return once', async () => {
  let made = 0
  const session = createSession({
    storage: sessionStorageOn(memoryStorage()),
    makeClient: () => ((made += 1), { auth: { onAuthStateChange() {} } }),
    env: { href: () => `${APP}/`, onWake() {} },
  })
  await Promise.all([session.start(), session.start()])
  assert.equal(made, 1)
})

// Leaves for Google in one page and comes back in the next.
async function comeBack(search, options = {}) {
  const first = await openTab(options)
  await first.session.signIn()
  const back = new URL(new URL(went).searchParams.get('redirect_to'))
  for (const [name, value] of new URLSearchParams(search)) back.searchParams.set(name, value)
  return openTab({ ...options, base: first.base, href: back.href })
}

test('back from Google: signed in, a clean address, and only the session is kept', async () => {
  const tab = await comeBack('code=abc')
  assert.equal(tab.now().status, 'signedIn')
  assert.equal(tab.page.location.href, `${APP}/`)
  assert.deepEqual(keysOf(tab.base), [SESSION_KEY])
  const kept = JSON.parse(tab.base.getItem(SESSION_KEY))
  assert.deepEqual(Object.keys(kept).sort(), ['access_token', 'expires_at', 'expires_in', 'refresh_token', 'token_type', 'user'])
  assert.deepEqual(kept.user, { id: 'A' })
  assert.doesNotMatch(tab.base.getItem(SESSION_KEY), /google-key|example\.test|Élève/)
})

test('refused by the database: the right screen, and nothing left behind', async () => {
  for (const [text, reason] of [['not_school_account', 'notSchool'], ['google_only', 'notSchool'], ['testers_only', 'testers'], ['Élève Test 1', 'failed']]) {
    const tab = await comeBack(`error=server_error&error_code=hook&error_description=${encodeURIComponent(text)}`)
    assert.deepEqual(tab.now(), { status: 'signedOut', reason, busy: false })
    assert.equal(tab.page.location.href, `${APP}/`)
    assert.deepEqual(keysOf(tab.base), [])
  }
})

test('too many requests, a filter’s page or no network on the way back: « n’a pas abouti »', async () => {
  const lost = () => {
    throw new TypeError('Failed to fetch')
  }
  for (const exchange of [() => json(429, { message: 'x' }), () => new Response('<html>', { status: 200 }), () => new Response('<html>', { status: 403 }), lost]) {
    const tab = await comeBack('code=abc', { server: fakeServer({ exchange }) })
    assert.deepEqual(tab.now(), { status: 'signedOut', reason: 'failed', busy: false })
    assert.equal(tab.page.location.href, `${APP}/`)
    assert.deepEqual(keysOf(tab.base), [])
  }
})

test('the server never answers on the way back: given up', async (t) => {
  const exchange = (signal) => new Promise((_, reject) => signal.addEventListener('abort', () => reject(signal.reason)))
  t.mock.timers.enable({ apis: ['setTimeout'] })
  let done = false
  const back = comeBack('code=abc', { server: fakeServer({ exchange }) }).finally(() => (done = true))
  for (let i = 0; i < 300 && !done; i += 1) {
    await settled()
    t.mock.timers.tick(1000)
  }
  assert.equal((await back).now().reason, 'failed')
})

test('storage blocked: the return says it failed, never the same page without a word', async () => {
  const first = await openTab()
  await first.session.signIn()
  const back = await openTab({ href: `${APP}/?code=abc` }) // nothing was kept
  assert.equal(back.now().reason, 'failed')
})

test('a link someone wrote: no reason of theirs, and it signs nobody out or in', async () => {
  const wrote = `${APP}/?error=x&error_description=testers_only`
  assert.deepEqual((await openTab({ href: wrote })).now(), { status: 'signedOut', reason: 'failed', busy: false })
  assert.equal((await openTab({ href: wrote, base: browserOf('A') })).now().status, 'signedIn')
  const code = await openTab({ href: `${APP}/?code=abc`, base: browserOf('A') })
  assert.deepEqual(code.now(), { status: 'signedIn', account: 'A', visit: 1 })
  assert.equal(code.page.location.href, `${APP}/`)
  // Nor does it make them wait for a server that doesn't answer.
  const slow = await openTab({ href: `${APP}/?code=abc`, base: browserOf('A', { left: -10 }), server: fakeServer({ renewal: () => new Promise(() => {}) }) })
  assert.equal(slow.now().status, 'signedIn')
  // The older kind of return, with someone else's keys in the address.
  const keys = await openTab({ href: `${APP}/#access_token=${keyOf('B', 1)}&refresh_token=r&expires_in=3600&token_type=bearer` })
  assert.equal(keys.now().status, 'signedOut')
  assert.deepEqual(keysOf(keys.base), [])
})

test('signing out: at once, everything erased, and the server is told with the last key', async () => {
  const tab = await openTab({ base: browserOf('A') })
  const ending = tab.session.end('left', 1)
  assert.deepEqual(tab.now(), { status: 'signedOut', reason: 'left', busy: false })
  assert.deepEqual(keysOf(tab.base), [])
  await ending
  assert.deepEqual(tab.server.calls, [{ kind: 'logout local', token: `Bearer ${keyOf('A', 0)}` }])
  assert.equal(tab.now().reason, 'left')
})

test('signing out without a network and with a key that has ended: at once too', async () => {
  const never = () => new Promise(() => {})
  const tab = await openTab({ base: browserOf('A'), server: fakeServer({ renewal: never, logout: never }) })
  signInto(tab.base, 'A', { left: -10 })
  tab.session.end('left', 1)
  assert.equal(tab.now().reason, 'left')
  assert.deepEqual(keysOf(tab.base), [])
  assert.deepEqual((await openTab({ base: tab.base })).now(), { status: 'signedOut', reason: null, busy: false })
})

test('signing out during a renewal: its late answer isn’t kept', async () => {
  const server = fakeServer()
  let answer
  server.answers.renewal = () => new Promise((resolve) => (answer = () => resolve(json(200, server.session('A')))))
  const tab = await openTab({ base: browserOf('A'), server })
  signInto(tab.base, 'A', { left: 5 })
  const asked = apiOf(tab).myRole().catch((error) => error.kind)
  await settled()
  tab.session.end('left', 1)
  answer()
  assert.equal(await asked, 'signedOut')
  await settled()
  assert.deepEqual(keysOf(tab.base), [])
  assert.equal(tab.now().reason, 'left')
})

test('an old visit’s « Se déconnecter » never signs out the next student', async () => {
  const tab = await openTab({ base: browserOf('A') })
  signInto(tab.base, 'B')
  tab.wake()
  assert.deepEqual(tab.now(), { status: 'signedIn', account: 'B', visit: 2 })
  await tab.session.end('left', 1)
  assert.deepEqual(tab.now(), { status: 'signedIn', account: 'B', visit: 2 })
})

test('a tab asleep while another one signs out: signed out when it wakes, and it writes nothing back', async () => {
  const server = fakeServer()
  let answer
  server.answers.renewal = () => new Promise((resolve) => (answer = () => resolve(json(200, server.session('A')))))
  const tab = await openTab({ base: browserOf('A'), server })
  signInto(tab.base, 'A', { left: 5 })
  apiOf(tab).myRole().catch(() => {})
  await settled()
  tab.base.removeItem(SESSION_KEY) // the other tab
  tab.wake('visibilitychange')
  assert.equal(tab.now().status, 'signedOut')
  answer()
  await settled()
  assert.deepEqual(keysOf(tab.base), [])
  assert.equal(tab.now().status, 'signedOut')
})

test('signing in again after a sign-out in the same tab: that session and its renewals are kept', async () => {
  const server = database(fakeServer())
  server.answers.renewal = () => json(200, server.session('B'))
  const tab = await openTab({ base: browserOf('A'), server })
  await tab.session.end('left', 1)
  signInto(tab.base, 'B', { left: 5 }) // from another tab
  tab.wake()
  assert.deepEqual(tab.now(), { status: 'signedIn', account: 'B', visit: 2 })
  await apiOf(tab).myRole()
  assert.equal(JSON.parse(tab.base.getItem(SESSION_KEY)).access_token, keyOf('B', 1))
})

// A opens the app with a key that has ended, on a slow network, and leaves.
test('a late renewal of the student who left touches neither the next one nor their sign-in', async () => {
  const server = fakeServer()
  let answer
  server.answers.renewal = () => new Promise((resolve) => (answer = () => resolve(json(200, server.session('A')))))
  const leave = async () => {
    const base = browserOf('A', { left: -10 })
    const tab = await openTab({ base, server })
    tab.session.end('left', 1)
    return tab
  }
  const other = await leave()
  signInto(other.base, 'B') // from another tab
  other.wake()
  answer()
  await settled()
  assert.equal(other.now().account, 'B')
  assert.equal(sessionStorageOn(other.base).read().token, keyOf('B', 0))
  assert.ok(server.calls.every(({ token }) => token !== `Bearer ${keyOf('B', 0)}`))

  const same = await leave()
  await same.session.signIn()
  const codes = keysOf(same.base)
  assert.ok(codes.length > 0)
  answer()
  await settled()
  assert.deepEqual(keysOf(same.base), codes)
})

// --- The key of each request -------------------------------------------------------

// The database's answers. `refuses(token)`: this key is refused.
function database(server, refuses = () => false, refusal = () => json(401, { code: 'PGRST303', message: 'JWT expired' })) {
  const auth = server.fetch
  server.asked = []
  server.fetch = async (input, init) => {
    if (!String(input).includes('/rest/v1/')) return auth(input, init)
    const token = new Headers(init.headers).get('Authorization').replace('Bearer ', '')
    server.asked.push(token)
    return refuses(token) ? refusal() : json(200, 'student')
  }
  return server
}

test('a request carries the visit’s own key', async () => {
  const server = database(fakeServer())
  const tab = await openTab({ base: browserOf('A'), server })
  assert.equal(await apiOf(tab).myRole(), 'student')
  assert.deepEqual(server.asked, [keyOf('A', 0)])
  // The next student, before this tab has noticed.
  signInto(tab.base, 'B')
  const old = tab.session.apiFor({ account: 'A', visit: 1 })
  await assert.rejects(old.myRole(), { kind: 'signedOut' })
  assert.deepEqual(server.asked, [keyOf('A', 0)])
  assert.equal(tab.now().account, 'B')
})

test('a key refused by the database is renewed once, and the request sent again', async () => {
  const server = database(fakeServer(), (token) => token === keyOf('A', 0))
  const tab = await openTab({ base: browserOf('A'), server })
  assert.equal(await apiOf(tab).myRole(), 'student')
  assert.deepEqual(server.asked, [keyOf('A', 0), keyOf('A', 1)])
  assert.equal(server.calls.filter(({ kind }) => kind === 'renewal').length, 1)
  assert.deepEqual(tab.now(), { status: 'signedIn', account: 'A', visit: 1 })
})

test('another account signs in while a refused key is renewed: nothing is sent as them', async () => {
  const server = database(fakeServer(), (token) => token === keyOf('A', 0))
  const tab = await openTab({ base: browserOf('A'), server })
  server.answers.renewal = () => {
    signInto(tab.base, 'B', { token: keyOf('B', 7) })
    return json(200, server.session('B'))
  }
  await assert.rejects(apiOf(tab).myRole(), { kind: 'signedOut' })
  assert.deepEqual(server.asked, [keyOf('A', 0)])
  assert.equal(tab.now().account, 'B')
})

test('a refused renewal ends the session for good, reload included', async () => {
  const refused = () => json(400, { code: 400, error_code: 'refresh_token_not_found', msg: 'x' })
  for (const left of [3600, -10]) {
    const server = database(fakeServer({ renewal: refused }), () => true)
    const base = browserOf('A')
    const tab = await openTab({ base, server })
    signInto(base, 'A', { left })
    await assert.rejects(apiOf(tab).myRole(), { kind: 'signedOut' })
    await settled()
    assert.deepEqual(tab.now(), { status: 'signedOut', reason: 'expired', busy: false })
    assert.deepEqual(keysOf(base), [])
    assert.equal((await openTab({ base })).now().status, 'signedOut')
  }
})

test('the renewal is refused because another tab has just made it: still signed in', async () => {
  const server = database(fakeServer(), (token) => token === keyOf('A', 0))
  const base = browserOf('A')
  const tab = await openTab({ base, server })
  server.answers.renewal = () => {
    signInto(base, 'A', { token: keyOf('A', 7) })
    return json(400, { code: 400, error_code: 'refresh_token_already_used', msg: 'x' })
  }
  assert.equal(await apiOf(tab).myRole(), 'student')
  assert.deepEqual(server.asked, [keyOf('A', 0), keyOf('A', 7)])
  assert.equal(tab.now().status, 'signedIn')
})

test('a filter’s 401 isn’t the end of the session', async () => {
  const server = database(fakeServer(), () => true, () => new Response('<html>', { status: 401 }))
  const tab = await openTab({ base: browserOf('A'), server })
  await assert.rejects(apiOf(tab).myRole(), { kind: 'noAnswer' })
  assert.equal(server.calls.length, 0)
  assert.equal(tab.now().status, 'signedIn')
})

test('no network, a filter or too many requests during a renewal: still signed in', async (t) => {
  const lost = () => {
    throw new TypeError('Failed to fetch')
  }
  for (const renewal of [lost, () => json(429, {}), () => new Response('<html>', { status: 403 }), () => json(503, {}), () => json(402, { message: 'x' }), () => json(200, {})]) {
    const base = browserOf('A')
    const tab = await openTab({ base, server: database(fakeServer({ renewal })) })
    signInto(base, 'A', { left: -10 })
    t.mock.timers.enable({ apis: ['setTimeout'] })
    const asked = apiOf(tab).myRole().then(() => 'answered', (error) => error.kind)
    for (let i = 0; i < 80; i += 1) { // until the library gives up
      await settled()
      t.mock.timers.tick(1000)
    }
    assert.equal(await asked, 'noAnswer')
    t.mock.timers.reset()
    assert.deepEqual(tab.now(), { status: 'signedIn', account: 'A', visit: 1 })
    assert.deepEqual(keysOf(base), [SESSION_KEY])
  }
})
