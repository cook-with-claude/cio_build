import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import { dirname, join, relative, resolve, sep } from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

// Which part of the app may use which (docs/architecture.md 3): a change on one
// side can't break the other, and the rules never depend on a screen.
const SRC = dirname(fileURLToPath(import.meta.url))
const FORBIDDEN = [
  { from: 'components/student/', to: ['components/counselor/', 'App', 'LiveApp', 'LiveSite', 'preview/'], why: 'the student side never uses the counselor side' },
  { from: 'components/counselor/', to: ['components/student/', 'App', 'LiveApp', 'LiveSite', 'preview/'], why: 'the counselor side never uses the student side' },
  // Everything else in components/ is shared by both sides.
  { from: 'components/', to: ['components/student/', 'components/counselor/', 'App', 'LiveApp', 'LiveSite', 'preview/'], why: 'a shared component never uses one side' },
  { from: 'state/', to: ['components/', 'App', 'LiveApp', 'LiveSite', 'preview/'], why: 'the state never uses a screen' },
  { from: 'lib/', to: ['components/', 'state/', 'App', 'LiveApp', 'LiveSite', 'preview/'], why: 'the rules and helpers never use a screen or the state' },
  // Fake answers for ecrans-connexion.html: may use everything, and nothing uses it.
  { from: 'preview/', to: [], why: 'only the preview page' },
  { from: 'data/', to: ['components/', 'state/', 'App', 'LiveApp', 'LiveSite', 'preview/'], why: 'the data never uses a screen or the state' },
]
// Only these may know every part. Any other file needs a rule above.
const TOP = ['App.jsx', 'LiveApp.jsx', 'LiveSite.jsx', 'main.jsx']
const withoutRule = (file) => !TOP.includes(file) && !FORBIDDEN.some(({ from }) => file.startsWith(from))

// Every file named by an import, an « export … from » or an import() in `code`.
function importsOf(code) {
  return [...code.matchAll(/(?:\bfrom|\bimport)\s*\(?\s*(['"`])([^'"`\n]+)\1/g)].map((match) => match[2])
}

// The path inside src/ of an import written in `file`; null for a library.
function target(file, name) {
  const inside = name.match(/^(?:@|\/src)\/(.*)$/)
  if (!inside && !name.startsWith('.')) return null
  return relative(SRC, inside ? resolve(SRC, inside[1]) : resolve(SRC, dirname(file), name)).split(sep).join('/')
}

function crossings(file, code) {
  const rule = FORBIDDEN.find(({ from }) => file.startsWith(from))
  if (!rule) return []
  return importsOf(code)
    .map((name) => target(file, name))
    .filter((path) => path && rule.to.some((to) => (to.endsWith('/') ? `${path}/`.startsWith(to) : path.replace(/\.[cm]?[jt]sx?$/, '') === to)))
    .map((path) => `src/${file} uses src/${path}: ${rule.why}`)
}

test('no part of the app uses a part it must not know', () => {
  // (A test may look at several parts at once.)
  const files = readdirSync(SRC, { recursive: true })
    .map((file) => file.split(sep).join('/'))
    .filter((file) => /\.[cm]?[jt]sx?$/.test(file) && !/\.test\.[cm]?[jt]sx?$/.test(file))
  assert.ok(files.length > 50, 'the files of src/ are found')
  for (const { from } of FORBIDDEN) assert.ok(files.some((file) => file.startsWith(from)), `src/${from} still exists: if it moved, change this list`)
  assert.deepEqual(files.filter(withoutRule), [], 'a new folder or file directly in src/ needs a rule in FORBIDDEN')
  assert.deepEqual(files.flatMap((file) => crossings(file, readFileSync(join(SRC, file), 'utf8'))), [])
})

test('each way of crossing is seen', () => {
  const student = 'components/student/StudentView.jsx'
  for (const code of [
    "import CounselorCell from '@/components/counselor/CounselorCell'",
    "import {\n  a,\n  b,\n} from '../counselor/CounselorCell'",
    "import '../../components/counselor/CounselorCell.jsx'",
    "export { a } from '@/components/counselor/CounselorCell'",
    "const Cell = lazy(() => import('@/components/counselor/CounselorCell'))",
    "import App from '@/App'",
    "import a from '/src/components/counselor/CounselorCell'",
    "import a from '@/lib/../components/counselor/CounselorCell'",
  ]) {
    assert.equal(crossings(student, code).length, 1, code)
  }
  assert.equal(crossings('components/counselor/CounselorView.jsx', "import a from '@/components/student/availability'").length, 1)
  assert.equal(crossings('components/WeekView.jsx', "import a from './student/StudentCell'").length, 1)
  assert.equal(crossings('state/selectors.js', "import a from '@/components/WeekView'").length, 1)
  assert.equal(crossings('lib/rules.js', "import a from '../state/selectors'").length, 1)
  assert.equal(crossings('data/mockData.js', "import a from '@/state/selectors'").length, 1)
})

test('a new folder needs a rule', () => {
  assert.deepEqual(['hooks/both.js', 'other.js', 'App.jsx', 'main.jsx', 'lib/rules.js'].filter(withoutRule), ['hooks/both.js', 'other.js'])
})

test('what is allowed stays allowed', () => {
  const code = "import { useState } from 'react'\nimport a from './StudentCell'\nimport b from '@/components/WeekView'\nimport c from '@/state/selectors'\nimport d from '@/lib/rules'"
  assert.deepEqual(crossings('components/student/StudentView.jsx', code), [])
  assert.deepEqual(crossings('App.jsx', "import a from '@/components/student/StudentSide'\nimport b from '@/components/counselor/CounselorSide'"), [])
})
