// The student's live store: the demo store's names, answered by the server
// (docs/foundation.md 2). Loading, races and the clock are liveData.js's; the
// conversion is studentState.js's.

import { useState } from 'react'
import { ApiError } from '../lib/api.js'
import { addDays } from '../lib/dates.js'
import { beirutNow, clockOffset } from '../lib/serverClock.js'
import { createLiveData } from './liveData.js'
import { readsDisagree, studentBooking, studentState, toServerWeeks } from './studentState.js'
import { useLiveData } from './useLiveData.js'

// Days off are asked from a while back (past appointments) to the end of the
// coming year; the server gives 401 days at most.
const DAYS_OFF_BEFORE = 60
const DAYS_OFF_AFTER = 340

export function createStudentStore(api, { env, newId = () => crypto.randomUUID() } = {}) {
  const clock = () => (env ? env.now() : Date.now())

  // The times, with the server's clock measured around this request alone.
  async function askTimes() {
    const sentAt = clock()
    const bookable = await api.bookableSlots()
    return { bookable, offset: clockOffset(bookable.now, sentAt, clock()) }
  }

  // `data`: the state, and in `kept` what only a full load asks for.
  async function load({ full, previous }) {
    const today = live.getSnapshot().now.date
    const from = addDays(today, -DAYS_OFF_BEFORE)
    const to = addDays(today, DAYS_OFF_AFTER)
    let [settings, times, bookings, kept] = await Promise.all([
      api.settings(),
      askTimes(),
      api.myBookings(),
      full
        ? Promise.all([api.myProfile(), api.daysOff(from, to), api.myTimetable()]).then(([profile, list, timetable]) => ({
            profile,
            daysOff: { from, to, list },
            timetable,
          }))
        : previous.kept,
    ])
    // No row to read: this account has no profile.
    if (!settings || !kept.profile) throw new ApiError('refused', 'no_profile')

    if (readsDisagree({ bookable: times.bookable, bookings })) {
      ;[times, bookings] = await Promise.all([askTimes(), api.myBookings()])
    }
    const raw = { ...kept, settings, bookable: times.bookable, bookings }
    const state = studentState(raw, beirutNow(times.offset, clock()))
    return { data: { state, kept }, offset: times.offset }
  }

  const live = createLiveData({ load, env })

  // « Seulement les créneaux compatibles »: in memory only, laid over the
  // loaded state.
  let onlyCompatible = false
  const listeners = new Set()
  let from = []
  let snapshot

  function getSnapshot() {
    const inner = live.getSnapshot()
    if (inner === from[0] && onlyCompatible === from[1]) return snapshot
    from = [inner, onlyCompatible]
    const { data, status, stale, now, busy } = inner
    if (!data) snapshot = { status, now }
    else {
      const { timetable } = data.state
      snapshot = { ...data.state, timetable: timetable && { ...timetable, onlyCompatible }, status, stale, now, busy }
    }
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

  const me = () => live.getSnapshot().data?.state.students[0].id

  // A tap on the timetable is sent again only if the row still reads as it did
  // before the tap, and both outcomes need a full reload.
  function tapTimetable(name, call) {
    const read = (data) => JSON.stringify(data?.kept.timetable)
    const before = read(live.getSnapshot().data)
    return live.run(name, call, { full: true, again: (data) => read(data) === before })
  }

  const actions = {
    // One id per click, the same if the click is sent again.
    async bookSlot(slotId, studentId, { topic, topicOther = null, longReason = null, longReasonOther = null }) {
      const click = { slotId, topic, topicOther, longReason, longReasonOther, requestId: newId() }
      const answer = await live.run(`bookSlot:${slotId}`, () => api.book(click))
      return studentBooking(answer, studentId, [slotId])
    },
    // `at` is the demo's clock: the server has its own.
    async cancelBooking(bookingId, at, reason) {
      const studentId = me()
      const answer = await live.run(`cancelBooking:${bookingId}`, () => api.cancelMine(bookingId, reason))
      return studentBooking(answer, studentId)
    },
    async setTimetable(days) {
      const weeks = toServerWeeks(days)
      const requestId = newId()
      await tapTimetable('setTimetable', () => api.saveTimetable(weeks, requestId))
    },
    async clearTimetable() {
      const requestId = newId()
      await tapTimetable('clearTimetable', () => api.deleteTimetable(requestId))
      setOnlyCompatible(false) // as in the demo: the switch goes with the timetable
    },
    setOnlyCompatible,
    async chooseClass(name) {
      await live.run(`chooseClass:${name}`, () => api.chooseClass(name), { full: true })
    },
    reload: () => live.reload({ full: true }),
  }

  return { engine, actions }
}

// One store per `api` for as long as the screen is mounted (state, not useMemo,
// which React may forget). Mounting again starts empty: nothing of a student is
// kept outside the screen.
export function useStudentStore(api) {
  const [held, setHeld] = useState(() => ({ api, store: createStudentStore(api) }))
  if (held.api !== api) setHeld({ api, store: createStudentStore(api) })
  const state = useLiveData(held.store.engine)
  return [state, held.store.actions]
}
