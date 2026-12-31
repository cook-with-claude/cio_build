import assert from 'node:assert/strict'
import { execFileSync, spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { after, beforeEach, test } from 'node:test'
import { fileURLToPath } from 'node:url'

import { changedMigrations, isMerged, TAKEN_OUT } from './merged-migrations.mjs'

const SCRIPT = fileURLToPath(new URL('merged-migrations.mjs', import.meta.url))
const made = []
let repo

const git = (...args) => execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false', ...args], { cwd: repo, stdio: 'pipe' })
const migration = (name) => join(repo, 'supabase', 'migrations', name)
const commit = () => { git('add', '-A'); git('commit', '-m', 'change') }

// A throw-away repo: one merged migration on "origin/main", then a branch.
beforeEach(() => {
  repo = mkdtempSync(join(tmpdir(), 'merged-migrations-'))
  made.push(repo)
  git('init', '-b', 'main')
  mkdirSync(join(repo, 'supabase', 'migrations'), { recursive: true })
  writeFileSync(migration('1_merged.sql'), 'select 1;\n')
  writeFileSync(join(repo, 'other.sql'), 'select 1;\n')
  commit()
  git('update-ref', 'refs/remotes/origin/main', 'HEAD')
  git('switch', '-c', 'work')
})
after(() => made.forEach((folder) => rmSync(folder, { recursive: true, force: true })))

test('a new migration, edited as often as needed before its merge, is fine', () => {
  writeFileSync(migration('2_new.sql'), 'select 2;\n')
  commit()
  writeFileSync(migration('2_new.sql'), 'select 3;\n')
  writeFileSync(join(repo, 'other.sql'), 'select 3;\n')
  commit()
  assert.deepEqual(changedMigrations(repo), [])
  assert.equal(isMerged(migration('2_new.sql')), false)
  assert.equal(isMerged(migration('3_not_written_yet.sql')), false)
  assert.equal(isMerged(join(repo, 'other.sql')), false)
})

test('editing, renaming or deleting a merged one is caught', () => {
  const merged = ['supabase/migrations/1_merged.sql']
  assert.equal(isMerged(migration('1_merged.sql')), true)
  writeFileSync(migration('1_merged.sql'), 'select 9;\n')
  commit()
  assert.deepEqual(changedMigrations(repo), merged)
  git('reset', '--hard', 'origin/main')
  renameSync(migration('1_merged.sql'), migration('1_renamed.sql'))
  commit()
  assert.deepEqual(changedMigrations(repo), merged)
  git('reset', '--hard', 'origin/main')
  rmSync(migration('1_merged.sql'))
  commit()
  assert.deepEqual(changedMigrations(repo), merged)
})

test('a migration merged by someone else meanwhile is not this branch\'s change', () => {
  git('switch', 'main')
  writeFileSync(migration('2_theirs.sql'), 'select 2;\n')
  commit()
  git('update-ref', 'refs/remotes/origin/main', 'HEAD')
  git('switch', 'work')
  assert.deepEqual(changedMigrations(repo), [])
})

test('a wrong calendar file, never sent, can be deleted once it is on the list, and nothing more', () => {
  const calendar = '2_reference_data.sql'
  const path = `supabase/migrations/${calendar}`
  git('switch', 'main')
  writeFileSync(migration(calendar), 'select 2;\n')
  commit()
  git('update-ref', 'refs/remotes/origin/main', 'HEAD')
  git('switch', '-C', 'work')
  const changed = (...takenOut) => changedMigrations(repo, 'origin/main', takenOut)

  writeFileSync(migration(calendar), 'select 9;\n')
  commit()
  assert.deepEqual(changed(calendar), [path]) // edited, not deleted
  git('reset', '--hard', 'origin/main')
  rmSync(migration(calendar))
  rmSync(migration('1_merged.sql'))
  commit()
  assert.deepEqual(changed(calendar), ['supabase/migrations/1_merged.sql'])
  assert.deepEqual(changed(), ['supabase/migrations/1_merged.sql', path])
  assert.deepEqual(changed(calendar, '1_merged.sql'), ['supabase/migrations/1_merged.sql']) // calendar files only

  // The real repair: the corrected file, almost the same, comes with the deletion.
  git('switch', 'main')
  const days = Array.from({ length: 40 }, (_, i) => `select ${i};\n`).join('')
  writeFileSync(migration(calendar), days)
  commit()
  git('update-ref', 'refs/remotes/origin/main', 'HEAD')
  git('switch', '-C', 'work')
  rmSync(migration(calendar))
  writeFileSync(migration('3_reference_data.sql'), days.replace('select 7;', 'select 8;'))
  commit()
  assert.deepEqual(changed(calendar), [])
  assert.deepEqual(changed(), [path])
})

test('a file on the list is really gone', () => {
  for (const name of TAKEN_OUT) assert.equal(existsSync(new URL(`../supabase/migrations/${name}`, import.meta.url)), false, name)
})

test('a merged file deleted on this PC only is still locked', () => {
  rmSync(migration('1_merged.sql'))
  assert.equal(isMerged(migration('1_merged.sql')), true)
})

test('other capitals in the path open the same file on Windows, and are caught too', (t) => {
  const file = join(repo, 'Supabase', 'Migrations', '1_MERGED.sql')
  if (!existsSync(file)) return t.skip('this disk tells capitals apart')
  assert.equal(isMerged(file), true)
})

test('the hook blocks with exit code 2, and lets everything else through', () => {
  const hook = (file) => spawnSync(process.execPath, [SCRIPT, '--hook'], { input: JSON.stringify({ tool_input: { file_path: file } }), encoding: 'utf8' })
  const blocked = hook(migration('1_merged.sql'))
  assert.equal(blocked.status, 2)
  assert.match(blocked.stderr, /already on main/)
  assert.equal(hook(migration('2_new.sql')).status, 0)
  assert.equal(hook(join(repo, 'README.md')).status, 0)
})
