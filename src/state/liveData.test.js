import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createLiveData } from './liveData.js'

// Monday 2027-01-11, 10:00:00 in Beirut.
const TEN = Date.UTC(2027, 0, 11, 8, 0, 0)

// Lets every pending promise reaction run.
const flush = () => new Promise(setImmediate)

const failure = (kind) => Object.assign(new Error(kind ?? 'unexpected'), kind && { kind })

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
      fail: (kind = 'noAnswer') => d.reject(failure(kind)),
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
    tries.push({ ok: d.resolve, fail: (kind) => d.reject(failure(kind)) })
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

test('lost answer, nothing changed: sent once more, after the reload', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const seen = []
  const done = watch(engine.run('book', call, { again: (data) => seen.push(data) > 0 }))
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

test('lost answer, something changed: not sent again, resolves with nothing', async () => {
  const { engine, loads } = await ready()
  const { call, tries } = action()
  const done = watch(engine.run('book', call, { again: () => false }))
  tries[0].fail('noAnswer')
  await flush()
  loads[1].answer('B')
  await flush()
  assert.deepEqual(done, { done: true, value: undefined })
  assert.equal(tries.length, 1)
})

for (const kind of ['refused', 'noAnswer']) {
  test(`the second try is final: ${kind} is thrown after its reload`, async () => {
    const { engine, loads } = await ready()
    const { call, tries } = action()
    const done = watch(engine.run('book', call)) // no `again`: yes
    tries[0].fail('noAnswer')
    await flush()
    loads[1].answer('B')
    await flush()
    tries[1].fail(kind)
    await flush()
    assert.equal(done.done, false)
    loads[2].answer('C')
    await flush()
    assert.equal(done.error.kind, kind)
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

test('lost answer during another action: again sees the reload, even if not kept', async () => {
  const { engine, loads } = await ready()
  const one = action()
  const two = action()
  const seen = []
  engine.run('book', one.call, { again: (data) => seen.push(data) && false })
  engine.run('cancel', two.call)
  one.tries[0].fail('noAnswer')
  await flush()
  loads[1].answer('fresh')
  await flush()
  assert.deepEqual(seen, ['fresh'])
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
