// Her screens' live store: what useDemoStore() is for the demo, on the server
// (docs/counselor-screens.md 1 and 5). Nothing is shown as done before the
// server says so.

import { useEffect, useMemo, useState } from 'react'
import { ApiError } from '@/lib/api'
import { saysNothingChanged } from '@/lib/errorMessages'
import { addDays, startOfWeek } from '@/lib/dates'
import { BOOKING_WINDOWS, daySlotTimes, slotMinutesOn } from '@/lib/rules'
import { counselorBooking, counselorState } from './counselorState'
import { createLiveData, readAll } from './liveData'
import { freeOpenSlots, slotsInCell } from './selectors'
import { useLiveData } from './useLiveData'

// Days off asked around today, as for the student.
const DAYS_OFF_BEFORE = 60
const DAYS_OFF_AFTER = 340

// Her own slots, as text to compare: not the bookings, which students change.
const looks = (slots) => JSON.stringify(slots.map((s) => [s.start, s.end, s.kind]).sort())

// The paths of liveData.js: a week holds its days, a day its cells.
const weekPath = (monday) => `grid/${monday}`
const dayPath = (date) => `${weekPath(startOfWeek(date))}/${date}`
const cellPath = (date, start) => `${dayPath(date)}/${start}`
const bookingPath = (id) => `booking/${id}`
// The day of an appointment she cancelled or refused: its times (two for 50
// minutes) are given back or closed. Not the grid's paths: it stops an older change of those
// times, but not « Annuler la journée ».
const freedWeekPath = (monday) => `freed/${monday}`
const freedPath = (date) => `${freedWeekPath(startOfWeek(date))}/${date}`
// The other way round: the day whose times she opened, closed or copied. An older
// cancellation is never sent after such a change, whose times it would undo.
const changedWeekPath = (monday) => `changed/${monday}`
const changedPath = (date) => `${changedWeekPath(startOfWeek(date))}/${date}`
// The week a copy reads. An older change of it is over before the copy leaves, and
// isn't sent again after it: a time she closed must not be copied open. Nor is an
// older copy sent again after a newer change of the week it reads. Not for
// « Annuler la journée », which is always sent again.
const copiedWeekPath = (monday) => `copied/${monday}`
const copiedPath = (date) => `${copiedWeekPath(startOfWeek(date))}/${date}`

// What « Ouvrir toute la journée » makes of an empty time (open_day in the SQL):
// the first one of the morning is protected.
const openedKind = (start) => (start === BOOKING_WINDOWS[0].start ? 'protected' : 'open')

// Was « Refuser » done, once its answer is lost? `asked` is the booking as it
// was at the click: a request, or a confirmed one whose longer time waits.
function refusalCheck(asked, bookings) {
  const found = bookings.find((b) => b.id === asked.id)
  // Gone: refused, or cancelled by the student. Sent again, the server tells
  // which, and does nothing.
  if (!found) return 'before'
  if (asked.status === 'pending') {
    // Accepted meanwhile, « Refuser » would now refuse its longer time instead.
    return { refused: 'done', pending: 'before' }[found.status] ?? 'changed'
  }
  if (found.status !== 'confirmed') return 'changed' // cancelled: its longer time went with it
  return { dropped: 'done', requested: 'before' }[found.longStatus] ?? 'changed'
}

export function createCounselorStore(api, { env, newId = () => crypto.randomUUID(), weekStart }) {
  // The first day each load asked for.
  const firstDays = new WeakMap()

  // No row to read: this account has no profile. Said by the read itself, so
  // that another read lost on the network can't hide it.
  async function askSettings() {
    const settings = await api.settings()
    if (!settings) throw new ApiError('refused', 'no_profile')
    return settings
  }

  // `key` is the Monday on screen. Everything is asked every time, days off
  // included: a closure can be added or called off while the tab is open.
  async function load({ key }) {
    const today = engine.getSnapshot().now.date
    const weekBefore = addDays(key, -7)
    const from = weekBefore < today ? weekBefore : today
    const range = { from: addDays(today, -DAYS_OFF_BEFORE), to: addDays(today, DAYS_OFF_AFTER) }
    const [settings, slots, bookings, list] = await readAll([
      askSettings(),
      api.counselorSlots(from),
      api.counselorBookings(from),
      api.daysOff(range.from, range.to),
    ])
    const data = counselorState({ settings, slots, bookings, daysOff: { ...range, list } })
    firstDays.set(data, from)
    return { data, offset: null } // no server clock for her yet
  }

  const engine = createLiveData({ load, env })
  engine.setKey(weekStart)

  const isLoaded = (data, date) => date >= firstDays.get(data)

  // The check of a click on her grid: `isDone(data)` is what she asked,
  // `slotsOf(data)` what it changes. A day that wasn't loaded can't be told.
  function gridCheck(date, isDone, slotsOf) {
    const data = engine.requireData()
    // The length too: in an empty week, a new setting changes what a click opens.
    const read = (d) => `${slotMinutesOn(d.slots, date, d.settings)} ${looks(slotsOf(d))}`
    const before = isLoaded(data, date) ? read(data) : null
    return (after) => {
      if (!isLoaded(after, date)) return 'unknown'
      if (isDone(after)) return 'done'
      if (before === null) return 'unknown'
      return read(after) === before ? 'before' : 'changed'
    }
  }

  async function dayAction(name, date, send, isDone) {
    const check = gridCheck(date, isDone, (d) => d.slots.filter((s) => s.date === date))
    const id = newId()
    return engine.run(`${name}:${date}`, () => send(date, id), {
      check,
      touches: [dayPath(date), changedPath(date)],
      yieldsTo: [dayPath(date), freedPath(date), copiedPath(date)],
    })
  }

  // An action answered with a booking. undefined when the answer was lost but
  // the reload shows it was done.
  const onBooking = async (name, call, options) => {
    const answer = await engine.run(name, call, options)
    return answer && counselorBooking(answer, engine.getSnapshot().data?.slots ?? [])
  }

  // Meetings sent and not settled: day, time and details -> { requestId, lost }.
  // `lost`: its answer never came. The same details sent again keep their id, so a
  // meeting that did arrive isn't refused as « vient d'être réservé ». Holds names:
  // emptied with the data.
  const unanswered = new Map()
  engine.subscribe(() => {
    if (['signedOut', 'noAccess'].includes(engine.getSnapshot().status)) unanswered.clear()
  })

  // Copies made here: batch id -> the Monday it filled, which its undo changes too.
  const copiedInto = new Map()

  // Async, so that a store that has ended rejects and never throws.
  const actions = {
    // The tool's kind, or `none` when the cell already is that kind: decided
    // here, once, like the demo's reducer.
    async toggleCell(date, start, kind) {
      const { slots, settings } = engine.requireData()
      const minutes = slotMinutesOn(slots, date, settings)
      const inCell = slotsInCell(slots, date, start, minutes)
      const already = inCell.length > 0 && inCell.every((s) => s.kind === kind)
      const sent = { date, start, kind: already ? 'none' : kind, requestId: newId() }
      const kindNow = (d) => d.slots.find((s) => s.date === date && s.start === start)?.kind ?? 'none'
      const check = gridCheck(
        date,
        (d) => kindNow(d) === sent.kind,
        (d) => slotsInCell(d.slots, date, start, minutes),
      )
      return engine.run(`toggleCell:${date}:${start}:${kind}`, () => api.setCell(sent), {
        check,
        touches: [cellPath(date, start), changedPath(date)],
        yieldsTo: [cellPath(date, start), freedPath(date), copiedPath(date)],
      })
    },
    async openDay(date) {
      const cells = ({ slots, settings }) => {
        const minutes = slotMinutesOn(slots, date, settings)
        return daySlotTimes(minutes).map((start) => ({ start, inCell: slotsInCell(slots, date, start, minutes) }))
      }
      const filled = cells(engine.requireData()).filter((c) => c.inCell.length > 0).map((c) => c.start)
      // Every time that was empty is now as this button leaves it, not merely taken.
      const isDone = (after) =>
        cells(after).every(
          ({ start, inCell }) =>
            inCell.length > 0 && (filled.includes(start) || inCell.every((s) => s.kind === openedKind(start))),
        )
      return dayAction('openDay', date, api.openDay, isDone)
    },
    closeDay: (date) =>
      dayAction('closeDay', date, api.closeDay, (d) => freeOpenSlots(d, date).length === 0),
    // Always sent again as it was, an appointment made in between included
    // (Nadim, 2026-12-26), unless she has changed that day's grid since. The
    // server ignores the second one if the first arrived.
    async cancelDay(date) {
      const id = newId()
      return engine.run(`cancelDay:${date}`, () => api.cancelDay(date, id), { touches: [dayPath(date)] })
    },

    // -> { batchId, count }: the server's count, and the id to undo it with.
    async copyPreviousWeek(weekStart) {
      const batchId = newId()
      copiedInto.set(batchId, weekStart)
      const copy = async () => ({ batchId, count: await api.copyWeek(weekStart, batchId) })
      return engine.run(`copyPreviousWeek:${weekStart}`, copy, {
        touches: [weekPath(weekStart), changedWeekPath(weekStart), copiedWeekPath(addDays(weekStart, -7))],
        yieldsTo: [
          weekPath(weekStart), freedWeekPath(weekStart), copiedWeekPath(weekStart),
          changedWeekPath(addDays(weekStart, -7)),
        ],
      })
    },
    async undoCopy(batchId) {
      const monday = copiedInto.get(batchId)
      return engine.run(`undoCopy:${batchId}`, () => api.undoCopy(batchId), {
        ...(monday && {
          touches: [weekPath(monday), changedWeekPath(monday)],
          yieldsTo: [weekPath(monday), freedWeekPath(monday), copiedWeekPath(monday)],
        }),
      })
    },

    // `changes` holds only what she changed.
    async updateSettings(changes) {
      const before = engine.requireData().settings
      const sent = { ...changes, requestId: newId() }
      const names = Object.keys(changes)
      const readsAs = (settings, wanted) => names.every((name) => settings[name] === wanted[name])
      return engine.run(`updateSettings:${JSON.stringify(changes)}`, () => api.updateSettings(sent), {
        check({ settings }) {
          if (readsAs(settings, changes)) return 'done'
          return readsAs(settings, before) ? 'before' : 'changed'
        },
        touches: names.map((name) => `settings/${name}`),
      })
    },

    acceptRequest: (id) =>
      onBooking(`acceptRequest:${id}`, () => api.answer(id, 'accept'), { touches: [bookingPath(id)] }),
    acceptLongRequest: (id) =>
      onBooking(`acceptLongRequest:${id}`, () => api.answer(id, 'accept_long'), { touches: [bookingPath(id)] }),
    async refuseRequest(id) {
      const booking = engine.requireData().bookings.find((b) => b.id === id)
      const waits = booking?.status === 'pending' || booking?.longStatus === 'requested'
      return onBooking(`refuseRequest:${id}`, () => api.answer(id, 'refuse'), {
        check: (after) =>
          waits && isLoaded(after, booking.date) ? refusalCheck(booking, after.bookings) : 'unknown',
        touches: booking ? [bookingPath(id), freedPath(booking.date)] : [bookingPath(id)],
        yieldsTo: booking ? [bookingPath(id), changedPath(booking.date)] : [bookingPath(id)],
      })
    },
    async counselorCancel(id, closeSlot) {
      const booking = engine.requireData().bookings.find((b) => b.id === id)
      return onBooking(`counselorCancel:${id}`, () => api.cancel(id, Boolean(closeSlot)), {
        touches: booking ? [bookingPath(id), freedPath(booking.date)] : [bookingPath(id)],
        yieldsTo: booking
          ? [bookingPath(id), changedPath(booking.date), ...(closeSlot ? [copiedPath(booking.date)] : [])]
          : [bookingPath(id)],
        what: Boolean(closeSlot),
      })
    },

    // Touches a path of its own: a newer meeting never stops « Annuler la
    // journée » from being sent again, but a newer change of that time stops
    // the meeting.
    async addMeeting({ date, start, name, topic }) {
      const path = `meeting/${date}/${start}`
      const details = JSON.stringify([name, topic])
      const meeting = `${path} ${details}`
      const entry = unanswered.get(meeting) ?? { requestId: newId(), lost: false }
      const isRetry = entry.lost
      const call = async () => {
        unanswered.set(meeting, entry)
        const answer = await api.addMeeting({ date, start, name, topic, requestId: entry.requestId })
        if (answer?.status !== 'cancelled') return answer
        // It had arrived, and was cancelled since, maybe with the whole day. Never
        // recorded anew by itself: she is told, and her next click is a new meeting.
        unanswered.delete(meeting)
        throw new ApiError('changed', 'changed_meanwhile')
      }
      try {
        const booking = await onBooking(`addMeeting:${date}:${start}`, call, {
          touches: [path],
          yieldsTo: [path, cellPath(date, start)],
          what: details,
        })
        unanswered.delete(meeting)
        return booking
      } catch (error) {
        if (error?.kind !== 'refused') {
          if (error?.kind !== 'busy') entry.lost = true
          throw error
        }
        // A refusal that says nothing about the meeting (too many requests, for
        // one) leaves an earlier lost try as unsure as it was: its id is kept.
        if (isRetry && saysNothingChanged(error.code)) throw new ApiError('noAnswer', 'no_answer')
        unanswered.delete(meeting)
        throw error
      }
    },

    reload: () => engine.reload(),
  }

  return { engine, actions, setWeek: (monday) => engine.setKey(monday) }
}

// What her screens read. Without data (before the first answer, signed out, no
// access any more): `status` and `now` only.
export const screenState = ({ status, stale, data, now, busy }) =>
  data ? { ...data, status, stale, now, busy } : { status, now }

// -> [state, actions]. `weekStart` is the Monday on screen, `account` whoever is
// signed in (their id): the same `api` can serve another account later.
export function useCounselorStore(api, weekStart, account) {
  if (!account) throw new Error('useCounselorStore needs the account that is signed in')
  // One store per `api` and account, kept across renders. A new one is used at
  // once: the previous account's state isn't returned even for one render.
  const make = () => ({ api, account, ...createCounselorStore(api, { weekStart }) })
  const [held, setHeld] = useState(make)
  let store = held
  if (store.api !== api || store.account !== account) {
    store = make()
    setHeld(store)
  }

  const snapshot = useLiveData(store.engine)
  useEffect(() => store.setWeek(weekStart), [store, weekStart])

  const state = useMemo(() => screenState(snapshot), [snapshot])
  return [state, store.actions]
}
