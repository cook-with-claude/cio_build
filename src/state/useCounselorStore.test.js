import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { ApiError } from '../lib/api.js'
import { upcomingAppointments } from './selectors.js'
import { createCounselorStore, useCounselorStore } from './useCounselorStore.js'

// Monday 2027-01-11, 10:00 in Beirut.
const TEN = Date.UTC(2027, 0, 11, 8, 0, 0)
const TODAY = '2027-01-11'
const MON = '2027-01-11'
const WED = '2027-01-13'
const FRI = '2027-01-15'

const flush = () => new Promise(setImmediate)
const lost = () => new ApiError('noAnswer', 'no_answer')

const env = {
  now: () => TEN,
  setInterval: () => 0,
  clearInterval: () => {},
  isVisible: () => true,
  onVisible: () => () => {},
}

const slot = (id, date, start_time, end_time, kind = 'open') => ({ id, date, start_time, end_time, kind })
const booking = (id, date, start_time, end_time, more) => ({
  id, source: 'online', student_name: 'Élève Test 10', class_name: 'Terminale B', in_person_name: null,
  slot_id: null, date, start_time, end_time, topic: 'metiers', topic_other: null, status: 'confirmed',
  auto_accepted: false, long_status: null, long_reason: null, long_reason_other: null,
  cancelled_by: null, late_reason: null, cancelled_at: null, ...more,
})

const WRITES = [
  'setCell', 'openDay', 'closeDay', 'copyWeek', 'undoCopy', 'answer', 'cancel', 'addMeeting', 'cancelDay',
  'updateSettings',
]

// A fake api. `db` is what the reads answer. `script[method]` is a list of
// what its next calls do (a function, which may change `db` and throw); once
// empty, a write succeeds with no answer.
function fakeApi(db = {}) {
  const fake = {
    db: {
      settings: { slot_minutes: 25, cutoff_time: '13:35:00', approval_mode: true, booking_horizon_weeks: 2 },
      slots: [],
      bookings: [],
      daysOff: [],
      ...db,
    },
    calls: [],
    script: {},
  }
  const method = (name, fallback) => async (...args) => {
    fake.calls.push([name, ...args])
    const step = fake.script[name]?.shift()
    return step ? step(...args) : fallback()
  }
  fake.api = {
    settings: method('settings', () => structuredClone(fake.db.settings)),
    counselorSlots: method('counselorSlots', () => structuredClone(fake.db.slots)),
    counselorBookings: method('counselorBookings', () => structuredClone(fake.db.bookings)),
    daysOff: method('daysOff', () => structuredClone(fake.db.daysOff)),
    ...Object.fromEntries(WRITES.map((name) => [name, method(name, () => null)])),
  }
  fake.named = (name) => fake.calls.filter((c) => c[0] === name).map((c) => c.slice(1))
  return fake
}

async function start(db, weekStart = MON) {
  const fake = fakeApi(db)
  let id = 0
  const store = createCounselorStore(fake.api, { env, newId: () => `id-${++id}`, weekStart })
  store.engine.start()
  await flush()
  const data = () => store.engine.getSnapshot().data
  return { fake, store, actions: store.actions, data }
}

// The write fails with no answer, after `then` changed what the reads answer.
const lostAfter = (then = () => {}) => () => {
  then()
  throw lost()
}

// --- Loading ------------------------------------------------------------------------

test('the first load is full: from the Monday before the week on screen, days off around today', async () => {
  const { fake, data } = await start({ daysOff: [{ date: '2027-02-08', label: 'Grève' }] })
  assert.deepEqual(fake.named('counselorSlots'), [['2027-01-04']])
  assert.deepEqual(fake.named('counselorBookings'), [['2027-01-04']])
  assert.deepEqual(fake.named('daysOff'), [['2026-11-12', '2027-12-17']])
  assert.deepEqual(data().daysOff, { from: '2026-11-12', to: '2027-12-17', labels: { '2027-02-08': 'Grève' } })
  assert.equal(data().live, true)
})

test('a change of week reloads, light, keeping the days off; a later week is asked from today', async () => {
  const { fake, store, data } = await start({ daysOff: [{ date: '2027-02-08', label: 'Grève' }] })
  store.setWeek('2027-02-01')
  await flush()
  store.setWeek('2027-02-01')
  store.setWeek('2026-12-28')
  await flush()
  assert.deepEqual(fake.named('counselorSlots').map(([from]) => from), ['2027-01-04', TODAY, '2026-12-21'])
  assert.equal(fake.named('daysOff').length, 1)
  assert.deepEqual(data().daysOff.labels, { '2027-02-08': 'Grève' })
})

test('an answer for a week she has left is not kept', async () => {
  const { fake, store, data } = await start()
  let release
  fake.script.counselorSlots = [() => new Promise((resolve) => (release = resolve))]
  store.setWeek('2027-01-18')
  fake.db.slots = [slot('new', WED, '08:40', '09:05')]
  store.setWeek('2027-01-25')
  await flush()
  release([slot('old', FRI, '08:40', '09:05')])
  await flush()
  assert.deepEqual(data().slots.map((s) => s.id), ['new'])
})

test('no settings row: nothing is shown', async () => {
  const { store } = await start({ settings: null })
  assert.equal(store.engine.getSnapshot().status, 'error')
  assert.equal(store.engine.getSnapshot().data, null)
})

test('reload() asks for everything again', async () => {
  const { fake, actions } = await start()
  await actions.reload()
  assert.equal(fake.named('daysOff').length, 2)
})

// --- The calls ----------------------------------------------------------------------

test('each action makes its call, with one new id per click', async () => {
  const { fake, actions } = await start()
  await actions.toggleCell(WED, '08:40', 'open')
  await actions.openDay(WED)
  await actions.closeDay(WED)
  await actions.cancelDay(FRI)
  await actions.undoCopy('batch')
  await actions.updateSettings({ approvalMode: false })
  await actions.acceptRequest('b1')
  await actions.acceptLongRequest('b2')
  await actions.refuseRequest('b3')
  await actions.counselorCancel('b4', undefined)
  await actions.counselorCancel('b5', true)
  await actions.addMeeting({ date: WED, start: '09:05', name: 'Élève Test 99', topic: 'sat' })
  assert.deepEqual(fake.calls.filter(([name]) => WRITES.includes(name)), [
    ['setCell', { date: WED, start: '08:40', kind: 'open', requestId: 'id-1' }],
    ['openDay', WED, 'id-2'],
    ['closeDay', WED, 'id-3'],
    ['cancelDay', FRI, 'id-4'],
    ['undoCopy', 'batch'],
    ['updateSettings', { approvalMode: false, requestId: 'id-5' }],
    ['answer', 'b1', 'accept'],
    ['answer', 'b2', 'accept_long'],
    ['answer', 'b3', 'refuse'],
    ['cancel', 'b4', false],
    ['cancel', 'b5', true],
    ['addMeeting', { date: WED, start: '09:05', name: 'Élève Test 99', topic: 'sat', requestId: 'id-6' }],
  ])
})

test('a booking answered comes back in the screens’ shape, and the state is reloaded first', async () => {
  const sent = booking('b1', FRI, '08:40', '09:05', { slot_id: 's1' })
  const { fake, actions, data } = await start({ slots: [slot('s1', FRI, '08:40', '09:05')] })
  fake.script.answer = [() => {
    fake.db.bookings = [sent]
    return sent
  }]
  const answered = await actions.acceptRequest('b1')
  assert.deepEqual(answered.slotIds, ['s1'])
  assert.equal(answered.start, '08:40')
  assert.deepEqual(upcomingAppointments(data(), TODAY).map((a) => a.student.name), ['Élève Test 10'])
})

test('copying gives the batch and the server’s count; a double tap sends once', async () => {
  const { fake, actions } = await start()
  fake.script.copyWeek = [() => 3]
  const first = actions.copyPreviousWeek('2027-01-18')
  const second = actions.copyPreviousWeek('2027-01-18')
  assert.deepEqual(await first, { batchId: 'id-1', count: 3 })
  assert.deepEqual(await second, { batchId: 'id-1', count: 3 })
  assert.deepEqual(fake.named('copyWeek'), [['2027-01-18', 'id-1']])
})

test('what is under way is in `busy`, by what was tapped', async () => {
  const { store, actions } = await start()
  const done = actions.toggleCell(WED, '08:40', 'open')
  assert.deepEqual(Object.keys(store.engine.getSnapshot().busy), [`toggleCell:${WED}:08:40:open`])
  await done
  assert.deepEqual(store.engine.getSnapshot().busy, {})
})

test('a refusal is thrown and never sent again', async () => {
  const { fake, actions } = await start()
  fake.script.openDay = [() => {
    throw new ApiError('refused', 'day_past')
  }]
  await assert.rejects(actions.openDay(WED), { code: 'day_past' })
  assert.equal(fake.named('openDay').length, 1)
})

// --- The grid -----------------------------------------------------------------------

test('a cell already of that kind is closed; the cell has the week’s own slot length', async () => {
  const { fake, actions } = await start({ slots: [slot('s1', WED, '08:40', '09:10')] })
  await actions.toggleCell(WED, '08:40', 'open')
  await actions.toggleCell(WED, '08:40', 'protected')
  // 09:10 starts where the 30-minute slot ends.
  await actions.toggleCell(WED, '09:10', 'open')
  assert.deepEqual(fake.named('setCell').map(([c]) => c.kind), ['none', 'protected', 'open'])
})

test('a lost click on an unchanged cell is sent again as it was', async () => {
  const { fake, actions } = await start({ slots: [slot('s1', WED, '08:40', '09:05')] })
  fake.script.setCell = [lostAfter()]
  await actions.toggleCell(WED, '08:40', 'open')
  const [first, second] = fake.named('setCell')
  assert.equal(first[0].kind, 'none')
  assert.deepEqual(second, first)
})

test('a lost click is not sent again once the cell has changed', async () => {
  const changes = {
    'it worked': [],
    'another device protected it': [slot('s2', WED, '08:40', '09:05', 'protected')],
  }
  for (const [what, after] of Object.entries(changes)) {
    const { fake, actions } = await start({ slots: [slot('s1', WED, '08:40', '09:05')] })
    fake.script.setCell = [lostAfter(() => (fake.db.slots = after))]
    assert.equal(await actions.toggleCell(WED, '08:40', 'open'), undefined, what)
    assert.equal(fake.named('setCell').length, 1, what)
  }
})

test('a student booking the cell meanwhile counts as a change; another cell doesn’t', async () => {
  const slots = [slot('s1', WED, '08:40', '09:05')]
  const booked = await start({ slots })
  booked.fake.script.setCell = [lostAfter(() => (booked.fake.db.bookings = [booking('b1', WED, '08:40', '09:05')]))]
  await booked.actions.toggleCell(WED, '08:40', 'protected')
  assert.equal(booked.fake.named('setCell').length, 1)

  const elsewhere = await start({ slots })
  elsewhere.fake.script.setCell = [
    lostAfter(() => (elsewhere.fake.db.slots = [...slots, slot('s2', WED, '10:05', '10:30')])),
  ]
  await elsewhere.actions.toggleCell(WED, '08:40', 'protected')
  assert.equal(elsewhere.fake.named('setCell').length, 2)
})

for (const [action, method] of [['openDay', 'openDay'], ['closeDay', 'closeDay']]) {
  test(`${action}: sent again with the same id only while the day looks the same`, async () => {
    const db = { slots: [slot('s1', WED, '08:40', '09:05')], bookings: [booking('b1', WED, '10:05', '10:30')] }
    const same = await start(db)
    // Another day changed: that is not this one.
    same.fake.script[method] = [lostAfter(() => (same.fake.db.slots = [...db.slots, slot('s2', FRI, '08:40', '09:05')]))]
    await same.actions[action](WED)
    assert.deepEqual(same.fake.named(method), [[WED, 'id-1'], [WED, 'id-1']])

    for (const after of [{ slots: [] }, { bookings: [] }, { bookings: [booking('b2', WED, '11:00', '11:25')] }]) {
      const changed = await start(db)
      changed.fake.script[method] = [lostAfter(() => Object.assign(changed.fake.db, after))]
      await changed.actions[action](WED)
      assert.equal(changed.fake.named(method).length, 1)
    }
  })
}

test('a day that was not loaded again is not sent again', async () => {
  const { fake, store, actions } = await start()
  let fail
  fake.script.closeDay = [() => new Promise((_, reject) => (fail = reject))]
  // She closes a day of last week, then moves on before the answer is lost.
  const done = actions.closeDay('2027-01-08')
  store.setWeek('2027-01-25')
  fail(lost())
  await done
  assert.equal(fake.named('closeDay').length, 1)
})

// --- Settings, requests and the rest ------------------------------------------------

test('a lost setting is sent again only while that setting is as before', async () => {
  const same = await start()
  // Another setting changed meanwhile: not the one she clicked.
  same.fake.script.updateSettings = [lostAfter(() => (same.fake.db.settings.approval_mode = false))]
  await same.actions.updateSettings({ cutoffTime: '15:00' })
  const sent = [{ cutoffTime: '15:00', requestId: 'id-1' }]
  assert.deepEqual(same.fake.named('updateSettings'), [sent, sent])

  // It worked, or another device chose something else.
  for (const cutoff_time of ['15:00:00', '18:00:00']) {
    const changed = await start()
    changed.fake.script.updateSettings = [lostAfter(() => (changed.fake.db.settings.cutoff_time = cutoff_time))]
    await changed.actions.updateSettings({ cutoffTime: '15:00' })
    assert.equal(changed.fake.named('updateSettings').length, 1)
  }
})

test('« Refuser » is sent again only while the request, or its longer time, still waits', async () => {
  const request = (more) => booking('b1', FRI, '08:40', '09:05', more)
  const cases = [
    ['a request still waiting', request({ status: 'pending' }), [request({ status: 'pending' })], 2],
    ['a longer time still waiting', request({ long_status: 'requested' }), [request({ long_status: 'requested' })], 2],
    ['the request is gone: refused', request({ status: 'pending' }), [], 1],
    ['the longer time is gone, the appointment stays', request({ long_status: 'requested' }), [request({ long_status: 'dropped' })], 1],
    ['accepted on another device', request({ status: 'pending' }), [request()], 1],
  ]
  for (const [what, before, after, calls] of cases) {
    const { fake, actions } = await start({ bookings: [before] })
    fake.script.answer = [lostAfter(() => (fake.db.bookings = after))]
    await actions.refuseRequest('b1')
    assert.equal(fake.named('answer').length, calls, what)
  }
})

test('an answer, a cancellation, a copy, its undo and a meeting are sent again as they were', async () => {
  const clicks = [
    ['answer', (a) => a.acceptRequest('b1')],
    ['answer', (a) => a.acceptLongRequest('b1')],
    ['cancel', (a) => a.counselorCancel('b1', true)],
    ['cancelDay', (a) => a.cancelDay(WED)],
    ['copyWeek', (a) => a.copyPreviousWeek('2027-01-18')],
    ['undoCopy', (a) => a.undoCopy('batch')],
    ['addMeeting', (a) => a.addMeeting({ date: WED, start: '08:40', name: null, topic: null })],
  ]
  for (const [method, click] of clicks) {
    const { fake, actions } = await start()
    // Whatever the screen shows now.
    fake.script[method] = [lostAfter(() => (fake.db.slots = [slot('s1', WED, '08:40', '09:05')]))]
    await click(actions)
    const [first, second] = fake.named(method)
    assert.deepEqual(second, first, method)
  }
})

test('lost twice: the screen is told', async () => {
  const { fake, actions } = await start()
  fake.script.undoCopy = [lostAfter(), lostAfter()]
  await assert.rejects(actions.undoCopy('batch'), { kind: 'noAnswer' })
})

// --- The hook -----------------------------------------------------------------------

test('before the first answer, the hook gives the status and the time only', () => {
  const seen = []
  const Screen = () => {
    const [state, actions] = useCounselorStore(fakeApi().api, MON)
    seen.push([state, actions])
    return null
  }
  renderToStaticMarkup(createElement(Screen))
  const [[state, actions]] = seen
  assert.deepEqual(Object.keys(state), ['status', 'now'])
  assert.equal(state.status, 'loading')
  assert.equal(typeof actions.toggleCell, 'function')
})
