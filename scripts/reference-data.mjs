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
// Every calendar change: edit schoolCalendar.js, run `npm run gen:reference`,
// commit both files, then apply the migration. It cancels the appointments on a
// new day off: docs/runbook.md, « The calendar changes ».

import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

import { SCHOOL_YEARS } from '../src/data/schoolCalendar.js'
import { TOPICS, TOPICS_BY_LEVEL } from '../src/lib/topics.js'
import { BOOKING_WINDOWS, daySlotTimes, LUNCH, SLOT_LENGTHS } from '../src/lib/rules.js'
import { isCleanText } from '../src/lib/text.js'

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
  // No $ or \ (the generated SQL quotes labels inside $$ … $$), and nothing the
  // database refuses (private.add_holiday checks the same). None belongs in a
  // French label.
  if (/[$\\]/.test(label) || !isCleanText(label, max)) {
    throw new Error(`${what}: the label contains $, \\, an invisible character or a space at either end`)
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
    // A typo in a year would change the name too (security audit).
    if (Number(lastDay.slice(0, 4)) !== Number(firstDay.slice(0, 4)) + 1) {
      throw new Error(`School year ${name}: it must end the year after it starts, not go from ${firstDay} to ${lastDay}`)
    }
    // Students' classes refer to the name: it follows the dates, so it can't change.
    if (name !== `${firstDay.slice(0, 4)}-${lastDay.slice(0, 4)}`) {
      throw new Error(`School year ${name}: its days go from ${firstDay} to ${lastDay}, so its name must be ${firstDay.slice(0, 4)}-${lastDay.slice(0, 4)}`)
    }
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

// The statement that brings the four tables in line with the JS, all or nothing.
// Safe to run again: unchanged rows stay, and closures (source 'closure') are
// never undone. It refuses, and changes nothing:
//   - new bells while times are open from today on (bell_grid_has_slots);
//   - a school year made shorter while appointments are left on the days taken
//     out (day_off_has_bookings, private.calendar_guard): run the closure line on
//     those days first (docs/runbook.md);
//   - a new day off with a meeting given in person on it (holiday_has_meetings):
//     close that day by hand first (docs/runbook.md);
//   - a school year taken out while bookings would be left outside every year
//     (school_year_has_bookings).
export function renderSyncSql({ schoolYears, daysOff, topics, slotStarts }) {
  const years = values(schoolYears, (y) =>
    `${sqlString(y.name)}, date ${sqlString(y.firstDay)}, date ${sqlString(y.lastDay)}, date ${sqlString(y.toussaintEnd)}`)
  const days = values(daysOff, (d) => `date ${sqlString(d.day)}, ${sqlString(d.label)}, ${sqlString(d.schoolYear)}`)
  const topicRows = values(topics, (t) =>
    `${sqlString(t.level)}, ${t.position}::smallint, ${sqlString(t.topic)}, ${sqlString(t.label)}`)
  const starts = values(slotStarts, (s) =>
    `${s.slotMinutes}::smallint, time ${sqlString(s.start)}, time ${sqlString(s.periodStart)}, time ${sqlString(s.periodEnd)}`)
  const yearNames = schoolYears.map((y) => sqlString(y.name)).join(', ')
  return `do $import$
declare
  off          record;
  listed       date[] := '{}';
  grid_changes int;
  at_moment    timestamptz;  -- the import's one clock, read once its locks are held
  today        date;
begin
  -- Nobody books, cancels or opens a time meanwhile.
  perform private.lock_settings_alone();
  -- The days already closed for students, under the calendar they closed with.
  at_moment := private.settle_before_import();
  today := (at_moment at time zone 'Asia/Beirut')::date;

  -- School years: add or update (stale years are removed after their days off).
  merge into private.school_years as t
  using (values
${years}
  ) as s (name, first_day, last_day, toussaint_end)
  on t.name = s.name
  when matched and (t.first_day, t.last_day, t.toussaint_end) is distinct from (s.first_day, s.last_day, s.toussaint_end) then
    update set first_day = s.first_day, last_day = s.last_day, toussaint_end = s.toussaint_end
  when not matched then
    insert (name, first_day, last_day, toussaint_end) values (s.name, s.first_day, s.last_day, s.toussaint_end);

  -- Days off from the calendar. A new one goes through private.add_holiday, which
  -- cancels the appointments on it. A closure on the same date stays one: it
  -- only learns the holiday's name (private.reopen_closure gives the holiday back).
  for off in
    select s.day, s.label, s.school_year
      from (values
${days}
      ) as s (day, label, school_year)
     order by s.day
  loop
    listed := listed || off.day;
    if exists (select 1 from private.days_off t where t.day = off.day) then
      update private.days_off t set label = off.label, school_year = off.school_year
       where t.day = off.day and t.source = 'calendar'
         and (t.label, t.school_year) is distinct from (off.label, off.school_year);
      update private.days_off t
         set holiday = off.label, label = private.closure_label(t.day, off.label)
       where t.day = off.day and t.source = 'closure' and t.holiday is distinct from off.label;
    else
      raise notice '%', private.add_holiday(off.day, off.label, off.school_year, at_moment);
    end if;
  end loop;
  delete from private.days_off t where t.source = 'calendar' and t.day <> all (listed);
  update private.days_off t
     set holiday = null, label = private.closure_label(t.day, null)
   where t.holiday is not null and t.day <> all (listed);

  -- A year taken out while bookings would be left outside every school year: its
  -- own, or some left behind when its first or last day changed. The year-end
  -- deletion would never find them.
  if exists (select 1 from private.school_years y where y.name not in (${yearNames}))
     and exists (select 1 from public.bookings b
                  where not exists (select 1 from private.school_years k
                                     where k.name in (${yearNames}) and b.date between k.first_day and k.last_day)) then
    raise exception 'school_year_has_bookings';
  end if;
  delete from private.school_years where name not in (${yearNames});

  -- Free times on days no longer in a school year: she opens them again herself if
  -- the days come back (Nadim, 2026-12-23). Her protected time stays.
  perform private.remove_free_times(x.date)
    from (select distinct s.date from public.slots s
           where s.date >= today and not private.is_school_day(s.date)) x;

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
  get diagnostics grid_changes = row_count;
  -- Times already opened on the old bells would stay bookable across a new one.
  if grid_changes > 0 and exists (select 1 from public.slots s where s.date >= today) then
    raise exception 'bell_grid_has_slots';
  end if;
end
$import$;
`
}

const HEADER = `-- GENERATED by scripts/reference-data.mjs (npm run gen:reference) from
-- src/data/schoolCalendar.js, src/lib/topics.js and src/lib/rules.js.
-- Do not edit: change those files and run the generator again.`

export function renderMigration(data) {
  return `${HEADER}
-- Loads the official calendar, the topic lists and the bell grid into the
-- private reference tables (docs/architecture.md section 5).

-- A new day off cancels the appointments on it, for good (private.add_holiday,
-- docs/architecture.md 8.3 and 9): look first (docs/runbook.md, « The calendar
-- changes »).

${renderSyncSql(data)}`
}

const isWeekday = (day) => ![0, 6].includes(new Date(`${day}T00:00:00Z`).getUTCDay())

// The school days of the first school year.
function firstYearSchoolDays({ schoolYears, daysOff }) {
  const off = new Set(daysOff.map((d) => d.day))
  const days = []
  for (let day = schoolYears[0].firstDay; day <= schoolYears[0].lastDay; day = nextDate(day)) {
    if (isWeekday(day) && !off.has(day)) days.push(day)
  }
  if (!days.length) throw new Error('No school day in the first school year')
  return days
}

// The day off the test takes out, then finds again with an appointment on it: the
// last one of the first school year that falls on a weekday.
function aWeekdayOff({ schoolYears, daysOff }) {
  const day = daysOff.findLast((d) => d.schoolYear === schoolYears[0].name && isWeekday(d.day))?.day
  if (!day) throw new Error('No day off on a weekday in the first school year')
  return day
}

export function renderSyncTest(data) {
  const { schoolYears, daysOff, topics, slotStarts } = data
  const schoolDays = firstYearSchoolDays(data)
  const closureDay = schoolDays[0]  // the test puts a pretend closure on it
  const changedDay = daysOff[0].day
  const removedDay = daysOff.at(-1).day
  const bookedDay = aWeekdayOff(data)
  const openDay = schoolDays.findLast((day) => day < bookedDay)
  const slot = slotStarts[0]
  // Other calendars the test imports: the first year ending the day before its last
  // school day; the next year alone.
  const lastSchoolDay = schoolDays.at(-1)
  const first = schoolYears[0]
  const shorterYear = {
    ...data,
    schoolYears: schoolYears.map((y) => (y === first ? { ...y, lastDay: schoolDays.at(-2) } : y)),
    daysOff: daysOff.filter((d) => d.schoolYear !== first.name || d.day <= schoolDays.at(-2)),
  }
  const nextYearOnly = {
    ...data,
    schoolYears: [{ name: '2098-2099', firstDay: '2098-09-15', lastDay: '2099-06-30', toussaintEnd: '2098-11-02' }],
    daysOff: [{ day: '2098-11-02', label: 'Fête test', schoolYear: '2098-2099' }],
  }
  const otherImport = (name, other) => `create function pg_temp.${name}() returns void language plpgsql as $f$
begin
  execute $sync$
${renderSyncSql(other)}$sync$;
end
$f$;
`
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

select plan(37);

-- Commit-time checks run at the end of each statement.
set constraints all immediate;

-- The import, as in the migration.
create function pg_temp.import() returns void language plpgsql as $f$
begin
  execute $sync$
${renderSyncSql(data)}$sync$;
end
$f$;
${otherImport('short_import', shorterYear)}${otherImport('next_year_import', nextYearOnly)}
${checks('after the migrations')}

-- A sudden closure on a school day; another on a calendar day off (as if
-- the closure came first); one calendar day changed by hand; one level's
-- topics in reverse order; a slot start changed and another removed. Then
-- the import runs again.
insert into private.closures (closure, day, label, created_at)
values (901, date ${sqlString(closureDay)}, null, now()), (902, date ${sqlString(removedDay)}, 'Grève', now());
insert into private.days_off (day, label, source)
  values (date ${sqlString(closureDay)}, 'Fermeture exceptionnelle', 'closure');
delete from private.days_off where day = date ${sqlString(removedDay)};
insert into private.days_off (day, label, source)
  values (date ${sqlString(removedDay)}, 'Grève', 'closure');
update private.days_off set label = 'Changé à la main' where day = date ${sqlString(changedDay)};
update private.topics set position = 100 - position where level = ${sqlString(topics[0].level)};
update private.slot_starts set period_end = period_end + interval '5 minutes'
 where slot_minutes = ${slotStarts[0].slotMinutes} and start_time = time ${sqlString(slotStarts[0].start)};
delete from private.slot_starts
 where slot_minutes = ${slotStarts.at(-1).slotMinutes} and start_time = time ${sqlString(slotStarts.at(-1).start)};

select pg_temp.import();

${checks('after a second import')}
select is(
  (select label || ' / ' || source from private.days_off where day = date ${sqlString(closureDay)}),
  'Fermeture exceptionnelle / closure',
  'a second import keeps a closure on a school day'
);
select is(
  (select label || ' / ' || source from private.days_off where day = date ${sqlString(removedDay)}),
  'Grève / closure',
  'a second import keeps a closure on a date the calendar also lists, with its own name'
);
select is(
  (select holiday from private.days_off where day = date ${sqlString(removedDay)}),
  ${sqlString(daysOff.at(-1).label)},
  'and tells it about the holiday it covers'
);
select is(
  (select count(*)::int from private.days_off where source = 'closure'),
  2,
  'a second import adds or removes no closure'
);

-- A holiday added after bookings: ${bookedDay} is a school day until the import, with a
-- meeting on it (one given in person needs no account). The clock is set
-- before it, inside this rolled-back transaction only.
create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$ select (date ${sqlString(openDay)} - 1 + time '10:00') at time zone 'Asia/Beirut' $$;
delete from private.closures where day = date ${sqlString(bookedDay)};
delete from private.days_off where day = date ${sqlString(bookedDay)};
with s as (
  insert into public.slots (date, start_time, end_time, kind)
  values (date ${sqlString(bookedDay)}, time ${sqlString(slot.start)}, time ${sqlString(slot.start)} + interval '${slot.slotMinutes} minutes', 'open')
  returning *),
b as (
  insert into public.bookings (source, slot_id, date, start_time, end_time, status, request_id)
  select 'in_person', s.id, s.date, s.start_time, s.end_time, 'confirmed', gen_random_uuid() from s
  returning *)
insert into public.slot_holds (slot_id, booking_id, position) select b.slot_id, b.id, 1 from b;
select is(private.is_school_day(date ${sqlString(bookedDay)}), true, 'setup: a school day with a meeting on it');

select throws_ok('select pg_temp.import()', 'P0001', 'holiday_has_meetings', 'a new day off with a meeting given in person on it: refused');
select is((select status from public.bookings where date = date ${sqlString(bookedDay)}), 'confirmed', 'and the meeting stays');
select isnt((select max(l) from private.close_days(date ${sqlString(bookedDay)}, 1, private.closure_code(date ${sqlString(bookedDay)}, 1, null, private.now_local())) l), null, 'the day closed by hand first');
select lives_ok('select pg_temp.import()', 'then the import goes through');
select is((select holiday from private.days_off where day = date ${sqlString(bookedDay)}), ${sqlString(daysOff.find((d) => d.day === bookedDay).label)}, 'and the closure learns the holiday''s name');
select isnt((select max(l) from private.reopen_closure((select closure from private.closures where day = date ${sqlString(bookedDay)})) l), null, 'the closure can be called off');
select is(
  (select concat_ws(' ', b.status, b.cancelled_by, (select count(*) from public.slot_holds h where h.booking_id = b.id))
     from public.bookings b where b.date = date ${sqlString(bookedDay)}),
  'cancelled school 0',
  'the meeting is cancelled, by the school'
);
select is(
  (select source from private.days_off where day = date ${sqlString(bookedDay)}),
  'calendar',
  'the day is an ordinary holiday'
);
select is_empty($$ select 1 from public.slots where date = date ${sqlString(bookedDay)} $$, 'and its open time is gone');

-- New bells while a time is open (${openDay}): refused, and nothing is changed.
insert into public.slots (date, start_time, end_time, kind)
values (date ${sqlString(openDay)}, time ${sqlString(slot.start)}, time ${sqlString(slot.start)} + interval '${slot.slotMinutes} minutes', 'open');
update private.slot_starts set period_end = period_end + interval '5 minutes'
 where slot_minutes = ${slot.slotMinutes} and start_time = time ${sqlString(slot.start)};
update private.days_off set label = 'Changé à la main' where day = date ${sqlString(changedDay)};
select throws_ok('select pg_temp.import()', 'P0001', 'bell_grid_has_slots', 'new bells are refused while a time is open');
select is((select label from private.days_off where day = date ${sqlString(changedDay)}), 'Changé à la main', 'and nothing else was imported');
update private.slot_starts set period_end = period_end - interval '5 minutes'
 where slot_minutes = ${slot.slotMinutes} and start_time = time ${sqlString(slot.start)};

-- Two closures with no name of their own, shown under a holiday's: one the
-- calendar no longer has, one it calls otherwise now.
update private.closures set label = null where closure in (901, 902);
update private.days_off set label = 'Fête déplacée', holiday = 'Fête déplacée' where day = date ${sqlString(closureDay)};
update private.days_off set label = 'Ancien nom', source = 'closure', school_year = null, holiday = 'Ancien nom'
 where day = date ${sqlString(removedDay)};
select pg_temp.import();
select is((select concat_ws(' / ', label, source, holiday) from private.days_off where day = date ${sqlString(closureDay)}),
  'Fermeture exceptionnelle / closure', 'a holiday that moved away: the closure stays, without its name');
select is((select concat_ws(' / ', label, source, holiday) from private.days_off where day = date ${sqlString(removedDay)}),
  ${sqlString(daysOff.at(-1).label)} || ' / closure / ' || ${sqlString(daysOff.at(-1).label)}, 'a holiday renamed: the closure follows');

-- A name someone chose stays, even when the holiday had the same one (Codex #4 S4).
update private.closures set label = 'Grève' where closure = 901;
update private.days_off set label = 'Grève', holiday = 'Grève' where day = date ${sqlString(closureDay)};
select pg_temp.import();
select is((select concat_ws(' / ', label, source, holiday) from private.days_off where day = date ${sqlString(closureDay)}),
  'Grève / closure', 'a name chosen for the closure stays when the holiday of the same name moves');

-- Codex #4 B3: the whole calendar loaded on a day whose next days are holidays: no list is due for them.
delete from private.days_closed;
delete from public.slot_holds; delete from public.bookings; delete from public.slots;
delete from private.closures; delete from private.days_off; delete from private.school_years;
create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$ select (date ${sqlString(bookedDay)} - 2 + time '23:00') at time zone 'Asia/Beirut' $$;
select pg_temp.import();
select is_empty($$ select 1 from private.days_closed $$, 'a calendar loaded for the first time records no closed day');

-- Codex #4 B1: the year ends earlier by mistake, just after a day's cutoff, then is put right.
create or replace function private.now_moment()
returns timestamptz
language sql
volatile
set search_path = ''
as $$ select (date ${sqlString(lastSchoolDay)} - 2 + time '23:00') at time zone 'Asia/Beirut' $$;
insert into public.slots (date, start_time, end_time, kind)
select date ${sqlString(lastSchoolDay)}, s.start_time, s.start_time + s.slot_minutes * interval '1 minute', case when s.n = 1 then 'open' else 'protected' end
  from (select x.*, row_number() over (order by x.start_time) n from private.slot_starts x where x.slot_minutes = ${slot.slotMinutes}) s where s.n <= 3;
-- (The third: protected before a meeting that was cancelled since; it shows as open.)
update public.slots s set kind = 'open', before_meeting = 'protected'
 where s.date = date ${sqlString(lastSchoolDay)} and s.start_time = (select max(x.start_time) from public.slots x where x.date = s.date);
select pg_temp.short_import();
select is(private.is_school_day(date ${sqlString(lastSchoolDay)}), false, 'setup: the last school day is out of the year');
select pg_temp.import();
select is(
  (select to_char(closed_at at time zone 'Asia/Beirut', 'YYYY-MM-DD HH24:MI') from private.days_closed where day = date ${sqlString(lastSchoolDay)}),
  (select to_char(date ${sqlString(lastSchoolDay)} - 2 + cutoff_time, 'YYYY-MM-DD HH24:MI') from public.settings),
  'the day closed before the mistake stays recorded as closed at its real hour');
select is((select string_agg(kind, ',') from public.slots where date = date ${sqlString(lastSchoolDay)}), 'protected,protected',
  'her free time there is gone, her protected time stays');

-- Second pass, B2: a year can't be called anything else than its two years.
select throws_ok($$ update private.school_years set name = '1999-2000' $$, '23514', null, 'a school year can''t be renamed');
select throws_ok($$ update private.school_years set last_day = last_day + interval '1 year',
  name = extract(year from first_day)::int || '-' || extract(year from last_day)::int + 1 where name = ${sqlString(first.name)} $$, '23514', null, 'nor last two years, even with the name to match');

-- Codex #4 B4: a year can't be taken out while it holds bookings.
insert into public.bookings (source, date, start_time, end_time, status, cancelled_by, request_id)
values ('in_person', date ${sqlString(schoolDays[0])}, time ${sqlString(slot.start)}, time ${sqlString(slot.start)} + interval '25 minutes', 'cancelled', 'counselor', gen_random_uuid());
select throws_ok('select pg_temp.next_year_import()', 'P0001', 'school_year_has_bookings', 'a year that still holds bookings isn''t taken out');
update private.school_years set first_day = first_day + 1 where name = ${sqlString(first.name)};
select throws_ok('select pg_temp.next_year_import()', 'P0001', 'school_year_has_bookings', 'nor one whose bookings were left before its start, when it was made to start later');
update private.school_years set last_day = date ${sqlString(schoolDays.at(-3))} where name = ${sqlString(first.name)};
update public.bookings set date = date ${sqlString(lastSchoolDay)};
select throws_ok('select pg_temp.next_year_import()', 'P0001', 'school_year_has_bookings', 'nor one whose bookings were left after its end, when it was made shorter');
delete from public.bookings;
select lives_ok('select pg_temp.next_year_import()', 'once they are deleted, it can be');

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
