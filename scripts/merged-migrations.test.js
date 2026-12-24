import assert from 'node:assert/strict'
import { execFileSync, spawnSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { after, beforeEach, test } from 'node:test'
import { fileURLToPath } from 'node:url'

import { changedMigrations, isMerged } from './merged-migrations.mjs'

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

test('the hook blocks with exit code 2, and lets everything else through', () => {
  const hook = (file) => spawnSync(process.execPath, [SCRIPT, '--hook'], { input: JSON.stringify({ tool_input: { file_path: file } }), encoding: 'utf8' })
  const blocked = hook(migration('1_merged.sql'))
  assert.equal(blocked.status, 2)
  assert.match(blocked.stderr, /already on main/)
  assert.equal(hook(migration('2_new.sql')).status, 0)
  assert.equal(hook(join(repo, 'README.md')).status, 0)
})
