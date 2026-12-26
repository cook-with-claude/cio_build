// Her screens' live store: what useDemoStore() is for the demo, on the server
// (docs/counselor-screens.md 1 and 5). Nothing is shown as done before the
// server says so.

import { useEffect, useMemo, useState } from 'react'
import { ApiError } from '@/lib/api'
import { addDays } from '@/lib/dates'
import { slotMinutesOn } from '@/lib/rules'
import { counselorBooking, counselorState } from './counselorState'
import { createLiveData } from './liveData'
import { ACTIVE_BOOKING_STATUSES, activeBookingForSlot, slotsInCell } from './selectors'
import { useLiveData } from './useLiveData'

// Days off asked around today, as for the student.
const DAYS_OFF_BEFORE = 60
const DAYS_OFF_AFTER = 340

// What she sees of these slots and of this date's appointments.
const looks = (data, slots, date) =>
  JSON.stringify([
    slots
      .map((s) => [s.start, s.end, s.kind, activeBookingForSlot(data.bookings, s.id)?.id ?? null])
      .sort(),
    data.bookings
      .filter((b) => b.date === date && ACTIVE_BOOKING_STATUSES.includes(b.status))
      .map((b) => b.id)
      .sort(),
  ])
const dayLooks = (data, date) => looks(data, data.slots.filter((s) => s.date === date), date)
const cellLooks = (data, date, start, minutes) => {
  const slots = slotsInCell(data.slots, date, start, minutes)
  const ids = slots.map((s) => s.id)
  const bookings = data.bookings.filter((b) => b.slotIds.some((id) => ids.includes(id)))
  return looks({ bookings }, slots, date)
}

export function createCounselorStore(api, { env, newId = () => crypto.randomUUID(), weekStart }) {
  // The first day each load asked for.
  const firstDays = new WeakMap()

  // `key` is the Monday on screen.
  async function load({ full, key, previous }) {
    const today = engine.getSnapshot().now.date
    const weekBefore = addDays(key, -7)
    const from = weekBefore < today ? weekBefore : today
    const range = { from: addDays(today, -DAYS_OFF_BEFORE), to: addDays(today, DAYS_OFF_AFTER) }
    const [settings, slots, bookings, list] = await Promise.all([
      api.settings(),
      api.counselorSlots(from),
      api.counselorBookings(from),
      full ? api.daysOff(range.from, range.to) : null,
    ])
    if (!settings) throw new ApiError('refused', 'no_profile')
    const data = counselorState({ settings, slots, bookings, daysOff: full ? { ...range, list } : undefined })
    if (!full) data.daysOff = previous?.daysOff
    firstDays.set(data, from)
    return { data, offset: null } // no server clock for her yet
  }

  const engine = createLiveData({ load, env })
  engine.setKey(weekStart)

  const data = () => engine.getSnapshot().data

  // For what may be sent again only if it still looks as it did at the click.
  // A day that wasn't loaded again can't be checked: not sent.
  const unchanged = (date, read) => {
    const before = read(data())
    return (after) => date >= firstDays.get(after) && read(after) === before
  }
  const dayAction = (name, date, send) => {
    const id = newId()
    return engine.run(`${name}:${date}`, () => send(date, id), {
      again: unchanged(date, (d) => dayLooks(d, date)),
    })
  }

  // An action answered with a booking. undefined when it wasn't sent again.
  const onBooking = async (name, call, options) => {
    const answer = await engine.run(name, call, options)
    return answer && counselorBooking(answer, data()?.slots ?? [])
  }

  const actions = {
    // The tool's kind, or `none` when the cell already is that kind: decided
    // here, once, like the demo's reducer.
    toggleCell(date, start, kind) {
      const { slots, settings } = data()
      const minutes = slotMinutesOn(slots, date, settings)
      const inCell = slotsInCell(slots, date, start, minutes)
      const already = inCell.length > 0 && inCell.every((s) => s.kind === kind)
      const sent = { date, start, kind: already ? 'none' : kind, requestId: newId() }
      return engine.run(`toggleCell:${date}:${start}:${kind}`, () => api.setCell(sent), {
        again: unchanged(date, (d) => cellLooks(d, date, start, minutes)),
      })
    },
    openDay: (date) => dayAction('openDay', date, api.openDay),
    closeDay: (date) => dayAction('closeDay', date, api.closeDay),
    // Always sent again as it was: a student cancelling meanwhile changes the
    // day too, and must not make a lost cancellation look done. The server
    // ignores the second one if the first arrived.
    cancelDay(date) {
      const id = newId()
      return engine.run(`cancelDay:${date}`, () => api.cancelDay(date, id))
    },

    // -> { batchId, count }: the server's count, and the id to undo it with.
    copyPreviousWeek(weekStart) {
      const batchId = newId()
      return engine.run(`copyPreviousWeek:${weekStart}`, async () => ({
        batchId,
        count: await api.copyWeek(weekStart, batchId),
      }))
    },
    undoCopy: (batchId) => engine.run(`undoCopy:${batchId}`, () => api.undoCopy(batchId)),

    // `changes` holds only what she changed.
    updateSettings(changes) {
      const sent = { ...changes, requestId: newId() }
      const before = data().settings
      return engine.run(`updateSettings:${JSON.stringify(changes)}`, () => api.updateSettings(sent), {
        again: ({ settings }) => Object.keys(changes).every((name) => settings[name] === before[name]),
      })
    },

    acceptRequest: (id) => onBooking(`acceptRequest:${id}`, () => api.answer(id, 'accept')),
    acceptLongRequest: (id) => onBooking(`acceptLongRequest:${id}`, () => api.answer(id, 'accept_long')),
    // Sent again only while the request, or its longer time, still waits: on a
    // confirmed booking a second « Refuser » would be `already_answered`.
    refuseRequest: (id) =>
      onBooking(`refuseRequest:${id}`, () => api.answer(id, 'refuse'), {
        again: ({ bookings }) =>
          bookings.some((b) => b.id === id && (b.status === 'pending' || b.longStatus === 'requested')),
      }),
    counselorCancel: (id, closeSlot) =>
      onBooking(`counselorCancel:${id}`, () => api.cancel(id, Boolean(closeSlot))),
    addMeeting({ date, start, name, topic }) {
      const sent = { date, start, name, topic, requestId: newId() }
      return onBooking(`addMeeting:${date}:${start}`, () => api.addMeeting(sent))
    },

    reload: () => engine.reload({ full: true }),
  }

  return { engine, actions, setWeek: (monday) => engine.setKey(monday) }
}

// -> [state, actions]. `weekStart` is the Monday on screen. Before the first
// answer, `state` has `status` and `now` only.
export function useCounselorStore(api, weekStart) {
  // One store per `api`, kept across renders.
  const make = () => ({ api, ...createCounselorStore(api, { weekStart }) })
  const [store, setStore] = useState(make)
  if (store.api !== api) setStore(make())

  const snapshot = useLiveData(store.engine)
  useEffect(() => store.setWeek(weekStart), [store, weekStart])

  const state = useMemo(() => {
    const { status, stale, data, now, busy } = snapshot
    return data ? { ...data, status, stale, now, busy } : { status, now }
  }, [snapshot])
  return [state, store.actions]
}
