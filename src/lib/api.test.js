import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { test } from 'node:test'
import { ApiError, CALLS, createApi } from './api.js'

// A fake supabase-js client: records what is asked, then answers `reply`
// (a value, or a function of the abort signal).
function fakeClient(reply = { data: null, error: null, status: 200 }) {
  const log = []
  function builder(entry) {
    let signal
    const b = {
      select: (cols) => ((entry.select = cols), b),
      setHeader: (name, value) => (((entry.headers ??= {})[name] = value), b),
      retry: (on) => ((entry.retry = on), b),
      maybeSingle: () => ((entry.single = true), b),
      abortSignal: (s) => ((signal = entry.signal = s), b),
      then: (ok, ko) =>
        new Promise((resolve) => resolve(typeof reply === 'function' ? reply(signal) : reply)).then(ok, ko),
    }
    return b
  }
  const client = {
    rpc(fn, params, options) {
      const entry = { fn, params, options }
      log.push(entry)
      return builder(entry)
    },
    from(table) {
      const entry = { table }
      log.push(entry)
      return builder(entry)
    },
  }
  return { client, log }
}

const METHODS = [
  'myRole', 'settings', 'daysOff', 'myProfile', 'listClasses', 'chooseClass', 'bookableSlots',
  'myBookings', 'myTimetable', 'saveTimetable', 'deleteTimetable', 'book', 'cancelMine',
  'counselorSlots', 'counselorBookings', 'setCell', 'openDay', 'closeDay', 'copyWeek', 'undoCopy',
  'answer', 'cancel', 'addMeeting', 'cancelDay', 'updateSettings',
]

test('the api has the calls of docs/foundation.md section 1, and no other', () => {
  assert.deepEqual(Object.keys(createApi(fakeClient().client, { accessToken: null })).sort(), [...METHODS].sort())
})

// What each method is given, and what the server must receive.
const SENT = [
  ['myRole', [], 'my_role', {}],
  ['daysOff', ['2026-09-01', '2026-09-30'], 'list_days_off', { p_from: '2026-09-01', p_to: '2026-09-30' }],
  ['listClasses', [], 'list_classes', {}],
  ['chooseClass', ['T1'], 'choose_my_class', { p_class: 'T1' }],
  ['bookableSlots', [], 'list_bookable_slots', {}],
  ['myBookings', [], 'my_bookings', {}],
  ['saveTimetable', [['w'], 'r1'], 'save_my_timetable', { p_weeks: ['w'], p_request_id: 'r1' }],
  ['deleteTimetable', ['r1'], 'delete_my_timetable', { p_request_id: 'r1' }],
  [
    'book',
    [{ slotId: 's1', topic: 'autre', topicOther: 'Césure', longReason: 'autre', longReasonOther: 'Deux pays', requestId: 'r1' }],
    'book_slot',
    { p_slot_id: 's1', p_topic: 'autre', p_topic_other: 'Césure', p_long_reason: 'autre', p_long_reason_other: 'Deux pays', p_request_id: 'r1' },
  ],
  ['cancelMine', ['b1', 'malade'], 'cancel_my_booking', { p_booking_id: 'b1', p_reason: 'malade' }],
  ['counselorSlots', ['2026-09-01'], 'counselor_slots', { p_from: '2026-09-01' }],
  ['counselorBookings', ['2026-09-01'], 'counselor_bookings', { p_from: '2026-09-01' }],
  ['setCell', [{ date: '2026-09-01', start: '09:00', kind: 'open', requestId: 'r1' }], 'set_cell', { p_date: '2026-09-01', p_start: '09:00', p_kind: 'open', p_request_id: 'r1' }],
  ['openDay', ['2026-09-01', 'r1'], 'open_day', { p_date: '2026-09-01', p_request_id: 'r1' }],
  ['closeDay', ['2026-09-01', 'r1'], 'close_day', { p_date: '2026-09-01', p_request_id: 'r1' }],
  ['copyWeek', ['2026-09-07', 'k1'], 'copy_previous_week', { p_week_start: '2026-09-07', p_batch_id: 'k1' }],
  ['undoCopy', ['k1'], 'undo_copy', { p_batch_id: 'k1' }],
  ['answer', ['b1', 'refuse'], 'answer_request', { p_booking_id: 'b1', p_answer: 'refuse' }],
  ['cancel', ['b1', false], 'cancel_booking', { p_booking_id: 'b1', p_close_slot: false }],
  [
    'addMeeting',
    [{ date: '2026-09-01', start: '09:00', name: 'Élève Test 1', topic: 'sat', requestId: 'r1' }],
    'add_in_person_booking',
    { p_date: '2026-09-01', p_start: '09:00', p_name: 'Élève Test 1', p_topic: 'sat', p_request_id: 'r1' },
  ],
  ['cancelDay', ['2026-09-01', 'r1'], 'cancel_day', { p_date: '2026-09-01', p_request_id: 'r1' }],
  [
    'updateSettings',
    [{ slotMinutes: 25, cutoffTime: '13:35', approvalMode: false, requestId: 'r1' }],
    'update_settings',
    { p_request_id: 'r1', p_slot_minutes: 25, p_cutoff_time: '13:35', p_approval_mode: false },
  ],
]

test('each method sends its parameters in the body, never in the address', async () => {
  assert.deepEqual(SENT.map(([m]) => m).sort(), Object.keys(CALLS).sort())
  for (const [method, args, fn, params] of SENT) {
    const { client, log } = fakeClient({ data: 'answer', error: null, status: 200 })
    assert.equal(await createApi(client, { accessToken: null })[method](...args), 'answer', method)
    assert.equal(log.length, 1, method)
    assert.equal(log[0].fn, fn, method)
    assert.deepEqual(log[0].params, params, method)
    assert.equal(log[0].options, undefined, `${method}: no get: true`)
    assert.ok(log[0].signal instanceof AbortSignal, method)
  }
})

test('every parameter is sent, null when missing', async () => {
  for (const [method, { params }] of Object.entries(CALLS)) {
    const { client, log } = fakeClient()
    await createApi(client, { accessToken: null })[method]()
    assert.deepEqual(log[0].params, Object.fromEntries(params.map((p) => [p, null])), method)
  }
})

test('table reads: named columns only, no filter, no automatic retry', async () => {
  const reads = [
    ['settings', 'settings', 'slot_minutes, cutoff_time, approval_mode, booking_horizon_weeks'],
    ['myProfile', 'profiles', 'id, full_name, class_name, level, class_year'],
    ['myTimetable', 'timetables', 'school_year, weeks'],
  ]
  for (const [method, table, select] of reads) {
    const { client, log } = fakeClient({ data: { a: 1 }, error: null, status: 200 })
    assert.deepEqual(await createApi(client, { accessToken: null })[method](), { a: 1 })
    const { signal, ...asked } = log[0]
    assert.deepEqual(asked, { table, select, retry: false, single: true }, method)
    assert.ok(signal instanceof AbortSignal)
  }
})

// --- The three kinds of failure -------------------------------------------------

const rejects = async (reply, kind, code, options) => {
  const api = createApi(fakeClient(reply).client, { accessToken: null, ...options })
  await assert.rejects(api.book({}), (error) => {
    assert.ok(error instanceof ApiError)
    assert.deepEqual([error.kind, error.code], [kind, code])
    assert.equal(error.message, `${kind}:${code}`)
    assert.equal(error.cause, undefined)
    assert.deepEqual(Object.keys(error).sort(), ['code', 'kind'])
    assert.ok(!JSON.stringify([error.message, error.stack, { ...error }]).includes('Élève'))
    return true
  })
}

const refusal = (status, code, message) => ({
  data: null,
  status,
  error: { code, message, details: 'Élève Test 1', hint: 'Élève Test 1' },
})

test('refused: HTTP 400, P0001 and a known code', async () => {
  await rejects(refusal(400, 'P0001', 'day_closed'), 'refused', 'day_closed')
  await rejects(refusal(400, 'P0001', 'not_a_student'), 'refused', 'not_a_student')
})

test('refused unknown: anything else, and no server text', async () => {
  await rejects(refusal(400, 'P0001', 'Élève Test 1'), 'refused', 'unknown')
  await rejects(refusal(400, '22P02', 'day_closed'), 'refused', 'unknown')
  await rejects(refusal(409, 'P0001', 'day_closed'), 'refused', 'unknown')
  await rejects(refusal(404, 'PGRST202', 'Élève Test 1'), 'refused', 'unknown')
  await rejects(refusal(403, '', 'blocked by a filter'), 'refused', 'unknown')
})

test('signedOut: the database’s 401 or not_signed_in', async () => {
  await rejects(refusal(401, '42501', 'permission denied'), 'signedOut', 'not_signed_in')
  await rejects(refusal(401, 'PGRST301', 'JWT expired'), 'signedOut', 'not_signed_in')
  await rejects(refusal(403, '42501', 'permission denied'), 'signedOut', 'not_signed_in') // rights taken away
  await rejects(refusal(400, 'P0001', 'not_signed_in'), 'signedOut', 'not_signed_in')
})

test('noAnswer: no network, HTTP 5xx or a thrown error', async () => {
  await rejects(refusal(0, '', 'TypeError: Failed to fetch'), 'noAnswer', 'no_answer')
  await rejects(refusal(undefined, '', 'Élève Test 1'), 'noAnswer', 'no_answer')
  await rejects(refusal(500, 'P0001', 'day_closed'), 'noAnswer', 'no_answer')
  await rejects(refusal(503, '', 'Élève Test 1'), 'noAnswer', 'no_answer')
  const thrown = () => {
    throw new Error('Élève Test 1')
  }
  await rejects(thrown, 'noAnswer', 'no_answer')
  await assert.rejects(createApi({ rpc: thrown }, { accessToken: null }).myRole(), { message: 'noAnswer:no_answer' })
  await assert.rejects(createApi({ from: thrown }, { accessToken: null }).settings(), { message: 'noAnswer:no_answer' })
})

// A captive portal or filtering proxy: the write may have been done.
test('noAnswer: an unreadable answer below 400, or HTTP 408', async () => {
  for (const status of [200, 201, 302]) {
    await rejects(refusal(status, undefined, '<html>Élève Test 1</html>'), 'noAnswer', 'no_answer')
  }
  await rejects(refusal(408, '', 'Request Timeout'), 'noAnswer', 'no_answer')
  // The session isn't over because a filter asks for its own password.
  await rejects(refusal(401, undefined, '<html>'), 'noAnswer', 'no_answer')
  await rejects(refusal(401, 'proxy_auth', 'x'), 'noAnswer', 'no_answer')
})

test('noAnswer after our time limit, and the request is aborted', async () => {
  let signal
  const never = (s) => {
    signal = s
    return new Promise(() => {})
  }
  await rejects(never, 'noAnswer', 'no_answer', { timeoutMs: 5 })
  assert.equal(signal.aborted, true)
})

test('the timer is cleared after an answer and after a failure; 15 s by default', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] })
  for (const reply of [{ data: 1, error: null, status: 200 }, refusal(400, 'P0001', 'day_closed')]) {
    const { client, log } = fakeClient(reply)
    await createApi(client, { accessToken: null }).myRole().catch(() => {})
    t.mock.timers.tick(20000)
    assert.equal(log[0].signal.aborted, false)
  }
  const { client, log } = fakeClient(() => new Promise(() => {}))
  const call = assert.rejects(createApi(client, { accessToken: null }).myRole(), { kind: 'noAnswer' })
  await Promise.resolve()
  t.mock.timers.tick(14999)
  assert.equal(log[0].signal.aborted, false)
  t.mock.timers.tick(1)
  await call
  assert.equal(log[0].signal.aborted, true)
})

// --- The SQL ---------------------------------------------------------------------

// Parameter names of the last definition of each public function.
function publicFunctions() {
  const dir = new URL('../../supabase/migrations/', import.meta.url)
  const found = {}
  const statement = /^(create(?: or replace)?|drop) function (?:if exists )?public\.(\w+)\s*\(([^)]*)\)/gm
  for (const file of readdirSync(dir).filter((f) => f.endsWith('.sql')).sort()) {
    const sql = readFileSync(new URL(file, dir), 'utf8').replace(/--.*$/gm, '')
    for (const [, verb, name, list] of sql.matchAll(statement)) {
      if (verb === 'drop') delete found[name]
      else found[name] = list.split(',').map((p) => p.trim().split(/\s+/)[0]).filter(Boolean)
    }
  }
  return found
}

test('CALLS matches the migrations: same names, same parameters, same order', () => {
  const functions = publicFunctions()
  for (const [method, { fn, params }] of Object.entries(CALLS)) {
    assert.deepEqual(params, functions[fn], `${method} -> ${fn}`)
  }
})

test('each request carries its own account’s token; none is sent once there is none', async () => {
  let token = 'token-A'
  const { client, log } = fakeClient()
  const api = createApi(client, { accessToken: async () => token })
  await api.deleteTimetable('r1')
  await api.myProfile()
  assert.deepEqual(log.map((entry) => entry.headers), Array(2).fill({ Authorization: 'Bearer token-A' }))
  token = null // signed out, or someone else signed in
  for (const send of [() => api.deleteTimetable('r2'), () => api.myProfile()]) {
    await assert.rejects(send(), { kind: 'signedOut', code: 'not_signed_in' })
  }
  assert.equal(log.length, 2)
})

test('a refused token: a new one is asked for once, and the request sent again', async () => {
  const asked = []
  const tokens = ['old', 'new', 'never']
  const accessToken = async (options) => (asked.push(options), tokens[asked.length - 1])
  const replies = [refusal(401, 'PGRST303', 'JWT expired'), { data: 'student', error: null, status: 200 }]
  const { client, log } = fakeClient(() => replies.shift())
  assert.equal(await createApi(client, { accessToken }).myRole(), 'student')
  assert.deepEqual(asked, [undefined, { stale: 'old' }])
  assert.deepEqual(log.map((entry) => entry.headers.Authorization), ['Bearer old', 'Bearer new'])

  // Refused twice: over, no third try.
  asked.length = 0
  const again = fakeClient(refusal(401, 'PGRST303', 'JWT expired'))
  await assert.rejects(createApi(again.client, { accessToken }).myRole(), { kind: 'signedOut' })
  assert.equal(again.log.length, 2)
  // Any other failure may have been written: never sent again by itself.
  for (const reply of [refusal(503, '', 'x'), refusal(401, undefined, '<html>'), refusal(400, 'P0001', 'day_closed')]) {
    asked.length = 0
    const once = fakeClient(reply)
    await assert.rejects(createApi(once.client, { accessToken }).deleteTimetable('r1'))
    assert.equal(once.log.length, 1)
  }
})

test('a token that never comes, or comes too late: given up, and never sent', async () => {
  const { client, log } = fakeClient()
  let give
  const api = createApi(client, { timeoutMs: 5, accessToken: () => new Promise((resolve) => (give = resolve)) })
  await assert.rejects(api.deleteTimetable('r1'), { kind: 'noAnswer' })
  give('late')
  await new Promise(setImmediate)
  assert.equal(log.length, 0)
})

test('an api made without saying whose token it carries is refused at once', () => {
  assert.throws(() => createApi(fakeClient().client), /accessToken/)
  assert.throws(() => createApi(fakeClient().client, { timeoutMs: 5 }), /accessToken/)
})
