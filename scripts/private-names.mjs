// The guard for rule 6 (public repo): before Claude commits or pushes, look for
// a real name or a school e-mail address in what is about to become public.
//
//   node scripts/private-names.mjs --hook   Claude Code, before each command
//                                           (.claude/settings.json)
//
// The names are in .claude/private-names.txt: one per line, « # » for a comment.
// That file is gitignored and stays on each builder's PC, so this script never
// contains a name and never prints one: it says where to look.
// It only sees commands Claude runs on a PC, not a commit made by hand.

import { execFileSync } from 'node:child_process'
import { existsSync, readFileSync, realpathSync, statSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

export const LIST = '.claude/private-names.txt'
// One character before the @ is enough, and stays fast on a very long word.
const ADDRESS = /[\p{L}\p{N}._%+-]@cpf\.edu\.lb(?![\p{L}\p{N}])/iu
const TOO_BIG = 5_000_000

const git = (cwd, ...args) => execFileSync('git', ['-c', 'core.quotepath=off', ...args], {
  cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 256 * 1024 * 1024,
})

// « Élève-Test », « eleve test » and « ELEVETEST » are the same name.
const plain = (text) => text.normalize('NFD').replace(/\p{M}/gu, '')

export function readList(text) {
  const names = parse(text)
  // Saved in another encoding, the accents are lost and nothing would ever match.
  if (/[\0\uFFFD]/.test(text) || !names.length) throw new Error(`${LIST} is empty or not saved as UTF-8`)
  return names
}

function parse(text) {
  return text.split(/\r?\n/).map((line) => line.replace(/#.*/, '').trim()).filter(Boolean).map((name) => {
    const words = plain(name).split(/[^\p{L}\p{N}]+/u).filter(Boolean)
    return words.length ? new RegExp(`(?<![\\p{L}\\p{N}])${words.join('[\\s_.\'’-]*')}(?![\\p{L}\\p{N}])`, 'iu') : null
  }).filter(Boolean)
}

// What is private in this text: 'name', 'address' or null.
export function find(text, names) {
  if (ADDRESS.test(text)) return 'address'
  const simple = plain(text)
  return names.some((name) => name.test(simple)) ? 'name' : null
}

// The added lines of a diff, with their file and line number.
export function addedLines(diff) {
  const lines = []
  let file = ''
  let number = 0
  let left = 0 // added lines still to come in this block, so « +++ » inside a file is not a header
  for (const line of diff.split('\n')) {
    const block = /^@@ -\S+ \+(\d+)(?:,(\d+))? @@/.exec(line)
    if (left > 0 && line.startsWith('+')) {
      lines.push({ where: `${file}:${number}`, text: line.slice(1) })
      number += 1
      left -= 1
    } else if (block) {
      number = Number(block[1])
      left = Number(block[2] ?? 1)
    } else if (left === 0 && line.startsWith('+++ ')) {
      file = line.slice(4).replace(/^"?b\//, '').replace(/["\t]+$/, '')
    }
  }
  return lines
}

const DIFF = ['--unified=0', '--no-color', '--no-ext-diff', '--no-textconv', '--no-renames', '--src-prefix=a/', '--dst-prefix=b/']
const paths = (list) => list.split('\0').filter(Boolean).map((path) => ({ where: `the file name ${path}`, text: path }))

// Everything not committed yet. Not only what is staged: « git add » is often
// in the same command as « git commit », so it has not run yet.
function uncommitted(root) {
  let base = 'HEAD'
  try { git(root, 'rev-parse', '--verify', '-q', 'HEAD') } catch { base = git(root, 'hash-object', '-t', 'tree', '--stdin').trim() }
  const untracked = git(root, 'ls-files', '--others', '--exclude-standard', '-z')
  const found = [
    ...addedLines(git(root, 'diff', ...DIFF, base)),
    ...addedLines(git(root, 'diff', '--cached', ...DIFF, base)),
    ...paths(git(root, 'diff', '--name-only', '--no-renames', '--diff-filter=A', '-z', base)),
    ...paths(untracked),
  ]
  for (const path of untracked.split('\0').filter(Boolean)) {
    const full = join(root, path)
    if (!existsSync(full) || !statSync(full).isFile() || statSync(full).size > TOO_BIG) continue
    const text = readFileSync(full, 'utf8')
    if (text.includes('\0')) continue // a picture, a PDF…
    text.split('\n').forEach((line, i) => found.push({ where: `${path}:${i + 1}`, text: line }))
  }
  return found
}

// Commits that GitHub doesn't have yet: their messages, and each one's own
// lines, because a name removed by a later commit stays in the public history.
function unpushed(root, command) {
  const refs = new Set(['HEAD'])
  let tags = false
  for (const { program, args } of calls(command)) {
    const start = program === 'git' ? args.findIndex((arg) => arg.text === 'push') : -1
    if (start < 0) continue
    for (const { text: word } of args.slice(start + 1)) {
      if (['--all', '--branches', '--mirror'].includes(word)) refs.add('--branches')
      if (['--tags', '--follow-tags', '--mirror'].includes(word)) { refs.add('--tags'); tags = true }
      if (/[$`]/.test(word)) { refs.add('--branches').add('--tags'); tags = true } // « "$BRANCH" »: could be any of them
      const ref = word.replace(/^\+/, '').split(':')[0]
      if (!ref || ref.startsWith('-')) continue
      try {
        git(root, 'rev-parse', '--verify', '-q', `${ref}^{commit}`)
        refs.add(ref)
        if (git(root, 'tag', '--list', ref.replace('refs/tags/', '')).trim()) tags = true
      } catch { /* « origin », not a branch */ }
    }
  }
  const range = [...refs, '--not', '--remotes']
  return [
    ...git(root, 'log', '--format=%h%x09%B%x00', ...range).split('\0').map((entry) => {
      const [hash, message = ''] = entry.trim().split(/\t([\s\S]*)/)
      return { where: `the message of commit ${hash}`, text: message }
    }),
    ...addedLines(git(root, 'log', '-p', '--format=', ...DIFF, ...range)),
    ...paths(git(root, 'log', '--name-only', '--format=', '--no-renames', '--diff-filter=A', '-z', ...range)),
    ...(tags ? [{ where: 'the name or message of a tag', text: git(root, 'for-each-ref', '--format=%(refname:short) %(contents)', 'refs/tags') }] : []),
  ]
}

const GIT = String.raw`\bgit(?:\.exe)?["']?\s`
const GH = String.raw`\bgh(?:\.exe)?["']?\s`
const COMMITS = new RegExp(`${GIT}(?:[^\\n;&|]*\\s)?(?:commit|push)\\b`)
const PUSHES = new RegExp(`${GIT}(?:[^\\n;&|]*\\s)?push\\b|${GH}[^\\n;&|]*\\bpr\\s+create\\b`)
const WRITES = new RegExp(`${GH}(?:[^\\n;&|]*\\s)?(?:api|create|edit|comment|close|reopen|review|merge|upload)\\b`)

// Long texts typed in the command (heredocs) and comment lines are left out:
// they are prose, and « use --file » in a message is not an option.
const withoutProse = (command) => command
  .replace(/<<-?\s*(['"]?)(\w+)\1([^\n]*)\n(?:[\s\S]*?\n)??[ \t]*\2(?!\w)/g, '$3')
  .replace(/@(['"])\r?\n[\s\S]*?\n\1@/g, "''")
  .replace(/^\s*#.*$/gm, '')

// The command cut into its parts (« a && b » is two), each one a list of words.
function parts(command) {
  const all = [[]]
  for (const [word] of withoutProse(command).matchAll(/[;&|()\n]+|(?:"(?:\\[\s\S]|[^"\\])*"|'[^']*'|[^\s;&|()"'])+|["']/g)) {
    if (/^[;&|()\n]/.test(word)) all.push([])
    else all.at(-1).push({ text: word.replace(/"((?:\\[\s\S]|[^"\\])*)"|'([^']*)'/g, (_, a, b) => a ?? b), quoted: /^["']/.test(word) })
  }
  return all
}

// The git and gh commands among them, with their own arguments.
const calls = (command) => parts(command).flatMap((words) => {
  const at = words.findIndex(({ text }) => /(?:^|[\\/])(?:git|gh)(?:\.exe)?$/i.test(text))
  return at < 0 ? [] : [{ program: /git(?:\.exe)?$/i.test(words[at].text) ? 'git' : 'gh', args: words.slice(at + 1) }]
})

// Git Bash writes C:/ as /c/, and its /tmp is the Windows temporary folder.
const local = (path) => (process.platform !== 'win32' ? path : path
  .replace(/^\/tmp(?=\/|$)/, () => tmpdir())
  .replace(/^\/([a-z])(?=\/|$)/i, (_, drive) => `${drive}:/`))

// The folders the command works in: « cd folder » and « git -C folder » too.
// unsure: one of them can't be read from the text, e.g. « cd "$FOLDER" ».
export function folders(command, cwd) {
  const all = [cwd]
  let here = cwd
  let unsure = false
  const visit = (folder, stay) => {
    const full = resolve(here, local(folder))
    if (!existsSync(full)) { unsure = true; return }
    if (stay) here = full
    all.push(full)
  }
  for (const words of parts(command)) {
    const cd = words.findIndex(({ text, quoted }) => !quoted && /^(?:cd|pushd|sl|chdir|Set-Location|Push-Location)$/i.test(text))
    const folder = cd < 0 ? undefined : words.slice(cd + 1).find(({ text }) => !/^-\w/.test(text) && text !== '--')
    if (folder) visit(folder.text, true)
    const tool = words.findIndex(({ text }) => /(?:^|[\\/])git(?:\.exe)?$/i.test(text))
    for (let i = tool + 1; tool >= 0 && words[i]?.text.startsWith('-'); i += 1) {
      if (words[i].text === '-C' && words[i + 1]) visit(words[i + 1].text, false)
      if (/^-[cC]$/.test(words[i].text)) i += 1
    }
  }
  return { all: [...new Set(all)].filter(existsSync), unsure }
}

// The texts given as a file: « gh pr create --body-file text.md »,
// « git commit -F text.md », and any file the same command shows with cat or
// Get-Content: « --body "$(cat text.md)" », « cat text.md | gh … ».
const SHOWN = /(\$\(\s*)?(?:\b(?:cat|type|gc|Get-Content)(?:\s+-(?:Raw|Path|LiteralPath|Encoding\s+\w+))*\s+|\$\(<\s*)(?:"([^"]+)"|'([^']+)'|([^\s;&|)<>"']+))/gi
function textFiles(command, places) {
  const files = []
  for (const { program, args } of calls(command)) {
    if (program === 'git' && !args.some(({ text }) => text === 'commit' || text === 'tag')) continue
    const short = program === 'git' ? /^-[aensqv]*F(.*)$/s : /^-F(.*)$/s
    args.forEach(({ text, quoted }, i) => {
      if (quoted) return
      const option = /^--(?:body-file|notes-file|file|input)(?:=(.*))?$/s.exec(text) ?? short.exec(text)
      if (!option) return
      const value = option[1] || args[i + 1]?.text || '-'
      // gh api (or workflow run) -F field=value is not a file, -F field=@file is one.
      files.push(program === 'gh' && /^(?:api|workflow)$/.test(args[0]?.text) && value.includes('=') ? /=@(.+)/s.exec(value)?.[1] ?? '-' : value)
    })
  }
  const found = (file) => places.map((place) => resolve(place, local(file))).find((full) => existsSync(full) && statSync(full).isFile())
  for (const [, inText, a, b, c] of withoutProse(command).matchAll(SHOWN)) {
    const file = a ?? b ?? c
    if (inText || found(file)) files.push(file) // otherwise « type » is just a word
  }
  return [...new Set(files)].filter((file) => file !== '-').map((file) => { // « - »: the text is in the command itself
    const full = found(file)
    if (!full) return { where: `the text file ${file}`, unread: true }
    return { where: `the text file ${file}`, text: readFileSync(full, 'utf8') }
  })
}

const top = (folder) => { try { return git(folder, 'rev-parse', '--show-toplevel').trim() } catch { return null } }
const shared = (root) => realpathSync.native(resolve(root, git(root, 'rev-parse', '--git-common-dir').trim()))

// Every place with something private, for a command about to run.
export function check(typed, cwd, project = cwd) {
  const command = typed.replace(/(?<=\s)[\\`]\r?\n\s*/g, ' ') // a command continued on the next line
  const commits = COMMITS.test(command)
  const pushes = PUSHES.test(command)
  if (!commits && !pushes && !WRITES.test(command)) return { places: [], listed: true }
  const home = top(project)
  if (!home) return { places: [], listed: true }
  const { all, unsure } = folders(command, cwd)
  // This project only, worktrees included: never another repo on the PC.
  const roots = new Set(all.map(top).filter((root) => root && shared(root) === shared(home)))
  if (!roots.size) roots.add(home)
  if (unsure) {
    for (const [, tree] of git(home, 'worktree', 'list', '--porcelain').matchAll(/^worktree (.+)$/gm)) if (existsSync(tree) && top(tree)) roots.add(top(tree))
  }
  // A worktree uses the list of the main folder.
  const list = join(dirname(shared(home)), LIST)
  const listed = existsSync(list)
  const names = listed ? readList(readFileSync(list, 'utf8')) : []
  const texts = [{ where: 'the command itself (its message or text)', text: command }, ...textFiles(command, all)]
  for (const root of roots) texts.push(...(commits ? uncommitted(root) : []), ...(pushes ? unpushed(root, command) : []))
  const places = texts.flatMap(({ where, text, unread }) => {
    const kind = unread ? null : find(text, names)
    if (!kind && !unread) return []
    const place = find(where, names) ? 'a file whose own name is private' : where // never repeat the name
    if (unread) return [`${place}: it can't be read. Write it first, in a separate command, and give its full path (C:/…), without a variable`]
    return [`${place} (${kind === 'name' ? 'a name on the private list' : 'a school e-mail address'})`]
  })
  return { places: [...new Set(places)], listed }
}

function main() {
  const { tool_input: input, cwd } = JSON.parse(readFileSync(0, 'utf8'))
  const { places, listed } = check(input?.command ?? '', cwd ?? process.cwd(), process.env.CLAUDE_PROJECT_DIR || undefined)
  if (places.length) {
    const more = places.length > 20 ? `\n- and ${places.length - 20} more` : ''
    console.error(`Stopped: this repo is public (docs/rules.md, rule 6), and something private would go into it.\n- ${places.slice(0, 20).join('\n- ')}${more}\nReplace it with a role (« la conseillère ») or « Élève Test 1 »; move a private file out of the repo. Don't work around this check: if it is wrong, ask Nadim.`)
    process.exit(2) // 2 = Claude Code blocks the command and shows Claude the message
  }
  if (!listed) console.log(JSON.stringify({ systemMessage: `No ${LIST} on this PC: only school e-mail addresses were checked, not names (docs/runbook.md, « The private names »).` }))
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  try { main() } catch (error) {
    // A guard that breaks must not open the door.
    console.error(`The check for private names could not run (scripts/private-names.mjs): ${error.message}`)
    process.exit(2)
  }
}
