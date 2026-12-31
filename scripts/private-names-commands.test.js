// The commands private-names.mjs has to understand: pushes, folders, text files.
import assert from 'node:assert/strict'
import { writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'

import { git, repo, write } from '../test/private-names-repo.js'
import { check } from './private-names.mjs'

const places = (command, cwd = repo) => check(command, cwd).places

test('a push looks inside every commit GitHub does not have, messages included', () => {
  write('notes.md', 'one\nZéphyrin\n')
  git('commit', '-am', 'hidden')
  write('notes.md', 'one\n')
  git('commit', '-am', 'thanks Zéphyrin')
  const found = places('git push')
  assert.equal(found.length, 2)
  assert.match(found[0], /message of commit/)
  assert.match(found[1], /notes\.md:2/)
  git('update-ref', 'refs/remotes/origin/main', 'HEAD')
  assert.deepEqual(places('git push'), [])
})

test('a worktree is checked with the list of the main folder, from cd or git -C', () => {
  const tree = join(repo, 'tree')
  git('worktree', 'add', '-b', 'side', tree)
  writeFileSync(join(tree, 'side.md'), 'Zéphyrin\n')
  for (const command of ['cd tree && git commit -m ok', 'git -C "tree" commit -m ok']) assert.ok(places(command).some((place) => place.startsWith('side.md:1 ')), command)
  assert.ok(places('git commit -m ok', tree).length)
})

test('pushing another branch, all of them, or a tag is checked too', () => {
  git('switch', '-c', 'other')
  write('notes.md', 'Zéphyrin\n')
  git('commit', '-am', 'hidden')
  git('switch', 'main')
  assert.deepEqual(places('git push origin main'), [])
  for (const command of ['git push origin other', 'git push origin +other:new', 'git push --all']) assert.equal(places(command).length, 1, command)
  git('tag', '-a', 'v1', '-m', 'for Zéphyrin')
  assert.deepEqual(places('git push origin main'), [])
  for (const command of ['git push --tags', 'git push origin v1']) assert.match(places(command).join(), /tag/, command)
})

test('from outside, the project is still checked, and another repo never is', () => {
  const tree = join(repo, '.git', 'tree')
  git('worktree', 'add', '-b', 'side', tree)
  writeFileSync(join(tree, 'side.md'), 'Zéphyrin\n')
  const from = (command) => check(command, tmpdir(), repo).places
  for (const command of [`Set-Location -LiteralPath '${tree}'; git commit -m ok`, `pushd "${tree}" && git commit -m ok`, 'cd "$TREE" && git commit -m ok', 'git -C "$TREE" commit -m ok', `& "C:\\x\\git.exe" -c a=b -C "${tree}" commit -m ok`]) assert.equal(from(command).length, 1, command)
  assert.deepEqual(from('git commit -m ok'), [])

  const theirs = join(repo, '.git', 'theirs')
  git('init', theirs)
  writeFileSync(join(theirs, 'theirs.md'), 'Zéphyrin\n')
  assert.deepEqual(check('git commit -m ok', theirs, repo).places, [])
})

test('« -F » and « --file » elsewhere in the command are not text files', () => {
  for (const command of [
    'grep -F "foo" a.md && git commit -m ok',
    "awk -F ',' x.csv; git push",
    'git commit -m "Docs: use --body-file for long texts"',
    "git commit -m 'read the -F and --file options'",
    'git commit -m "$(cat <<\'EOF\'\nDon\'t use --file here, nor -F there\ngit commit -F nothing.md\nEOF\n)"',
    "# don't stop here\ngit commit -m ok",
    'git push && gh workflow run drift.yml -F mode=check',
    'git commit -m "Fix the type of a slot"',
    'gh pr create --body-file - <<\'EOF\'\n```\ngit commit -F x.md\n```\nEOF',
    'gh pr create --title x --body "say \\"--file y\\" and cd nowhere"',
  ]) assert.deepEqual(places(command), [], command)
})

test('the other ways to give a text file are read too', () => {
  writeFileSync(join(repo, '.git', 'text.md'), 'for Zéphyrin')
  for (const command of ['git commit -F".git/text.md"', 'git commit -aF .git/text.md', 'gh pr create --body "$(cat .git/text.md)"', 'gh pr edit 1 --body "$(cat \'.git/text.md\')"',
    'gh pr create --body "$(cat ".git/text.md")"', 'gh pr create --body (Get-Content -Raw ".git/text.md")', '$b = Get-Content -Raw ".git/text.md"; gh pr create --body $b', 'cat ".git/text.md" | gh pr create --body-file -',
     "grep \"it's\" x; gh pr comment 1 --body-file '.git/text.md'"]) assert.match(places(command).join(), /the text file/, command)
  const hidden = places('gh pr create --body-file "$DIR/zephyrin.md"')
  assert.equal(hidden.length, 2) // the command has the name, and the file can't be read
  assert.doesNotMatch(hidden.join(), /zephyrin/i)
})

test('a branch given by a variable means every branch', () => {
  git('switch', '-c', 'other')
  write('notes.md', 'Zéphyrin\n')
  git('commit', '-am', 'hidden')
  git('switch', 'main')
  assert.equal(places('git push -u origin "$BRANCH"').length, 1)
})
