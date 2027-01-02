import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import path from 'node:path'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { build, resolveConfig } from 'vite'

import { checkDataMode, checkLiveFiles, checkLiveValues, filesIn, pageDescription } from './data-mode.mjs'

// Made-up values: only their shape matters.
const URL_OK = 'https://example.supabase.co'
const KEY_OK = 'sb_publishable_test'
const live = { VITE_DATA: 'live', VITE_SUPABASE_URL: URL_OK, VITE_SUPABASE_PUBLISHABLE_KEY: KEY_OK }

test('npm run dev without VITE_DATA is the demo', () => {
  assert.equal(checkDataMode({ command: 'serve', env: {} }), 'demo')
  assert.equal(checkDataMode({ command: 'serve', env: { VITE_DATA: '' } }), 'demo')
})

test('demo is accepted in a build and in dev', () => {
  for (const command of ['build', 'serve']) {
    assert.equal(checkDataMode({ command, env: { VITE_DATA: 'demo' } }), 'demo')
  }
})

test('a build without VITE_DATA stops, and says what to do', () => {
  for (const env of [{}, { VITE_DATA: '' }]) {
    assert.throws(() => checkDataMode({ command: 'build', env }), /VITE_DATA is missing.*VITE_DATA=demo/s)
  }
})

test('on GitHub Actions, a build without VITE_DATA is a demo check run', () => {
  for (const env of [{ GITHUB_ACTIONS: 'true' }, { GITHUB_ACTIONS: 'true', VITE_DATA: '' }]) {
    assert.equal(checkDataMode({ command: 'build', env }), 'demo')
  }
  for (const value of ['', 'false', '1']) {
    assert.throws(() => checkDataMode({ command: 'build', env: { GITHUB_ACTIONS: value } }), /VITE_DATA is missing/)
  }
})

test('on GitHub Actions, VITE_DATA still wins and every other check applies', () => {
  const build = (env) => () => checkDataMode({ command: 'build', env: { GITHUB_ACTIONS: 'true', ...env } })
  assert.equal(build(live)(), 'live')
  assert.throws(build({ ...live, NETLIFY: 'true' }), /Netlify/)
  assert.throws(build({ VITE_DATA: 'live' }), /VITE_SUPABASE_URL/)
  assert.throws(build({ VITE_DATA: 'prod' }), /"demo" or "live"/)
  assert.throws(build({ NETLIFY: 'true' }), /Netlify/)
  assert.throws(build({ NETLIFY: 'true', VITE_DATA: 'demo' }), /Netlify/)
  assert.throws(build({ VITE_ANYTHING: 'sb_secret_abc123' }), /VITE_ANYTHING/)
})

test('any other value of VITE_DATA stops', () => {
  for (const command of ['build', 'serve']) {
    for (const value of ['Demo', 'prod', 'live ', 'true']) {
      assert.throws(() => checkDataMode({ command, env: { VITE_DATA: value } }), /"demo" or "live"/)
    }
  }
})

test('the demo is never built or served on Netlify', () => {
  for (const command of ['build', 'serve']) {
    assert.throws(() => checkDataMode({ command, env: { VITE_DATA: 'demo', NETLIFY: 'true' } }), /Netlify/)
  }
  // Also when the demo is only the default.
  assert.throws(() => checkDataMode({ command: 'serve', env: { NETLIFY: 'true' } }), /Netlify/)
})

test('a secret or old-style key in any VITE_ value stops everything', () => {
  for (const command of ['build', 'serve']) {
    for (const data of ['demo', 'live', undefined]) {
      for (const value of ['sb_secret_abc123', 'xx sb_secret_abc123', 'eyJhbGciOi.abc123']) {
        for (const name of ['VITE_SUPABASE_PUBLISHABLE_KEY', 'VITE_ANYTHING']) {
          assert.throws(
            () => checkDataMode({ command, env: { ...live, VITE_DATA: data, [name]: value } }),
            (error) => error.message.includes(name) && !error.message.includes('abc123'),
          )
        }
      }
    }
  }
})

test('spaces or a quote in front of an old-style key do not hide it', () => {
  for (const value of [' eyJabc123', '\t\neyJabc123', '"eyJabc123"', "'eyJabc123", ' " eyJabc123']) {
    assert.throws(
      () => checkDataMode({ command: 'build', env: { VITE_DATA: 'demo', VITE_ANYTHING: value } }),
      (error) => error.message.includes('VITE_ANYTHING') && !error.message.includes('abc123'),
    )
  }
})

test('an authorization prefix in front of an old-style key does not hide it', () => {
  for (const value of [
    'Bearer eyJabc123', 'bearer eyJabc123', 'BEARER   eyJabc123', ' "Bearer eyJabc123"', "Bearer 'eyJabc123'",
    'https://x.test/eyJabc.eyJdef.ghi', '(eyJabc.eyJdef.ghi)', 'Bearer%20eyJabc.eyJdef.ghi',
    'Bearer\teyJabc123', 'Bearer:eyJabc123', 'Authorization: Bearer eyJabc123', 'token=eyJabc123',
  ]) {
    assert.throws(
      () => checkDataMode({ command: 'build', env: { VITE_DATA: 'demo', VITE_ANYTHING: value } }),
      (error) => error.message.includes('VITE_ANYTHING') && !error.message.includes('abc123'),
      value,
    )
  }
})

test('ordinary values raise no false alarm', () => {
  for (const value of ['', 'Bearer', 'bearer of news', URL_OK, KEY_OK, 'sb_publishable_abc_eyJ-eyJ', 'heyJude', 'Bearer EYJ']) {
    assert.equal(checkDataMode({ command: 'build', env: { VITE_DATA: 'demo', VITE_ANYTHING: value } }), 'demo')
  }
})

test('live values: an https address and a publishable key are accepted', () => {
  assert.doesNotThrow(() => checkLiveValues(live))
})

test('live values: a missing or wrong address stops', () => {
  for (const url of [undefined, '', 'http://example.supabase.co', 'example.supabase.co']) {
    assert.throws(() => checkLiveValues({ ...live, VITE_SUPABASE_URL: url }), /VITE_SUPABASE_URL/)
  }
})

test('live values: a missing or wrong key stops, without printing it', () => {
  for (const key of [undefined, '', 'abc123', 'xsb_publishable_abc123']) {
    assert.throws(
      () => checkLiveValues({ ...live, VITE_SUPABASE_PUBLISHABLE_KEY: key }),
      (error) => error.message.includes('VITE_SUPABASE_PUBLISHABLE_KEY') && !error.message.includes('abc123'),
    )
  }
})

test('live is checked, then refused on Netlify until the app is ready', () => {
  for (const command of ['build', 'serve']) {
    assert.throws(() => checkDataMode({ command, env: { VITE_DATA: 'live' } }), /VITE_SUPABASE_URL/)
    assert.throws(() => checkDataMode({ command, env: { ...live, NETLIFY: 'true' } }), /not possible on Netlify yet/)
    assert.equal(checkDataMode({ command, env: live }), 'live')
  }
})

test('the files of a live site: no part of the demo, no secret key', () => {
  const chunk = (modules, code = '') => ({ 'index.js': { modules, code } })
  const used = { renderedLength: 10 }
  assert.doesNotThrow(() => checkLiveFiles(chunk({ '/x/src/LiveApp.jsx': used, '/x/src/App.jsx': { renderedLength: 0 } }, "startsWith('sb_secret_')")))
  for (const file of ['App.jsx', 'data/mockData.js', 'state/useDemoStore.js', 'preview/main.jsx']) {
    assert.throws(() => checkLiveFiles(chunk({ [`/x/src/${file}`]: used })), new RegExp(file))
  }
  for (const holds of [{ code: 'a="sb_secret_abc12345"' }, { source: 'sb_secret_abc12345' }]) {
    assert.throws(() => checkLiveFiles({ 'index.js': holds }), (error) => /index\.js/.test(error.message) && !error.message.includes('abc12345'))
  }
})

test('a secret key in public/, which Vite copies as it is, is found too', (t) => {
  const folder = mkdtempSync(path.join(tmpdir(), 'cio-public-'))
  t.after(() => rmSync(folder, { recursive: true }))
  mkdirSync(path.join(folder, 'deep'))
  writeFileSync(path.join(folder, 'icon.svg'), '<svg/>')
  assert.doesNotThrow(() => checkLiveFiles(filesIn(folder)))
  for (const key of ['sb_secret_abc12345', 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoieCJ9.x']) {
    writeFileSync(path.join(folder, 'deep', 'icon.svg'), key) // the same name as the harmless one
    assert.throws(() => checkLiveFiles(filesIn(folder)), /deep.icon\.svg/)
  }
})

test('only the demo says it is one', () => {
  assert.match(pageDescription('demo'), /démo/)
  assert.doesNotMatch(pageDescription('live'), /démo|fictives/)
})

test('a wrong VITE_DATA is not printed back', () => {
  assert.throws(
    () => checkDataMode({ command: 'build', env: { VITE_DATA: 'abc123' } }),
    (error) => !error.message.includes('abc123'),
  )
})

// The real vite.config.js, so a variable it forgets to pass on is noticed.
// An empty VITE_DATA counts as missing and beats a developer's .env.local.
async function resolveWith(command, values) {
  const names = ['VITE_DATA', 'NETLIFY', 'GITHUB_ACTIONS', 'NODE_ENV'] // Vite sets NODE_ENV
  const before = names.map((name) => [name, process.env[name]])
  try {
    for (const name of names) delete process.env[name]
    Object.assign(process.env, values)
    const root = fileURLToPath(new URL('..', import.meta.url))
    const config = await resolveConfig({ root, configFile: `${root}vite.config.js`, logLevel: 'silent' }, command)
    return config.define['import.meta.env.VITE_DATA']
  } finally {
    for (const [name, value] of before) {
      if (value === undefined) delete process.env[name]
      else process.env[name] = value
    }
  }
}

test('vite.config.js passes the variables on and defines VITE_DATA', async () => {
  assert.equal(await resolveWith('serve', { VITE_DATA: '' }), '"demo"')
  assert.equal(await resolveWith('build', { VITE_DATA: '', GITHUB_ACTIONS: 'true' }), '"demo"')
  await assert.rejects(resolveWith('serve', { VITE_DATA: 'demo', NETLIFY: 'true' }), /Netlify/)
})

// Both sites, really built (in memory).
test('the live site holds nothing of the demo, and the demo still builds', async () => {
  const root = fileURLToPath(new URL('..', import.meta.url))
  const buildWith = async (values) => {
    const names = ['VITE_DATA', 'VITE_SUPABASE_URL', 'VITE_SUPABASE_PUBLISHABLE_KEY', 'NETLIFY', 'NODE_ENV']
    const before = names.map((name) => [name, process.env[name]])
    try {
      delete process.env.NETLIFY
      Object.assign(process.env, values)
      const { output } = await build({ root, configFile: `${root}vite.config.js`, logLevel: 'silent', build: { write: false } })
      return output
    } finally {
      for (const [name, value] of before) {
        if (value === undefined) delete process.env[name]
        else process.env[name] = value
      }
    }
  }
  const pages = (output) => output.map(({ fileName }) => fileName).filter((name) => name.endsWith('.html')).sort()
  const text = (output) => output.map((file) => String(file.code ?? file.source)).join('\n')
  const liveSite = await buildWith(live)
  assert.deepEqual(pages(liveSite), ['index.html'])
  assert.doesNotMatch(text(liveSite), /Élève Test|\(démo/)
  const demoSite = await buildWith({ VITE_DATA: 'demo' })
  assert.deepEqual(pages(demoSite), ['ecrans-connexion.html', 'index.html'])
  assert.match(text(demoSite), /Élève Test 1/) // the check above looks for the right thing
})
