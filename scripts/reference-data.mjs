// Reference-data generator: copies the official calendar, the topic lists and
// the bell grid from the app's own files into the database, so the screens
// and the server can never disagree (docs/architecture.md sections 5 and 14).
//
//   npm run gen:reference           write a new migration if the data changed,
//                                   and rewrite the database sync test
//   npm run gen:reference -- --check  only check that both are up to date
//
// Sources: src/data/schoolCalendar.js, src/lib/topics.js, src/lib/rules.js.
// Targets: supabase/migrations/<timestamp>_reference_data.sql (one new file per
// change: a migration is never edited once written) and
// supabase/tests/database/10_reference_data_sync.test.sql (rewritten).
// `npm test` fails if either is out of date (reference-data.test.js).
//
// Every yearly calendar update: edit schoolCalendar.js, run
// `npm run gen:reference`, commit both files, then apply the migration.

import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

import { SCHOOL_YEARS } from '../src/data/schoolCalendar.js'
import { TOPICS, TOPICS_BY_LEVEL } from '../src/lib/topics.js'
import { BOOKING_WINDOWS, daySlotTimes, LUNCH, SLOT_LENGTHS } from '../src/lib/rules.js'

const ROOT = new URL('../', import.meta.url)
export const MIGRATIONS_DIR = fileURLToPath(new URL('supabase/migrations/', ROOT))
export const SYNC_TEST_FILE = fileURLToPath(new URL('supabase/tests/database/10_reference_data_sync.test.sql', ROOT))
const MIGRATION_SUFFIX = '_reference_data.sql'

// The levels the database accepts (private.topics.level).
const LEVELS = ['terminale', 'premiere', 'seconde']
// Length limits, the same as the table checks in the private_reference_tables migration.
const MAX_DAY_OFF_LABEL = 80
const MAX_TOPIC_LABEL = 60

// --- Dates and times as strings ("YYYY-MM-DD", "HH:MM"), as in src/lib/dates.js

function checkDate(value, what) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new Error(`${what}: "${value}" is not a YYYY-MM-DD date`)
  }
  const d = new Date(`${value}T00:00:00Z`)
  if (Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== value) {
    throw new Error(`${what}: ${value} is not a real date`)
  }
  return value
}

function nextDate(value) {
  const d = new Date(`${value}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() + 1)
  return d.toISOString().slice(0, 10)
}

const minutes = (time) => {
  const [h, m] = time.split(':').map(Number)
  return h * 60 + m
}
const clock = (total) => `${String(Math.floor(total / 60)).padStart(2, '0')}:${String(total % 60).padStart(2, '0')}`

function checkLabel(label, max, what) {
  if (typeof label !== 'string' || !label.trim()) throw new Error(`${what}: the label is empty`)
  if (label.length > max) throw new Error(`${what}: the label is longer than ${max} characters`)
  // No $ or \ (the generated test quotes labels inside $$ … $$), no invisible
  // line or direction characters. None belongs in a French label.
  if (/[$\\\u2028\u2029\u200e\u200f\u202a-\u202e\u2066-\u2069]/.test(label)) {
    throw new Error(`${what}: the label contains $, \\ or an invisible character`)
  }
  return label
}

// --- Building the rows (and refusing anything wrong) --------------------------

function buildYears(years) {
  if (!years?.length) throw new Error('No school year in the calendar')
  const schoolYears = []
  const daysOff = []
  const seenDays = new Map()
  for (const year of years) {
    const name = year.name
    if (!/^\d{4}-\d{4}$/.test(name ?? '')) throw new Error(`School year "${name}": the name must look like 2026-2027`)
    if (!year.firstDay) throw new Error(`School year ${name}: no first day`)
    if (!year.lastDay) throw new Error(`School year ${name}: no last day`)
    const firstDay = checkDate(year.firstDay, `School year ${name}, first day`)
    const lastDay = checkDate(year.lastDay, `School year ${name}, last day`)
    if (lastDay <= firstDay) throw new Error(`School year ${name}: the last day is before the first day`)
    for (const other of schoolYears) {
      if (other.name === name) throw new Error(`School year ${name} is listed twice`)
      if (firstDay <= other.lastDay && other.firstDay <= lastDay) {
        throw new Error(`School years ${other.name} and ${name} overlap`)
      }
    }
    const toussaint = (year.daysOff ?? []).filter((d) => d.toussaint)
    if (toussaint.length === 0) throw new Error(`School year ${name}: no Toussaint break (mark it toussaint: true)`)
    if (toussaint.length > 1) throw new Error(`School year ${name}: only one Toussaint break per year`)
    const allSaints = `${firstDay.slice(0, 4)}-11-01`
    if (!(toussaint[0].from <= allSaints && allSaints <= (toussaint[0].to ?? toussaint[0].from))) {
      throw new Error(`School year ${name}: the Toussaint break must include ${allSaints}`)
    }

    for (const off of year.daysOff) {
      const from = checkDate(off.from, `School year ${name}, day off`)
      const to = checkDate(off.to ?? off.from, `School year ${name}, day off from ${from}`)
      if (to < from) throw new Error(`School year ${name}: day off ${from} ends before it starts (${to})`)
      if (from < firstDay || to > lastDay) {
        throw new Error(`School year ${name}: day off ${from} is outside the year (${firstDay} to ${lastDay})`)
      }
      for (let day = from; day <= to; day = nextDate(day)) {
        const label = checkLabel(off.label, MAX_DAY_OFF_LABEL, `School year ${name}, day off ${day}`)
        if (seenDays.has(day)) throw new Error(`Day off ${day} is listed twice (${seenDays.get(day)} and ${label})`)
        seenDays.set(day, label)
        daysOff.push({ day, label, schoolYear: name })
      }
    }
    schoolYears.push({ name, firstDay, lastDay, toussaintEnd: toussaint[0].to ?? toussaint[0].from })
  }
  schoolYears.sort((a, b) => a.firstDay.localeCompare(b.firstDay))
  daysOff.sort((a, b) => a.day.localeCompare(b.day))
  return { schoolYears, daysOff }
}

function buildTopics(topics, topicsByLevel) {
  const labels = new Map(topics.map((t) => [t.id, t.label]))
  if (labels.size !== topics.length) throw new Error('TOPICS lists the same topic id twice')
  const extra = Object.keys(topicsByLevel).filter((level) => !LEVELS.includes(level))
  if (extra.length) throw new Error(`Unknown level ${extra.join(', ')} (the database knows ${LEVELS.join(', ')})`)
  const rows = []
  for (const level of LEVELS) {
    const ids = topicsByLevel[level]
    if (!ids?.length) throw new Error(`Level ${level} has no topic`)
    ids.forEach((topic, i) => {
      if (!labels.has(topic)) throw new Error(`Level ${level} lists topic "${topic}", which is not in TOPICS`)
      if (!/^[a-z][a-z-]*$/.test(topic)) throw new Error(`Topic id "${topic}": lowercase letters and dashes only`)
      if (ids.indexOf(topic) !== i) throw new Error(`Level ${level} lists topic ${topic} twice`)
      rows.push({ level, position: i + 1, topic, label: checkLabel(labels.get(topic), MAX_TOPIC_LABEL, `Topic ${topic}`) })
    })
  }
  return rows
}

// Each window runs from one bell to the next and holds as many back-to-back
// slots as fit (the same reading as dayRows in src/lib/rules.js). The result
// must give exactly the app's own start times (slotTimes = daySlotTimes), so
// a change on one side without the other stops here.
function buildSlotStarts(slotLengths, windows, lunch, slotTimes) {
  const rows = []
  for (const length of slotLengths) {
    if (!Number.isInteger(length) || length <= 0) throw new Error(`Slot length "${length}" is not a whole number of minutes`)
    const fromWindows = []
    for (const w of windows) {
      for (let t = minutes(w.start); t + length <= minutes(w.end); t += length) {
        if (t < minutes(lunch.end) && t + length > minutes(lunch.start)) {
          throw new Error(`${length} min: a slot at ${clock(t)} would overlap lunch (${lunch.start}-${lunch.end})`)
        }
        fromWindows.push({ slotMinutes: length, start: clock(t), periodStart: w.start, periodEnd: w.end })
      }
    }
    const app = slotTimes(length)
    const mine = fromWindows.map((r) => r.start)
    if (JSON.stringify(app) !== JSON.stringify(mine)) {
      throw new Error(`${length} min: the app's start times (${app.join(' ')}) differ from the bell windows (${mine.join(' ')})`)
    }
    rows.push(...fromWindows)
  }
  return rows
}

export function buildReferenceData({ years, topics, topicsByLevel, slotLengths, windows, lunch, slotTimes }) {
  return {
    ...buildYears(years),
    topics: buildTopics(topics, topicsByLevel),
    slotStarts: buildSlotStarts(slotLengths, windows, lunch, slotTimes),
  }
}

export const referenceDataFromApp = () =>
  buildReferenceData({
    years: SCHOOL_YEARS,
    topics: TOPICS,
    topicsByLevel: TOPICS_BY_LEVEL,
    slotLengths: SLOT_LENGTHS,
    windows: BOOKING_WINDOWS,
    lunch: LUNCH,
    slotTimes: daySlotTimes,
  })

// --- SQL -------------------------------------------------------------------------

// A SQL string literal. Quotes are doubled; control characters are refused
// (none belongs in a label).
export function sqlString(text) {
  // oxlint-disable-next-line no-control-regex -- matching control characters is the point
  if (/[\u0000-\u001f\u007f]/.test(text)) throw new Error(`"${text}" contains a control character`)
  return `'${text.replaceAll("'", "''")}'`
}

const values = (rows, render) => rows.map((r) => `    (${render(r)})`).join(',\n')

// The statements that bring the four tables in line with the JS. Safe to run
// again: unchanged rows stay, and closures (source 'closure') are never touched.
export function renderSyncSql({ schoolYears, daysOff, topics, slotStarts }) {
  const years = values(schoolYears, (y) =>
    `${sqlString(y.name)}, date ${sqlString(y.firstDay)}, date ${sqlString(y.lastDay)}, date ${sqlString(y.toussaintEnd)}`)
  const days = values(daysOff, (d) => `date ${sqlString(d.day)}, ${sqlString(d.label)}, ${sqlString(d.schoolYear)}`)
  const topicRows = values(topics, (t) =>
    `${sqlString(t.level)}, ${t.position}::smallint, ${sqlString(t.topic)}, ${sqlString(t.label)}`)
  const starts = values(slotStarts, (s) =>
    `${s.slotMinutes}::smallint, time ${sqlString(s.start)}, time ${sqlString(s.periodStart)}, time ${sqlString(s.periodEnd)}`)
  return `-- School years: add or update (stale years are removed after their days off).
merge into private.school_years as t
using (values
${years}
) as s (name, first_day, last_day, toussaint_end)
on t.name = s.name
when matched and (t.first_day, t.last_day, t.toussaint_end) is distinct from (s.first_day, s.last_day, s.toussaint_end) then
  update set first_day = s.first_day, last_day = s.last_day, toussaint_end = s.toussaint_end
when not matched then
  insert (name, first_day, last_day, toussaint_end) values (s.name, s.first_day, s.last_day, s.toussaint_end);

-- Days off from the calendar. A closure on the same date is left as it is.
merge into private.days_off as t
using (values
${days}
) as s (day, label, school_year)
on t.day = s.day
when matched and t.source = 'calendar' and (t.label, t.school_year) is distinct from (s.label, s.school_year) then
  update set label = s.label, school_year = s.school_year
when not matched by target then
  insert (day, label, source, school_year) values (s.day, s.label, 'calendar', s.school_year)
when not matched by source and t.source = 'calendar' then
  delete;

delete from private.school_years
 where name not in (${schoolYears.map((y) => sqlString(y.name)).join(', ')});

-- Topics per level, in order.
merge into private.topics as t
using (values
${topicRows}
) as s (level, position, topic, label)
on t.level = s.level and t.topic = s.topic
when matched and (t.position, t.label) is distinct from (s.position, s.label) then
  update set position = s.position, label = s.label
when not matched by target then
  insert (level, position, topic, label) values (s.level, s.position, s.topic, s.label)
when not matched by source then
  delete;

-- Slot start times for each length, with their bell period.
merge into private.slot_starts as t
using (values
${starts}
) as s (slot_minutes, start_time, period_start, period_end)
on t.slot_minutes = s.slot_minutes and t.start_time = s.start_time
when matched and (t.period_start, t.period_end) is distinct from (s.period_start, s.period_end) then
  update set period_start = s.period_start, period_end = s.period_end
when not matched by target then
  insert (slot_minutes, start_time, period_start, period_end) values (s.slot_minutes, s.start_time, s.period_start, s.period_end)
when not matched by source then
  delete;
`
}

const HEADER = `-- GENERATED by scripts/reference-data.mjs (npm run gen:reference) from
-- src/data/schoolCalendar.js, src/lib/topics.js and src/lib/rules.js.
-- Do not edit: change those files and run the generator again.`

export function renderMigration(data) {
  return `${HEADER}
-- Loads the official calendar, the topic lists and the bell grid into the
-- private reference tables (docs/architecture.md section 5).

-- Guard: once bookings exist, a new day off must go through private.cancel_day
-- (docs/architecture.md section 9, "Closures") so bookings on it are cancelled
-- with a kind e-mail. This generator doesn't do that yet: update it first.
do $guard$
begin
  if to_regclass('public.bookings') is not null then
    raise exception 'reference data: bookings exist; update scripts/reference-data.mjs to call private.cancel_day for new days off';
  end if;
end
$guard$;

${renderSyncSql(data)}`
}

// A weekday (Monday to Friday) inside the first school year that is not a day
// off: the test puts a pretend closure on it.
function aSchoolDay({ schoolYears, daysOff }) {
  const off = new Set(daysOff.map((d) => d.day))
  for (let day = schoolYears[0].firstDay; day <= schoolYears[0].lastDay; day = nextDate(day)) {
    const weekday = new Date(`${day}T00:00:00Z`).getUTCDay()
    if (weekday >= 1 && weekday <= 5 && !off.has(day)) return day
  }
  throw new Error('No school day in the first school year')
}

export function renderSyncTest(data) {
  const { schoolYears, daysOff, topics, slotStarts } = data
  const closureDay = aSchoolDay(data)
  const changedDay = daysOff[0].day
  const removedDay = daysOff.at(-1).day
  const yearsQ = values(schoolYears, (y) =>
    `${sqlString(y.name)}, date ${sqlString(y.firstDay)}, date ${sqlString(y.lastDay)}, date ${sqlString(y.toussaintEnd)}`)
  const daysQ = values(daysOff, (d) => `date ${sqlString(d.day)}, ${sqlString(d.label)}, ${sqlString(d.schoolYear)}`)
  const topicsQ = values(topics, (t) =>
    `${sqlString(t.level)}, ${t.position}::smallint, ${sqlString(t.topic)}, ${sqlString(t.label)}`)
  const startsQ = values(slotStarts, (s) =>
    `${s.slotMinutes}::smallint, time ${sqlString(s.start)}, time ${sqlString(s.periodStart)}, time ${sqlString(s.periodEnd)}`)
  // Each check compares the table with the JS data, both ways (set_eq).
  const checks = (when) => `select set_eq(
  $$ select name, first_day, last_day, toussaint_end from private.school_years $$,
  $$ values
${yearsQ} $$,
  'school years match schoolCalendar.js (${when})'
);
select set_eq(
  $$ select day, label, school_year from private.days_off where source = 'calendar' $$,
  $$ select * from (values
${daysQ}
     ) as v (day, label, school_year)
     where not exists (select 1 from private.days_off c where c.day = v.day and c.source = 'closure') $$,
  'calendar days off match schoolCalendar.js (${when})'
);
select set_eq(
  $$ select level, position, topic, label from private.topics $$,
  $$ values
${topicsQ} $$,
  'topics match topics.js (${when})'
);
select set_eq(
  $$ select slot_minutes, start_time, period_start, period_end from private.slot_starts $$,
  $$ values
${startsQ} $$,
  'slot start times match the bell grid in rules.js (${when})'
);`

  return `${HEADER}
-- Checks that the reference tables hold exactly what the JS files say, then
-- that running the import again restores calendar rows and keeps a closure.
-- Hand-written checks of the same tables: 11_reference_data.test.sql.
begin;
create extension if not exists pgtap with schema extensions;

select plan(11);

${checks('after the migrations')}

-- A sudden closure on a school day; another on a calendar day off (as if
-- the closure came first); one calendar day changed by hand; one level's
-- topics in reverse order; a slot start changed and another removed. Then
-- the import runs again.
insert into private.days_off (day, label, source)
  values (date ${sqlString(closureDay)}, 'Fermeture exceptionnelle', 'closure');
delete from private.days_off where day = date ${sqlString(removedDay)};
insert into private.days_off (day, label, source)
  values (date ${sqlString(removedDay)}, 'Fermeture exceptionnelle', 'closure');
update private.days_off set label = 'Changé à la main' where day = date ${sqlString(changedDay)};
update private.topics set position = 100 - position where level = ${sqlString(topics[0].level)};
update private.slot_starts set period_end = period_end + interval '5 minutes'
 where slot_minutes = ${slotStarts[0].slotMinutes} and start_time = time ${sqlString(slotStarts[0].start)};
delete from private.slot_starts
 where slot_minutes = ${slotStarts.at(-1).slotMinutes} and start_time = time ${sqlString(slotStarts.at(-1).start)};

${renderSyncSql(data)}
${checks('after a second import')}
select is(
  (select label || ' / ' || source from private.days_off where day = date ${sqlString(closureDay)}),
  'Fermeture exceptionnelle / closure',
  'a second import keeps a closure on a school day'
);
select is(
  (select label || ' / ' || source from private.days_off where day = date ${sqlString(removedDay)}),
  'Fermeture exceptionnelle / closure',
  'a second import keeps a closure on a date the calendar also lists'
);
select is(
  (select count(*)::int from private.days_off where source = 'closure'),
  2,
  'a second import adds or removes no closure'
);

select * from finish();
rollback;
`
}

// --- Files -----------------------------------------------------------------------

// The newest generated migration, or null.
export function latestReferenceMigration(dir = MIGRATIONS_DIR) {
  const names = readdirSync(dir).filter((n) => /^\d{14}_reference_data\.sql$/.test(n)).sort()
  return names.length ? `${dir}${names.at(-1)}` : null
}

// A migration timestamp (UTC, YYYYMMDDHHMMSS) later than every existing one,
// so the new file runs last.
function nextTimestamp(dir, now = new Date()) {
  const stamp = now.toISOString().replace(/\D/g, '').slice(0, 14)
  const latest = readdirSync(dir).map((n) => n.slice(0, 14)).filter((s) => /^\d{14}$/.test(s)).sort().at(-1)
  if (!latest || stamp > latest) return stamp
  // Same second or a clock behind the newest file: one second after it.
  const d = new Date(`${latest.slice(0, 4)}-${latest.slice(4, 6)}-${latest.slice(6, 8)}T${latest.slice(8, 10)}:${latest.slice(10, 12)}:${latest.slice(12, 14)}Z`)
  return new Date(d.getTime() + 1000).toISOString().replace(/\D/g, '').slice(0, 14)
}

function main(args) {
  const data = referenceDataFromApp()
  const migration = renderMigration(data)
  const syncTest = renderSyncTest(data)
  const latest = latestReferenceMigration()
  const migrationOk = latest !== null && readFileSync(latest, 'utf8') === migration
  const testOk = existsSync(SYNC_TEST_FILE) && readFileSync(SYNC_TEST_FILE, 'utf8') === syncTest

  if (args.includes('--check')) {
    if (migrationOk && testOk) return console.log('Reference data: up to date.')
    console.error('Reference data: out of date. Run `npm run gen:reference` and commit the new files.')
    process.exit(1)
  }
  if (migrationOk) {
    console.log(`Reference data unchanged: ${latest.slice(MIGRATIONS_DIR.length)} is up to date.`)
  } else {
    const file = `${MIGRATIONS_DIR}${nextTimestamp(MIGRATIONS_DIR)}${MIGRATION_SUFFIX}`
    writeFileSync(file, migration)
    console.log(`New migration: supabase/migrations/${file.slice(MIGRATIONS_DIR.length)}`)
  }
  if (!testOk) {
    writeFileSync(SYNC_TEST_FILE, syncTest)
    console.log('Rewrote supabase/tests/database/10_reference_data_sync.test.sql')
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main(process.argv.slice(2))
