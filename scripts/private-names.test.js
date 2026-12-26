import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'

import { git, NAMES, repo, SCHOOL, write } from '../test/private-names-repo.js'
import { addedLines, check, find, folders, LIST, readList } from './private-names.mjs'

const SCRIPT = fileURLToPath(new URL('private-names.mjs', import.meta.url))
const names = readList(NAMES)
const places = (command, cwd = repo) => check(command, cwd).places

test('a name is found whatever its accents, capitals and separators, but only as a whole word', () => {
  for (const text of ['Zéphyrin', 'mme ZEPHYRIN,', 'Ze\u0301phyrin', 'du-testard.pdf', 'DuTestard', 'du  Testard']) assert.equal(find(text, names), 'name', text)
  for (const text of ['Zéphyrine', 'du test', 'testard', '', 'la conseillère']) assert.equal(find(text, names), null, text)
})

test('a school address is found, the school domain alone and test addresses are fine', () => {
  assert.equal(find(`write to eleve.test${SCHOOL}.`, []), 'address')
  for (const text of ['rdv.cpf.edu.lb', SCHOOL, 'eleve.test1@example.test', `x${SCHOOL}x`]) assert.equal(find(text, []), null, text)
})

test('added lines keep their file and number, even when a line looks like a header', () => {
  const diff = '--- a/x.md\n+++ b/x.md\n@@ -0,0 +4,2 @@\n+++ trap\n+last\n--- a/y.md\n+++ b/y.md\n@@ -1 +1 @@\n-old\n+new\n'
  assert.deepEqual(addedLines(diff), [
    { where: 'x.md:4', text: '++ trap' }, { where: 'x.md:5', text: 'last' }, { where: 'y.md:1', text: 'new' },
  ])
})

test('a commit is stopped for a changed, staged or new file, and says where', () => {
  assert.deepEqual(places('git commit -m ok'), [])
  write('notes.md', 'one\ntwo\nZéphyrin\n')
  assert.deepEqual(places('git add -A && git commit -m ok'), ['notes.md:3 (a name on the private list)'])
  git('add', '-A')
  write('notes.md', 'one\ntwo\n') // staged with the name, cleaned on the disk only
  assert.deepEqual(places('git commit -m ok'), ['notes.md:3 (a name on the private list)'])
  git('reset', '--hard')
  write('new.md', `x\na${SCHOOL}\n`)
  assert.deepEqual(places('git commit -m ok'), ['new.md:2 (a school e-mail address)'])
})

test('a private file name is caught and not repeated', () => {
  write('zephyrin.txt', 'x\n')
  const found = places('git commit -m ok')
  assert.equal(found.length, 1)
  assert.doesNotMatch(found[0], /zephyrin/i)
})

test('removing a name is allowed', () => {
  write('notes.md', 'one\nZéphyrin\n')
  git('commit', '-am', 'old mistake')
  write('notes.md', 'one\n')
  assert.deepEqual(places('git commit -am clean'), [])
})

test('the text of a commit or pull request is read too, other commands are left alone', () => {
  assert.equal(places('git commit -m "for Zéphyrin"').length, 1)
  assert.equal(places('gh pr create --body "for Zéphyrin"').length, 1)
  for (const command of ['grep Zéphyrin notes.md', 'git status', 'npm test']) assert.deepEqual(places(command), [], command)
})

test('Git Bash paths are understood on Windows', (t) => {
  if (process.platform !== 'win32') return t.skip('Windows only')
  const bash = repo.replace(/^([A-Z]):/i, (_, drive) => `/${drive.toLowerCase()}`).replaceAll('\\', '/')
  assert.equal(folders(`cd ${bash} && git commit`, tmpdir()).all.length, 2)
})

test('the hook blocks with exit code 2 without printing the name, warns without a list, and blocks if it breaks', () => {
  const hook = (input) => spawnSync(process.execPath, [SCRIPT, '--hook'], { input, encoding: 'utf8', env: { ...process.env, CLAUDE_PROJECT_DIR: repo } })
  const run = (command) => hook(JSON.stringify({ cwd: repo, tool_input: { command } }))
  const blocked = run('git commit -m "for Zéphyrin"')
  assert.equal(blocked.status, 2)
  assert.match(blocked.stderr, /rule 6/)
  assert.doesNotMatch(blocked.stderr, /z[eé]phyrin/i)
  assert.equal(run('git commit -m ok').status, 0)
  assert.equal(run('git commit -m ok').stdout, '')
  rmSync(join(repo, LIST))
  const warned = run('git commit -m "for Zéphyrin"')
  assert.equal(warned.status, 0)
  assert.match(JSON.parse(warned.stdout).systemMessage, /not names/)
  assert.equal(hook('not json').status, 2)
})

test('a text given as a file is read, and one that cannot be read stops the command', () => {
  const text = join(repo, '.git', 'text.md') // not a file of the project
  writeFileSync(text, 'for Zéphyrin')
  for (const command of ['gh pr create --title x --body-file .git/text.md', 'gh pr comment 1 -F ".git/text.md"', 'git commit --file=.git/text.md', 'gh api x -F body=@.git/text.md']) assert.match(places(command).join(), /the text file/, command)
  assert.match(places('gh pr create --body-file missing.md').join(), /separate command/)
  assert.deepEqual(places('gh api x -F draft=true'), [])
  assert.deepEqual(places('gh pr create --body-file -'), [])
})

test('every gh command that writes is read, one that only looks is not', () => {
  for (const command of ['gh api x -f body="Zéphyrin"', 'gh pr close 1 --comment "Zéphyrin"', 'gh -R o/r pr comment 1 -b "Zéphyrin"', 'git \\\n commit -m "Zéphyrin"']) assert.equal(places(command).length, 1, command)
  assert.deepEqual(places('gh pr view 1 | grep Zéphyrin'), [])
})

test('a list that is empty or badly saved stops everything', () => {
  for (const text of ['', '# nothing\n', Buffer.from('Zéphyrin', 'latin1'), Buffer.from('Zéphyrin', 'utf16le')]) {
    write(LIST, text)
    assert.throws(() => places('git commit -m ok'), /UTF-8/)
  }
  write(LIST, '\uFEFFZéphyrin\n')
  assert.equal(places('git commit -m "Zéphyrin"').length, 1)
})

test('a very long word does not slow the check down', () => {
  const start = performance.now()
  find('a'.repeat(200_000), names)
  assert.ok(performance.now() - start < 2000)
})

test('/tmp of Git Bash is the Windows temporary folder', (t) => {
  if (process.platform !== 'win32') return t.skip('Windows only')
  writeFileSync(join(repo, '.git', 'text.md'), 'all good')
  const file = `/tmp/${repo.split(/[\\/]/).at(-1)}/.git/text.md`
  assert.deepEqual(places(`gh pr create --body-file ${file}`), [])
})
