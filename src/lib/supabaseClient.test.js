import assert from 'node:assert/strict'
import { test } from 'node:test'
import { clientFetch, memoryStorage, SESSION_KEY, sessionStorageOn } from './supabaseClient.js'

const URLS = {
  renewal: 'https://db.test/auth/v1/token?grant_type=refresh_token',
  exchange: 'https://db.test/auth/v1/token?grant_type=pkce',
  data: 'https://db.test/rest/v1/rpc/my_role',
}
const SESSION = JSON.stringify({ access_token: 'key', user: { id: 'A' } })
const json = (status, body) => new Response(JSON.stringify(body), { status })

test('storage: reads who is signed in, whatever is in it', () => {
  const base = memoryStorage()
  const storage = sessionStorageOn(base)
  assert.equal(storage.read(), null)
  for (const bad of ['', 'null', '{', '{}', '"x"', '{"access_token":"key"}']) {
    base.setItem(SESSION_KEY, bad)
    assert.equal(storage.read(), null, bad)
  }
  base.setItem(SESSION_KEY, SESSION)
  assert.deepEqual(storage.read(), { token: 'key', account: 'A' })
})

test('storage: erase() takes all of the sign-in’s keys and nothing else, and keeps a late session out', () => {
  const base = memoryStorage()
  const storage = sessionStorageOn(base)
  base.setItem('cio-theme', 'dark')
  storage.setItem(SESSION_KEY, SESSION)
  storage.setItem(`${SESSION_KEY}-flow-1-code-verifier`, 'code')
  assert.equal(storage.hasLeft(), true)
  storage.erase()
  assert.equal(base.length, 1)
  assert.equal(base.getItem('cio-theme'), 'dark')
  storage.setItem(SESSION_KEY, SESSION)
  assert.equal(storage.read(), null)
  // Leaving for Google again still works, and the next session is kept.
  storage.setItem(`${SESSION_KEY}-flow-2-code-verifier`, 'code')
  assert.equal(storage.hasLeft(), true)
  storage.forgetLeaving()
  assert.equal(storage.hasLeft(), false)
  storage.open()
  storage.setItem(SESSION_KEY, SESSION)
  assert.equal(storage.read().account, 'A')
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
  for (const [status, body] of [[200, {}], [400, { code: 400 }], [402, { code: 'x' }], [403, { error: 'x' }], [408, { code: 'x' }], [500, { code: 'x' }], [400, null]]) {
    await assert.rejects(clientFetch(async () => json(status, body))(URLS.renewal), TypeError, `${status}`)
  }
})

test('fetch: every other request is left alone', async () => {
  const answer = json(429, {})
  assert.equal(await clientFetch(async () => answer)(URLS.data), answer)
})
