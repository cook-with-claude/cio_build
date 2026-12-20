import assert from 'node:assert/strict'
import { test } from 'node:test'
import { initialSettings as settings } from '@/data/mockData'
import {
  BOOKING_WINDOWS,
  DEFAULT_SLOT_MINUTES,
  LUNCH,
  SLOT_LENGTHS,
  cancellationKind,
  dayRows,
  daySlotTimes,
  firstVisibleDate,
  isLocked,
  isWithinHorizon,
  lastBookableDate,
  levelBookingBlock,
  lockMoment,
  nextSummary,
  openToAllLevelsFrom,
  reminderMoment,
  sameWeekClosed,
  studentBookingBlock,
  weekSlotMinutes,
} from './rules.js'

// 2026-11-16 is a Monday. These weeks have no holiday, so the rules show
// on their own; holidays are tested in data/schoolCalendar.test.js.
const MON = '2026-11-16'
const TUE = '2026-11-17'
const WED = '2026-11-18'
const THU = '2026-11-19'
const FRI = '2026-11-20'
const LAST_FRI = '2026-11-13'
const NEXT_MON = '2026-11-23'
const at = (date, time) => ({ date, time })
const slot = (date, start, end, kind = 'open') => ({ id: `${date}-${start}`, date, start, end, kind })

// --- Item 1: her hours ------------------------------------------------------

test('25-minute slots follow the bells, with her lunch at 11h55', () => {
  assert.deepEqual(daySlotTimes(25), [
    '07:45', '08:10', // 1st period
    '08:40', '09:05', // 2nd period
    '09:35', // récréation
    '10:05', '10:30',
    '11:00', '11:25',
    '12:25', // after her lunch
    '12:50', // pause méridienne
    '13:35', '14:00',
    '14:30',
  ])
  const rows = dayRows(25)
  const lunchAt = rows.findIndex((r) => r.kind === 'lunch')
  assert.deepEqual(rows[lunchAt], { kind: 'lunch', start: '11:55', end: '12:25' })
  assert.equal(rows[lunchAt - 1].start, '11:25')
  assert.equal(rows[lunchAt + 1].start, '12:25')
})

test('no slot crosses a bell, lunch or 15h00, whatever the length', () => {
  const toMin = (t) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3))
  for (const length of SLOT_LENGTHS) {
    for (const start of daySlotTimes(length)) {
      const s = toMin(start)
      const e = s + length
      const inside = BOOKING_WINDOWS.some((w) => s >= toMin(w.start) && e <= toMin(w.end))
      assert.ok(inside, `${length} min at ${start}`)
      assert.ok(s >= toMin(LUNCH.end) || e <= toMin(LUNCH.start), `${length} min at ${start} crosses lunch`)
    }
  }
})

test('every length offered gives slots, and 25 minutes is the default', () => {
  for (const length of SLOT_LENGTHS) assert.ok(daySlotTimes(length).length > 0, `${length} min`)
  assert.ok(SLOT_LENGTHS.includes(DEFAULT_SLOT_MINUTES))
  assert.equal(DEFAULT_SLOT_MINUTES, 25)
  assert.equal(settings.slotMinutes, DEFAULT_SLOT_MINUTES)
})

test('leftover time before a bell is not a slot', () => {
  // 30 min: one slot per period (25 minutes are left before each bell), none after her lunch.
  assert.deepEqual(daySlotTimes(30), ['07:45', '08:40', '09:35', '10:05', '11:00', '12:50', '13:35', '14:30'])
  // 45 min: no slot in the récréation or after 14h30.
  assert.deepEqual(daySlotTimes(45), ['07:45', '08:40', '10:05', '11:00', '12:50', '13:35'])
})

// --- Item 2: slot length per week ---------------------------------------------

test('a week with no slot yet takes the length from the settings', () => {
  assert.equal(weekSlotMinutes([], MON, { ...settings, slotMinutes: 45 }), 45)
})

test('a prepared week keeps its length when the setting changes', () => {
  const slots = [slot(TUE, '09:00', '09:30')]
  assert.equal(weekSlotMinutes(slots, MON, { ...settings, slotMinutes: 45 }), 30)
  // Only this week counts: next week is still unprepared.
  assert.equal(weekSlotMinutes(slots, NEXT_MON, { ...settings, slotMinutes: 45 }), 45)
})

test('protected time alone also marks a week as prepared', () => {
  const slots = [slot(WED, '08:00', '08:20', 'protected')]
  assert.equal(weekSlotMinutes(slots, MON, settings), 20)
})

// --- Item 3: cutoff 2 days before, at her hour -------------------------------
// The shared examples (test/rule-cases.json, ruleCases.test.js) run the same
// rules against the database; these are the JS-only details.

// The demo's settings still start at 15:00 (the 13:35 option comes with her
// settings screen, M2/M3); the rule itself follows whatever hour is set.
const at1335 = { ...settings, cutoffTime: '13:35' }

test('bookings close at the cutoff hour, exactly 2 calendar days before (rule 4, 2026-12-02)', () => {
  const closes = (date) => lockMoment(date, at1335)
  assert.deepEqual(closes(MON), { date: '2026-11-14', time: '13:35' }) // Monday -> Saturday
  assert.deepEqual(closes(TUE), { date: '2026-11-15', time: '13:35' }) // Tuesday -> Sunday
  assert.deepEqual(closes(WED), { date: MON, time: '13:35' }) // Wednesday -> Monday
  assert.deepEqual(closes(THU), { date: TUE, time: '13:35' }) // Thursday -> Tuesday
  assert.deepEqual(closes(FRI), { date: WED, time: '13:35' }) // Friday -> Wednesday
})

test('the cutoff falls on a holiday or a break day as it is, never moved', () => {
  const closes = (date) => lockMoment(date, at1335).date
  assert.equal(closes('2026-11-02'), '2026-10-31') // Monday after the mid-term break -> its last Saturday
  assert.equal(closes('2027-01-04'), '2027-01-02') // Monday after Christmas -> Saturday 2 January
  assert.equal(closes('2027-01-08'), '2027-01-06') // Friday 8 January -> Armenian Christmas
})

test('a day is still bookable just before its cutoff, locked at it', () => {
  assert.equal(isLocked(WED, at(MON, '13:34'), at1335), false)
  assert.equal(isLocked(WED, at(MON, '13:35'), at1335), true)
  assert.equal(isLocked(MON, at('2026-11-14', '13:34'), at1335), false) // Saturday
  assert.equal(isLocked(MON, at('2026-11-14', '13:35'), at1335), true)
  assert.equal(isLocked(TUE, at('2026-11-14', '21:00'), at1335), false) // Tuesday closes on Sunday
  assert.equal(isLocked(TUE, at('2026-11-15', '13:35'), at1335), true)
})

test('tomorrow is always closed; two days ahead is bookable until the cutoff hour', () => {
  assert.equal(isLocked(TUE, at(MON, '07:00'), at1335), true)
  assert.equal(isLocked(WED, at(MON, '07:00'), at1335), false)
})

test('no same-day bookings, even early in the morning', () => {
  assert.equal(isLocked(MON, at(MON, '00:00'), at1335), true)
})

test('past days are locked', () => {
  assert.equal(isLocked(MON, at(TUE, '08:00'), at1335), true)
})

test('the cutoff follows the setting', () => {
  const noon = { ...settings, cutoffTime: '12:00' }
  assert.equal(isLocked(WED, at(MON, '11:59'), noon), false)
  assert.equal(isLocked(WED, at(MON, '12:00'), noon), true)
})

test('same-week rule: this week only before the cutoff hour, later weeks at any hour', () => {
  assert.equal(sameWeekClosed(THU, at(MON, '13:34'), at1335), false)
  assert.equal(sameWeekClosed(THU, at(MON, '13:35'), at1335), true)
  assert.equal(sameWeekClosed(NEXT_MON, at(MON, '21:00'), at1335), false) // next week
  assert.equal(sameWeekClosed(NEXT_MON, at('2026-11-22', '21:00'), at1335), false) // Sunday: next week is a later week
  assert.equal(sameWeekClosed(THU, at(MON, '14:00'), settings), false) // follows her hour (15:00 here)
})

// --- Item 4: late cancellation -------------------------------------------------

test('a student cancels freely before the cutoff, late after it, not once started', () => {
  const s = slot(WED, '10:00', '10:30')
  assert.equal(cancellationKind(s, at(MON, '14:59'), settings), 'free')
  assert.equal(cancellationKind(s, at(MON, '15:00'), settings), 'late')
  assert.equal(cancellationKind(s, at(TUE, '12:00'), settings), 'late')
  assert.equal(cancellationKind(s, at(WED, '09:59'), settings), 'late')
  assert.equal(cancellationKind(s, at(WED, '10:00'), settings), 'none')
  assert.equal(cancellationKind(s, at(THU, '08:00'), settings), 'none')
})

// --- Horizon, lock hints, reminder, summary ------------------------------------

test('students can book up to the horizon (2 weeks), not beyond', () => {
  const now = at(MON, '10:00')
  assert.equal(lastBookableDate(now, settings), '2026-11-30')
  assert.equal(isWithinHorizon('2026-11-30', now, settings), true)
  assert.equal(isWithinHorizon('2026-12-01', now, settings), false)
  assert.equal(firstVisibleDate('2026-12-01', settings), '2026-11-17')
})

test('why students cannot book an open slot: the first reason that applies', () => {
  const now = at(MON, '15:00')
  assert.equal(studentBookingBlock(MON, now, settings), 'closed') // today
  assert.equal(studentBookingBlock(WED, now, settings), 'closed') // past the cutoff
  assert.equal(studentBookingBlock('2026-11-21', now, settings), 'not-school-day') // Saturday
  assert.equal(studentBookingBlock(THU, now, settings), 'same-week')
  assert.equal(studentBookingBlock(THU, at(MON, '14:59'), settings), null)
  assert.equal(studentBookingBlock(NEXT_MON, now, settings), null)
  assert.equal(studentBookingBlock('2026-12-01', now, settings), 'too-far')
  // The level only counts when given (her tooltip is about the day).
  const october = at('2026-10-19', '10:00')
  assert.equal(studentBookingBlock('2026-10-22', october, settings), null)
  assert.equal(studentBookingBlock('2026-10-22', october, settings, 'premiere'), 'terminale-only')
  assert.equal(studentBookingBlock('2026-10-22', october, settings, 'terminale'), null)
})

test('the reminder goes out at 7h00 on the morning of the session', () => {
  assert.deepEqual(reminderMoment(slot(TUE, '13:00', '13:30')), { date: TUE, time: '07:00' })
})

test('« Liste définitive »: one per school day, on D − 2 at cutoff + 5 min, weekends included', () => {
  const sent = (date, time = '15:05') => ({ date, time })
  // On a Saturday: Monday's; on a Sunday: Tuesday's.
  assert.deepEqual(nextSummary(at('2026-11-21', '10:00'), settings), { dates: [NEXT_MON], sentAt: sent('2026-11-21') })
  assert.deepEqual(nextSummary(at('2026-11-22', '10:00'), settings), { dates: ['2026-11-24'], sentAt: sent('2026-11-22') })
  // Still today's after it is sent.
  assert.deepEqual(nextSummary(at(MON, '18:00'), settings), { dates: [WED], sentAt: sent(MON) })
  // Nothing goes out on a Thursday or a Friday (their D + 2 is a weekend day): the next is Saturday's.
  assert.deepEqual(nextSummary(at(THU, '10:00'), settings), { dates: [NEXT_MON], sentAt: sent('2026-11-21') })
  assert.deepEqual(nextSummary(at(LAST_FRI, '10:00'), settings), { dates: [MON], sentAt: sent('2026-11-14') })
  // Follows her hour.
  assert.deepEqual(nextSummary(at(MON, '10:00'), { ...settings, cutoffTime: '13:35' }).sentAt, sent(MON, '13:40'))
})

test('« Liste définitive » over a break, and at the end of the school calendar', () => {
  // Monday 4 January (back from Christmas): its list goes out on Saturday 2 January, during the break.
  assert.deepEqual(nextSummary(at('2026-12-18', '16:00'), settings), { dates: ['2027-01-04'], sentAt: { date: '2027-01-02', time: '15:05' } })
  // The last school day of the listed calendar (30 June 2027), then nothing.
  assert.deepEqual(nextSummary(at('2027-06-28', '10:00'), settings).dates, ['2027-06-30'])
  assert.equal(nextSummary(at('2027-06-29', '10:00'), settings), null)
})

// --- Who can book: Terminale only until the end of the Toussaint break -----

test('until the end of the Toussaint break, only Terminale students can book', () => {
  for (const date of ['2026-09-14', '2026-10-23', '2026-11-01']) {
    assert.equal(levelBookingBlock('terminale', at(date, '10:00')), null, date)
    assert.equal(levelBookingBlock('premiere', at(date, '10:00')), 'terminale-only', date)
    assert.equal(levelBookingBlock('seconde', at(date, '10:00')), 'terminale-only', date)
  }
})

test('after the Toussaint break, Première and Seconde can book too', () => {
  assert.equal(levelBookingBlock('premiere', at('2026-11-02', '07:00')), null)
  assert.equal(levelBookingBlock('seconde', at('2027-03-01', '10:00')), null)
  assert.equal(openToAllLevelsFrom(at('2026-10-20', '10:00')), '2026-11-02')
})
