import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createElement, useState } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { ApiError } from '../lib/api.js'
import { addMinutes } from '../lib/dates.js'
import { daySlotTimes } from '../lib/rules.js'
import { upcomingAppointments } from './selectors.js'
import { createCounselorStore, screenState, useCounselorStore } from './useCounselorStore.js'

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

async function start(db, weekStart = MON, withEnv = env) {
  const fake = fakeApi(db)
  let id = 0
  const store = createCounselorStore(fake.api, { env: withEnv, newId: () => `id-${++id}`, weekStart })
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

test('a change of week reloads; a later week is asked from today', async () => {
  const { fake, store } = await start()
  store.setWeek('2027-02-01')
  await flush()
  store.setWeek('2027-02-01')
  store.setWeek('2026-12-28')
  await flush()
  assert.deepEqual(fake.named('counselorSlots').map(([from]) => from), ['2027-01-04', TODAY, '2026-12-21'])
})

test('a closure added, then called off, shows at the next minute refresh or change of week', async () => {
  let everyMinute
  const setInterval = (callback, ms) => {
    if (ms === 60000) everyMinute = callback
    return 0
  }
  const { fake, store, data } = await start({}, MON, { ...env, setInterval })
  assert.deepEqual(data().daysOff.labels, {})
  fake.db.daysOff = [{ date: WED, label: 'Grève' }]
  everyMinute()
  await flush()
  assert.deepEqual(data().daysOff.labels, { [WED]: 'Grève' })
  fake.db.daysOff = []
  store.setWeek('2027-01-18')
  await flush()
  assert.deepEqual(data().daysOff.labels, {})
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

test('no settings row: this account has no access, nothing is shown', async () => {
  const { store } = await start({ settings: null })
  assert.equal(store.engine.getSnapshot().status, 'noAccess')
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

const CHANGED = { kind: 'changed', code: 'changed_meanwhile' }

test('a lost click on a cell: done if it is as she asked, told if another device chose otherwise', async () => {
  const s1 = slot('s1', WED, '08:40', '09:05')
  const locked = slot('s2', WED, '08:40', '09:05', 'protected')
  // [what, slots before, tool, slots after, done?]
  const cases = [
    ['closed, as asked', [s1], 'open', [], true],
    ['protected elsewhere, asked closed', [s1], 'open', [locked], false],
    ['protected, as asked', [s1], 'protected', [locked], true],
    ['closed elsewhere, asked protected', [s1], 'protected', [], false],
  ]
  for (const [what, before, kind, after, done] of cases) {
    const { fake, actions } = await start({ slots: before })
    fake.script.setCell = [lostAfter(() => (fake.db.slots = after))]
    const click = actions.toggleCell(WED, '08:40', kind)
    if (done) assert.equal(await click, undefined, what)
    else await assert.rejects(click, CHANGED, what)
    assert.equal(fake.named('setCell').length, 1, what)
  }
})

test('a booking or another cell meanwhile doesn’t change the cell: sent again', async () => {
  const slots = [slot('s1', WED, '08:40', '09:05')]
  const changes = [
    { bookings: [booking('b1', WED, '08:40', '09:05')] },
    { slots: [...slots, slot('s2', WED, '10:05', '10:30')] },
  ]
  for (const after of changes) {
    const { fake, actions } = await start({ slots })
    fake.script.setCell = [lostAfter(() => Object.assign(fake.db, after))]
    await actions.toggleCell(WED, '08:40', 'protected')
    assert.equal(fake.named('setCell').length, 2)
  }
})

test('a lost « Fermer toute la journée »', async () => {
  const [s1, s2] = [slot('s1', WED, '08:40', '09:05'), slot('s2', WED, '10:05', '10:30')]
  const b1 = booking('b1', WED, '08:40', '09:05')
  // [what, what the reload shows, calls, told as changed?]
  const cases = [
    ['nothing changed', {}, 2],
    ['another day changed', { slots: [s1, s2, slot('s3', FRI, '08:40', '09:05')] }, 2],
    ['a student booked meanwhile, one free time is left', { bookings: [b1] }, 2],
    ['done: only the booked time is left', { slots: [s1], bookings: [b1] }, 1],
    ['another device closed one of the two', { slots: [s1] }, 1, true],
  ]
  for (const [what, after, calls, changed] of cases) {
    const { fake, actions } = await start({ slots: [s1, s2] })
    fake.script.closeDay = [lostAfter(() => Object.assign(fake.db, after))]
    if (changed) await assert.rejects(actions.closeDay(WED), CHANGED, what)
    else await actions.closeDay(WED)
    assert.deepEqual(fake.named('closeDay'), Array(calls).fill([WED, 'id-1']), what)
  }
})

test('a lost « Ouvrir toute la journée »', async () => {
  const s1 = slot('s1', WED, '08:40', '09:05', 'protected')
  const kind = (time) => (time === '07:45' ? 'protected' : 'open')
  const whole = daySlotTimes(25).map((time) => slot(time, WED, time, addMinutes(time, 25), kind(time)))
  const shut = whole.map((s) => ({ ...s, kind: 'protected' }))
  const cases = [
    ['nothing changed', [s1], 2],
    ['done: every time of the day has a slot', whole, 1],
    ['another device opened one time', [s1, slot('s2', WED, '10:05', '10:30')], 1, true],
    ['one time is missing', whole.slice(1), 1, true],
    ['another device protected the whole day', shut, 1, true],
  ]
  for (const [what, after, calls, changed] of cases) {
    const { fake, actions } = await start({ slots: [s1] })
    fake.script.openDay = [lostAfter(() => (fake.db.slots = after))]
    if (changed) await assert.rejects(actions.openDay(WED), CHANGED, what)
    else await actions.openDay(WED)
    assert.deepEqual(fake.named('openDay'), Array(calls).fill([WED, 'id-1']), what)
  }
})

test('a day that was not loaded again can’t be told: not sent again, still lost', async () => {
  const { fake, store, actions } = await start()
  let fail
  fake.script.closeDay = [() => new Promise((_, reject) => (fail = reject))]
  // She closes a day of last week, then moves on before the answer is lost.
  const done = actions.closeDay('2027-01-08')
  store.setWeek('2027-01-25')
  fail(lost())
  await assert.rejects(done, { kind: 'noAnswer' })
  assert.equal(fake.named('closeDay').length, 1)
})

// --- A newer action on the same thing -------------------------------------------------

// Loses `older` once `newer` has been done.
async function overtake(method, older, newer) {
  const { fake, actions } = await start({ slots: [slot('s1', WED, '08:40', '09:05')] })
  let fail
  fake.script[method] = [() => new Promise((_, reject) => (fail = reject))]
  const lostOne = older(actions)
  const settled = lostOne.then(() => 'done', (error) => error.kind)
  const done = newer(actions, fake)
  fail(lost())
  await done
  return [await settled, fake.named(method).length]
}
const meetingAt = (start) => ({ date: WED, start, name: 'Élève Test 1', topic: null })

test('an older lost action is not sent again over a newer one on the same thing', async () => {
  const cases = {
    'cancelDay, then a cell of that day': ['cancelDay', (a) => a.cancelDay(WED), (a) => a.toggleCell(WED, '10:05', 'open')],
    'cancelDay, then the day opened': ['cancelDay', (a) => a.cancelDay(WED), (a) => a.openDay(WED)],
    'cancelDay, then its week copied': ['cancelDay', (a) => a.cancelDay(WED), (a) => a.copyPreviousWeek(MON)],
    'a cell, then its day': ['setCell', (a) => a.toggleCell(WED, '08:40', 'open'), (a) => a.openDay(WED)],
    'a copied week, then a cell': ['copyWeek', (a) => a.copyPreviousWeek(MON), (a) => a.toggleCell(WED, '10:05', 'open')],
    'a meeting, then its day cancelled': ['addMeeting', (a) => a.addMeeting(meetingAt('08:40')), (a) => a.cancelDay(WED)],
    'a meeting, then its day closed': ['addMeeting', (a) => a.addMeeting(meetingAt('08:40')), (a) => a.closeDay(WED)],
    'an answer, then a cancellation': ['answer', (a) => a.acceptRequest('b1'), (a) => a.counselorCancel('b1', false)],
    'a setting, then the same one': [
      'updateSettings',
      (a) => a.updateSettings({ approvalMode: false }),
      // The newer one ends on the value of before the first click.
      (a, fake) => {
        fake.script.updateSettings.push(() => null)
        return a.updateSettings({ approvalMode: true })
      },
    ],
  }
  for (const [what, [method, older, newer]] of Object.entries(cases)) {
    const [outcome, calls] = await overtake(method, older, newer)
    assert.equal(outcome, 'changed', what)
    assert.equal(calls, what.startsWith('a setting') ? 2 : 1, what)
  }
})

test('a newer action on something else doesn’t stop the older one', async () => {
  const cases = {
    'cancelDay, then a meeting that day': ['cancelDay', (a) => a.cancelDay(WED), (a) => a.addMeeting(meetingAt('10:05'))],
    'cancelDay, then another day': ['cancelDay', (a) => a.cancelDay(WED), (a) => a.openDay(FRI)],
    'a meeting, then another cell': ['addMeeting', (a) => a.addMeeting(meetingAt('08:40')), (a) => a.toggleCell(WED, '10:05', 'open')],
    'a setting, then another one': [
      'updateSettings',
      (a) => a.updateSettings({ approvalMode: false }),
      (a) => a.updateSettings({ cutoffTime: '15:00' }),
    ],
  }
  for (const [what, [method, older, newer]] of Object.entries(cases)) {
    const [outcome, calls] = await overtake(method, older, newer)
    assert.equal(outcome, 'done', what)
    assert.equal(calls, what.startsWith('a setting') ? 3 : 2, what)
  }
})

test('« Annuler la journée » is sent again as it was, an appointment made meanwhile included', async () => {
  const { fake, actions } = await start()
  fake.script.cancelDay = [lostAfter(() => {
    fake.db.slots = [slot('s1', WED, '08:40', '09:05')]
    fake.db.bookings = [booking('b1', WED, '08:40', '09:05')]
  })]
  await actions.cancelDay(WED)
  assert.deepEqual(fake.named('cancelDay'), [[WED, 'id-1'], [WED, 'id-1']])
})

// --- Settings, requests and the rest ------------------------------------------------

test('a lost setting: sent again, done, or told as changed', async () => {
  const both = { cutoffTime: '15:00', approvalMode: false }
  // [what, changes, the row after, calls, told as changed?]
  const cases = [
    ['nothing changed', { cutoffTime: '15:00' }, {}, 2],
    ['another setting changed', { cutoffTime: '15:00' }, { approval_mode: false }, 2],
    ['done', { cutoffTime: '15:00' }, { cutoff_time: '15:00:00' }, 1],
    ['another device chose 18:00', { cutoffTime: '15:00' }, { cutoff_time: '18:00:00' }, 1, true],
    ['both done', both, { cutoff_time: '15:00:00', approval_mode: false }, 1],
    ['only one of the two', both, { approval_mode: false }, 1, true],
  ]
  for (const [what, changes, after, calls, changed] of cases) {
    const { fake, actions } = await start()
    fake.script.updateSettings = [lostAfter(() => Object.assign(fake.db.settings, after))]
    if (changed) await assert.rejects(actions.updateSettings(changes), CHANGED, what)
    else await actions.updateSettings(changes)
    assert.deepEqual(fake.named('updateSettings'), Array(calls).fill([{ ...changes, requestId: 'id-1' }]), what)
  }
})

test('a lost « Refuser »: sent again only while what she refused still waits', async () => {
  const request = (more) => booking('b1', FRI, '08:40', '09:05', more)
  const pending = request({ status: 'pending' })
  const pendingLong = request({ status: 'pending', long_status: 'requested' })
  const longer = request({ long_status: 'requested' })
  const cases = [
    ['a request still waiting', pending, [pending], 2],
    ['the request is gone: the server says why', pending, [], 2],
    ['the request is refused', pending, [request({ status: 'refused' })], 1],
    ['accepted on another device', pending, [request()], 1, true],
    ['accepted by the cutoff', pending, [request({ auto_accepted: true })], 1, true],
    ['accepted, its longer time still waits', pendingLong, [longer], 1, true],
    ['a longer time still waiting', longer, [longer], 2],
    ['the longer time is dropped', longer, [request({ long_status: 'dropped' })], 1],
    ['the appointment is gone: the server says why', longer, [], 2],
    ['the longer time was granted', longer, [request({ long_status: 'granted' })], 1, true],
  ]
  for (const [what, before, after, calls, changed] of cases) {
    const { fake, actions } = await start({ bookings: [before] })
    fake.script.answer = [lostAfter(() => (fake.db.bookings = after))]
    if (changed) await assert.rejects(actions.refuseRequest('b1'), CHANGED, what)
    else await actions.refuseRequest('b1')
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

test('« Réessayer » after a meeting lost for good keeps its id, once it settles a new one', async () => {
  const { fake, actions } = await start()
  const ids = () => fake.named('addMeeting').map(([sent]) => sent.requestId)
  const meeting = meetingAt('08:40')
  fake.script.addMeeting = [lostAfter(), lostAfter()]
  await assert.rejects(actions.addMeeting(meeting), { kind: 'noAnswer' })
  await actions.addMeeting({ ...meeting })
  assert.deepEqual(ids(), ['id-1', 'id-1', 'id-1'])
  await actions.addMeeting(meeting) // after a success
  assert.equal(ids().at(-1), 'id-2')

  fake.script.addMeeting = [lostAfter(), lostAfter(), () => {
    throw new ApiError('refused', 'slot_not_available')
  }]
  await assert.rejects(actions.addMeeting(meeting), { kind: 'noAnswer' })
  await assert.rejects(actions.addMeeting(meeting), { code: 'slot_not_available' })
  await actions.addMeeting(meeting) // after a refusal
  assert.deepEqual(ids().slice(4), ['id-3', 'id-3', 'id-3', 'id-4'])

  fake.script.addMeeting = [lostAfter(), lostAfter()]
  await assert.rejects(actions.addMeeting(meeting), { kind: 'noAnswer' })
  await actions.addMeeting({ ...meeting, topic: 'sat' }) // other details
  assert.deepEqual(ids().slice(8), ['id-5', 'id-5', 'id-6'])
})

test('a lost meeting that had arrived and was cancelled since: she is told, it is never recorded anew by itself', async () => {
  const { fake, actions } = await start()
  const ids = () => fake.named('addMeeting').map(([sent]) => sent.requestId)
  const answered = (status) => () => booking('m1', WED, '08:40', '09:05', { source: 'in_person', status })
  fake.script.addMeeting = [lostAfter(), lostAfter(), answered('cancelled')]
  await assert.rejects(actions.addMeeting(meetingAt('08:40')), { kind: 'noAnswer' })
  await assert.rejects(actions.addMeeting(meetingAt('08:40')), CHANGED)
  assert.deepEqual(ids(), ['id-1', 'id-1', 'id-1'])
  await actions.addMeeting(meetingAt('08:40')) // her own new decision
  assert.equal(ids().at(-1), 'id-2')

  // Cancelled between the lost answer and the second try of one click.
  fake.script.addMeeting = [lostAfter(), answered('cancelled')]
  await assert.rejects(actions.addMeeting(meetingAt('09:30')), CHANGED)
  assert.deepEqual(ids().slice(4), ['id-3', 'id-3'])
})

test('a double tap on a meeting gets one answer, a refusal included', async () => {
  const { fake, actions } = await start()
  fake.script.addMeeting = [() => {
    throw new ApiError('refused', 'unknown')
  }]
  const taps = await Promise.allSettled([actions.addMeeting(meetingAt('08:40')), actions.addMeeting(meetingAt('08:40'))])
  assert.deepEqual(taps.map((tap) => tap.reason?.message), ['refused:unknown', 'refused:unknown'])
})

// --- No access any more ---------------------------------------------------------------

const refuse = (kind, code) => () => {
  throw new ApiError(kind, code)
}

test('losing access drops every student detail at once, on a reload or an action', async () => {
  const losses = {
    'a reload': (fake, actions) => {
      fake.script.counselorBookings = [refuse('refused', 'not_counselor')]
      return actions.reload()
    },
    'an action': (fake, actions) => {
      fake.script.openDay = [refuse('refused', 'not_counselor')]
      return assert.rejects(actions.openDay(WED), { code: 'not_counselor' })
    },
  }
  for (const [what, lose] of Object.entries(losses)) {
    const { fake, store, actions } = await start({ bookings: [booking('b1', WED, '08:40', '09:05')] })
    const shown = () => screenState(store.engine.getSnapshot())
    assert.equal(shown().students[0].name, 'Élève Test 10', what)
    await lose(fake, actions)
    assert.deepEqual(shown(), { status: 'noAccess', now: { date: TODAY, time: '10:00' } }, what)
  }
})

test('stopped, signed out or without access, every action rejects and sends nothing', async () => {
  const clicks = {
    toggleCell: [WED, '08:40', 'open'], openDay: [WED], closeDay: [WED], cancelDay: [WED],
    copyPreviousWeek: ['2027-01-18'], undoCopy: ['batch'], updateSettings: [{ approvalMode: false }],
    acceptRequest: ['b1'], acceptLongRequest: ['b1'], refuseRequest: ['b1'], counselorCancel: ['b1', true],
    addMeeting: [meetingAt('08:40')],
  }
  const ends = {
    stopped: ({ store }) => store.engine.stop(),
    signedOut: ({ fake, actions }) => {
      fake.script.settings = [refuse('signedOut', 'not_signed_in')]
      return actions.reload()
    },
    noAccess: ({ fake, actions }) => {
      fake.script.settings = [refuse('refused', 'not_counselor')]
      return actions.reload()
    },
  }
  for (const [what, end] of Object.entries(ends)) {
    const started = await start()
    assert.deepEqual(Object.keys(clicks).sort(), Object.keys(started.actions).filter((a) => a !== 'reload').sort())
    await end(started)
    for (const [name, args] of Object.entries(clicks)) {
      let click
      assert.doesNotThrow(() => (click = started.actions[name](...args)), `${what}: ${name}`)
      await assert.rejects(click, ApiError, `${what}: ${name}`)
    }
    assert.deepEqual(started.fake.calls.filter(([name]) => WRITES.includes(name)), [], what)
  }
})

test('a double tap sends once, whatever the action', async () => {
  const { fake, actions } = await start()
  await Promise.all([actions.toggleCell(WED, '08:40', 'open'), actions.toggleCell(WED, '08:40', 'open')])
  await Promise.all([actions.addMeeting(meetingAt('08:40')), actions.addMeeting(meetingAt('08:40'))])
  assert.equal(fake.named('setCell').length, 1)
  assert.equal(fake.named('addMeeting').length, 1)
})

// --- The hook -----------------------------------------------------------------------

test('before the first answer, the hook gives the status and the time only', () => {
  const seen = []
  const Screen = () => {
    const [state, actions] = useCounselorStore(fakeApi().api, MON, 'a')
    seen.push([state, actions])
    return null
  }
  renderToStaticMarkup(createElement(Screen))
  const [[state, actions]] = seen
  assert.deepEqual(Object.keys(state), ['status', 'now'])
  assert.equal(state.status, 'loading')
  assert.equal(typeof actions.toggleCell, 'function')
})

test('a new account or a new api gets a new store at once, the same ones keep theirs', () => {
  const [first, other] = [fakeApi().api, fakeApi().api]
  const steps = [[first, 'a'], [first, 'a'], [first, 'b'], [other, 'b']]
  const seen = []
  const Screen = () => {
    const [step, setStep] = useState(0)
    const [api, account] = steps[step]
    const [, actions] = useCounselorStore(api, MON, account)
    ;(seen[step] ??= new Set()).add(actions)
    if (step < steps.length - 1) setStep(step + 1)
    return null
  }
  renderToStaticMarkup(createElement(Screen))
  // One store per step, in every render of that step.
  assert.deepEqual(seen.map((stores) => stores.size), [1, 1, 1, 1])
  const [a, sameA, b, c] = seen.map(([actions]) => actions)
  assert.equal(sameA, a)
  assert.notEqual(b, a)
  assert.notEqual(c, b)
})

test('losing access clears the names even if another read is lost at the same time', async () => {
  const { fake, store, actions } = await start({ bookings: [booking('b1', WED, '08:40', '09:05')] })
  fake.script.settings = [lostAfter()]
  fake.script.counselorBookings = [() => {
    throw new ApiError('refused', 'not_counselor')
  }]
  await actions.reload()
  assert.equal(store.engine.getSnapshot().status, 'noAccess')
  assert.equal(store.engine.getSnapshot().data, null)
})

test('« Refuser » lost, then the student cancels: she is told, it is not said done', async () => {
  const { fake, actions } = await start({ bookings: [booking('b1', FRI, '08:40', '09:05', { status: 'pending' })] })
  fake.script.answer = [
    lostAfter(() => (fake.db.bookings = [])),
    () => {
      throw new ApiError('refused', 'already_answered')
    },
  ]
  await assert.rejects(actions.refuseRequest('b1'), { code: 'already_answered' })
})

test('a time she gave back stops an older « Fermer », but not « Annuler la journée »', async () => {
  for (const [name, method, calls] of [['closeDay', 'closeDay', 1], ['cancelDay', 'cancelDay', 2]]) {
    const { fake, actions } = await start({
      slots: [slot('s1', WED, '08:40', '09:05'), slot('s2', WED, '10:05', '10:30')],
      bookings: [booking('b1', WED, '08:40', '09:05')],
    })
    let lose
    fake.script[method] = [() => new Promise((_, reject) => (lose = () => reject(lost())))]
    fake.script.cancel = [() => {
      fake.db.bookings = []
      return booking('b1', WED, '08:40', '09:05', { status: 'cancelled', cancelled_by: 'counselor' })
    }]
    const older = actions[name](WED)
    const newer = actions.counselorCancel('b1', false)
    lose()
    if (calls === 1) await assert.rejects(older, CHANGED)
    else await older
    await newer
    assert.equal(fake.named(method).length, calls, name)
  }
})

test('« Réessayer » refused for another reason: the first try stays unsure, and keeps its id', async () => {
  const { fake, actions } = await start()
  const meeting = { date: WED, start: '08:40', name: 'Élève Test 1', topic: null }
  const tooMany = () => {
    throw new ApiError('refused', 'unknown')
  }
  fake.script.addMeeting = [lostAfter(), lostAfter(), tooMany, tooMany]
  for (let i = 0; i < 3; i += 1) await assert.rejects(actions.addMeeting(meeting), { kind: 'noAnswer' })
  await actions.addMeeting(meeting)
  assert.deepEqual([...new Set(fake.named('addMeeting').map(([m]) => m.requestId))], ['id-1'])
})

test('an older opening or copy waits for nothing, but a newer cancellation waits for it', async () => {
  for (const [method, older] of [
    ['openDay', (a) => a.openDay(WED)],
    ['copyWeek', (a) => a.copyPreviousWeek(MON)],
    ['setCell', (a) => a.toggleCell(WED, '09:05', 'open')],
  ]) {
    const { fake, actions } = await start({
      slots: [slot('s1', WED, '08:40', '09:05'), slot('s2', WED, '09:05', '09:30')],
      bookings: [booking('b1', WED, '08:40', '09:05', { long_status: 'requested' })],
    })
    let lose
    fake.script[method] = [() => new Promise((_, reject) => (lose = () => reject(lost())))]
    const first = older(actions)
    const cancelled = actions.counselorCancel('b1', false)
    await flush()
    assert.equal(fake.named('cancel').length, 0, method)
    lose()
    await assert.rejects(first, CHANGED, method)
    await cancelled
    assert.deepEqual([fake.named(method).length, fake.named('cancel').length], [1, 1], method)
  }
})

test('a missing profile clears the names even if every other read is lost', async () => {
  const { fake, store, actions } = await start({ bookings: [booking('b1', WED, '08:40', '09:05')] })
  fake.db.settings = null
  for (const name of ['counselorSlots', 'counselorBookings', 'daysOff']) fake.script[name] = [lostAfter()]
  await actions.reload()
  assert.equal(store.engine.getSnapshot().status, 'noAccess')
})

test('another meeting refused at the same time does not make a lost one sure', async () => {
  const { fake, actions } = await start()
  const lostOne = { date: WED, start: '08:40', name: 'Élève Test 1', topic: null }
  const tooMany = () => {
    throw new ApiError('refused', 'unknown')
  }
  fake.script.addMeeting = [lostAfter(), lostAfter(), tooMany]
  await assert.rejects(actions.addMeeting(lostOne), { kind: 'noAnswer' })
  await assert.rejects(actions.addMeeting({ ...lostOne, name: 'Élève Test 2' }), { code: 'unknown' })
  await actions.addMeeting(lostOne)
  assert.deepEqual(fake.named('addMeeting').map(([m]) => m.requestId), ['id-1', 'id-1', 'id-2', 'id-1'])
})

test('a newer opening, closing or copy waits for an older cancellation, which is not sent after it', async () => {
  for (const [method, newer] of [
    ['openDay', (a) => a.openDay(WED)],
    ['closeDay', (a) => a.closeDay(WED)],
    ['copyWeek', (a) => a.copyPreviousWeek(MON)],
    ['setCell', (a) => a.toggleCell(WED, '09:05', 'open')],
  ]) {
    const { fake, actions } = await start({
      slots: [slot('s1', WED, '08:40', '09:05'), slot('s2', WED, '10:00', '10:25')],
      bookings: [booking('b1', WED, '08:40', '09:05')],
    })
    let lose
    fake.script.cancel = [() => new Promise((_, reject) => (lose = () => reject(lost())))]
    const cancelled = actions.counselorCancel('b1', true)
    const second = newer(actions)
    await flush()
    assert.equal(fake.named(method).length, 0, method)
    lose()
    await assert.rejects(cancelled, CHANGED, method)
    await second
    assert.deepEqual([fake.named('cancel').length, fake.named(method).length], [1, 1], method)
  }
})

test('two cancellations of one day do not wait for each other', async () => {
  const { fake, actions } = await start({
    slots: [slot('s1', WED, '08:40', '09:05'), slot('s2', WED, '09:05', '09:30')],
    bookings: [booking('b1', WED, '08:40', '09:05'), booking('b2', WED, '09:05', '09:30')],
  })
  const both = [actions.counselorCancel('b1', false), actions.counselorCancel('b2', false)]
  await flush()
  assert.equal(fake.named('cancel').length, 2)
  await Promise.all(both)
})

// --- Actions that change the same times --------------------------------------------------

const NEXT = '2027-01-18'

// `older` is sent and its answer held, then `newer` is tapped, then the older one
// is lost: the newer one waits for it, and the older one is not sent again.
async function crossed(older, olderCall, newer, newerCall, db) {
  const t = await start(db)
  const first = await t.actions.copyPreviousWeek(MON) // a batch to undo
  t.fake.calls.length = 0
  let lose
  t.fake.script[olderCall] = [() => new Promise((_, reject) => (lose = () => reject(lost())))]
  const one = older(t.actions, first.batchId)
  one.catch(() => {})
  await flush()
  const two = newer(t.actions, first.batchId)
  await flush()
  const what = `${olderCall}, then ${newerCall}`
  const sent = () => t.fake.calls.map(([name]) => name).filter((name) => WRITES.includes(name))
  assert.deepEqual(sent(), [olderCall], `${what}: the newer one waits`)
  lose()
  await assert.rejects(one, CHANGED, what)
  await two
  assert.deepEqual(sent(), [olderCall, newerCall], `${what}: the older one is not sent again`)
}

test('an undo, a copy or a refusal never undoes a newer change of the same times, in either order', async () => {
  const db = {
    slots: [slot('s1', WED, '08:40', '09:05'), slot('s2', WED, '10:05', '10:30')],
    bookings: [booking('b1', WED, '08:40', '09:05', { status: 'pending' })],
  }
  const undo = [(a, batch) => a.undoCopy(batch), 'undoCopy']
  const copy = [(a) => a.copyPreviousWeek(MON), 'copyWeek']
  const open = [(a) => a.openDay(WED), 'openDay']
  const close = [(a) => a.closeDay(WED), 'closeDay']
  const cell = [(a) => a.toggleCell(WED, '10:05', 'protected'), 'setCell']
  const refuse = [(a) => a.refuseRequest('b1'), 'answer']
  for (const [a, b] of [[undo, open], [undo, close], [undo, copy], [undo, cell], [refuse, close], [refuse, open], [refuse, copy]]) {
    await crossed(...a, ...b, db)
    await crossed(...b, ...a, db)
  }
})

test('a copy leaves after the changes of the week it reads, which are not sent again after it', async () => {
  const db = { slots: [slot('s1', WED, '08:40', '09:05')] }
  const copyNext = [(a) => a.copyPreviousWeek(NEXT), 'copyWeek']
  await crossed((a) => a.toggleCell(WED, '08:40', 'open'), 'setCell', ...copyNext, db)
  await crossed((a) => a.closeDay(WED), 'closeDay', ...copyNext, db)
  await crossed((a) => a.openDay(WED), 'openDay', ...copyNext, db)
  await crossed((a) => a.copyPreviousWeek(MON), 'copyWeek', ...copyNext, db)
  await crossed((a, batch) => a.undoCopy(batch), 'undoCopy', ...copyNext, db)
  const booked = { ...db, bookings: [booking('b1', WED, '08:40', '09:05')] }
  await crossed((a) => a.counselorCancel('b1', true), 'cancel', ...copyNext, booked)
})

test('a copy is not sent again after a newer change of the week it reads', async () => {
  const db = { slots: [slot('s1', WED, '08:40', '09:05')] }
  const copyNext = [(a) => a.copyPreviousWeek(NEXT), 'copyWeek']
  await crossed(...copyNext, (a) => a.closeDay(WED), 'closeDay', db)
  await crossed(...copyNext, (a) => a.toggleCell(WED, '10:05', 'open'), 'setCell', db)
  await crossed(...copyNext, (a) => a.copyPreviousWeek(MON), 'copyWeek', db)
  await crossed(...copyNext, (a, batch) => a.undoCopy(batch), 'undoCopy', db)
})

test('« Annuler la journée » is sent again even after a copy of that week', async () => {
  const { fake, actions } = await start()
  let lose
  fake.script.cancelDay = [() => new Promise((_, reject) => (lose = () => reject(lost())))]
  const cancelled = actions.cancelDay(WED)
  await flush()
  await actions.copyPreviousWeek(NEXT)
  lose()
  await cancelled
  assert.equal(fake.named('cancelDay').length, 2)
})

test('cancel the day, open it, cancel it again: the third tap is not said done', async () => {
  const { fake, actions } = await start()
  let answer
  fake.script.cancelDay = [() => new Promise((resolve) => (answer = resolve))]
  const first = actions.cancelDay(WED)
  const second = actions.openDay(WED)
  await assert.rejects(actions.cancelDay(WED), { kind: 'busy' })
  answer(null)
  await Promise.all([first, second])
  assert.deepEqual([fake.named('cancelDay').length, fake.named('openDay').length], [1, 1])
})

test('« Refuser » the longer time lost, then the appointment cancelled: not said done', async () => {
  const asked = booking('b1', WED, '08:40', '09:05', { long_status: 'requested' })
  const { fake, actions } = await start({ bookings: [asked] })
  fake.script.answer = [lostAfter(() => (fake.db.bookings = [{ ...asked, status: 'cancelled', long_status: 'dropped' }]))]
  await assert.rejects(actions.refuseRequest('b1'), CHANGED)
  assert.equal(fake.named('answer').length, 1)
})

test('a lost click on an empty week is not sent again once the length of the times has changed', async () => {
  const { fake, actions } = await start()
  fake.script.setCell = [lostAfter(() => (fake.db.settings = { ...fake.db.settings, slot_minutes: 45 }))]
  await assert.rejects(actions.toggleCell(WED, '08:40', 'open'), CHANGED)
  assert.equal(fake.named('setCell').length, 1)
})

test('before the first answer, no action is sent', async () => {
  const fake = fakeApi()
  fake.script.settings = [() => new Promise(() => {})] // never answers
  const { engine, actions } = createCounselorStore(fake.api, { env, weekStart: MON })
  engine.start()
  for (const click of [
    () => actions.cancelDay(WED), () => actions.acceptRequest('b1'), () => actions.copyPreviousWeek(NEXT),
    () => actions.undoCopy('batch'), () => actions.addMeeting(meetingAt('08:40')),
  ]) await assert.rejects(click(), ApiError)
  assert.deepEqual(fake.calls.filter(([name]) => WRITES.includes(name)), [])
})

test('the hook refuses to start without an account', () => {
  const Screen = () => useCounselorStore(fakeApi().api, MON) && null
  assert.throws(() => renderToStaticMarkup(createElement(Screen)), /account/)
})
