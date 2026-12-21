import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { expandCancelCases, expandRuleCases, expandTextCases, loadCancelCases, loadRuleCases, loadTextCases } from '../test/ruleCases.js'
import {
  CANCEL_CASES_TEST_FILE,
  RULE_CASES_TEST_FILE,
  TEXT_CASES_TEST_FILE,
  renderCancelCasesTest,
  renderRuleCasesTest,
  renderTextCasesTest,
} from './rule-cases.mjs'

test('the database test of the shared rule examples is up to date (npm run gen:rule-cases)', () => {
  assert.equal(readFileSync(RULE_CASES_TEST_FILE, 'utf8'), renderRuleCasesTest(loadRuleCases()))
})

test('every shared example becomes one database check', () => {
  const sql = renderRuleCasesTest(loadRuleCases())
  const checks = sql.split('\n').filter((l) => l.startsWith('select is('))
  assert.equal(checks.length, loadRuleCases().length)
  assert.ok(sql.includes(`select plan(${checks.length});`))
})

test('quotes in a name are escaped for SQL', () => {
  const [c] = expandRuleCases({ groups: [{ name: "l'heure", now: '2027-01-11T10:00:00+02:00', days: { '2027-01-13': 'ok' } }] })
  assert.ok(renderRuleCasesTest([c]).includes("'l''heure: 2027-01-13'"))
})

const group = (extra) => ({ groups: [{ name: 'g', now: '2027-01-11T10:00:00+02:00', days: { '2027-01-13': 'ok' }, ...extra }] })

test('a student with no level becomes a SQL null', () => {
  const cases = expandRuleCases({ groups: [{ name: 'g', now: '2027-01-11T10:00:00+02:00', level: null, days: { '2027-01-13': 'no-level' } }] })
  assert.ok(renderRuleCasesTest(cases).includes("'13:35'::time, 2, null), 'ok'), 'no-level'"))
})

test('a broken example is refused, not silently skipped', () => {
  assert.throws(() => expandRuleCases({ groups: [] }), /no groups/)
  assert.throws(() => expandRuleCases(group({ now: '2027-01-11 10:00' })), /now must/) // no offset
  assert.throws(() => expandRuleCases(group({ now: '2027-01-11T10:00+02:00' })), /now must/) // no seconds
  assert.throws(() => expandRuleCases(group({ cutoff: '13:30' })), /not an hour she can pick/)
  assert.throws(() => expandRuleCases(group({ level: 'cm2' })), /unknown level/)
  assert.throws(() => expandRuleCases(group({ horizonWeeks: 0 })), /horizonWeeks/)
  assert.throws(() => expandRuleCases(group({ days: { '2027-02-30': 'ok' } })), /not a date/)
  assert.throws(() => expandRuleCases(group({ days: { '2027-01-13': 'open' } })), /unknown answer/)
  assert.throws(() => expandRuleCases(group({ days: {} })), /no days/)
  assert.throws(() => expandRuleCases(group({ dayz: {} })), /unknown field/)
  assert.throws(() => expandRuleCases(group({ name: 'a$b' })), /bad name/)
  const twice = { groups: [group().groups[0], group().groups[0]] }
  assert.throws(() => expandRuleCases(twice), /used twice/)
})

test('recorded closures go into private.days_closed just before the check, and out just after', () => {
  const closed = { '2027-01-13': { at: '2027-01-11T10:00:00+02:00', listAt: '2027-01-11T10:05:00+02:00' } }
  const sql = renderRuleCasesTest(expandRuleCases(group({ closed, days: { '2027-01-13': 'closed' } }))).split('\n')
  const check = sql.findIndex((l) => l.startsWith('select is('))
  assert.equal(
    sql[check - 1],
    "insert into private.days_closed (day, closed_at, list_due_at) values ('2027-01-13', '2027-01-11T10:00:00+02:00', '2027-01-11T10:05:00+02:00');",
  )
  assert.equal(sql[check + 1], "delete from private.days_closed where day in ('2027-01-13'::date);")
  // Without closures, nothing is written around the check.
  const plain = renderRuleCasesTest(expandRuleCases(group())).split('\n')
  assert.ok(!plain.some((l) => l.includes('days_closed')))
})

test('a broken closure is refused', () => {
  const at = '2027-01-11T10:00:00+02:00'
  for (const closed of [
    [],
    { 'not-a-date': { at, listAt: at } },
    { '2027-01-13': { at } },
    { '2027-01-13': { at, listAt: at, extra: 1 } },
    { '2027-01-13': { at: '2027-01-11 10:00', listAt: at } },
    { '2027-01-13': { at: '2027-01-12T10:00:00+02:00', listAt: at } }, // after now
    { '2027-01-13': { at, listAt: '2027-01-11T09:59:00+02:00' } }, // list before closing
  ]) {
    assert.throws(() => expandRuleCases(group({ closed })), /closed/, JSON.stringify(closed))
  }
})

// --- Cancellations --------------------------------------------------------------

test('the database test of the shared cancellation examples is up to date (npm run gen:rule-cases)', () => {
  assert.equal(readFileSync(CANCEL_CASES_TEST_FILE, 'utf8'), renderCancelCasesTest(loadCancelCases()))
})

test('every shared cancellation example becomes one database check', () => {
  const sql = renderCancelCasesTest(loadCancelCases())
  const checks = sql.split('\n').filter((l) => l.startsWith('select is('))
  assert.equal(checks.length, loadCancelCases().length)
  assert.ok(sql.includes(`select plan(${checks.length});`))
  assert.ok(checks[0].startsWith('select is(private.cancellation_kind('))
})

const cancelGroup = (extra) => ({
  groups: [{ name: 'g', now: '2027-01-11T10:00:00+02:00', sessions: { '2027-01-13 08:40': 'free' }, ...extra }],
})

test('a broken cancellation example is refused, not silently skipped', () => {
  assert.throws(() => expandCancelCases({ groups: [] }), /no groups/)
  assert.throws(() => expandCancelCases(cancelGroup({ now: '2027-01-11 10:00' })), /now must/)
  assert.throws(() => expandCancelCases(cancelGroup({ cutoff: '13:30' })), /not an hour she can pick/)
  assert.throws(() => expandCancelCases(cancelGroup({ sessions: { '2027-01-13': 'free' } })), /must look like/)
  assert.throws(() => expandCancelCases(cancelGroup({ sessions: { '2027-02-30 08:40': 'free' } })), /must look like/)
  assert.throws(() => expandCancelCases(cancelGroup({ sessions: { '2027-01-13 8:40': 'free' } })), /must look like/)
  assert.throws(() => expandCancelCases(cancelGroup({ sessions: { '2027-01-13 08:40': 'ok' } })), /unknown answer/)
  assert.throws(() => expandCancelCases(cancelGroup({ sessions: {} })), /no sessions/)
  assert.throws(() => expandCancelCases(cancelGroup({ days: {} })), /unknown field/)
  const twice = { groups: [cancelGroup().groups[0], cancelGroup().groups[0]] }
  assert.throws(() => expandCancelCases(twice), /used twice/)
})

test('a cancellation example\'s recorded closures go in and out around its check', () => {
  const closed = { '2027-01-13': { at: '2027-01-11T10:00:00+02:00', listAt: '2027-01-11T10:05:00+02:00' } }
  const sql = renderCancelCasesTest(expandCancelCases(cancelGroup({ closed, sessions: { '2027-01-13 08:40': 'late' } }))).split('\n')
  const check = sql.findIndex((l) => l.startsWith('select is('))
  assert.ok(sql[check - 1].startsWith('insert into private.days_closed'))
  assert.equal(sql[check + 1], "delete from private.days_closed where day in ('2027-01-13'::date);")
})

// --- Free text ----------------------------------------------------------------------

test('the database test of the shared free-text examples is up to date (npm run gen:rule-cases)', () => {
  assert.equal(readFileSync(TEXT_CASES_TEST_FILE, 'utf8'), renderTextCasesTest(loadTextCases()))
})

test('every shared free-text example becomes one database check, its text as UTF-8 hex', () => {
  const sql = renderTextCasesTest(loadTextCases())
  const checks = sql.split('\n').filter((l) => l.startsWith('select is('))
  assert.equal(checks.length, loadTextCases().length)
  assert.ok(sql.includes(`select plan(${checks.length});`))
  const [c] = expandTextCases({ cases: [{ name: "l'été", text: "a'\u200b", max: 25, ok: false }] })
  assert.ok(renderTextCasesTest([c]).includes("decode('6127e2808b', 'hex')"))
  assert.ok(renderTextCasesTest([c]).includes("'l''été (max 25)'"))
})

test('a broken free-text example is refused, not silently skipped', () => {
  const one = (extra) => ({ cases: [{ name: 't', text: 'a', max: 25, ok: true, ...extra }] })
  assert.throws(() => expandTextCases({ cases: [] }), /no cases/)
  assert.throws(() => expandTextCases(one({ max: 0 })), /bad max/)
  assert.throws(() => expandTextCases(one({ ok: 'yes' })), /ok must/)
  assert.throws(() => expandTextCases(one({ text: 3 })), /bad text/)
  assert.throws(() => expandTextCases(one({ extra: 1 })), /exactly/)
  assert.throws(() => expandTextCases({ cases: [one().cases[0], one().cases[0]] }), /used twice/)
})
