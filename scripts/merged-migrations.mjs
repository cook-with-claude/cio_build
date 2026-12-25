// The lock on merged migrations: once a file in supabase/migrations is on main,
// it is never edited, renamed or deleted; a change is a new migration.
// A database that already ran the file would never see the edit.
// One exception, on Nadim's word: TAKEN_OUT, below.
//
//   node scripts/merged-migrations.mjs         CI: checks the whole branch
//   node scripts/merged-migrations.mjs --hook  Claude Code, before each edit
//                                              (.claude/settings.json)
//
// The hook gives the answer early, but only sees Claude's own edit tools on a
// PC. CI is the real lock: it sees every change, whoever made it.

import { execFileSync } from 'node:child_process'
import { existsSync, readFileSync, realpathSync } from 'node:fs'
import { basename, dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const FOLDER = 'supabase/migrations/'
const MAIN = 'origin/main'

// Calendar files with a wrong day, deleted before any project received them
// (docs/runbook.md, « The calendar changes »): a later file can't correct them,
// because the wrong day would still cancel its appointments. Add the file's name
// here in the pull request that deletes it, only when Nadim says so and
// « Send to cio-dev », preview, still lists it as waiting. The corrected calendar comes in a new file.
export const TAKEN_OUT = []

const RULE = 'A merged migration is never changed: write a new one (.claude/rules/database.md).'

const git = (cwd, ...args) => execFileSync('git', args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })

// Merged migrations that this branch edits, renames or deletes.
export function changedMigrations(cwd, main = MAIN, takenOut = TAKEN_OUT) {
  const allowed = (status, file) =>
    status === 'D' && file.endsWith('_reference_data.sql') && takenOut.includes(basename(file))
  return git(cwd, 'diff', '--name-status', '--no-renames', '--diff-filter=a', `${main}...HEAD`, '--', `:/${FOLDER}*.sql`)
    .split('\n').filter(Boolean).map((line) => line.split('\t'))
    .filter(([status, file]) => !allowed(status, file))
    .map(([, file]) => file)
}

// Is this file a migration that is already on main?
export function isMerged(file, main = MAIN) {
  if (!existsSync(dirname(file))) return false
  // The names as they are on the disk: Windows also opens « Supabase/Migrations ».
  const real = existsSync(file) ? realpathSync.native(file) : join(realpathSync.native(dirname(file)), basename(file))
  const folder = dirname(real)
  if (!real.endsWith('.sql') || !`${folder.replaceAll('\\', '/')}/`.endsWith(`/${FOLDER}`)) return false
  return git(folder, 'ls-tree', '--name-only', main, '--', `./${basename(real)}`).trim() !== ''
}

function main([mode]) {
  if (mode === '--hook') {
    const file = JSON.parse(readFileSync(0, 'utf8')).tool_input?.file_path ?? ''
    if (!isMerged(file)) return
    console.error(`${basename(file)} is already on main. ${RULE}`)
    process.exit(2) // 2 = Claude Code blocks the edit and shows Claude the message
  }
  const changed = changedMigrations(process.cwd())
  if (changed.length) {
    console.error(`::error::${changed.join(', ')}: already on main. ${RULE}`)
    process.exit(1)
  }
  console.log('No merged migration was changed.')
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) main(process.argv.slice(2))
