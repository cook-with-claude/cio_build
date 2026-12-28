// The student's live store: the demo store's names, answered by the server
// (docs/foundation.md 2). Loading, races and the clock are liveData.js's; the
// conversion is studentState.js's.

import { useState } from 'react'
import { ApiError } from '../lib/api.js'
import { addDays } from '../lib/dates.js'
import { isLocked } from '../lib/rules.js'
import { beirutNow, clockOffset } from '../lib/serverClock.js'
import { createLiveData, readAll } from './liveData.js'
import { readsDisagree, settleBookings, studentBooking, studentState, timetableText, toServerWeeks } from './studentState.js'
import { ACTIVE_BOOKING_STATUSES } from './selectors.js'
import { useLiveData } from './useLiveData.js'

// Days off are asked from a while back (past appointments) to the end of the
// coming year; the server gives 401 days at most.
const DAYS_OFF_BEFORE = 60
const DAYS_OFF_AFTER = 340

// Which of their appointments are past the cutoff at `now`: a confirmed one too,
// since its cancellation then asks for a reason.
const lockedAt = ({ bookings, settings, closedDays }, now) =>
  bookings.filter((b) => ACTIVE_BOOKING_STATUSES.includes(b.status) && isLocked(b.date, now, settings, closedDays)).map((b) => b.id).join()

// One store belongs to one account: `account` (the signed-in user's id, which is
// also profiles.id) or, when not given, the first profile it reads.
export function createStudentStore(api, { account, env, newId = () => crypto.randomUUID() } = {}) {
  let owner = account ?? null
  const clock = () => (env ? env.now() : Date.now())

  // The times, with the server's clock measured around this request alone.
  async function askTimes() {
    const sentAt = clock()
    const bookable = await api.bookableSlots()
    return { bookable, offset: clockOffset(bookable.now, sentAt, clock()) }
  }

  // Read with every load: the same `api` may have changed hands meanwhile, and
  // nothing of one student may be shown with another's.
  async function askProfile() {
    const profile = await api.myProfile()
    if (!profile) throw new ApiError('refused', 'no_profile')
    owner ??= profile.id
    if (profile.id !== owner) throw new ApiError('signedOut', 'not_signed_in')
    return profile
  }

  // No row to read: this account has no profile.
  async function askSettings() {
    const settings = await api.settings()
    if (!settings) throw new ApiError('refused', 'no_profile')
    return settings
  }

  // Around the server's date: the phone's may be years away.
  async function askDaysOff(bookable) {
    const today = bookable.now.slice(0, 10)
    const from = addDays(today, -DAYS_OFF_BEFORE)
    const to = addDays(today, DAYS_OFF_AFTER)
    return { from, to, list: await api.daysOff(from, to) }
  }

  // `data`: the state, when it was made, and in `kept` what only a full load asks for.
  async function load({ full, previous }) {
    let startedAt = clock()
    const asked = askTimes()
    let [profile, settings, times, bookings, kept] = await readAll([
      askProfile(),
      askSettings(),
      asked,
      api.myBookings(),
      full
        ? readAll([asked.then(({ bookable }) => askDaysOff(bookable)), api.myTimetable()]).then(
            ([daysOff, timetable]) => ({ daysOff, timetable }),
          )
        : previous.kept,
    ])
    // A cutoff passed while the answers were on their way: she may have moved the
    // hour just before it, after the settings were read.
    const crossed = () => {
      const raw = { ...kept, profile, settings, bookable: times.bookable, bookings }
      const before = beirutNow(times.offset, startedAt)
      const then = studentState(raw, before)
      return lockedAt(then, beirutNow(times.offset, clock())) !== lockedAt(then, before)
    }
    // She moved the hour since the last load: were the times read before or after?
    const hourMoved = previous && previous.state.settings.cutoffTime !== settings.cutoff_time.slice(0, 5)
    let again = hourMoved || readsDisagree({ settings, bookable: times.bookable, bookings }) || crossed()
    // Once for a disagreement, and once more if the cutoff passed during that read.
    for (let left = 2; again && left > 0; left -= 1) {
      startedAt = clock()
      ;[profile, settings, times, bookings] = await readAll([askProfile(), askSettings(), askTimes(), api.myBookings()])
      again = crossed()
    }
    const raw = { ...kept, profile, settings, bookable: times.bookable, bookings }
    const at = beirutNow(times.offset, clock())
    return { data: { state: studentState(raw, at), at, kept }, offset: times.offset }
  }

  const live = createLiveData({ load, env })

  // When the clock passes an appointment's cutoff, the screen follows at once (a
  // request reads accepted, marked `stale`); the server is asked right away, in
  // case she has just refused it or moved the hour.
  let asked = null
  live.subscribe(() => {
    const { data, now } = live.getSnapshot()
    if (!data || data === asked || lockedAt(data.state, now) === lockedAt(data.state, data.at)) return
    asked = data
    live.reload()
  })

  // « Seulement les créneaux compatibles »: in memory only, laid over the
  // loaded state.
  let onlyCompatible = false
  const listeners = new Set()
  let from = []
  let snapshot
  // The loaded state (`source`) as it reads now: with the switch, and with the
  // requests settled if the clock has passed their cutoff since the load. Always
  // worked out from what was loaded: a phone's clock set back takes it back too.
  let view = {}
  const statuses = ({ bookings }) => bookings.map((b) => `${b.status} ${b.longStatus}`).join()

  function stateNow(source, now) {
    if (source !== view.source || onlyCompatible !== view.onlyCompatible) {
      const { timetable } = source
      const state = timetable ? { ...source, timetable: { ...timetable, onlyCompatible } } : source
      view = { source, onlyCompatible, loaded: state, state }
    }
    const next = settleBookings(view.loaded, now)
    if (statuses(next) !== statuses(view.state)) view.state = next
    return view.state
  }

  function getSnapshot() {
    const inner = live.getSnapshot()
    if (inner === from[0] && onlyCompatible === from[1]) return snapshot
    from = [inner, onlyCompatible]
    const { data, status, stale, now, busy } = inner
    if (!data) view = {} // nothing of the student stays behind
    if (data) {
      const state = stateNow(data.state, now)
      // Settled by this clock alone: not sure until the server has said so.
      snapshot = { ...state, status, stale: stale || state !== view.loaded, now, busy }
    } else snapshot = { status, now }
    return snapshot
  }

  const engine = {
    ...live,
    getSnapshot,
    subscribe(listener) {
      listeners.add(listener)
      const unsubscribe = live.subscribe(listener)
      return () => {
        listeners.delete(listener)
        unsubscribe()
      }
    },
  }

  function setOnlyCompatible(value) {
    if (onlyCompatible === Boolean(value)) return
    onlyCompatible = Boolean(value)
    listeners.forEach((listener) => listener())
  }

  // Saving and deleting touch the same thing, so a lost tap is never sent again
  // after a newer one. `isDone(data)`: the reloaded timetable is what was asked.
  function tapTimetable(name, call, isDone, what) {
    const before = timetableText(live.requireData().kept.timetable)
    const check = (data) => {
      if (isDone(data)) return 'done'
      return timetableText(data.kept.timetable) === before ? 'before' : 'changed'
    }
    return live.run(name, call, { check, full: true, touches: ['timetable'], what })
  }

  // All async: an action that can't be sent rejects, it never throws. Booking
  // and cancelling are safe to send again as they are.
  const actions = {
    // One id per click, the same if the click is sent again.
    // The second argument is the demo's student: here, whoever is signed in.
    async bookSlot(slotId, _, { topic, topicOther = null, longReason = null, longReasonOther = null }) {
      const studentId = live.requireData().state.students[0].id
      const click = { slotId, topic, topicOther, longReason, longReasonOther, requestId: newId() }
      const answer = await live.run(`bookSlot:${slotId}`, () => api.book(click), {
        touches: ['booking'],
        what: JSON.stringify([topic, topicOther, longReason, longReasonOther]),
      })
      return studentBooking(answer, studentId, [slotId])
    },
    // `at` is the demo's clock: the server has its own.
    async cancelBooking(bookingId, at, reason) {
      const studentId = live.requireData().state.students[0].id
      const answer = await live.run(`cancelBooking:${bookingId}`, () => api.cancelMine(bookingId, reason), {
        touches: ['booking'],
        what: reason,
      })
      return studentBooking(answer, studentId)
    },
    async setTimetable(days) {
      const weeks = toServerWeeks(days)
      const requestId = newId()
      const sent = JSON.stringify(weeks)
      // The state's timetable: a row of another school year isn't what was saved.
      await tapTimetable(
        'setTimetable',
        () => api.saveTimetable(weeks, requestId),
        ({ state }) => state.timetable !== null && JSON.stringify(toServerWeeks(state.timetable.days)) === sent,
        sent,
      )
    },
    async clearTimetable() {
      const requestId = newId()
      await tapTimetable('clearTimetable', () => api.deleteTimetable(requestId), ({ kept }) => !kept.timetable)
      setOnlyCompatible(false) // as in the demo: the switch goes with the timetable
    },
    setOnlyCompatible,
    async chooseClass(name) {
      live.requireData()
      await live.run(`chooseClass:${name}`, () => api.chooseClass(name), { full: true, touches: ['class'] })
    },
    reload: () => live.reload({ full: true }),
  }

  return { engine, actions }
}

// One store per `api` and `account` (the signed-in user's id) for as long as the
// screen is mounted (state, not useMemo, which React may forget). Mounting again
// starts empty: nothing of a student is kept outside the screen.
export function useStudentStore(api, account) {
  if (!account) throw new Error('useStudentStore needs the account that is signed in')
  const create = () => ({ api, account, store: createStudentStore(api, { account }) })
  const [held, setHeld] = useState(create)
  let current = held
  if (held.api !== api || held.account !== account) {
    current = create() // used at once: the other account's state is never returned
    setHeld(current)
  }
  const state = useLiveData(current.store.engine)
  return [state, current.store.actions]
}
