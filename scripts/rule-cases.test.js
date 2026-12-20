import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { expandRuleCases, loadRuleCases } from '../test/ruleCases.js'
import { RULE_CASES_TEST_FILE, renderRuleCasesTest } from './rule-cases.mjs'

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
