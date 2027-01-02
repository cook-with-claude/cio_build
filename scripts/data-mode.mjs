import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'

// Demo or live? Vite writes VITE_DATA into the site when it builds it, so a
// wrong choice can't be fixed afterwards: stop the build instead
// (docs/foundation.md, section 3). No message ever prints a value: the repo and
// its build logs are public, and a value could be a key.

// The real site can't open yet: the students' week and the counselor's grid aren't
// connected ([A] and [B] step 1), and nothing signs anyone out after 30 days without
// opening the app (docs/foundation.md 4). Whoever finishes the last one removes this
// constant and its check.
const LIVE_IS_NOT_READY = 'VITE_DATA=live is not possible on Netlify yet: the screens and the 30-day sign-out come first (docs/foundation.md).'

export function checkLiveValues(env) {
  if (!env.VITE_SUPABASE_URL?.startsWith('https://')) {
    throw new Error('VITE_DATA=live needs VITE_SUPABASE_URL, an address starting with https://')
  }
  if (!env.VITE_SUPABASE_PUBLISHABLE_KEY?.startsWith('sb_publishable_')) {
    throw new Error('VITE_DATA=live needs VITE_SUPABASE_PUBLISHABLE_KEY, a key starting with sb_publishable_')
  }
}

// An old-style key at the start of the value, or after a space, a quote, or what
// comes before a key in a header (`Bearer eyJ...`, `Authorization:eyJ...`).
// Elsewhere (`https://x/eyJ...`, `Bearer%20eyJ...`), only its full shape, two parts
// starting with eyJ: the random end of a publishable key may contain these letters.
const OLD_STYLE_KEY = /(?:^|[\s"'`:=,])eyJ|eyJ[\w-]+\.eyJ/

// command: Vite's "build" or "serve". env: the VITE_* values, plus NETLIFY and
// GITHUB_ACTIONS.
// Returns "demo" or "live", or throws.
export function checkDataMode({ command, env }) {
  // First, in every mode: whatever starts with VITE_ can end up in the website.
  for (const [name, value] of Object.entries(env)) {
    if (name.startsWith('VITE_') && (value?.includes('sb_secret_') || OLD_STYLE_KEY.test(value ?? ''))) {
      throw new Error(`${name} looks like a secret or an old-style key. Never put one in a VITE_ variable: use the publishable key (sb_publishable_...).`)
    }
  }

  // GitHub Actions only checks that the site builds and never publishes it, so
  // there a build without VITE_DATA is the demo.
  if (!env.VITE_DATA && command === 'build' && env.GITHUB_ACTIONS !== 'true') {
    throw new Error('VITE_DATA is missing. To build the demo, set VITE_DATA=demo (see "Run it locally" in README.md).')
  }
  const data = env.VITE_DATA || 'demo'
  if (data !== 'demo' && data !== 'live') {
    throw new Error('VITE_DATA must be "demo" or "live".')
  }

  if (data === 'demo' && env.NETLIFY) {
    throw new Error('The demo is never built on Netlify: the real site can never show fake data.')
  }
  if (data === 'live') {
    checkLiveValues(env)
    if (env.NETLIFY) throw new Error(LIVE_IS_NOT_READY)
  }
  return data
}

// What must never be in the files of a live site. `files`: Vite's bundle, name -> file.
// Our own code of the demo is recognised by its place, whatever it is called.
export function checkLiveFiles(files) {
  for (const [name, file] of Object.entries(files)) {
    const demo = Object.entries(file.modules ?? {}).find(
      ([id, { renderedLength }]) => /\/src\/(App\.jsx|data\/mockData\.js|state\/useDemoStore\.js|preview\/)/.test(id) && renderedLength > 0,
    )
    if (demo) throw new Error(`The live site would hold a part of the demo: ${demo[0].replace(/^.*\/src\//, 'src/')}`)
    // The library holds the bare prefix; a real key goes on after it. Or an old-style key.
    if (/sb_secret_[\w-]{8}|eyJ[\w-]+\.eyJ/.test(file.code ?? file.source ?? '')) throw new Error(`${name} holds a secret key.`)
  }
}

// Vite copies public/ as it is, next to its bundle: the files checkLiveFiles() would
// not see. Named by their path: two folders can hold the same name.
export const filesIn = (folder) =>
  Object.fromEntries(
    readdirSync(folder, { recursive: true, withFileTypes: true })
      .filter((entry) => !entry.isDirectory())
      .map(({ parentPath, name }) => path.join(parentPath, name))
      .map((file) => [path.relative(folder, file), { source: readFileSync(file, 'utf8') }]),
  )

export const pageDescription = (data) =>
  `Réservez un rendez-vous avec la conseillère d’orientation${data === 'demo' ? ' (démo, données fictives)' : ''}.`
