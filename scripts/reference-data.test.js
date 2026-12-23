import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

import {
  buildReferenceData,
  latestReferenceMigration,
  referenceDataFromApp,
  renderMigration,
  renderSyncTest,
  sqlString,
  SYNC_TEST_FILE,
} from './reference-data.mjs'
import { daySlotTimes, SLOT_LENGTHS } from '../src/lib/rules.js'
import { TOPICS_BY_LEVEL } from '../src/lib/topics.js'

// A small, valid input to break one piece at a time.
const year = (overrides = {}) => ({
  name: '2030-2031',
  firstDay: '2030-09-09',
  lastDay: '2031-06-27',
  daysOff: [
    { from: '2030-10-26', to: '2030-11-03', label: 'Vacances de mi-trimestre', toussaint: true },
    { from: '2030-12-25', label: 'Noël' },
  ],
  ...overrides,
})
const input = (overrides = {}) => ({
  years: [year()],
  topics: [
    { id: 'parcoursup', label: 'Parcoursup' },
    { id: 'autre', label: 'Autre' },
  ],
  topicsByLevel: { terminale: ['parcoursup', 'autre'], premiere: ['autre'], seconde: ['autre'] },
  slotLengths: [25],
  windows: [
    { start: '07:45', end: '08:40' },
    { start: '12:25', end: '12:50' },
  ],
  lunch: { start: '11:55', end: '12:25' },
  slotTimes: () => ['07:45', '08:10', '12:25'],
  ...overrides,
})

// --- The real data ---------------------------------------------------------

test('the 2026-2027 year, with the end of its Toussaint break', () => {
  const { schoolYears } = referenceDataFromApp()
  assert.deepEqual(schoolYears.find((y) => y.name === '2026-2027'), {
    name: '2026-2027',
    firstDay: '2026-09-14',
    lastDay: '2027-06-30',
    toussaintEnd: '2026-11-01',
  })
})

test('one day off per date: a break is expanded day by day, weekends included', () => {
  const { daysOff } = referenceDataFromApp()
  const christmas = daysOff.filter((d) => d.label === 'Vacances de Noël')
  assert.equal(christmas.length, 16) // 19 Dec 2026 to 3 Jan 2027
  assert.equal(christmas[0].day, '2026-12-19')
  assert.equal(christmas.at(-1).day, '2027-01-03')
  assert.ok(christmas.every((d) => d.schoolYear === '2026-2027'))
  assert.equal(new Set(daysOff.map((d) => d.day)).size, daysOff.length)
  assert.deepEqual(daysOff.find((d) => d.day === '2027-03-10'), {
    day: '2027-03-10',
    label: 'Fitr',
    schoolYear: '2026-2027',
  })
})

test('topics: each level gets its list, in order, with labels', () => {
  const { topics } = referenceDataFromApp()
  for (const level of Object.keys(TOPICS_BY_LEVEL)) {
    const rows = topics.filter((t) => t.level === level)
    assert.deepEqual(rows.map((t) => t.topic), TOPICS_BY_LEVEL[level])
    assert.deepEqual(rows.map((t) => t.position), rows.map((_, i) => i + 1))
  }
  assert.equal(topics.find((t) => t.topic === 'etranger').label, 'Études à l’étranger')
})

test('slot starts: the same times as the app, for every length, each with its bell period', () => {
  const { slotStarts } = referenceDataFromApp()
  for (const minutes of SLOT_LENGTHS) {
    const rows = slotStarts.filter((s) => s.slotMinutes === minutes)
    assert.deepEqual(rows.map((s) => s.start), daySlotTimes(minutes))
  }
  const at = (minutes, start) => slotStarts.find((s) => s.slotMinutes === minutes && s.start === start)
  assert.deepEqual(at(25, '08:10'), { slotMinutes: 25, start: '08:10', periodStart: '07:45', periodEnd: '08:40' })
  assert.deepEqual(at(25, '12:50'), { slotMinutes: 25, start: '12:50', periodStart: '12:50', periodEnd: '13:35' })
  assert.equal(slotStarts.filter((s) => s.slotMinutes === 25).length, 14)
  assert.equal(at(25, '11:55'), undefined)
  assert.equal(at(15, '11:55'), undefined)
})

// --- Refusals: the generator stops rather than load a wrong calendar ---------

test('refuses a year without a first day, a last day or a Toussaint break', () => {
  assert.throws(() => buildReferenceData(input({ years: [year({ firstDay: undefined })] })), /2030-2031.*first day/)
  assert.throws(() => buildReferenceData(input({ years: [year({ lastDay: '' })] })), /2030-2031.*last day/)
  const noToussaint = year({ daysOff: [{ from: '2030-12-25', label: 'Noël' }] })
  assert.throws(() => buildReferenceData(input({ years: [noToussaint] })), /2030-2031.*Toussaint/)
})

test('refuses two Toussaint breaks in one year', () => {
  const two = year({
    daysOff: [
      { from: '2030-10-26', to: '2030-11-03', label: 'A', toussaint: true },
      { from: '2030-12-25', label: 'B', toussaint: true },
    ],
  })
  assert.throws(() => buildReferenceData(input({ years: [two] })), /2030-2031.*one Toussaint/)
})

test('refuses a Toussaint break that does not include 1 November', () => {
  const wrong = year({
    daysOff: [{ from: '2030-12-21', to: '2031-01-05', label: 'Vacances de Noël', toussaint: true }],
  })
  assert.throws(() => buildReferenceData(input({ years: [wrong] })), /2030-2031.*2030-11-01/)
})

test('refuses a label with $, \\ or an invisible character', () => {
  for (const label of ['Fête $$', 'a\\b', 'Noël\u2028', '\u202eNoël', 'No\u200bël', ' Noël']) {
    const bad = year({ daysOff: [...year().daysOff, { from: '2031-03-03', label }] })
    assert.throws(() => buildReferenceData(input({ years: [bad] })), /2031-03-03.*invisible/)
  }
})

test('refuses the same topic id twice in TOPICS, and a slot length that is not whole minutes', () => {
  const topics = [...input().topics, { id: 'autre', label: 'Autre encore' }]
  assert.throws(() => buildReferenceData(input({ topics })), /same topic id twice/)
  assert.throws(() => buildReferenceData(input({ slotLengths: ['25'] })), /whole number/)
  assert.throws(() => buildReferenceData(input({ slotLengths: [12.5] })), /whole number/)
})

test('refuses impossible or badly written dates', () => {
  assert.throws(() => buildReferenceData(input({ years: [year({ firstDay: '2030-02-30' })] })), /2030-02-30/)
  assert.throws(() => buildReferenceData(input({ years: [year({ lastDay: '27/06/2031' })] })), /27\/06\/2031/)
  const badDayOff = year({ daysOff: [...year().daysOff, { from: '2031-13-01', label: 'X' }] })
  assert.throws(() => buildReferenceData(input({ years: [badDayOff] })), /2031-13-01/)
})

test('refuses a year that ends before it starts, or overlaps another', () => {
  assert.throws(
    () => buildReferenceData(input({ years: [year({ firstDay: '2031-07-01' })] })),
    /2030-2031.*before/,
  )
  const next = year({ name: '2031-2032', firstDay: '2031-06-01', lastDay: '2032-06-30', daysOff: [
    { from: '2031-10-25', to: '2031-11-02', label: 'T', toussaint: true },
  ] })
  assert.throws(() => buildReferenceData(input({ years: [year(), next] })), /overlap/)
  assert.throws(
    () => buildReferenceData(input({ years: [year(), year()] })),
    /2030-2031.*twice|overlap/,
  )
})

test('refuses a day off that ends before it starts, falls outside its year, overlaps another, or has no label', () => {
  const withDayOff = (d) => input({ years: [year({ daysOff: [...year().daysOff, d] })] })
  assert.throws(() => buildReferenceData(withDayOff({ from: '2031-02-10', to: '2031-02-01', label: 'X' })), /2031-02-10.*before/)
  assert.throws(() => buildReferenceData(withDayOff({ from: '2031-07-02', label: 'X' })), /2031-07-02.*outside/)
  assert.throws(() => buildReferenceData(withDayOff({ from: '2030-12-24', to: '2030-12-26', label: 'X' })), /2030-12-25.*twice/)
  assert.throws(() => buildReferenceData(withDayOff({ from: '2031-03-01', label: ' ' })), /2031-03-01.*label/)
})

test('refuses a level list naming an unknown topic, or the same topic twice', () => {
  const unknown = { terminale: ['parcoursup', 'nope'], premiere: ['autre'], seconde: ['autre'] }
  assert.throws(() => buildReferenceData(input({ topicsByLevel: unknown })), /nope/)
  const twice = { terminale: ['autre', 'autre'], premiere: ['autre'], seconde: ['autre'] }
  assert.throws(() => buildReferenceData(input({ topicsByLevel: twice })), /terminale.*autre.*twice/)
  const extraLevel = { terminale: ['autre'], premiere: ['autre'], seconde: ['autre'], cm2: ['autre'] }
  assert.throws(() => buildReferenceData(input({ topicsByLevel: extraLevel })), /cm2/)
})

test('refuses a bell grid where the app and the windows disagree', () => {
  // The app lists a start the windows don't give.
  assert.throws(() => buildReferenceData(input({ slotTimes: () => ['07:45', '08:10', '08:35'] })), /25 min/)
})

test('refuses a window that would put a slot in lunch', () => {
  const windows = [{ start: '11:40', end: '12:10' }]
  assert.throws(
    () => buildReferenceData(input({ windows, slotTimes: () => ['11:40'] })),
    /lunch/,
  )
})

// --- SQL output ----------------------------------------------------------------

test('text is quoted safely for SQL', () => {
  assert.equal(sqlString('Fête de l’Indépendance'), "'Fête de l’Indépendance'")
  assert.equal(sqlString("l'été"), "'l''été'")
  assert.throws(() => sqlString('a\u0000b'), /control/)
})

test('a label with a quote reaches the SQL doubled, never closing the string', () => {
  const tricky = year({
    daysOff: [...year().daysOff, { from: '2031-03-03', label: "Fermeture'); drop table x; --" }],
  })
  const sql = renderMigration(buildReferenceData(input({ years: [tricky] })))
  assert.ok(sql.includes("'Fermeture''); drop table x; --'"))
})

test('a school year is called by its two years: students\' classes refer to that name', () => {
  assert.throws(() => buildReferenceData(input({ years: [year({ name: '2029-2030' })] })), /must be 2030-2031/)
  // A typo in the last day, with the name changed to match.
  assert.throws(() => buildReferenceData(input({ years: [year({ name: '2030-2032', lastDay: '2032-06-25' })] })), /must end the year after it starts/)
})

test('the output is the same every time (no date, no random order)', () => {
  const data = referenceDataFromApp()
  assert.equal(renderMigration(data), renderMigration(referenceDataFromApp()))
  assert.equal(renderSyncTest(data), renderSyncTest(referenceDataFromApp()))
})

test('the import changes everything or nothing, and never adds a day off by itself', () => {
  const sql = renderMigration(referenceDataFromApp())
  // One statement: the settings stay locked, and a refusal undoes it all.
  assert.equal(sql.match(/^do \$import\$$/gm).length, 1)
  assert.ok(sql.trimEnd().endsWith('$import$;'))
  assert.match(sql, /perform private\.lock_settings_alone\(\);[^]*merge into private\.school_years/)
  // The closed days are settled before the calendar changes (Codex #4 B1, B3).
  assert.match(sql, /at_moment := private\.settle_before_import\(\);[^]*merge into private\.school_years/)
  // private.add_holiday cancels the appointments of a new day off.
  assert.match(sql, /private\.add_holiday\(off\.day, off\.label, off\.school_year, at_moment\)/)
  assert.doesNotMatch(sql, /insert into private\.days_off/)
})

// --- The committed files match the JS (CI fails if someone forgot) -------------

test('the latest reference-data migration matches the JS files (run npm run gen:reference)', () => {
  const latest = latestReferenceMigration()
  assert.ok(latest, 'no *_reference_data.sql migration found: run npm run gen:reference')
  assert.equal(readFileSync(latest, 'utf8'), renderMigration(referenceDataFromApp()))
})

test('the generated database sync test matches the JS files (run npm run gen:reference)', () => {
  assert.equal(readFileSync(SYNC_TEST_FILE, 'utf8'), renderSyncTest(referenceDataFromApp()))
})
