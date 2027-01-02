import assert from 'node:assert/strict'
import { test } from 'node:test'
import { clientFetch, memoryStorage, SESSION_KEY, sessionStorageOn } from './supabaseClient.js'

const URLS = {
  renewal: 'https://db.test/auth/v1/token?grant_type=refresh_token',
  exchange: 'https://db.test/auth/v1/token?grant_type=pkce',
  data: 'https://db.test/rest/v1/rpc/my_role',
}
const session = (values) => ({ access_token: 'key', refresh_token: 'r', token_type: 'bearer', expires_in: 3600, user: { id: 'A' }, ...values })
const SESSION = JSON.stringify(session({ visit: 'v' }))
const json = (status, body) => new Response(JSON.stringify(body), { status })

test('storage: reads who is signed in, whatever is in it', () => {
  const base = memoryStorage()
  const storage = sessionStorageOn(base, memoryStorage())
  assert.equal(storage.read(), null)
  for (const bad of ['', 'null', '{', '{}', '"x"', '{"access_token":"key"}']) {
    base.setItem(SESSION_KEY, bad)
    assert.equal(storage.read(), null, bad)
  }
  base.setItem(SESSION_KEY, SESSION)
  assert.deepEqual(storage.read(), { token: 'key', account: 'A', visit: 'v' })
})

test('storage: erase() takes all of the sign-in’s keys and nothing else', () => {
  const base = memoryStorage()
  const tab = memoryStorage()
  const storage = sessionStorageOn(base, tab)
  base.setItem('cio-theme', 'dark')
  storage.arrive()
  storage.setItem(SESSION_KEY, SESSION)
  storage.setItem(`${SESSION_KEY}-flow-1-code-verifier`, 'code')
  assert.equal(storage.hasLeft(), true)
  assert.equal(storage.erase(), true)
  assert.equal(storage.hasLeft(), false)
  assert.equal(base.length, 2) // the theme, and the number of the visit that ended
  assert.doesNotMatch(base.getItem(`${SESSION_KEY}-ended`), /key|A/)
  assert.equal(base.getItem('cio-theme'), 'dark')
  assert.equal(tab.length, 0)
})

test('storage: only a sign-in that is arriving, or the renewal of what is there, is written', () => {
  const base = memoryStorage()
  const storage = sessionStorageOn(base, memoryStorage())
  const write = (values) => storage.setItem(SESSION_KEY, JSON.stringify(session(values)))
  const key = () => JSON.parse(base.getItem(SESSION_KEY))?.refresh_token
  write()
  assert.equal(key(), undefined)
  storage.arrive()
  write({ refresh_token: 'r1' })
  write({ refresh_token: 'x' }) // kept once: the library saves twice after an exchange
  assert.equal(storage.arrived(), true)
  const { visit } = storage.read()
  assert.ok(visit)
  assert.equal(base.length, 1) // the mark is gone
  write({ refresh_token: 'x' }) // arrived once, not twice
  assert.equal(key(), 'r1')
  storage.renewed('r1', 'r2')
  write({ refresh_token: 'r2' })
  assert.equal(key(), 'r2')
  assert.equal(storage.read().visit, visit)
  storage.renewed('r1', 'r3') // another tab renewed it first
  write({ refresh_token: 'r3' })
  assert.equal(key(), 'r2')
  storage.refused('r1') // the library erases, but this isn't the one refused
  storage.removeItem(SESSION_KEY)
  assert.equal(key(), 'r2')
  storage.refused('r2')
  storage.removeItem(SESSION_KEY)
  assert.equal(base.length, 0)
  storage.renewed('r2', 'r4')
  write({ refresh_token: 'r4' })
  assert.equal(base.length, 0)
})

test('storage: who has left, or was replaced, never comes back', () => {
  const base = memoryStorage()
  const storage = sessionStorageOn(base, memoryStorage())
  const arrive = (token) => {
    storage.arrive()
    storage.setItem(SESSION_KEY, JSON.stringify(session({ refresh_token: token })))
    return base.getItem(SESSION_KEY)
  }
  const first = arrive('r1')
  const second = arrive('r2')
  base.setItem(SESSION_KEY, first) // a late tab, at the same instant
  assert.equal(storage.read(), null)
  assert.equal(storage.getItem(SESSION_KEY), null) // nor does the library see it
  base.setItem(SESSION_KEY, second)
  assert.ok(storage.read())
  storage.erase()
  base.setItem(SESSION_KEY, second)
  assert.equal(storage.read(), null)
})

test('storage: a browser that refuses only to erase still signs in, and loses the keys on leaving', () => {
  const base = memoryStorage()
  base.removeItem = () => {
    throw new Error('blocked')
  }
  const storage = sessionStorageOn(base, memoryStorage())
  storage.arrive()
  storage.setItem(SESSION_KEY, SESSION)
  storage.setItem(SESSION_KEY, SESSION) // as the library does
  assert.equal(storage.arrived(), true)
  assert.ok(storage.read())
  assert.equal(storage.erase(), false)
  assert.equal(base.getItem(SESSION_KEY), 'null')
})

test('storage: a page that opens while nobody is signed in removes nothing', () => {
  const base = memoryStorage()
  let removed = 0
  base.removeItem = () => (removed += 1) // it could be a sign-in of that very instant
  sessionStorageOn(base, memoryStorage())
  assert.equal(removed, 0)
})

test('storage: a tab that can’t keep that it has left remembers it itself', () => {
  const tab = memoryStorage()
  tab.setItem = () => {
    throw new Error('full')
  }
  const storage = sessionStorageOn(memoryStorage(), tab)
  storage.stayOut()
  assert.equal(storage.isOut(), true)
})

test('fetch: a new session keeps only what the app needs, on this phone’s clock', async () => {
  const fetch = clientFetch(
    async () => json(200, { access_token: 'key', refresh_token: 'r', token_type: 'bearer', expires_in: 3600, expires_at: 5, provider_token: 'google', user: { id: 'A', email: 'eleve.test1@example.test' } }),
    { now: () => 1000000 },
  )
  for (const url of [URLS.renewal, URLS.exchange]) {
    assert.deepEqual(await (await fetch(url)).json(), {
      access_token: 'key', refresh_token: 'r', token_type: 'bearer', expires_in: 3600, expires_at: 4600, user: { id: 'A' },
    })
  }
})

test('fetch: too many requests, then no renewal for 30 to 90 seconds', async () => {
  let time = 0
  let sent = 0
  const fetch = clientFetch(async () => ((sent += 1), json(429, {})), { now: () => time, random: () => 0.5 })
  await assert.rejects(fetch(URLS.renewal), TypeError)
  time = 59999
  await assert.rejects(fetch(URLS.renewal), TypeError)
  assert.equal(sent, 1)
  assert.equal((await fetch(URLS.exchange)).status, 429) // a sign-in isn't held back
  time = 60000
  await assert.rejects(fetch(URLS.renewal), TypeError)
  assert.equal(sent, 3)
})

test('fetch: a page that isn’t the sign-in server’s is a lost network; a real refusal goes through', async () => {
  const page = (status) => clientFetch(async () => new Response('<html>', { status }))
  for (const status of [200, 401, 403, 503]) await assert.rejects(page(status)(URLS.renewal), TypeError)
  await assert.rejects(page(200)(URLS.exchange), TypeError)
  for (const body of [{ code: 400, error_code: 'refresh_token_not_found' }, { code: 'refresh_token_not_found' }]) {
    assert.equal((await clientFetch(async () => json(400, body))(URLS.renewal)).status, 400)
  }
  // JSON, but from the host or a filter.
  const { refresh_token: _, ...noRenewalKey } = session()
  for (const [status, body] of [[200, {}], [200, noRenewalKey], [200, session({ expires_in: undefined })], [200, session({ user: {} })], [200, session({ expires_in: '3600' })], [200, session({ expires_in: -1 })], [200, session({ access_token: {} })], [403, { code: 'blocked' }], [400, { error_code: 'policy' }], [400, { code: 400 }], [402, { code: 'x' }], [403, { error: 'x' }], [408, { code: 'x' }], [500, { code: 'x' }], [400, null]]) {
    await assert.rejects(clientFetch(async () => json(status, body))(URLS.renewal), TypeError, `${status}`)
  }
})

test('fetch: every other request is left alone', async () => {
  const answer = json(429, {})
  assert.equal(await clientFetch(async () => answer)(URLS.data), answer)
})
