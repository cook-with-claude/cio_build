// Date helpers. Every date in the app is a plain "YYYY-MM-DD" string and every
// time is a "HH:MM" string, both already in Asia/Beirut local time. Keeping them
// as strings avoids timezone conversion bugs (and maps cleanly to SQL date/time
// columns later). Arithmetic is done on UTC-midnight Date objects, which never
// shift across daylight-saving changes.

import { SCHOOL_YEARS } from '../data/schoolCalendar.js'

export const TIMEZONE = 'Asia/Beirut'

// Today's date in Beirut, whatever the computer's own timezone is.
export function todayInBeirut(now = new Date()) {
  // en-CA formats dates as YYYY-MM-DD.
  return new Intl.DateTimeFormat('en-CA', { timeZone: TIMEZONE }).format(now)
}

// Current date and time in Beirut: { date: "YYYY-MM-DD", time: "HH:MM" }.
export function nowInBeirut(now = new Date()) {
  const time = new Intl.DateTimeFormat('en-GB', {
    timeZone: TIMEZONE,
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).format(now)
  return { date: todayInBeirut(now), time }
}

function toUtcDate(dateStr) {
  return new Date(`${dateStr}T00:00:00Z`)
}

function fromUtcDate(date) {
  return date.toISOString().slice(0, 10)
}

export function addDays(dateStr, days) {
  const d = toUtcDate(dateStr)
  d.setUTCDate(d.getUTCDate() + days)
  return fromUtcDate(d)
}

// Monday of the week containing dateStr.
export function startOfWeek(dateStr) {
  const day = toUtcDate(dateStr).getUTCDay() // 0 = Sunday … 6 = Saturday
  const offset = day === 0 ? -6 : 1 - day
  return addDays(dateStr, offset)
}

// The five school days (Monday–Friday) of the week starting on mondayStr.
export function weekDays(mondayStr) {
  return [0, 1, 2, 3, 4].map((i) => addDays(mondayStr, i))
}

// Shown on days outside every listed school year (next year's calendar not
// added yet): nothing can be opened or booked there (Nadim, 2026-12-20,
// Codex #4 Q2).
export const NO_CALENDAR_LABEL = 'Calendrier scolaire non disponible'

// The holiday or break `dateStr` falls in, as a French label (« Vacances de
// Noël »), « Vacances d’été » between two listed years, NO_CALENDAR_LABEL
// before the first or after the last listed year, or null on a school day.
// Weekends are not listed here. See data/schoolCalendar.js.
export function dayOffLabel(dateStr, years = SCHOOL_YEARS) {
  for (const year of years) {
    const off = year.daysOff.find((d) => d.from <= dateStr && dateStr <= (d.to ?? d.from))
    if (off) return off.label
  }
  if (years.some((y) => y.firstDay <= dateStr && dateStr <= y.lastDay)) return null
  const summer = years.some((year, i) => i > 0 && years[i - 1].lastDay < dateStr && dateStr < year.firstDay)
  return summer ? 'Vacances d’été' : NO_CALENDAR_LABEL
}

// Last day of the Toussaint break (the entry marked `toussaint: true` in
// data/schoolCalendar.js) of the school year `dateStr` belongs to; in the
// summer, of the coming year. null if the calendar doesn't say.
export function toussaintEnd(dateStr, years = SCHOOL_YEARS) {
  const year = years.find((y) => dateStr <= y.lastDay)
  const brk = year?.daysOff.find((d) => d.toussaint)
  return brk ? (brk.to ?? brk.from) : null
}

// True from Monday to Friday, inside a listed school year (from its first to
// its last day), except holidays and breaks. A date outside every listed year
// is never a school day: if next year's calendar has not been added yet,
// nothing can be opened or booked until it is (docs/architecture.md 7.2; the
// database's private.is_school_day says the same).
export function isSchoolDay(dateStr) {
  return isSchoolDayIn(dateStr, SCHOOL_YEARS)
}

// The same, for a given list of years (tests). Kept apart from isSchoolDay so
// `days.every(isSchoolDay)` can never pass an array index as the years.
export function isSchoolDayIn(dateStr, years) {
  const day = toUtcDate(dateStr).getUTCDay()
  const inYear = years.some((y) => y.firstDay <= dateStr && dateStr <= y.lastDay)
  return day >= 1 && day <= 5 && inYear && !dayOffLabel(dateStr, years)
}

// The first school day after dateStr (Friday -> Monday, skipping holidays), or
// null when there is none left in the listed years.
export function nextSchoolDay(dateStr, years = SCHOOL_YEARS) {
  const last = years.at(-1)?.lastDay
  for (let d = addDays(dateStr, 1); last && d <= last; d = addDays(d, 1)) {
    if (isSchoolDayIn(d, years)) return d
  }
  return null
}

// --- Days off from the server --------------------------------------------
// The live app reads them (list_days_off, docs/architecture.md 8.4), closures
// included: `daysOff` = { from, to, labels: { [date]: label } }. Inside
// [from, to] the labels decide; outside it, or without a list (the demo), the
// bundled calendar above.
const covers = (daysOff, dateStr) => Boolean(daysOff) && daysOff.from <= dateStr && dateStr <= daysOff.to

export function dayOffLabelWith(dateStr, daysOff) {
  return covers(daysOff, dateStr) ? (daysOff.labels[dateStr] ?? null) : dayOffLabel(dateStr)
}

export function isSchoolDayWith(dateStr, daysOff) {
  if (!covers(daysOff, dateStr)) return isSchoolDay(dateStr)
  const day = toUtcDate(dateStr).getUTCDay()
  return day >= 1 && day <= 5 && !daysOff.labels[dateStr]
}

export function nextSchoolDayWith(dateStr, daysOff) {
  const listed = SCHOOL_YEARS.at(-1).lastDay
  const last = daysOff && daysOff.to > listed ? daysOff.to : listed
  for (let d = addDays(dateStr, 1); d <= last; d = addDays(d, 1)) {
    if (isSchoolDayWith(d, daysOff)) return d
  }
  return null
}

export function timeToMinutes(time) {
  const [h, m] = time.split(':').map(Number)
  return h * 60 + m
}

export function minutesToTime(minutes) {
  const h = String(Math.floor(minutes / 60)).padStart(2, '0')
  const m = String(minutes % 60).padStart(2, '0')
  return `${h}:${m}`
}

export function addMinutes(time, minutes) {
  return minutesToTime(timeToMinutes(time) + minutes)
}

// --- French labels -------------------------------------------------------

const fmt = (options) => new Intl.DateTimeFormat('fr-FR', { timeZone: 'UTC', ...options })
const weekdayShort = fmt({ weekday: 'short' })
const weekdayLong = fmt({ weekday: 'long' })
const dayMonth = fmt({ day: 'numeric', month: 'long' })
const dayMonthYear = fmt({ day: 'numeric', month: 'long', year: 'numeric' })

const capitalize = (s) => s.charAt(0).toUpperCase() + s.slice(1)

// "Lun." / "Lundi"
export const formatWeekdayShort = (dateStr) => capitalize(weekdayShort.format(toUtcDate(dateStr)))
export const formatWeekdayLong = (dateStr) => capitalize(weekdayLong.format(toUtcDate(dateStr)))

// "26"
export const formatDayNumber = (dateStr) => String(toUtcDate(dateStr).getUTCDate())

// "lundi 26 octobre"
export const formatLongDate = (dateStr) =>
  `${weekdayLong.format(toUtcDate(dateStr))} ${dayMonth.format(toUtcDate(dateStr))}`

// Phones: "16 – 20 novembre", "30 novembre – 4 décembre" (fits one line
// between the week arrows; the full title stays for screen readers).
export function formatWeekRangeShort(mondayStr) {
  const friday = addDays(mondayStr, 4)
  const sameMonth = mondayStr.slice(0, 7) === friday.slice(0, 7)
  const from = sameMonth ? formatDayNumber(mondayStr) : dayMonth.format(toUtcDate(mondayStr))
  return `${from} – ${dayMonth.format(toUtcDate(friday))}`
}

// "Semaine du 26 au 30 octobre 2026" (month repeated when the week spans two months)
export function formatWeekRange(mondayStr) {
  const friday = addDays(mondayStr, 4)
  const sameMonth = mondayStr.slice(0, 7) === friday.slice(0, 7)
  const from = sameMonth ? formatDayNumber(mondayStr) : dayMonth.format(toUtcDate(mondayStr))
  return `Semaine du ${from} au ${dayMonthYear.format(toUtcDate(friday))}`
}

// "08:00" -> "8h00"
export const formatTime = (time) => {
  const [h, m] = time.split(':')
  return `${Number(h)}h${m}`
}
