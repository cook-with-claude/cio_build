import assert from 'node:assert/strict'
import { test } from 'node:test'
import { ApiError } from '../lib/api.js'
import { askWho } from './account.js'

const PROFILE = { full_name: 'Élève Test 1' }
const ask = (role, profile = PROFILE) => {
  const answer = (value) => async () => {
    if (value instanceof Error) throw value
    return value
  }
  return askWho({ myRole: answer(role), myProfile: answer(profile) })
}

test('the role comes from the server, with the name to show', async () => {
  assert.deepEqual(await ask('student'), { role: 'student', name: 'Élève Test 1' })
  assert.deepEqual(await ask('counselor'), { role: 'counselor', name: 'Élève Test 1' })
})

test('an account that can’t stay signed in', async () => {
  assert.deepEqual(await ask(new ApiError('refused', 'not_school_account')), { over: 'notSchool' })
  // Deleted: the sign-in screen, without « vos rendez-vous sont conservés ».
  assert.deepEqual(await ask(new ApiError('refused', 'no_profile')), { over: null })
  assert.deepEqual(await ask(new ApiError('signedOut', 'not_signed_in')), { over: 'expired' })
  assert.deepEqual(await ask('student', null), { over: null })
  assert.deepEqual(await ask('student', new ApiError('signedOut', 'not_signed_in')), { over: 'expired' })
})

test('anything else is an error screen, never a side', async () => {
  for (const role of [new ApiError('noAnswer', 'no_answer'), new ApiError('refused', 'unknown'), new Error('x'), 'admin', null]) {
    assert.deepEqual(await ask(role), { failed: true })
  }
})
