// Loading, refreshing, races and the server's clock, shared by the two live
// stores (docs/foundation.md 2). No React here: see useLiveData.js.
//
//   load({ full, key, previous }) -> { data, offset }
//
// `full` asks for everything (also what rarely changes), `previous` is the last
// data kept, `offset` is the server's clock (null: keep the last one). Errors
// are read by their `kind` only: 'refused' | 'signedOut' | 'noAnswer'.

import { beirutNow } from '../lib/serverClock.js'

const browserEnv = {
  now: () => Date.now(),
  setInterval: (callback, ms) => globalThis.setInterval(callback, ms),
  clearInterval: (id) => globalThis.clearInterval(id),
  isVisible: () => document.visibilityState === 'visible',
  onVisible(callback) {
    const onChange = () => document.visibilityState === 'visible' && callback()
    document.addEventListener('visibilitychange', onChange)
    return () => document.removeEventListener('visibilitychange', onChange)
  },
}

export function createLiveData({ load, refreshMs = 60000, tickMs = 15000, env = browserEnv }) {
  let status = 'loading'
  let stale = false
  let data = null
  let offset = 0
  let key
  let started = false
  let timers = []
  let unwatch = null

  // What decides whether a load's answer is still worth keeping.
  let sent = 0 // number of the last load that left
  let kept = 0 // number of the last answer kept
  let generation = 0 // goes up at stop and at sign-out
  let calling = 0 // actions whose call is in flight
  let called = 0 // actions whose call has ended
  // The first load that satisfies the last « full » asked, until its answer (or
  // a later full one) is kept; null when none is owed. So a full load that is
  // dropped or fails leaves the next one full.
  let fullFrom = null

  const pending = new Map() // action name -> its promise
  const listeners = new Set()
  let snapshot = { status, stale, data, now: beirutNow(offset, env.now()), busy: {} }

  // Writes what changed into a new snapshot. Silent while stopped: start()
  // calls it again, so nothing is lost.
  function publish() {
    if (!started) return
    let now = beirutNow(offset, env.now())
    if (now.date === snapshot.now.date && now.time === snapshot.now.time) now = snapshot.now
    let { busy } = snapshot
    const names = [...pending.keys()]
    if (names.length !== Object.keys(busy).length || names.some((name) => !busy[name])) {
      busy = Object.fromEntries(names.map((name) => [name, true]))
    }
    const next = { status, stale, data, now, busy }
    if (Object.keys(next).every((field) => next[field] === snapshot[field])) return
    snapshot = next
    listeners.forEach((listener) => listener())
  }

  function stopTimers() {
    timers.forEach((id) => env.clearInterval(id))
    timers = []
    unwatch?.()
    unwatch = null
  }

  // For good: signing in again makes a new engine.
  function signOut() {
    generation += 1
    status = 'signedOut'
    stale = false
    data = null
    stopTimers()
    publish()
  }

  const askFull = () => (fullFrom = sent + 1)

  // May this answer still be written? Not if the engine stopped or signed out
  // since it left, if a newer one was kept, if an action was running or ended
  // meanwhile (it may show the time before the click), or if the key changed.
  const isOutdated = (ticket) =>
    ticket.generation !== generation ||
    ticket.number <= kept ||
    calling > 0 ||
    ticket.called !== called ||
    ticket.key !== key

  // One load. Never rejects. `ok` with `data` says the server answered and the
  // engine is still the one that asked, even if the answer was not written.
  async function loadOnce() {
    if (!started || status === 'signedOut') return { ok: false }
    const ticket = { number: (sent += 1), generation, called, key, full: fullFrom !== null }
    let answer
    try {
      const result = await load({ full: ticket.full, key, previous: data })
      answer = { data: result.data, offset: result.offset }
    } catch (error) {
      if (!isOutdated(ticket)) {
        if (error?.kind === 'signedOut') signOut()
        else if (status === 'ready') stale = true
        else status = 'error'
        publish()
      }
      return { ok: false }
    }
    const ok = ticket.generation === generation
    if (!isOutdated(ticket)) {
      kept = ticket.number
      if (ticket.full && ticket.number >= fullFrom) fullFrom = null
      status = 'ready'
      stale = false
      data = answer.data
      if (Number.isFinite(answer.offset)) offset = answer.offset
      publish()
    }
    return { ok, data: answer.data }
  }

  // One try of an action, then the reload that shows what it did.
  async function attempt(call, full) {
    const result = {}
    calling += 1
    try {
      result.answer = await call()
      result.ok = true
    } catch (error) {
      result.error = error
    } finally {
      calling -= 1
      called += 1
    }
    if (result.error?.kind === 'signedOut') signOut()
    if (full) askFull()
    result.reload = await loadOnce()
    return result
  }

  async function act(call, again, full) {
    let result = await attempt(call, full)
    if (result.ok) return result.answer
    // Only a lost answer is ever sent again, and only once we could look.
    if (result.error?.kind !== 'noAnswer' || !result.reload.ok) throw result.error
    // What was clicked no longer looks as before: the first try worked, or
    // someone else changed it.
    if (!again(result.reload.data)) return undefined
    result = await attempt(call, full)
    if (result.ok) return result.answer
    throw result.error
  }

  return {
    subscribe(listener) {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },

    getSnapshot: () => snapshot,

    start() {
      if (started) return
      started = true
      publish()
      if (status === 'signedOut') return
      timers = [
        env.setInterval(() => {
          // A load sent during an action would only be dropped.
          if (env.isVisible() && pending.size === 0) loadOnce()
        }, refreshMs),
        env.setInterval(publish, tickMs),
      ]
      unwatch = env.onVisible(() => {
        publish()
        askFull()
        loadOnce()
      })
      askFull()
      loadOnce()
    },

    stop() {
      if (!started) return
      started = false
      generation += 1
      stopTimers()
    },

    async reload({ full = false } = {}) {
      if (full) askFull()
      await loadOnce()
    },

    // What the loads are for (the week on screen): changing it loads again.
    setKey(next) {
      if (next === key) return
      key = next
      loadOnce()
    },

    // Sends `call`, reloads, and settles like the server. While `name` runs,
    // the same name gets the same promise: a double tap sends once.
    run(name, call, { again = () => true, full = false } = {}) {
      if (pending.has(name)) return pending.get(name)
      const promise = act(call, again, full).finally(() => {
        pending.delete(name)
        publish()
      })
      pending.set(name, promise)
      publish()
      return promise
    },
  }
}
