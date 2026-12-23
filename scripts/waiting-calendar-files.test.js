import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'

import { calendarFiles, waitingMigrations } from './waiting-calendar-files.mjs'

// What the CLI (3.7.0) prints with --output-format json, around its summary.
const output = (migrations, more = {}) => [
  'DRY RUN: migrations will *not* be pushed to the database.',
  'Skipping migration .gitkeep... (file name must match pattern "<timestamp>_name.sql")',
  ...(migrations.length ? ['Would push these migrations:', ...migrations.map((m) => ` • ${m}`)] : []),
  JSON.stringify({ upToDate: migrations.length === 0, dryRun: true, migrations, seeds: [], roles: [], ...more }),
  'A new version of Supabase CLI is available: v3.8.0 (currently installed v3.7.0)',
].join('\n')

const calendar = '20270101000000_reference_data.sql'
const second = '20270102000000_reference_data.sql'
const other = '20270103000000_other_change.sql'

test('the calendar files among the migrations waiting', () => {
  assert.deepEqual(waitingMigrations(output([])), [])
  assert.deepEqual(calendarFiles(waitingMigrations(output([calendar, other]))), [calendar])
  assert.deepEqual(calendarFiles(waitingMigrations(output([calendar, second, other]))), [calendar, second])
})

// The CLI prints plain text without that option: every send would be refused.
test('« Send to cio-dev » asks the CLI for its JSON summary', () => {
  const workflow = readFileSync(new URL('../.github/workflows/send-to-cio-dev.yml', import.meta.url), 'utf8')
  assert.match(workflow, /db push --linked --dry-run --output-format json > waiting\.txt/)
})

test('anything unclear is an error, never « nothing is waiting »', () => {
  assert.throws(() => waitingMigrations(''), /no summary/)
  assert.throws(() => waitingMigrations('Remote database is up to date.'), /no summary/)
  assert.throws(() => waitingMigrations(`Would push these migrations:\n • ${calendar}\n • ${second}`), /no summary/)
  assert.throws(() => waitingMigrations(output([calendar, 'migration 2 (new format)'])), /not a migration file name/)
  assert.throws(() => waitingMigrations(output([calendar, calendar])), /listed twice/)
  assert.throws(() => waitingMigrations(output([calendar], { upToDate: true })), /doesn't say clearly/)
  assert.throws(() => waitingMigrations(output([], { migrations: undefined })), /doesn't say clearly/)
  assert.throws(() => waitingMigrations(output([calendar], { seeds: ['supabase/seed.sql'] })), /seed file must never be sent/)
})
