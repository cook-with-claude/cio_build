// Loads the shared examples (docs/architecture.md section 14) and checks their
// shape, so a typo fails loudly instead of testing nothing:
//   test/rule-cases.json    the time rules (src/lib/ruleCases.test.js)
//   test/cancel-cases.json  how a student can cancel (src/lib/cancelCases.test.js)
//   test/text-cases.json    the free text allowed (src/lib/textCases.test.js)
// scripts/rule-cases.mjs writes the database side of all three.

import { readFileSync } from 'node:fs'
import { CUTOFF_TIMES, DEFAULT_CUTOFF_TIME } from '../src/lib/rules.js'

export const RULE_CASES_FILE = new URL('./rule-cases.json', import.meta.url)
export const CANCEL_CASES_FILE = new URL('./cancel-cases.json', import.meta.url)
export const TEXT_CASES_FILE = new URL('./text-cases.json', import.meta.url)

export const ANSWERS = ['ok', 'closed', 'not-school-day', 'same-week', 'too-far', 'no-level', 'terminale-only']
export const CANCEL_ANSWERS = ['free', 'late', 'none']
const LEVELS = ['terminale', 'premiere', 'seconde']

const isRealDate = (d) =>
  /^\d{4}-\d{2}-\d{2}$/.test(d) && new Date(`${d}T00:00:00Z`).toISOString().slice(0, 10) === d
// An instant with seconds and an explicit offset (Z or ±HH:MM), so both sides read the same moment.
const isInstant = (t) =>
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:\d{2})$/.test(t) && !Number.isNaN(Date.parse(t))
const isGoodName = (name) => typeof name === 'string' && name.trim() !== '' && !/[$\\]/.test(name)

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

// What every group of the time and cancellation examples shares: a unique
// name, a moment (`now`), an hour she can pick (`cutoff`, default hers) and
// recorded closures (`closed`). Checks those and the group's own fields;
// returns the group with its defaults and where it is, for error messages.
// (Codex #4 S9: one check for both files, so a calendar change reaches both.)
function readGroup(kind, group, ownFields, defaults, names) {
  const g = { cutoff: DEFAULT_CUTOFF_TIME, closed: {}, ...defaults, ...group }
  const where = `${kind} "${g.name}"`
  const unknown = Object.keys(group).filter((k) => !['name', 'now', 'cutoff', 'closed', ...ownFields].includes(k))
  if (unknown.length) throw new Error(`${where}: unknown field ${unknown.join(', ')}`)
  if (!isGoodName(g.name)) throw new Error(`${where}: bad name`)
  if (names.has(g.name)) throw new Error(`${where}: the name is used twice`)
  names.add(g.name)
  if (!isInstant(g.now)) throw new Error(`${where}: now must look like 2027-01-11T10:00:00+02:00`)
  if (!CUTOFF_TIMES.includes(g.cutoff)) throw new Error(`${where}: cutoff ${g.cutoff} is not an hour she can pick`)
  checkClosed(g.closed, g.now, where)
  return { g, where }
}

const groupsOf = (data, kind) => {
  if (!Array.isArray(data?.groups) || data.groups.length === 0) throw new Error(`${kind}: no groups`)
  return data.groups
}

// --- Time rules (test/rule-cases.json) --------------------------------------------
// The hours she can pick and the default: CUTOFF_TIMES in src/lib/rules.js
// (a test keeps it equal to the settings.cutoff_time check of the database).

// -> [{ name, now, cutoff, horizonWeeks, level, closed, day, expect }], one per day of each group.
export function expandRuleCases(data) {
  const names = new Set()
  const cases = []
  for (const group of groupsOf(data, 'rule-cases')) {
    const { g, where } = readGroup('rule-cases', group, ['horizonWeeks', 'level', 'days'], { horizonWeeks: 2, level: 'terminale' }, names)
    if (!Number.isInteger(g.horizonWeeks) || g.horizonWeeks < 1) throw new Error(`${where}: bad horizonWeeks`)
    // null: a student with no level yet (the database refuses them).
    if (g.level !== null && !LEVELS.includes(g.level)) throw new Error(`${where}: unknown level ${g.level}`)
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

// --- Cancellations (test/cancel-cases.json) ------------------------------------
// Each group: a moment, an optional hour and recorded closures, and for each
// session ("YYYY-MM-DD HH:MM", its start) how a student can cancel it then.

// -> [{ name, now, cutoff, closed, date, start, expect }], one per session of each group.
export function expandCancelCases(data) {
  const names = new Set()
  const cases = []
  for (const group of groupsOf(data, 'cancel-cases')) {
    const { g, where } = readGroup('cancel-cases', group, ['sessions'], {}, names)
    const sessions = Object.entries(g.sessions ?? {})
    if (sessions.length === 0) throw new Error(`${where}: no sessions`)
    for (const [session, expect] of sessions) {
      const m = /^(\S+) ([01]\d|2[0-3]):([0-5]\d)$/.exec(session)
      if (!m || !isRealDate(m[1])) throw new Error(`${where}: ${session} must look like 2027-01-13 08:40`)
      if (!CANCEL_ANSWERS.includes(expect)) throw new Error(`${where}: ${session}: unknown answer ${expect}`)
      cases.push({ name: g.name, now: g.now, cutoff: g.cutoff, closed: g.closed, date: m[1], start: `${m[2]}:${m[3]}`, expect })
    }
  }
  return cases
}

export const loadCancelCases = () => expandCancelCases(JSON.parse(readFileSync(CANCEL_CASES_FILE, 'utf8')))

// --- Free text (test/text-cases.json) -------------------------------------------
// Each case: the text as typed, its limit, and whether it is accepted once
// trimmed (the twin functions: trimText/isCleanText, private.trim_text/is_clean_text).

// -> [{ name, text, max, ok }]
export function expandTextCases(data) {
  if (!Array.isArray(data?.cases) || data.cases.length === 0) throw new Error('text-cases: no cases')
  const names = new Set()
  for (const c of data.cases) {
    const where = `text-cases "${c?.name}"`
    const keys = Object.keys(c ?? {}).sort().join(',')
    if (keys !== 'max,name,ok,text') throw new Error(`${where}: needs exactly name, text, max and ok`)
    if (!isGoodName(c.name)) throw new Error(`${where}: bad name`)
    if (names.has(c.name)) throw new Error(`${where}: the name is used twice`)
    names.add(c.name)
    if (typeof c.text !== 'string' || c.text.includes('\u0000')) throw new Error(`${where}: bad text`)
    if (!Number.isInteger(c.max) || c.max < 1) throw new Error(`${where}: bad max`)
    if (typeof c.ok !== 'boolean') throw new Error(`${where}: ok must be true or false`)
  }
  return data.cases
}

export const loadTextCases = () => expandTextCases(JSON.parse(readFileSync(TEXT_CASES_FILE, 'utf8')))
