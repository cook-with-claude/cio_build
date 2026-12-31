import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createElement, useState } from 'react'
import { renderToString } from 'react-dom/server'
import { dayHasAvailableSlot, nextAvailableSlot, studentCell, studentDayNote } from '@/components/student/availability'
import { ApiError } from '@/lib/api'
import { cancellationKind } from '@/lib/rules'
import { blankTimetable } from '@/lib/timetable'
import { toServerWeeks } from './studentState.js'
import { createStudentStore, useStudentStore } from './useStudentStore.js'

// Mon 2027-01-11, 10:00:00 in Beirut, on the phone and (unless said) the server.
const TEN = Date.UTC(2027, 0, 11, 8, 0, 0)
const MON = '2027-01-11'
const WED = '2027-01-13'
const THU = '2027-01-14'
const ME = '00000000-0000-4000-8000-0000000000b2'
const OTHER = '00000000-0000-4000-8000-0000000000b3'

const flush = () => new Promise(setImmediate)
const lost = () => new ApiError('noAnswer', 'no_answer')

const time = (id, date, start_time, end_time, booking_id = null) => ({ id, date, start_time, end_time, booking_id })
const row = (id, date, start_time, end_time, more) => ({
  id,
  status: 'confirmed',
  auto_accepted: false,
  date,
  start_time,
  end_time,
  topic: 'metiers',
  topic_other: null,
  long_status: null,
  long_reason: null,
  long_reason_other: null,
  cancelled_by: null,
  ...more,
})

const weeks = (value) => toServerWeeks(blankTimetable(value))

// A phone whose time and timers only move when the test says so.
function fakeEnv(at = TEN) {
  let now = at
  const timers = []
  const watchers = []
  return {
    timers,
    watchers,
    now: () => now,
    advance: (ms) => (now += ms),
    setInterval: (fn, ms) => timers.push({ fn, ms }),
    clearInterval: () => {},
    isVisible: () => true,
    onVisible(fn) {
      watchers.push(fn)
      return () => {}
    },
  }
}

// A fake api answering from `server`, which the test changes as it likes.
// `calls`: [name, ...arguments]. `will[name]`: what the next calls of that
// action do, in order (a function that may change `server` and throw).
function fakeApi(changes) {
  const server = {
    now: '2027-01-11T10:00:00.000+02:00',
    profile: { id: ME, full_name: 'Élève Test 1', class_name: 'Terminale B', level: 'terminale', class_year: '2026-2027' },
    settings: { slot_minutes: 25, cutoff_time: '13:35:00', approval_mode: true, booking_horizon_weeks: 2 },
    days: [{ date: WED, reason: null, label: null, free_tomorrow: false }],
    slots: [time('s1', WED, '09:05', '09:30')],
    bookings: [],
    daysOff: [],
    timetable: null,
    ...changes,
  }
  const calls = []
  const will = {}
  const answer = (name, value, ...args) => {
    calls.push([name, ...args])
    const next = will[name]?.shift()
    return new Promise((resolve) => resolve(next ? next() : structuredClone(value())))
  }
  const read = (name, value) => (...args) => answer(name, value, ...args)
  const api = {
    settings: read('settings', () => server.settings),
    bookableSlots: read('bookableSlots', () => ({ now: server.now, days: server.days, slots: server.slots })),
    myBookings: read('myBookings', () => server.bookings),
    myProfile: read('myProfile', () => server.profile),
    daysOff: read('daysOff', () => server.daysOff),
    myTimetable: read('myTimetable', () => server.timetable),
    book: read('book', () => row('b9', WED, '09:05', '09:30', { status: 'pending' })),
    cancelMine: read('cancelMine', () => row('b1', THU, '10:05', '10:30', { status: 'cancelled', cancelled_by: 'student' })),
    saveTimetable: read('saveTimetable', () => null),
    deleteTimetable: read('deleteTimetable', () => null),
    chooseClass: read('chooseClass', () => ({ class_name: 'Terminale B' })),
  }
  const names = () => calls.map(([name]) => name).sort()
  const of = (name) => calls.filter((c) => c[0] === name).map((c) => c.slice(1))
  return { api, server, calls, will, names, of }
}

const LIGHT = ['bookableSlots', 'myBookings', 'myProfile', 'settings']
const FULL = ['bookableSlots', 'daysOff', 'myBookings', 'myProfile', 'myTimetable', 'settings']

// A store that has loaded once; `calls` is emptied.
async function ready(changes, options) {
  const fake = fakeApi(changes)
  const env = fakeEnv()
  let n = 0
  const store = createStudentStore(fake.api, { env, newId: () => `id-${++n}`, ...options })
  store.engine.start()
  await flush()
  const state = () => store.engine.getSnapshot()
  fake.calls.length = 0
  return { ...fake, ...store, env, state }
}

// The minute's reload.
async function minute(s) {
  s.env.timers.find((t) => t.ms === 60000).fn()
  await flush()
}

const fail = () => {
  throw lost()
}

// --- Loading ----------------------------------------------------------------

test('before the first answer: status and now only', () => {
  const { api } = fakeApi()
  const { engine } = createStudentStore(api, { env: fakeEnv() })
  assert.deepEqual(engine.getSnapshot(), { status: 'loading', now: { date: MON, time: '10:00' } })
})

test('the first load asks for everything, days off from 60 days back to 340 ahead', async () => {
  const fake = fakeApi()
  const { engine } = createStudentStore(fake.api, { env: fakeEnv() })
  engine.start()
  await flush()
  assert.deepEqual(fake.names(), FULL)
  assert.deepEqual(fake.of('daysOff'), [['2026-11-12', '2027-12-17']])
  const state = engine.getSnapshot()
  assert.equal(state.status, 'ready')
  assert.equal(state.stale, false)
  assert.deepEqual(state.busy, {})
  assert.equal(state.students[0].name, 'Élève Test 1')
  assert.equal(state.live, true)
})

test('the state carries none of the server’s raw answers', async () => {
  const { state } = await ready({ timetable: { school_year: '2026-2027', weeks: weeks('free') } })
  assert.deepEqual(Object.keys(state()).sort(), [
    'bookings', 'busy', 'closedDays', 'daysOff', 'freeTomorrow', 'live', 'notifications', 'now', 'settings', 'slots',
    'stale', 'status', 'students', 'timetable',
  ])
})

test('the minute’s reload asks four things and keeps the rest', async () => {
  const s = await ready({
    daysOff: [{ date: THU, label: 'Grève' }],
    timetable: { school_year: '2026-2027', weeks: weeks('free') },
  })
  s.server.slots = []
  s.env.timers.find((t) => t.ms === 60000).fn()
  await flush()
  assert.deepEqual(s.names(), LIGHT)
  assert.deepEqual(s.state().slots, [])
  assert.equal(s.state().students[0].name, 'Élève Test 1')
  assert.equal(s.state().daysOff.labels[THU], 'Grève')
  assert.equal(s.state().timetable.days.Q1[1]['07:45'], 'free')
})

for (const [what, changes] of [['profile', { profile: null }], ['settings', { settings: null }]]) {
  test(`no ${what} row: no access`, async () => {
    const { api } = fakeApi(changes)
    const { engine } = createStudentStore(api, { env: fakeEnv() })
    engine.start()
    await flush()
    assert.deepEqual(engine.getSnapshot(), { status: 'noAccess', now: { date: MON, time: '10:00' } })
  })
}

test('the clock is the server’s, measured around the times request only', async () => {
  const fake = fakeApi({ now: '2027-01-11T10:20:00.000+02:00' })
  const env = fakeEnv()
  const slow = fake.api.myBookings
  fake.api.myBookings = async () => {
    await flush()
    env.advance(10 * 60000) // the bookings take ten minutes
    return slow()
  }
  const { engine } = createStudentStore(fake.api, { env })
  engine.start()
  await flush()
  await flush()
  // 10:20 on the server when the phone said 10:00, ten minutes later now.
  assert.deepEqual(engine.getSnapshot().now, { date: MON, time: '10:30' })
})

test('a phone in January 1970: the days off are asked around the server’s date', async () => {
  const fake = fakeApi({ daysOff: [{ date: THU, label: 'Grève' }] })
  const { engine } = createStudentStore(fake.api, { env: fakeEnv(Date.UTC(1970, 0, 1, 8)) })
  engine.start()
  await flush()
  assert.deepEqual(fake.of('daysOff'), [['2026-11-12', '2027-12-17']])
  const state = engine.getSnapshot()
  assert.equal(state.status, 'ready')
  assert.deepEqual(state.now, { date: MON, time: '10:00' })
  assert.equal(state.daysOff.labels[THU], 'Grève')
})

test('two reads that disagree: the times and bookings are asked once more, at once', async () => {
  const s = await ready()
  s.server.slots = [time('s2', THU, '10:05', '10:30', 'b1')]
  s.will.myBookings = [() => []]
  s.server.bookings = [row('b1', THU, '10:05', '10:30')]
  await s.actions.reload()
  assert.deepEqual(s.names(), [...FULL, ...LIGHT].sort())
  assert.deepEqual(s.state().bookings[0].slotIds, ['s2'])
})

test('still disagreeing: asked once, and the rules of the conversion apply', async () => {
  const s = await ready()
  s.server.slots = [time('s2', THU, '10:05', '10:30', 'gone')]
  s.env.timers.find((t) => t.ms === 60000).fn()
  await flush()
  assert.deepEqual(s.names(), [...LIGHT, ...LIGHT].sort())
  assert.equal(s.state().status, 'ready')
  assert.deepEqual(s.state().slots, [])
})

test('the screens’ helpers read the store’s state', async () => {
  const s = await ready()
  const state = s.state()
  assert.equal(dayHasAvailableSlot(state, ME, state.now, WED), true)
  assert.equal(studentCell(state, ME, state.now, WED, '09:05').status, 'available')
  assert.equal(nextAvailableSlot(state, state.now).id, 's1')
  assert.equal(studentDayNote(state, ME, state.now, THU), 'none-available')
})

// --- One account ----------------------------------------------------------------

const other = { id: OTHER, full_name: 'Élève Test 2', class_name: 'Terminale A', level: 'terminale', class_year: '2026-2027' }
const signedOut = { status: 'signedOut', now: { date: MON, time: '10:00' } }

test('someone else behind the same api: the light reload ends the store, nothing is combined', async () => {
  const s = await ready({ timetable: { school_year: '2026-2027', weeks: weeks('free') } })
  const seen = []
  s.engine.subscribe(() => seen.push(s.state()))
  s.server.profile = other
  s.server.bookings = [row('b7', THU, '10:05', '10:30')]
  await minute(s)
  assert.deepEqual(s.names(), LIGHT)
  assert.deepEqual(s.state(), signedOut)
  assert.deepEqual(seen, [signedOut])
  s.calls.length = 0
  await assert.rejects(s.actions.clearTimetable(), { kind: 'signedOut' })
  assert.deepEqual(s.calls, [])
})

test('someone else between the two reads that disagree: the store ends too', async () => {
  const s = await ready()
  s.server.slots = [time('s2', THU, '10:05', '10:30', 'b7')]
  s.will.myBookings = [
    () => {
      s.server.profile = other
      s.server.bookings = [row('b7', THU, '10:05', '10:30')]
      return []
    },
  ]
  s.will.myProfile = [() => ({ ...other, id: ME })]
  await minute(s)
  assert.deepEqual(s.state(), signedOut)
})

test('a store made for an account refuses the first profile of another', async () => {
  assert.equal((await ready({}, { account: ME })).state().status, 'ready')
  assert.deepEqual((await ready({}, { account: OTHER })).state(), signedOut)
})

const everyAction = (actions) => [
  () => actions.bookSlot('s1', ME, { topic: 'metiers' }),
  () => actions.cancelBooking('b1', null, 'malade'),
  () => actions.setTimetable(blankTimetable('free')),
  () => actions.clearTimetable(),
  () => actions.chooseClass('Terminale B'),
]

test('stopped, signed out, without access or not loaded: every action rejects and sends nothing', async () => {
  const refuse = (kind, code) => () => {
    throw new ApiError(kind, code)
  }
  const stopped = await ready()
  stopped.engine.stop()
  const out = await ready()
  out.will.settings = [refuse('signedOut', 'not_signed_in')]
  await minute(out)
  assert.deepEqual(out.state(), signedOut)
  const lostRole = await ready()
  lostRole.will.myBookings = [refuse('refused', 'not_a_student')]
  await minute(lostRole)
  assert.deepEqual(lostRole.state(), { ...signedOut, status: 'noAccess' })
  const early = fakeApi()
  const notLoaded = createStudentStore(early.api, { env: fakeEnv() })

  for (const [store, code] of [
    [stopped, 'stopped'],
    [out, 'not_signed_in'],
    [lostRole, 'not_a_student'],
    [{ ...early, ...notLoaded }, 'stopped'],
  ]) {
    store.calls.length = 0
    for (const act of everyAction(store.actions)) await assert.rejects(act(), { code })
    assert.deepEqual(store.calls, [])
  }
  notLoaded.engine.start()
  early.calls.length = 0
  // All at once, before the first answer.
  await Promise.all(everyAction(notLoaded.actions).map((act) => assert.rejects(act(), { code: 'not_ready' })))
  assert.deepEqual(early.names().filter((name) => !FULL.includes(name)), [])
})

// --- The cutoff passes between two reloads --------------------------------------

test('a request that crosses the cutoff reads accepted at once, before the server answers', async () => {
  const s = await ready({
    now: '2027-01-11T13:34:51.000+02:00',
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
    bookings: [row('b1', WED, '09:05', '09:30', { status: 'pending', long_status: 'requested', long_reason: 'dossier' })],
  })
  const before = s.state()
  const kind = (state) => cancellationKind(state.bookings[0], state.now, state.settings, state.closedDays)
  assert.deepEqual([before.bookings[0].status, kind(before)], ['pending', 'free'])
  const tick = s.env.timers.find((t) => t.ms === 15000).fn
  s.env.advance(15000)
  tick()
  const after = s.state()
  assert.equal(after.now.time, '13:35')
  assert.deepEqual([after.bookings[0].status, kind(after)], ['confirmed', 'late'])
  assert.equal(after.bookings[0].autoAccepted, true)
  assert.equal(after.bookings[0].longStatus, 'dropped')
  assert.equal(before.bookings[0].status, 'pending')
  assert.equal(s.state(), after) // a stable snapshot
  s.env.advance(60000)
  tick()
  assert.notEqual(s.state(), after)
  assert.equal(s.state().bookings, after.bookings) // only the minute changed
  assert.deepEqual(s.names(), [...LIGHT].sort()) // asked once, and shown before any answer
})

// --- Booking and cancelling ---------------------------------------------------

test('bookSlot sends one id, says what is busy and resolves the booking', async () => {
  const s = await ready()
  const first = s.actions.bookSlot('s1', ME, { topic: 'metiers' })
  assert.deepEqual(s.state().busy, { 'bookSlot:s1': true })
  s.actions.bookSlot('s1', ME, { topic: 'metiers' }) // double tap
  const booking = await first
  assert.deepEqual(s.of('book'), [
    [{ slotId: 's1', topic: 'metiers', topicOther: null, longReason: null, longReasonOther: null, requestId: 'id-1' }],
  ])
  assert.equal(booking.status, 'pending')
  assert.equal(booking.studentId, ME)
  assert.equal(booking.slotId, 's1')
  assert.equal(booking.start, '09:05')
  assert.deepEqual(s.state().busy, {})
  assert.deepEqual(s.names(), ['book', ...LIGHT].sort())
})

test('after a lost answer, the same click is sent again with the same id', async () => {
  const s = await ready()
  s.will.book = [fail]
  const booking = await s.actions.bookSlot('s1', ME, { topic: 'autre', topicOther: 'Essai', longReason: 'dossier' })
  assert.equal(booking.id, 'b9')
  const [first, second] = s.of('book')
  assert.deepEqual(second, first)
  assert.equal(first[0].requestId, 'id-1')
  await s.actions.bookSlot('s1', ME, { topic: 'metiers' })
  assert.notEqual(s.of('book')[2][0].requestId, first[0].requestId) // a new click
})

test('a refusal is thrown as it is, and not sent again', async () => {
  const s = await ready()
  const refusal = new ApiError('refused', 'slot_not_available')
  s.will.book = [
    () => {
      throw refusal
    },
  ]
  await assert.rejects(s.actions.bookSlot('s1', ME, { topic: 'metiers' }), (e) => e === refusal)
  assert.equal(s.of('book').length, 1)
})

test('cancelBooking resolves the booking as the server left it, after one resend', async () => {
  const s = await ready({ bookings: [row('b1', THU, '10:05', '10:30')] })
  s.will.cancelMine = [fail]
  const booking = await s.actions.cancelBooking('b1', s.state().now, 'malade')
  assert.equal(booking.status, 'cancelled')
  assert.equal(booking.cancelledBy, 'student')
  assert.equal(booking.studentId, ME)
  assert.deepEqual(s.of('cancelMine'), [
    ['b1', 'malade'],
    ['b1', 'malade'],
  ])
})

test('a lost booking is not sent again once a newer tap touched their bookings', async () => {
  const s = await ready({ bookings: [row('b1', THU, '10:05', '10:30')] })
  let loseIt
  s.will.book = [() => new Promise((_, reject) => (loseIt = () => reject(lost())))]
  const booking = s.actions.bookSlot('s1', ME, { topic: 'metiers' })
  const outcome = assert.rejects(booking, { kind: 'changed' })
  const newer = s.actions.cancelBooking('b1', null, 'malade')
  loseIt()
  await outcome
  await newer
  assert.equal(s.of('book').length, 1)
})

test('a lost class is not sent again after a newer choice', async () => {
  const s = await ready()
  let loseIt
  s.will.chooseClass = [() => new Promise((_, reject) => (loseIt = () => reject(lost())))]
  const outcome = assert.rejects(s.actions.chooseClass('Terminale A'), { kind: 'changed' })
  const newer = s.actions.chooseClass('Terminale B')
  loseIt()
  await outcome
  await newer
  assert.deepEqual(s.of('chooseClass'), [['Terminale A'], ['Terminale B']])
})

test('chooseClass reloads everything', async () => {
  const s = await ready()
  await s.actions.chooseClass('Terminale B')
  assert.deepEqual(s.of('chooseClass'), [['Terminale B']])
  assert.deepEqual(s.names(), ['chooseClass', ...FULL].sort())
})

test('reload() asks for everything', async () => {
  const s = await ready()
  await s.actions.reload()
  assert.deepEqual(s.names(), FULL)
})

// --- Timetable ----------------------------------------------------------------

test('setTimetable sends the server’s grid and reloads everything', async () => {
  const s = await ready()
  s.will.saveTimetable = [
    () => {
      s.server.timetable = { school_year: '2026-2027', weeks: weeks('free') }
      return null
    },
  ]
  await s.actions.setTimetable(blankTimetable('free'))
  assert.deepEqual(s.of('saveTimetable'), [[weeks('free'), 'id-1']])
  assert.deepEqual(s.names(), ['saveTimetable', ...FULL].sort())
  assert.equal(s.state().timetable.days.Q2[5]['14:30'], 'free')
})

test('a lost save is sent again, same id, only while the timetable looks as before', async () => {
  const s = await ready()
  s.will.saveTimetable = [fail]
  await s.actions.setTimetable(blankTimetable('free'))
  assert.deepEqual(s.of('saveTimetable'), [
    [weeks('free'), 'id-1'],
    [weeks('free'), 'id-1'],
  ])
})

test('a lost save that changed the timetable is not sent again, and is a success', async () => {
  const s = await ready()
  s.will.saveTimetable = [
    () => {
      s.server.timetable = { school_year: '2026-2027', weeks: weeks('free') }
      throw lost()
    },
  ]
  assert.equal(await s.actions.setTimetable(blankTimetable('free')), undefined)
  assert.equal(s.of('saveTimetable').length, 1)
})

test('clearTimetable: resent only while the row is still there', async () => {
  const row = { school_year: '2026-2027', weeks: weeks('busy') }
  const s = await ready({ timetable: row })
  s.will.deleteTimetable = [fail]
  await s.actions.clearTimetable()
  assert.deepEqual(s.of('deleteTimetable'), [['id-1'], ['id-1']])
  s.calls.length = 0
  s.will.deleteTimetable = [
    () => {
      s.server.timetable = null
      throw lost()
    },
  ]
  await s.actions.clearTimetable()
  assert.equal(s.of('deleteTimetable').length, 1)
  assert.equal(s.state().timetable, null)
})

// The database may give the keys back in another order.
const reordered = (value) =>
  value && typeof value === 'object'
    ? Object.fromEntries(Object.entries(value).reverse().map(([k, v]) => [k, reordered(v)]))
    : value
const saved = (value, school_year = '2026-2027') => ({ school_year, weeks: weeks(value) })
// A call that does `change` on the server, and whose answer is lost.
const lostAfter = (change) => () => {
  change()
  throw lost()
}

test('a lost save is a success even if the server orders the grid differently', async () => {
  const s = await ready()
  s.will.saveTimetable = [lostAfter(() => (s.server.timetable = { ...saved('free'), weeks: reordered(weeks('free')) }))]
  await s.actions.setTimetable(blankTimetable('free'))
  assert.equal(s.of('saveTimetable').length, 1)
})

test('a lost save, the same row in another order: still as before, so sent again', async () => {
  const s = await ready({ timetable: saved('busy') })
  s.will.saveTimetable = [lostAfter(() => (s.server.timetable = { ...saved('busy'), weeks: reordered(weeks('busy')) }))]
  await s.actions.setTimetable(blankTimetable('free'))
  assert.equal(s.of('saveTimetable').length, 2)
})

test('a lost save over last year’s same grid is sent again, not taken for a success', async () => {
  const s = await ready({ timetable: saved('free', '2025-2026') })
  s.will.saveTimetable = [fail]
  await s.actions.setTimetable(blankTimetable('free'))
  assert.equal(s.of('saveTimetable').length, 2)
})

test('a lost save or delete, and another device saved something else: neither a success nor sent again', async () => {
  const s = await ready({ timetable: saved('free') })
  s.actions.setOnlyCompatible(true)
  s.will.saveTimetable = [lostAfter(() => (s.server.timetable = saved('unsure')))]
  await assert.rejects(s.actions.setTimetable(blankTimetable('busy')), { kind: 'changed' })
  assert.equal(s.of('saveTimetable').length, 1)
  s.will.deleteTimetable = [lostAfter(() => (s.server.timetable = saved('busy')))]
  await assert.rejects(s.actions.clearTimetable(), { kind: 'changed' })
  assert.equal(s.of('deleteTimetable').length, 1)
  assert.equal(s.state().timetable.onlyCompatible, true) // nothing was deleted
})

test('a lost delete whose check is overtaken by a newer save never erases it', async () => {
  const s = await ready({ timetable: saved('busy') })
  s.actions.setOnlyCompatible(true)
  s.will.deleteTimetable = [fail]
  let answerOldRead
  s.will.myTimetable = [() => new Promise((resolve) => (answerOldRead = () => resolve(saved('busy'))))]
  const outcome = assert.rejects(s.actions.clearTimetable(), { kind: 'changed' })
  await flush() // the delete is lost, its check has left
  s.will.saveTimetable = [
    () => {
      s.server.timetable = saved('free')
      return null
    },
  ]
  s.will.deleteTimetable = [() => (s.server.timetable = null)]
  await s.actions.setTimetable(blankTimetable('free'))
  answerOldRead()
  await outcome
  assert.equal(s.of('deleteTimetable').length, 1)
  assert.deepEqual(s.server.timetable, saved('free'))
  assert.equal(s.state().timetable.days.Q1[1]['07:45'], 'free')
  assert.equal(s.state().timetable.onlyCompatible, true)
})

test('setOnlyCompatible shows at once, stays in memory and survives reloads', async () => {
  const s = await ready({ timetable: { school_year: '2026-2027', weeks: weeks('free') } })
  const before = s.state()
  let told = 0
  s.engine.subscribe(() => (told += 1))
  s.actions.setOnlyCompatible(true)
  assert.equal(told, 1)
  assert.equal(s.state().timetable.onlyCompatible, true)
  assert.equal(before.timetable.onlyCompatible, false)
  assert.equal(s.state(), s.state()) // the same snapshot until something changes
  assert.deepEqual(s.calls, [])
  await s.actions.reload()
  assert.equal(s.state().timetable.onlyCompatible, true)
})

test('a removed timetable starts again with every time shown', async () => {
  const saved = { school_year: '2026-2027', weeks: weeks('free') }
  const s = await ready({ timetable: saved })
  s.actions.setOnlyCompatible(true)
  await s.actions.clearTimetable() // the fake still reads the row
  assert.equal(s.state().timetable.onlyCompatible, false)
})

// --- The hook -------------------------------------------------------------------

// Without a DOM no effect runs: rendering only, but a render-phase update
// renders again.
test('useStudentStore keeps one store across renders and loads nothing while rendering', () => {
  const fake = fakeApi()
  const seen = []
  function Screen() {
    const [renders, setRenders] = useState(0)
    const [state, actions] = useStudentStore(fake.api, ME)
    seen.push(actions)
    if (renders < 2) setRenders(renders + 1)
    return createElement('p', null, state.status)
  }
  assert.equal(renderToString(createElement(Screen)), '<p>loading</p>')
  assert.equal(seen.length, 3)
  assert.equal(new Set(seen).size, 1)
  assert.deepEqual(fake.calls, [])
})

test('another account on the same api: a new store at once, never the old state', () => {
  const fake = fakeApi()
  const seen = []
  let account = ME
  function Screen() {
    const [renders, setRenders] = useState(0)
    const [, actions] = useStudentStore(fake.api, account)
    seen.push([account, actions])
    if (renders < 3) {
      if (renders === 1) account = OTHER
      setRenders(renders + 1)
    }
    return null
  }
  renderToString(createElement(Screen))
  const storesOf = (id) => new Set(seen.filter(([who]) => who === id).map(([, actions]) => actions))
  assert.equal(storesOf(ME).size, 1)
  assert.equal(storesOf(OTHER).size, 1)
  assert.ok(!storesOf(ME).has([...storesOf(OTHER)][0]))
})

test('two different timetables at once: the second is refused, not said saved', async () => {
  const s = await ready()
  const first = s.actions.setTimetable(blankTimetable('free'))
  await assert.rejects(s.actions.setTimetable(blankTimetable('busy')), { kind: 'busy' })
  await first
  assert.equal(s.of('saveTimetable').length, 1)
})

test('the hour moved later while loading: a request is not shown as accepted', async () => {
  const s = await ready()
  s.env.advance(3 * 3600000 + 36 * 60000) // Monday 13:36
  s.server.now = '2027-01-11T13:36:00.000+02:00'
  s.server.bookings = [row('b1', WED, '09:05', '09:30', { status: 'pending' })]
  s.server.slots = [time('s1', WED, '09:05', '09:30', 'b1')]
  // The first read of the settings still says 13:35.
  const old = { ...s.server.settings }
  s.server.settings.cutoff_time = '15:00:00'
  s.will.settings = [() => old]
  await s.actions.reload()
  assert.equal(s.of('settings').length, 2)
  assert.equal(s.state().settings.cutoffTime, '15:00')
  assert.equal(s.state().bookings[0].status, 'pending')
  assert.equal(s.state().bookings[0].autoAccepted, false)
})

test('a slow « Supprimer » cannot land after a newer save', async () => {
  const saved = { school_year: '2026-2027', weeks: weeks('free') }
  const s = await ready({ timetable: { school_year: '2026-2027', weeks: weeks('busy') } })
  let land
  s.will.deleteTimetable = [() => new Promise((resolve) => (land = () => resolve((s.server.timetable = null))))]
  s.will.saveTimetable = [() => ((s.server.timetable = saved), null)]
  const cleared = s.actions.clearTimetable()
  const kept = s.actions.setTimetable(blankTimetable('free'))
  await flush()
  assert.equal(s.of('saveTimetable').length, 0)
  land()
  await Promise.all([cleared, kept])
  assert.equal(s.state().timetable.days.Q1[1]['07:45'], 'free')
})

test('the hour moved later just before the old one: asked at once, and shown waiting again', async () => {
  const s = await ready({
    bookings: [row('b1', WED, '09:05', '09:30', { status: 'pending' })],
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
  })
  s.server.settings.cutoff_time = '15:00:00'
  s.server.now = '2027-01-11T13:35:00.000+02:00'
  s.env.advance(3 * 3600000 + 35 * 60000)
  const tick = s.env.timers.find((t) => t.ms === 15000)
  tick.fn()
  await flush()
  await flush()
  assert.equal(s.of('settings').length, 2) // once more, since the hour has moved
  assert.equal(s.state().bookings[0].status, 'pending')
  tick.fn()
  await flush()
  assert.equal(s.of('settings').length, 2) // not at every tick
})

test('the cutoff passes while the bookings are on their way: read again before anything reads accepted', async () => {
  const waiting = [row('b1', WED, '09:05', '09:30', { status: 'pending' })]
  const { api, server, will, of } = fakeApi({
    now: '2027-01-11T13:34:59.000+02:00',
    bookings: waiting,
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
  })
  const env = fakeEnv()
  let arrive
  will.myBookings = [() => new Promise((resolve) => (arrive = () => resolve(structuredClone(waiting))))]
  const { engine } = createStudentStore(api, { env })
  engine.start()
  await flush()
  server.settings.cutoff_time = '15:00:00' // she moves the hour
  server.now = '2027-01-11T13:35:01.000+02:00'
  env.advance(2000)
  const shown = []
  engine.subscribe(() => shown.push(engine.getSnapshot().bookings?.[0].status))
  arrive()
  await flush()
  await flush()
  assert.equal(engine.getSnapshot().bookings[0].status, 'pending')
  assert.ok(!shown.includes('confirmed'))
  assert.equal(of('settings').length, 2)
})

test('the cutoff passes during the second read: read once more before anything reads accepted', async () => {
  const waiting = [row('b1', WED, '09:05', '09:30', { status: 'pending' })]
  const s = await ready({
    now: '2027-01-11T13:34:50.000+02:00',
    bookings: waiting,
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
  })
  // The first set disagrees: a time held by an appointment that wasn't read.
  s.will.bookableSlots = [() => ({ now: s.server.now, days: s.server.days, slots: [time('s1', WED, '09:05', '09:30', 'b2')] })]
  let arrive
  s.will.myBookings = [
    () => structuredClone(waiting),
    () => new Promise((resolve) => (arrive = () => resolve(structuredClone(waiting)))),
  ]
  const done = s.actions.reload()
  await flush()
  s.server.bookings = [row('b1', WED, '09:05', '09:30', { status: 'refused' })] // refused just in time
  s.server.slots = []
  s.env.advance(20000)
  s.server.now = '2027-01-11T13:35:10.000+02:00'
  const shown = []
  s.engine.subscribe(() => shown.push(s.state().bookings[0].status))
  arrive()
  await done
  assert.equal(s.of('myBookings').length, 3)
  assert.equal(s.state().bookings[0].status, 'refused')
  assert.ok(!shown.includes('confirmed'))
})

test('the hour moved later while loading: a confirmed appointment is still cancelled freely', async () => {
  const s = await ready({
    bookings: [row('b1', WED, '09:05', '09:30')],
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
  })
  s.env.advance(3 * 3600000 + 36 * 60000) // Monday 13:36
  s.server.now = '2027-01-11T13:36:00.000+02:00'
  const old = { ...s.server.settings }
  s.server.settings.cutoff_time = '15:00:00'
  s.will.settings = [() => old]
  await s.actions.reload()
  const { bookings, now, settings, closedDays } = s.state()
  assert.equal(cancellationKind(bookings[0], now, settings, closedDays), 'free')
})

test('the hour moved later just after the day closed: the times and bookings are read again', async () => {
  const s = await ready({
    now: '2027-01-11T13:34:58.000+02:00',
    bookings: [row('b1', WED, '09:05', '09:30', { status: 'pending' })],
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
  })
  // Read at 13:34:58; closed at 13:35:00; the hour moved; then the settings read.
  const early = { now: s.server.now, days: s.server.days, slots: s.server.slots }
  const waiting = s.server.bookings
  s.will.bookableSlots = [() => structuredClone(early)]
  s.will.myBookings = [() => structuredClone(waiting)]
  s.server.settings.cutoff_time = '15:00:00'
  s.server.days = [{ date: WED, reason: 'closed', label: null, free_tomorrow: false }]
  s.server.bookings = [row('b1', WED, '09:05', '09:30', { auto_accepted: true })]
  await s.actions.reload()
  assert.equal(s.state().bookings[0].status, 'confirmed')
})

test('a closure read before the appointment it cancels: both are read again', async () => {
  const s = await ready({ bookings: [row('b1', WED, '09:05', '09:30')], slots: [time('s1', WED, '09:05', '09:30', 'b1')] })
  const before = s.server.bookings
  s.will.myBookings = [() => structuredClone(before)]
  s.server.days = [{ date: WED, reason: 'holiday', label: 'Grève', free_tomorrow: false }]
  s.server.slots = []
  s.server.bookings = [row('b1', WED, '09:05', '09:30', { status: 'cancelled', cancelled_by: 'school' })]
  await s.actions.reload()
  assert.equal(s.state().bookings[0].status, 'cancelled')
})

test('a phone’s clock put forward, then back: the request reads waiting again', async () => {
  const s = await ready({
    now: '2027-01-11T13:34:00.000+02:00',
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
    bookings: [row('b1', WED, '09:05', '09:30', { status: 'pending' })],
  })
  const tick = s.env.timers.find((t) => t.ms === 15000).fn
  s.will.settings = [() => new Promise(() => {})] // the check never answers
  s.env.advance(120000)
  tick()
  assert.equal(s.state().bookings[0].status, 'confirmed')
  s.env.advance(-120000)
  tick()
  assert.equal(s.state().bookings[0].status, 'pending')
})

test('« Réservable demain » shows as soon as the hour passes, before any reload', async () => {
  const s = await ready({
    now: '2027-01-11T13:34:50.000+02:00',
    days: [{ date: THU, reason: null, label: null, free_tomorrow: false }],
    slots: [time('s1', THU, '09:05', '09:30')],
  })
  const note = () => studentDayNote(s.state(), ME, s.state().now, THU)
  assert.equal(note(), null)
  s.env.advance(15000)
  s.env.timers.find((t) => t.ms === 15000).fn()
  assert.equal(note(), 'same-week')
  assert.deepEqual(s.names(), []) // nothing was asked
})

test('a booking belongs to whoever is signed in, whatever the screen passes', async () => {
  const s = await ready()
  assert.equal((await s.actions.bookSlot('s1', OTHER, { topic: 'metiers' })).studentId, ME)
})

test('the hook refuses to start without an account', () => {
  const Screen = () => useStudentStore(fakeApi().api) && null
  assert.throws(() => renderToString(createElement(Screen)), /account/)
})

test('the cutoff passes while a confirmed appointment is on its way: read again, still cancelled freely', async () => {
  const mine = [row('b1', WED, '09:05', '09:30')]
  const s = await ready({ now: '2027-01-11T13:34:59.000+02:00', bookings: mine, slots: [time('s1', WED, '09:05', '09:30', 'b1')] })
  let arrive
  s.will.myBookings = [() => new Promise((resolve) => (arrive = () => resolve(structuredClone(mine))))]
  const done = s.actions.reload()
  await flush()
  s.server.settings.cutoff_time = '15:00:00' // she moves the hour just before it
  s.server.now = '2027-01-11T13:35:01.000+02:00'
  s.env.advance(2000)
  arrive()
  await done
  const { bookings, now, settings, closedDays } = s.state()
  assert.equal(cancellationKind(bookings[0], now, settings, closedDays), 'free')
})

test('the hour passes between two loads for a confirmed appointment: asked at once, once', async () => {
  const s = await ready({
    now: '2027-01-11T13:34:51.000+02:00',
    bookings: [row('b1', WED, '09:05', '09:30')],
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
  })
  s.server.settings.cutoff_time = '15:00:00'
  s.server.now = '2027-01-11T13:35:06.000+02:00'
  const tick = s.env.timers.find((t) => t.ms === 15000).fn
  s.env.advance(15000)
  tick()
  await flush()
  await flush()
  const { bookings, now, settings, closedDays } = s.state()
  assert.equal(cancellationKind(bookings[0], now, settings, closedDays), 'free')
  const asked = s.calls.length
  s.env.advance(15000)
  tick()
  await flush()
  assert.equal(s.calls.length, asked)
})

test('an acceptance only worked out from the clock is marked as maybe out of date, until the server confirms', async () => {
  const s = await ready({
    now: '2027-01-11T13:34:51.000+02:00',
    bookings: [row('b1', WED, '09:05', '09:30', { status: 'pending' })],
    slots: [time('s1', WED, '09:05', '09:30', 'b1')],
  })
  assert.equal(s.state().stale, false)
  s.will.myBookings = [fail] // the check is lost
  s.env.advance(15000)
  s.env.timers.find((t) => t.ms === 15000).fn()
  assert.deepEqual([s.state().bookings[0].status, s.state().stale], ['confirmed', true])
  await flush()
  assert.equal(s.state().stale, true)
  s.server.now = '2027-01-11T13:35:10.000+02:00'
  s.server.bookings = [row('b1', WED, '09:05', '09:30', { status: 'refused' })] // refused just in time
  await minute(s)
  assert.deepEqual([s.state().bookings[0].status, s.state().stale], ['refused', false])
})
