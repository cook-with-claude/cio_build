import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createLiveData, readAll } from './liveData.js'

// Monday 2027-01-11, 10:00:00 in Beirut.
const TEN = Date.UTC(2027, 0, 11, 8, 0, 0)

// Lets every pending promise reaction run.
const flush = () => new Promise(setImmediate)

const failure = (kind, code) => Object.assign(new Error(kind ?? 'unexpected'), kind && { kind }, code && { code })

// A promise released by hand.
function deferred() {
  const d = {}
  d.promise = new Promise((resolve, reject) => Object.assign(d, { resolve, reject }))
  return d
}

// A clock, timers and tab visibility that only move when the test says so.
function fakeEnv() {
  let time = TEN
  let visible = true
  let nextId = 0
  const timers = new Map()
  const watchers = new Set()
  return {
    timers,
    watchers,
    now: () => time,
    setInterval(fn, ms) {
      timers.set(++nextId, { fn, ms, at: time + ms })
      return nextId
    },
    clearInterval: (id) => timers.delete(id),
    isVisible: () => visible,
    onVisible(fn) {
      watchers.add(fn)
      return () => watchers.delete(fn)
    },
    advance(ms) {
      const end = time + ms
      for (;;) {
        const due = [...timers.values()].filter((t) => t.at <= end).sort((a, b) => a.at - b.at)[0]
        if (!due) break
        time = due.at
        due.at += due.ms
        due.fn()
      }
      time = end
    },
    hide() {
      visible = false
    },
    show() {
      visible = true
      watchers.forEach((fn) => fn())
    },
  }
}

// An engine whose loads wait in `loads` until the test answers them.
function setup() {
  const env = fakeEnv()
  const loads = []
  const load = (args) => {
    const d = deferred()
    loads.push({
      ...args,
      answer: (data, offset = null) => d.resolve({ data, offset }),
      fail: (kind = 'noAnswer', code) => d.reject(failure(kind, code)),
    })
    return d.promise
  }
  const engine = createLiveData({ load, env })
  return { env, loads, engine, snap: () => engine.getSnapshot() }
}

// Started, with a first answer « A » already in.
async function ready() {
  const t = setup()
  t.engine.start()
  t.loads[0].answer('A')
  await flush()
  return t
}

// A server action whose tries are answered by hand.
function action() {
  const tries = []
  const call = () => {
    const d = deferred()
    tries.push({ ok: d.resolve, fail: (kind, code) => d.reject(failure(kind, code)) })
    return d.promise
  }
  return { call, tries }
}

// How a promise ended, without waiting for it.
function watch(promise) {
  const result = { done: false }
  promise.then(
    (value) => Object.assign(result, { done: true, value }),
    (error) => Object.assign(result, { done: true, error }),
  )
  return result
}

// An action whose answer was lost, then the reload « B » kept.
async function lost(options) {
  const t = await ready()
  const { call, tries } = action()
  const done = watch(t.engine.run('book', call, options))
  tries[0].fail('noAnswer', 'no_answer')
  await flush()
  t.loads[1].answer('B')
  await flush()
  return { ...t, tries, done }
}

test('start loads everything; the answer makes the snapshot ready', async () => {
  const { engine, loads, snap } = setup()
  assert.deepEqual(snap(), {
    status: 'loading',
    stale: false,
    data: null,
    now: { date: '2027-01-11', time: '10:00' },
    busy: {},
  })
  engine.start()
  assert.equal(loads.length, 1)
  assert.equal(loads[0].full, true)
  assert.equal(loads[0].previous, null)
  loads[0].answer('A')
  await flush()
  assert.equal(snap().status, 'ready')
  assert.equal(snap().data, 'A')
})

test('every minute a light load, with the previous data', async () => {
  const { env, loads } = await ready()
  env.advance(59_999)
  assert.equal(loads.length, 1)
  env.advance(1)
  assert.equal(loads.length, 2)
  assert.equal(loads[1].full, false)
  assert.equal(loads[1].previous, 'A')
})

test('a hidden tab loads nothing; coming back loads everything', async () => {
  const { env, loads } = await ready()
  env.hide()
  env.advance(300_000)
  assert.equal(loads.length, 1)
  env.show()
  assert.equal(loads.length, 2)
  assert.equal(loads[1].full, true)
})

test('listeners hear changes only, and the snapshot keeps its reference otherwise', async () => {
  const { env, engine, snap } = await ready()
  let heard = 0
  const unsubscribe = engine.subscribe(() => (heard += 1))
  const before = snap()
  env.hide()
  env.advance(45_000)
  assert.equal(snap(), before)
  assert.equal(heard, 0)
  env.advance(15_000)
  assert.equal(snap().now.time, '10:01')
  assert.equal(snap().data, 'A')
  assert.equal(heard, 1)
  unsubscribe()
  env.advance(60_000)
  assert.equal(heard, 1)
})

test('the offset of a kept answer moves now; null keeps the last one', async () => {
  const { engine, loads, snap } = setup()
  engine.start()
  loads[0].answer('A', 3_600_000)
  await flush()
  assert.equal(snap().now.time, '11:00')
  engine.reload()
  loads[1].answer('B', null)
  await flush()
  assert.equal(snap().now.time, '11:00')
})

test('a first load that fails is an error; the next good one repairs it', async () => {
  const { env, engine, loads, snap } = setup()
  engine.start()
  loads[0].fail()
  await flush()
  assert.equal(snap().status, 'error')
  assert.equal(snap().stale, false)
  env.advance(60_000)
  assert.equal(loads[1].full, true)
  loads[1].answer('B')
  await flush()
  assert.equal(snap().status, 'ready')
})

test('a failure once there is data only marks it stale, until the next kept answer', async () => {
  const { engine, loads, snap } = await ready()
  engine.reload()
  loads[1].fail(null) // an error without a kind is a failed load too
  await flush()
  assert.equal(snap().status, 'ready')
  assert.equal(snap().data, 'A')
  assert.equal(snap().stale, true)
  engine.reload()
  loads[2].answer('B')
  await flush()
  assert.equal(snap().stale, false)
  assert.equal(snap().data, 'B')
})

test('an old answer after a newer one is dropped, and so is an old failure', async () => {
  const { engine, loads, snap } = await ready()
  engine.reload()
  engine.reload()
  engine.reload()
  loads[3].answer('D')
  await flush()
  loads[1].answer('B')
  loads[2].fail()
  await flush()
  assert.equal(snap().data, 'D')
  assert.equal(snap().stale, false)
})

test('a load that left before a click is dropped, whether the action has ended or not', async () => {
  const { engine, loads, snap } = await ready()
  engine.reload()
  engine.reload()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  loads[1].answer('during')
  await flush()
  assert.equal(snap().data, 'A')
  tries[0].ok('yes')
  await flush()
  loads[2].answer('before')
  await flush()
  assert.equal(snap().data, 'A')
  assert.equal(done.done, false)
  assert.deepEqual(snap().busy, { book: true })
  loads[3].answer('after')
  await flush()
  assert.equal(snap().data, 'after')
  assert.equal(done.value, 'yes')
  assert.deepEqual(snap().busy, {})
})

test('a load for another key is dropped', async () => {
  const { engine, loads, snap } = await ready()
  engine.reload()
  engine.setKey('2027-01-18')
  assert.equal(loads[2].key, '2027-01-18')
  assert.equal(loads[2].full, false)
  loads[1].answer('old week')
  await flush()
  assert.equal(snap().data, 'A')
  loads[2].answer('new week')
  await flush()
  assert.equal(snap().data, 'new week')
  engine.setKey('2027-01-18')
  assert.equal(loads.length, 3)
})

test('a dropped full load leaves the next one full', async () => {
  const { env, engine, loads } = await ready()
  env.show()
  engine.setKey('k')
  assert.equal(loads[2].full, true)
  loads[1].answer('dropped')
  loads[2].fail()
  await flush()
  engine.reload()
  assert.equal(loads[3].full, true)
  loads[3].answer('C')
  await flush()
  engine.reload()
  assert.equal(loads[4].full, false)
})

test('an older full answer does not settle a full asked after it left', async () => {
  const { env, engine, loads } = await ready()
  env.show()
  env.show()
  loads[1].answer('first')
  await flush()
  loads[2].fail()
  await flush()
  engine.reload()
  assert.equal(loads[3].full, true)
})

test('no timed load leaves while an action runs', async () => {
  const { env, engine, loads } = await ready()
  const { call, tries } = action()
  engine.run('book', call)
  env.advance(120_000)
  assert.equal(loads.length, 1)
  tries[0].ok()
  await flush()
  assert.equal(loads.length, 2)
  loads[1].answer('B')
  await flush()
  env.advance(60_000)
  assert.equal(loads.length, 3)
})

test('the reload after an action is light, unless full is asked', async () => {
  const { engine, loads } = await ready()
  const first = action()
  engine.run('book', first.call)
  first.tries[0].ok()
  await flush()
  assert.equal(loads[1].full, false)
  loads[1].answer('B')
  await flush()
  const second = action()
  engine.run('profile', second.call, { full: true })
  second.tries[0].ok()
  await flush()
  assert.equal(loads[2].full, true)
})

test('a success resolves even when its reload fails', async () => {
  const { engine, loads, snap } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  tries[0].ok('yes')
  await flush()
  loads[1].fail()
  await flush()
  assert.equal(done.value, 'yes')
  assert.equal(snap().stale, true)
})

test('a triple tap sends once and gives one promise', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const first = engine.run('book', call)
  assert.equal(engine.run('book', call), first)
  assert.equal(engine.run('book', call), first)
  assert.equal(tries.length, 1)
  tries[0].ok('yes')
  await flush()
  assert.equal(engine.run('book', call), first) // still busy: reloading
  loads[1].answer('B')
  assert.equal(await first, 'yes')
  engine.run('book', call)
  assert.equal(tries.length, 2)
})

for (const [label, kind] of [['a refusal', 'refused'], ['an unexpected error', null]]) {
  test(`${label}: reload, then throw, never sent again`, async () => {
    const { engine, loads } = await ready()
    const { call, tries } = action()
    const done = watch(engine.run('book', call))
    tries[0].fail(kind)
    await flush()
    assert.equal(done.done, false)
    loads[1].answer('B')
    await flush()
    assert.equal(done.error.kind, kind ?? undefined)
    assert.equal(tries.length, 1)
  })
}

test('lost answer, as before the click: sent once more, after the reload', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const seen = []
  const done = watch(engine.run('book', call, { check: (data) => seen.push(data) && 'before' }))
  tries[0].fail('noAnswer')
  await flush()
  assert.equal(tries.length, 1)
  loads[1].answer('B')
  await flush()
  assert.deepEqual(seen, ['B'])
  assert.equal(tries.length, 2)
  tries[1].ok('yes')
  await flush()
  loads[2].answer('C')
  await flush()
  assert.equal(done.value, 'yes')
})

test('lost answer, what was asked is there: not sent again, resolves with nothing', async () => {
  const { done, tries } = await lost({ check: () => 'done' })
  assert.deepEqual(done, { done: true, value: undefined })
  assert.equal(tries.length, 1)
})

test('lost answer, something else is there: not sent again, thrown as changed', async () => {
  const { done, tries } = await lost({ check: () => 'changed' })
  assert.equal(done.error.kind, 'changed')
  assert.equal(done.error.code, 'changed_meanwhile')
  assert.equal(tries.length, 1)
})

test('lost answer, it can’t be told: not sent again, the lost answer is thrown', async () => {
  const { done, tries } = await lost({ check: () => 'unknown' })
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(tries.length, 1)
})

// What the second try ends with -> what the action throws. The first one may
// have worked: « Rien n’a été modifié » (codes without their own sentence) is
// never said.
for (const [kind, code, thrown] of [
  ['refused', 'unknown', 'no_answer'],
  ['refused', 'bad_request', 'no_answer'],
  [null, undefined, 'no_answer'],
  ['noAnswer', 'no_answer', 'no_answer'],
  ['refused', 'slot_not_available', 'slot_not_available'],
  ['refused', 'not_counselor', 'not_counselor'],
  ['signedOut', 'not_signed_in', 'not_signed_in'],
]) {
  test(`the second try is final: lost, then ${code ?? 'unexpected'}, throws ${thrown}`, async () => {
    const { done, tries, loads } = await lost() // no `check`: always sent again
    assert.equal(tries.length, 2)
    tries[1].fail(kind, code)
    await flush()
    if (loads.length > 2) {
      assert.equal(done.done, false)
      loads[2].answer('C')
      await flush()
    }
    assert.equal(done.error.code, thrown)
    assert.equal(tries.length, 2)
  })
}

test('lost answer and the reload fails too: thrown, not sent again', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  tries[0].fail('noAnswer')
  await flush()
  loads[1].fail()
  await flush()
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(tries.length, 1)
})

test('two overlapping actions: the reload of the last to finish is kept', async () => {
  const { engine, loads, snap } = await ready()
  const one = action()
  const two = action()
  const first = watch(engine.run('book', one.call))
  const second = watch(engine.run('cancel', two.call))
  assert.deepEqual(snap().busy, { book: true, cancel: true })
  one.tries[0].ok(1)
  await flush()
  loads[1].answer('half') // the other one is still running
  await flush()
  assert.equal(first.value, 1)
  assert.equal(snap().data, 'A')
  assert.deepEqual(snap().busy, { cancel: true })
  two.tries[0].ok(2)
  await flush()
  loads[2].answer('both')
  await flush()
  assert.equal(second.value, 2)
  assert.equal(snap().data, 'both')
})

test('lost answer during another action: only a reload that was kept decides', async () => {
  const { engine, loads } = await ready()
  const one = action()
  const two = action()
  const seen = []
  const done = watch(engine.run('book', one.call, { check: (data) => seen.push(data) && 'done' }))
  engine.run('cancel', two.call)
  one.tries[0].fail('noAnswer')
  await flush()
  loads[1].answer('too early') // the other one is still running
  await flush()
  assert.deepEqual(seen, [])
  two.tries[0].ok()
  await flush()
  loads[3].answer('fresh')
  await flush()
  loads[2].answer('too early as well')
  await flush()
  assert.deepEqual(seen, ['fresh'])
  assert.deepEqual(done, { done: true, value: undefined })
})

test('outdated reloads: looked at again twice at most, then the lost answer is thrown', async () => {
  const { engine, loads } = await ready()
  const one = action()
  const read = [] // what the check was given: an outdated answer must never be
  const done = watch(engine.run('book', one.call, { check: (data) => read.push(data) && 'before' }))
  engine.run('cancel', action().call) // never answered
  one.tries[0].fail('noAnswer')
  await flush()
  for (const number of [1, 2, 3]) {
    assert.equal(loads.length, number + 1)
    assert.equal(done.done, false)
    loads[number].answer('outdated')
    await flush()
  }
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(loads.length, 4)
  assert.equal(one.tries.length, 1)
  assert.deepEqual(read, [])
})

test('an outdated reload, then a good one: sent again', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  engine.run('book', call)
  tries[0].fail('noAnswer')
  await flush()
  engine.setKey('k')
  loads[1].answer('old key')
  await flush()
  assert.equal(tries.length, 1)
  loads[3].answer('B')
  await flush()
  assert.equal(tries.length, 2)
})

test('a newer load that was kept decides for an older one', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const seen = []
  engine.run('book', call, { check: (data) => seen.push(data) && 'before' })
  tries[0].fail('noAnswer')
  await flush()
  engine.reload()
  loads[2].answer('newer')
  await flush()
  assert.deepEqual(seen, [])
  loads[1].answer('older')
  await flush()
  assert.deepEqual(seen, ['newer'])
  assert.equal(tries.length, 2)
  assert.equal(loads.length, 3)
})

// --- A newer action stops a retry ------------------------------------------------

// « Supprimer » is lost and its reload is late; a save on the same row works
// and shows `saved`; then the late reload arrives.
for (const [label, saved] of [['another timetable', 'new'], ['the timetable of before', 'A']]) {
  test(`a lost delete never erases a newer save (${label})`, async () => {
    const { engine, loads, snap } = await ready()
    const erase = action()
    const save = action()
    const check = (data) => (data === null ? 'done' : data === 'A' ? 'before' : 'changed')
    const options = { full: true, touches: ['timetable'], check }
    const erased = watch(engine.run('clearTimetable', erase.call, options))
    erase.tries[0].fail('noAnswer')
    await flush()
    const done = watch(engine.run('setTimetable', save.call, options))
    save.tries[0].ok('saved')
    await flush()
    loads[2].answer(saved)
    await flush()
    assert.equal(done.value, 'saved')
    loads[1].answer('A')
    await flush()
    assert.equal(erase.tries.length, 1)
    assert.equal(erased.error.code, 'changed_meanwhile')
    assert.equal(snap().data, saved)
  })
}

const DAY = 'grid/2027-01-11/2027-01-13'
const CELL = `${DAY}/08:40`

// The first action's answer is lost, a second one works meanwhile, and the data
// looks as before. Is the first one sent again?
for (const [label, first, second, again] of [
  ['the same cell', { touches: [CELL] }, { touches: [CELL] }, false],
  ['a cell, then its day', { touches: [CELL] }, { touches: [DAY] }, false],
  ['a day, then one of its cells', { touches: [DAY] }, { touches: [CELL] }, false],
  ['one path of several', { touches: ['settings', DAY] }, { touches: ['x', CELL] }, false],
  ['two cells', { touches: [CELL] }, { touches: [`${DAY}/09:05`] }, true],
  ['two paths that only start alike', { touches: [CELL] }, { touches: [`${CELL}0`] }, true],
  ['yieldsTo wider than touches', { touches: [CELL], yieldsTo: ['bookings'] }, { touches: ['bookings/7'] }, false],
  ['yieldsTo without its own touches', { touches: [CELL], yieldsTo: ['bookings'] }, { touches: [CELL] }, true],
  ['yieldsTo nothing', { touches: [DAY], yieldsTo: [] }, { touches: [DAY] }, true],
  ['no paths given: other names never meet', {}, {}, true],
]) {
  test(`a newer action and a retry: ${label}`, async () => {
    const { engine, loads } = await ready()
    const one = action()
    const two = action()
    const done = watch(engine.run('one', one.call, first))
    engine.run('two', two.call, second)
    one.tries[0].fail('noAnswer')
    await flush() // the newer one leaves now, if it had to wait
    two.tries[0].ok()
    await flush()
    loads[1].answer('A')
    loads[2].answer('A')
    await flush()
    loads[3]?.answer('A')
    await flush()
    assert.equal(one.tries.length, again ? 2 : 1)
    assert.equal(done.error?.code, again ? undefined : 'changed_meanwhile')
  })
}

test('an older action on the same path does not stop a retry', async () => {
  const { engine, loads } = await ready()
  const older = action()
  const newer = action()
  engine.run('older', older.call, { touches: [DAY] })
  engine.run('newer', newer.call, { touches: [DAY] })
  older.tries[0].ok()
  await flush()
  newer.tries[0].fail('noAnswer')
  await flush()
  loads[2].answer('B')
  loads[1].answer('A')
  await flush()
  assert.equal(newer.tries.length, 2)
})

test('a newer action does not turn a success into a change', async () => {
  const { engine, loads } = await ready()
  const one = action()
  const two = action()
  const done = watch(engine.run('one', one.call, { touches: [CELL], check: () => 'done' }))
  engine.run('two', two.call, { touches: [CELL] })
  one.tries[0].fail('noAnswer')
  await flush()
  two.tries[0].ok()
  await flush()
  loads.slice(1).forEach((l) => l.answer('B'))
  await flush()
  loads[3]?.answer('B')
  await flush()
  assert.deepEqual(done, { done: true, value: undefined })
})

// --- The account lost its role -----------------------------------------------------

async function assertNoAccess({ env, engine, loads, snap }) {
  assert.equal(snap().status, 'noAccess')
  assert.equal(snap().data, null)
  assert.equal(snap().stale, false)
  assert.equal(env.timers.size, 0)
  assert.equal(env.watchers.size, 0)
  const count = loads.length
  loads.forEach((l) => l.answer('late'))
  await flush()
  engine.reload()
  engine.setKey('another')
  engine.stop()
  engine.start()
  env.show()
  env.advance(120_000)
  await flush()
  assert.equal(loads.length, count)
  assert.equal(env.timers.size, 0)
  assert.equal(snap().status, 'noAccess')
  assert.equal(snap().data, null)
}

for (const code of ['not_counselor', 'not_a_student', 'no_profile', 'not_school_account']) {
  test(`${code} from a load clears everything, for good`, async () => {
    const t = await ready()
    t.engine.reload()
    t.engine.reload() // still out when the refusal comes
    t.loads[1].fail('refused', code)
    await flush()
    await assertNoAccess(t)
  })

  test(`${code} from an action clears everything, for good`, async () => {
    const t = await ready()
    const { call, tries } = action()
    const done = watch(t.engine.run('book', call))
    t.engine.reload()
    tries[0].fail('refused', code)
    await flush()
    assert.equal(done.error.code, code)
    assert.deepEqual(t.snap().busy, {})
    await assertNoAccess(t)
  })

  test(`${code} from a load outdated by an action or a new key counts too`, async () => {
    const during = await ready()
    during.engine.reload()
    during.engine.run('book', action().call)
    during.loads[1].fail('refused', code)
    await flush()
    await assertNoAccess(during)

    const moved = await ready()
    moved.engine.reload()
    moved.engine.setKey('k')
    moved.loads[1].fail('refused', code)
    await flush()
    await assertNoAccess(moved)
  })
}

test('no access on the first load', async () => {
  const t = setup()
  t.engine.start()
  t.loads[0].fail('refused', 'no_profile')
  await flush()
  await assertNoAccess(t)
})

test('no access counts even from a load older than the kept answer', async () => {
  const t = await ready()
  t.engine.reload()
  t.engine.reload()
  t.loads[2].answer('C')
  await flush()
  t.loads[1].fail('refused', 'not_counselor')
  await flush()
  await assertNoAccess(t)
})

test('no access counts from a load sent before a stop too', async () => {
  for (const back of ['before', 'after']) {
    const t = await ready()
    t.engine.reload()
    t.engine.stop()
    if (back === 'before') t.engine.start()
    t.loads[1].fail('refused', 'not_counselor')
    await flush()
    if (back === 'after') t.engine.start()
    await assertNoAccess(t)
  }
})

test('any other refusal keeps the data', async () => {
  const { engine, loads, snap } = await ready()
  const { call, tries } = action()
  engine.run('book', call).catch(() => {})
  tries[0].fail('refused', 'day_closed')
  await flush()
  assert.equal(snap().data, 'A')
  loads[1].fail('refused', 'maintenance')
  await flush()
  assert.equal(snap().status, 'ready')
  assert.equal(snap().data, 'A')
  assert.equal(snap().stale, true)
})

test('no access while a lost answer is looked at: not sent again', async () => {
  const { engine, loads, snap } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  tries[0].fail('noAnswer', 'no_answer')
  await flush()
  loads[1].fail('refused', 'not_counselor')
  await flush()
  assert.equal(done.error.code, 'no_answer')
  assert.equal(tries.length, 1)
  assert.equal(snap().status, 'noAccess')
})

test('the first end is final: another action’s later refusal does not change it', async () => {
  const { engine, snap } = await ready()
  const one = action()
  const two = action()
  const first = watch(engine.run('one', one.call))
  const second = watch(engine.run('two', two.call))
  one.tries[0].fail('signedOut', 'not_signed_in')
  await flush()
  two.tries[0].fail('refused', 'not_a_student')
  await flush()
  assert.equal(first.error.code, 'not_signed_in')
  assert.equal(second.error.code, 'not_a_student')
  assert.equal(snap().status, 'signedOut')
  assert.throws(() => engine.requireData(), { code: 'not_signed_in' })
})

// --- Nothing is sent by an engine that isn't running --------------------------------

for (const [label, end, code] of [
  ['stopped', async ({ engine }) => engine.stop(), 'stopped'],
  ['signed out', async ({ engine, loads }) => {
    engine.reload()
    loads[1].fail('signedOut', 'not_signed_in')
    await flush()
  }, 'not_signed_in'],
  ['without access', async ({ engine, loads }) => {
    engine.reload()
    loads[1].fail('refused', 'not_counselor')
    await flush()
  }, 'not_counselor'],
]) {
  test(`${label}: run() rejects without calling the server, requireData() throws`, async () => {
    const t = await ready()
    await end(t)
    const { call, tries } = action()
    const count = t.loads.length
    await assert.rejects(t.engine.run('book', call), { code })
    assert.throws(() => t.engine.requireData(), { code })
    assert.equal(tries.length, 0)
    assert.equal(t.loads.length, count)
    assert.deepEqual(t.snap().busy, {})
  })
}

test('never started: run() rejects, requireData() throws', async () => {
  const { engine } = setup()
  const { call, tries } = action()
  await assert.rejects(engine.run('book', call), { kind: 'refused', code: 'stopped' })
  assert.throws(() => engine.requireData(), { code: 'stopped' })
  assert.equal(tries.length, 0)
})

test('stopped, then started again: run() and requireData() work', async () => {
  const { engine, loads } = await ready()
  engine.stop()
  engine.start()
  assert.equal(engine.requireData(), 'A')
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  tries[0].ok('yes')
  await flush()
  loads[2].answer('B')
  await flush()
  assert.equal(done.value, 'yes')
})

test('requireData gives the kept data, even stale; before the first answer it throws', async () => {
  const { engine, loads } = setup()
  engine.start()
  assert.throws(() => engine.requireData(), { kind: 'refused', code: 'not_ready' })
  loads[0].fail()
  await flush()
  assert.throws(() => engine.requireData(), { code: 'not_ready' })
  engine.reload()
  loads[1].answer('A')
  await flush()
  assert.equal(engine.requireData(), 'A')
  engine.reload()
  loads[2].fail()
  await flush()
  assert.equal(engine.requireData(), 'A')
})

test('signed out by a load: data dropped, timers stopped, late answers ignored', async () => {
  const { env, engine, loads, snap } = await ready()
  engine.reload()
  engine.reload()
  loads[2].fail('signedOut')
  await flush()
  assert.equal(snap().status, 'signedOut')
  assert.equal(snap().data, null)
  assert.equal(env.timers.size, 0)
  assert.equal(env.watchers.size, 0)
  loads[1].answer('late')
  await flush()
  engine.reload()
  engine.start()
  assert.equal(loads.length, 3)
  assert.equal(snap().status, 'signedOut')
})

test('signed out in mid-action', async () => {
  const { engine, loads, snap } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  engine.reload()
  tries[0].fail('signedOut')
  await flush()
  assert.equal(snap().status, 'signedOut')
  assert.equal(snap().data, null)
  assert.deepEqual(snap().busy, {})
  assert.equal(done.error.kind, 'signedOut')
  loads[1].answer('late')
  await flush()
  assert.equal(snap().data, null)
  assert.equal(loads.length, 2)
})

test('signed out by the reload after a lost answer: not sent again', async () => {
  const { engine, loads, snap } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  tries[0].fail('noAnswer')
  await flush()
  loads[1].fail('signedOut')
  await flush()
  assert.equal(snap().status, 'signedOut')
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(tries.length, 1)
})

test('stop during a load: nothing writes to the snapshot any more', async () => {
  const { env, engine, loads, snap } = setup()
  let heard = 0
  engine.subscribe(() => (heard += 1))
  engine.start()
  engine.stop()
  const before = snap()
  loads[0].answer('late', 3_600_000)
  await flush()
  env.advance(300_000)
  assert.equal(snap(), before)
  assert.equal(heard, 0)
  assert.equal(env.timers.size, 0)
  assert.equal(env.watchers.size, 0)
})

test('start, stop, start: one set of timers, the first load is dropped', async () => {
  const { env, engine, loads, snap } = setup()
  engine.start()
  engine.stop()
  engine.start()
  engine.start()
  assert.equal(env.timers.size, 2)
  assert.equal(env.watchers.size, 1)
  assert.equal(loads.length, 2)
  loads[0].fail()
  await flush()
  assert.equal(snap().status, 'loading')
  loads[1].answer('B')
  await flush()
  assert.equal(snap().data, 'B')
})

test('stop during an action: no write, no second send; a restart catches up', async () => {
  const { engine, loads, snap } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  engine.stop()
  const before = snap()
  tries[0].fail('noAnswer')
  await flush()
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(tries.length, 1)
  assert.equal(loads.length, 1)
  assert.equal(snap(), before)
  engine.start()
  assert.deepEqual(snap().busy, {})
})

test('stop while the reload after a lost answer is out: not sent again', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  tries[0].fail('noAnswer')
  await flush()
  engine.stop()
  loads[1].answer('B')
  await flush()
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(tries.length, 1)
})

test('the same action with another content while it runs: thrown, never sent nor said done', async () => {
  const { engine, loads } = await ready()
  const one = action()
  const two = action()
  const first = engine.run('save', one.call, { what: 'A' })
  assert.equal(engine.run('save', one.call, { what: 'A' }), first)
  await assert.rejects(engine.run('save', two.call, { what: 'B' }), { kind: 'busy' })
  assert.equal(two.tries.length, 0)
  one.tries[0].ok('yes')
  await flush()
  loads[1].answer('B')
  assert.equal(await first, 'yes')
})

test('a check that breaks: the lost answer is thrown, nothing is sent again', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const check = () => {
    throw new TypeError('missing row')
  }
  const done = watch(engine.run('book', call, { check }))
  tries[0].fail('noAnswer')
  await flush()
  loads[1].answer('B')
  await flush()
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(tries.length, 1)
})

test('readAll: an account that is out wins over a lost read, without waiting for the others', async () => {
  const out = Object.assign(failure('refused'), { code: 'not_counselor' })
  const slow = deferred()
  await assert.rejects(readAll([Promise.reject(failure('noAnswer')), slow.promise, Promise.reject(out)]), (e) => e === out)
  await assert.rejects(readAll([1, Promise.reject(failure('noAnswer'))]), { kind: 'noAnswer' })
  assert.deepEqual(await readAll([1, Promise.resolve(2)]), [1, 2])
})

test('a newer action on the same thing leaves once the older call is over', async () => {
  const { engine, loads } = await ready()
  const [one, two, three, other] = [action(), action(), action(), action()]
  const first = watch(engine.run('clear', one.call, { touches: ['timetable'] }))
  const second = watch(engine.run('save', two.call, { touches: ['timetable'] }))
  const third = watch(engine.run('import', three.call, { touches: ['timetable'] }))
  engine.run('book', other.call, { touches: ['booking'] })
  assert.deepEqual([one, two, three, other].map((a) => a.tries.length), [1, 0, 0, 1])
  one.tries[0].ok(1)
  await flush()
  assert.deepEqual([two, three].map((a) => a.tries.length), [1, 0]) // in the order clicked
  two.tries[0].ok(2)
  await flush()
  three.tries[0].ok(3)
  other.tries[0].ok()
  await flush()
  loads.slice(1).forEach((load) => load.answer('Z'))
  await flush()
  assert.deepEqual([first.value, second.value, third.value], [1, 2, 3])
})

test('an action that waits is never sent once the engine has stopped, even if started again', async () => {
  for (const again of [false, true]) {
    const { engine, loads } = await ready()
    const [one, two] = [action(), action()]
    watch(engine.run('clear', one.call, { touches: ['t'] }))
    const waiting = watch(engine.run('save', two.call, { touches: ['t'] }))
    engine.stop()
    if (again) engine.start()
    one.tries[0].ok()
    await flush()
    loads.slice(1).forEach((load) => load.answer('B'))
    await flush()
    assert.equal(two.tries.length, 0)
    assert.equal(waiting.error.code, 'stopped')
  }
})

test('stopped and started again before the answer is lost: not sent again', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call))
  engine.stop()
  engine.start()
  tries[0].fail('noAnswer')
  await flush()
  loads.slice(1).forEach((load) => load.answer('B'))
  await flush()
  assert.equal(done.error.kind, 'noAnswer')
  assert.equal(tries.length, 1)
})

test('close, open, close: the third tap is not taken for the first, nor said done', async () => {
  const { engine, loads } = await ready()
  const [close, open] = [action(), action()]
  const first = watch(engine.run('close', close.call, { touches: ['day'] }))
  const double = watch(engine.run('close', close.call, { touches: ['day'] }))
  const second = watch(engine.run('open', open.call, { touches: ['day'] }))
  const third = watch(engine.run('close', close.call, { touches: ['day'] }))
  await flush()
  assert.equal(third.error.kind, 'busy')
  close.tries[0].ok('closed')
  await flush()
  open.tries[0].ok('opened')
  await flush()
  loads.slice(1).forEach((load) => load.answer('B'))
  await flush()
  assert.deepEqual([first.value, double.value, second.value], ['closed', 'closed', 'opened'])
  assert.deepEqual([close.tries.length, open.tries.length], [1, 1])
})

test('an answer that comes once the account is out, or the screen gone, is not given back', async () => {
  for (const [end, expected] of [
    [async ({ engine, loads }) => {
      engine.reload()
      loads.at(-1).fail('refused', 'not_counselor')
      await flush()
    }, { kind: 'noAnswer', code: 'no_answer' }],
    [async ({ engine, loads }) => {
      engine.reload()
      loads.at(-1).fail('signedOut', 'not_signed_in')
      await flush()
    }, { kind: 'signedOut', code: 'not_signed_in' }],
    [({ engine }) => engine.stop(), { kind: 'noAnswer', code: 'no_answer' }],
  ]) {
    for (const lostFirst of [false, true]) {
      const t = await ready()
      const { call, tries } = action()
      const done = watch(t.engine.run('accept', call))
      if (lostFirst) {
        tries[0].fail('noAnswer')
        await flush()
        t.loads.at(-1).answer('B')
        await flush()
      }
      await end(t)
      tries.at(-1).ok('Élève Test 1')
      await flush()
      assert.equal(done.value, undefined)
      assert.deepEqual({ kind: done.error.kind, code: done.error.code }, expected)
    }
  }
})

test('before the first answer, run() sends nothing', async () => {
  const { engine } = setup()
  engine.start()
  const { call, tries } = action()
  await assert.rejects(engine.run('cancelDay', call), { code: 'not_ready' })
  assert.equal(tries.length, 0)
})
