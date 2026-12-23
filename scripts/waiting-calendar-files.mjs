// Before « Send to cio-dev » sends anything: is more than one calendar file waiting?
// Each one cancels the appointments on its new days off, even if the next file
// corrects it, and no migration can see the next (Codex #4 S2; docs/runbook.md,
// « The calendar changes »).
//
//   npx supabase db push --linked --dry-run --output-format json > waiting.txt
//   node scripts/waiting-calendar-files.mjs waiting.txt [--several-ok]
//
// Reads the CLI's own summary, the line of JSON with "dryRun": true (printed only
// with --output-format json, except when an AI agent runs it). Anything it
// can't read stops the send: a new version of the CLI must not skip this check.

import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const MIGRATION = /^\d{14}_[A-Za-z0-9_-]+\.sql$/

// The migrations waiting, or an error if the output isn't what we know.
export function waitingMigrations(output) {
  const summaries = output.split(/\r?\n/).filter((line) => line.startsWith('{')).flatMap((line) => {
    try {
      return [JSON.parse(line)]
    } catch {
      return []
    }
  }).filter((summary) => summary?.dryRun === true)
  if (summaries.length !== 1) throw new Error('no summary of the dry run (did the Supabase CLI change?)')
  const { upToDate, migrations, seeds } = summaries[0]
  // supabase/seed.sql is for test databases only: it empties days_closed.
  if (!Array.isArray(seeds) || seeds.length) throw new Error('the seed file must never be sent to a hosted project')
  if (typeof upToDate !== 'boolean' || !Array.isArray(migrations) || upToDate !== (migrations.length === 0)) {
    throw new Error('the summary doesn\'t say clearly what is waiting (did the Supabase CLI change?)')
  }
  const odd = migrations.filter((name) => typeof name !== 'string' || !MIGRATION.test(name))
  if (odd.length) throw new Error(`not a migration file name: ${odd.join(', ')}`)
  if (new Set(migrations).size !== migrations.length) throw new Error('the same file is listed twice')
  return migrations
}

export const calendarFiles = (migrations) => migrations.filter((name) => name.endsWith('_reference_data.sql'))

function main([file, option]) {
  try {
    const calendars = calendarFiles(waitingMigrations(readFileSync(file, 'utf8')))
    if (calendars.length > 1 && option !== '--several-ok') {
      throw new Error(`several calendar files are waiting (${calendars.join(', ')}). Each one cancels appointments, even if the next corrects it: docs/runbook.md, « The calendar changes »`)
    }
    console.log(`Calendar files waiting: ${calendars.length}`)
  } catch (error) {
    console.error(`::error::Nothing was sent: ${error.message}`)
    process.exit(1)
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main(process.argv.slice(2))
