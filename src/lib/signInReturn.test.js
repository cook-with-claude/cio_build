import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import { test } from 'node:test'
import { readReturn } from './signInReturn.js'

const APP = 'https://app.test/'

test('an ordinary address isn’t a return from Google', () => {
  for (const end of ['', '?eleve=1', '#haut', '?code=']) assert.equal(readReturn(APP + end), null, end)
})

test('each refusal has its screen, after the ? or the #', () => {
  for (const mark of ['?', '#']) {
    const back = (text) => readReturn(`${APP}${mark}error=server_error&error_description=${encodeURIComponent(text)}`)
    assert.deepEqual(back('not_school_account'), { reason: 'notSchool', hasCode: false })
    assert.deepEqual(back('google_only'), { reason: 'notSchool', hasCode: false })
    assert.deepEqual(back('testers_only'), { reason: 'testers', hasCode: false })
  }
})

test('anything else is only « n’a pas abouti »', () => {
  for (const end of ['?error=access_denied', '?code=abc', '?error_description=constructor', '?error_description=__proto__', '?error_description=Vous%20avez%20gagn%C3%A9', '#access_token=x']) {
    assert.deepEqual(readReturn(APP + end), { reason: 'failed', hasCode: end.includes('code=') && !end.includes('error_code=') }, end)
  }
})

test('the codes are the database’s own', () => {
  const dir = new URL('../../supabase/migrations/', import.meta.url)
  const sql = readdirSync(dir).map((file) => readFileSync(new URL(file, dir), 'utf8')).join('\n')
  const body = sql.slice(sql.lastIndexOf('function private.sign_in_refusal'))
  const codes = new Set([...body.slice(0, body.indexOf('$$;') + 1 || 3000).matchAll(/'((?:not|google|testers)_\w+)'/g)].map((match) => match[1]))
  assert.deepEqual([...codes].sort(), ['google_only', 'not_school_account', 'testers_only'])
})
