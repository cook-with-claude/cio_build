// A throw-away repo with an invented private list, for the tests of
// scripts/private-names.mjs. They are in two files so that they run side by side.
import { execFileSync } from 'node:child_process'
import { cpSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { after, before, beforeEach } from 'node:test'

import { LIST } from '../scripts/private-names.mjs'

// Invented names. The address is cut in two so that this file passes the check.
export const NAMES = '# invented\nZéphyrin\nDu Testard\n'
export const SCHOOL = '@cpf' + '.edu.lb'
const made = []
let ready
export let repo

export const git = (...args) => execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false', ...args], { cwd: repo, stdio: 'pipe' })
export const write = (name, text) => writeFileSync(join(repo, name), text)

// One ready repo, copied for each test: quicker than building it every time.
before(() => {
  repo = mkdtempSync(join(tmpdir(), 'private-names-'))
  made.push(repo)
  git('init', '-b', 'main')
  mkdirSync(join(repo, '.claude'))
  write(LIST, NAMES)
  write('.gitignore', `${LIST}\n`)
  write('notes.md', 'one\ntwo\n')
  git('add', '-A')
  git('commit', '-m', 'start')
  git('update-ref', 'refs/remotes/origin/main', 'HEAD')
  ready = repo
})
beforeEach(() => {
  repo = mkdtempSync(join(tmpdir(), 'private-names-'))
  made.push(repo)
  cpSync(ready, repo, { recursive: true })
})
after(() => made.forEach((folder) => rmSync(folder, { recursive: true, force: true })))
