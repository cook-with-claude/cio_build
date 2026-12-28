// Demo or live? Vite writes VITE_DATA into the site when it builds it, so a
// wrong choice can't be fixed afterwards: stop the build instead
// (docs/foundation.md, section 3). No message ever prints a value: the repo and
// its build logs are public, and a value could be a key.

// Nothing is wired to Supabase yet, so a "live" site would silently show the
// demo. Foundation step 4 (sign-in) removes this constant and its check.
const LIVE_WAITS_FOR_SIGN_IN = 'VITE_DATA=live is not possible yet: the live app needs sign-in (foundation step 4) first. Use VITE_DATA=demo.'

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
    throw new Error(LIVE_WAITS_FOR_SIGN_IN)
  }
  return data
}
