// Loading, refreshing, races and the server's clock, shared by the two live
// stores (docs/foundation.md 2). No React here: see useLiveData.js.
//
//   load({ full, key, previous }) -> { data, offset }
//
// `full` asks for everything (also what rarely changes), `previous` is the last
// data kept, `offset` is the server's clock (null: keep the last one).
//
// One engine belongs to one account. `status` ends for good at 'signedOut' or
// 'noAccess' (the account lost its role): the data is dropped, nothing more is
// loaded or sent, and the app makes a new engine.

import { ApiError } from '../lib/api.js'
import { saysNothingChanged } from '../lib/errorMessages.js'
import { beirutNow } from '../lib/serverClock.js'

// Refusals that are about the account, not about what was asked.
const ACCESS_LOST = ['not_counselor', 'not_a_student', 'no_profile', 'not_school_account']
const isAccountOut = (error) => error?.kind === 'signedOut' || ACCESS_LOST.includes(error?.code)

// Promise.all for a load's reads, except that an account that is out always
// wins, at once: a read lost on the network must not hide it, or a student's
// details would stay on screen as merely out of date.
export function readAll(reads) {
  return new Promise((resolve, reject) => {
    const asked = reads.map((read) => Promise.resolve(read))
    asked.forEach((read) => read.catch((error) => isAccountOut(error) && reject(error)))
    Promise.allSettled(asked).then((results) => {
      const failed = results.find((r) => r.status === 'rejected')
      if (failed) reject(failed.reason)
      else resolve(results.map((r) => r.value))
    })
  })
}

// `touches` are paths: a day holds its cells ('grid/2027-01-11/2027-01-13' and
// 'grid/2027-01-11/2027-01-13/08:40').
const overlap = (a, b) => a === b || a.startsWith(`${b}/`) || b.startsWith(`${a}/`)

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

  const pending = new Map() // action name -> { what, yieldsTo, sending, promise }
  let clicks = 0 // number of the last action sent
  const touched = new Map() // path -> number of the last action that touched it
  let over = null // the error every action gets once the engine has ended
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

  // Ends the engine if this error says the account is out. True if it did.
  function endedBy(error) {
    if (!isAccountOut(error)) return false
    if (over) return true // the first end stays
    generation += 1
    over = error
    status = error.kind === 'signedOut' ? 'signedOut' : 'noAccess'
    stale = false
    data = null
    stopTimers()
    publish()
    return true
  }

  // Why nothing may be sent now, or null.
  const refusal = () => over ?? (started ? null : new ApiError('refused', 'stopped'))

  const askFull = () => (fullFrom = sent + 1)

  // Has a newer action than this click touched one of these paths?
  const isOvertaken = (click, paths) =>
    [...touched].some(([path, n]) => n > click && paths.some((mine) => overlap(mine, path)))

  // A server's answer, on its way back to the screen: it holds a student's
  // details, so it goes no further than the data does. The action was done, so
  // it is never said to be refused, even by the loss of the account's role.
  function release(answer) {
    if (over?.kind === 'signedOut') throw over
    if (over || !started) throw new ApiError('noAnswer', 'no_answer')
    return answer
  }

  // May this answer still be written? Not if the engine stopped or signed out
  // since it left, if a newer one was kept, if an action was running or ended
  // meanwhile (it may show the time before the click), or if the key changed.
  const isOutdated = (ticket) =>
    ticket.generation !== generation ||
    ticket.number <= kept ||
    calling > 0 ||
    ticket.called !== called ||
    ticket.key !== key

  // One load. Never rejects. `ok`: the server answered, and the engine is still
  // the one that asked. `current`: `data` is this answer or a newer one, so it
  // may be used to decide something; an answer that was dropped may not.
  async function loadOnce() {
    if (refusal()) return { ok: false, current: false }
    const ticket = { number: (sent += 1), generation, called, key, full: fullFrom !== null }
    let answer
    try {
      const result = await load({ full: ticket.full, key, previous: data })
      answer = { data: result.data, offset: result.offset }
    } catch (error) {
      // Being out counts even if this load is outdated, or from before a stop:
      // which of two loads the server judged last can't be known, and nothing of
      // a student may stay on screen.
      if (!endedBy(error) && !isOutdated(ticket)) {
        if (status === 'ready') stale = true
        else status = 'error'
        publish()
      }
      return { ok: false, current: false }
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
    return { ok, current: ok && kept >= ticket.number }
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
    if (result.error) endedBy(result.error)
    if (full) askFull()
    result.reload = await loadOnce()
    return result
  }

  // Only a lost answer is ever sent again, once at most, and only when a read
  // made after it shows that sending again is right.
  //
  // `entry.sending` is there while its call waits or runs. A call that conflicts
  // with older ones waits for them, so that a slow « Supprimer » can't land after
  // a newer save. (Only the server could refuse one that lands after its timeout.)
  async function act(call, { check, full, yieldsTo }, click, entry, older) {
    const born = generation
    const send = async () => {
      let sent
      entry.sending = new Promise((resolve) => (sent = resolve))
      try {
        if (older.length > 0) {
          await Promise.all(older)
          if (refusal() || born !== generation) throw refusal() ?? new ApiError('refused', 'stopped')
        }
        return await call()
      } finally {
        entry.sending = null
        sent()
      }
    }
    const first = await attempt(send, full)
    if (first.ok) return release(first.answer)
    if (first.error?.kind !== 'noAnswer') throw first.error

    // Another action may have made the reload useless: look again.
    let { reload } = first
    for (let more = 2; more > 0 && reload.ok && !reload.current; more -= 1) reload = await loadOnce()
    if (!reload.current || refusal() || born !== generation) throw first.error

    let verdict = 'unknown'
    try {
      verdict = check(data)
    } catch {
      // A check that breaks can't tell: the lost answer is what counts.
    }
    if (verdict === 'done') return undefined
    if (verdict === 'changed' || (verdict === 'before' && isOvertaken(click, yieldsTo))) {
      throw new ApiError('changed', 'changed_meanwhile')
    }
    if (verdict !== 'before') throw first.error

    older = []
    const second = await attempt(send, full)
    if (second.ok) return release(second.answer)
    // The first try may have worked: never let the second one's refusal say
    // that nothing was changed.
    const { error } = second
    throw error?.kind !== 'signedOut' && saysNothingChanged(error?.code) ? first.error : error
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
      if (over) return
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

    // The data an action starts from. Throws when nothing may be sent.
    requireData() {
      const no = refusal() ?? (data === null ? new ApiError('refused', 'not_ready') : null)
      if (no) throw no
      return data
    },

    // Sends `call`, reloads, and settles like the server. While `name` runs,
    // the same name gets the same promise: a double tap sends once. `what` is
    // its content, where it can differ: another content isn't sent, and must not
    // look saved, so it is thrown as kind 'busy'. The same goes for a tap that
    // comes after a newer, opposite one (close, open, close).
    //
    // When the answer is lost, `check(data)` reads the reloaded data:
    //   'done'    what was asked is there: a success, without the server's answer
    //   'before'  it still looks as it did at the click: sent once more
    //   'changed' neither: thrown as kind 'changed'
    //   'unknown' it can't be told: the lost answer is thrown
    // `touches`: the paths this action changes. It isn't sent again once a newer
    // action has touched one of `yieldsTo` (its own paths unless said), and that
    // newer action leaves once this one's call is over.
    run(name, call, { check = () => 'before', full = false, touches = [name], yieldsTo = touches, what } = {}) {
      const no = refusal() ?? (data === null ? new ApiError('refused', 'not_ready') : null)
      if (no) return Promise.reject(no)
      const running = pending.get(name)
      if (running) {
        const isSameTap = running.what === what && !isOvertaken(running.click, running.yieldsTo)
        return isSameTap ? running.promise : Promise.reject(new ApiError('busy', 'busy'))
      }
      const older = [...pending.values()]
        .filter((e) => e.sending && e.yieldsTo.some((theirs) => touches.some((path) => overlap(theirs, path))))
        .map((e) => e.sending)
      const click = (clicks += 1)
      touches.forEach((path) => touched.set(path, click))
      const entry = { what, yieldsTo, click, sending: null }
      entry.promise = act(call, { check, full, yieldsTo }, click, entry, older).finally(() => {
        pending.delete(name)
        publish()
      })
      pending.set(name, entry)
      publish()
      return entry.promise
    },
  }
}
