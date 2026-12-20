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
