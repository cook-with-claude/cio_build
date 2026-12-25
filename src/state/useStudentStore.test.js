import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createElement, useState } from 'react'
import { renderToString } from 'react-dom/server'
import { dayHasAvailableSlot, nextAvailableSlot, studentCell, studentDayNote } from '@/components/student/availability'
import { ApiError } from '@/lib/api'
import { blankTimetable } from '@/lib/timetable'
import { toServerWeeks } from './studentState.js'
import { createStudentStore, useStudentStore } from './useStudentStore.js'

// Mon 2027-01-11, 10:00:00 in Beirut, on the phone and (unless said) the server.
const TEN = Date.UTC(2027, 0, 11, 8, 0, 0)
const MON = '2027-01-11'
const WED = '2027-01-13'
const THU = '2027-01-14'
const ME = '00000000-0000-4000-8000-0000000000b2'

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
function fakeEnv() {
  let now = TEN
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

const LIGHT = ['bookableSlots', 'myBookings', 'settings']
const FULL = ['bookableSlots', 'daysOff', 'myBookings', 'myProfile', 'myTimetable', 'settings']

// A store that has loaded once; `calls` is emptied.
async function ready(changes) {
  const fake = fakeApi(changes)
  const env = fakeEnv()
  let n = 0
  const store = createStudentStore(fake.api, { env, newId: () => `id-${++n}` })
  store.engine.start()
  await flush()
  const state = () => store.engine.getSnapshot()
  fake.calls.length = 0
  return { ...fake, ...store, env, state }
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

test('the minute’s reload asks three things and keeps the rest', async () => {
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
  test(`no ${what} row: the load fails`, async () => {
    const { api } = fakeApi(changes)
    const { engine } = createStudentStore(api, { env: fakeEnv() })
    engine.start()
    await flush()
    assert.equal(engine.getSnapshot().status, 'error')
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

test('two reads that disagree: the times and bookings are asked once more, at once', async () => {
  const s = await ready()
  s.server.slots = [time('s2', THU, '10:05', '10:30', 'b1')]
  s.will.myBookings = [() => []]
  s.server.bookings = [row('b1', THU, '10:05', '10:30')]
  await s.actions.reload()
  assert.deepEqual(s.names(), [...FULL, 'bookableSlots', 'myBookings'].sort())
  assert.deepEqual(s.state().bookings[0].slotIds, ['s2'])
})

test('still disagreeing: asked once, and the rules of the conversion apply', async () => {
  const s = await ready()
  s.server.slots = [time('s2', THU, '10:05', '10:30', 'gone')]
  s.env.timers.find((t) => t.ms === 60000).fn()
  await flush()
  assert.deepEqual(s.names(), [...LIGHT, 'bookableSlots', 'myBookings'].sort())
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
    const [state, actions] = useStudentStore(fake.api)
    seen.push(actions)
    if (renders < 2) setRenders(renders + 1)
    return createElement('p', null, state.status)
  }
  assert.equal(renderToString(createElement(Screen)), '<p>loading</p>')
  assert.equal(seen.length, 3)
  assert.equal(new Set(seen).size, 1)
  assert.deepEqual(fake.calls, [])
})
