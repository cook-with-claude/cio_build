// Loads the shared rule examples (test/rule-cases.json) and checks their
// shape, so a typo fails loudly instead of testing nothing. Used by
// src/lib/ruleCases.test.js (the JS side) and scripts/rule-cases.mjs (writes
// the database side). See docs/architecture.md section 14.

import { readFileSync } from 'node:fs'
import { CUTOFF_TIMES, DEFAULT_CUTOFF_TIME } from '../src/lib/rules.js'

export const RULE_CASES_FILE = new URL('./rule-cases.json', import.meta.url)

export const ANSWERS = ['ok', 'closed', 'not-school-day', 'same-week', 'too-far', 'no-level', 'terminale-only']
const LEVELS = ['terminale', 'premiere', 'seconde']
// The hours she can pick and the default: CUTOFF_TIMES in src/lib/rules.js
// (a test keeps it equal to the settings.cutoff_time check of the database).
const DEFAULTS = { cutoff: DEFAULT_CUTOFF_TIME, horizonWeeks: 2, level: 'terminale', closed: {} }

const isRealDate = (d) =>
  /^\d{4}-\d{2}-\d{2}$/.test(d) && new Date(`${d}T00:00:00Z`).toISOString().slice(0, 10) === d
// An instant with seconds and an explicit offset (Z or ±HH:MM), so both sides read the same moment.
const isInstant = (t) =>
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:\d{2})$/.test(t) && !Number.isNaN(Date.parse(t))

// `closed` (optional): days already recorded as closed, as private.days_closed
// holds them: { "YYYY-MM-DD": { "at": instant, "listAt": instant } }, both
// before `now` (a closure is recorded when it happens).
const checkClosed = (closed, now, where) => {
  if (typeof closed !== 'object' || closed === null || Array.isArray(closed)) throw new Error(`${where}: bad closed`)
  for (const [day, c] of Object.entries(closed)) {
    if (!isRealDate(day)) throw new Error(`${where}: closed ${day} is not a date`)
    const keys = Object.keys(c ?? {}).sort().join(',')
    if (keys !== 'at,listAt' || !isInstant(c.at) || !isInstant(c.listAt)) {
      throw new Error(`${where}: closed ${day} needs "at" and "listAt" instants`)
    }
    if (Date.parse(c.at) > Date.parse(now)) throw new Error(`${where}: closed ${day} after now`)
    if (Date.parse(c.listAt) < Date.parse(c.at)) throw new Error(`${where}: closed ${day}: list before closing`)
  }
}

// -> [{ name, now, cutoff, horizonWeeks, level, closed, day, expect }], one per day of each group.
export function expandRuleCases(data) {
  if (!Array.isArray(data?.groups) || data.groups.length === 0) throw new Error('rule-cases: no groups')
  const names = new Set()
  const cases = []
  for (const group of data.groups) {
    const g = { ...DEFAULTS, ...group }
    const where = `rule-cases "${g.name}"`
    const unknown = Object.keys(group).filter((k) => !['name', 'now', 'cutoff', 'horizonWeeks', 'level', 'closed', 'days'].includes(k))
    if (unknown.length) throw new Error(`${where}: unknown field ${unknown.join(', ')}`)
    if (typeof g.name !== 'string' || !g.name.trim() || /[$\\]/.test(g.name)) throw new Error(`${where}: bad name`)
    if (names.has(g.name)) throw new Error(`${where}: the name is used twice`)
    names.add(g.name)
    if (!isInstant(g.now)) throw new Error(`${where}: now must look like 2027-01-11T10:00:00+02:00`)
    if (!CUTOFF_TIMES.includes(g.cutoff)) throw new Error(`${where}: cutoff ${g.cutoff} is not an hour she can pick`)
    if (!Number.isInteger(g.horizonWeeks) || g.horizonWeeks < 1) throw new Error(`${where}: bad horizonWeeks`)
    // null: a student with no level yet (the database refuses them).
    if (g.level !== null && !LEVELS.includes(g.level)) throw new Error(`${where}: unknown level ${g.level}`)
    checkClosed(g.closed, g.now, where)
    const days = Object.entries(g.days ?? {})
    if (days.length === 0) throw new Error(`${where}: no days`)
    for (const [day, expect] of days) {
      if (!isRealDate(day)) throw new Error(`${where}: ${day} is not a date`)
      if (!ANSWERS.includes(expect)) throw new Error(`${where}: ${day}: unknown answer ${expect}`)
      cases.push({ name: g.name, now: g.now, cutoff: g.cutoff, horizonWeeks: g.horizonWeeks, level: g.level, closed: g.closed, day, expect })
    }
  }
  return cases
}

export const loadRuleCases = () => expandRuleCases(JSON.parse(readFileSync(RULE_CASES_FILE, 'utf8')))
