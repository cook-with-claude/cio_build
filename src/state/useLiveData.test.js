import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createElement } from 'react'
import { renderToString } from 'react-dom/server'
import { createLiveData } from './liveData.js'
import { useLiveData } from './useLiveData.js'

// Without a DOM no effect runs: this covers the first render only.
test('useLiveData returns the engine’s snapshot and loads nothing while rendering', () => {
  let loads = 0
  const engine = createLiveData({ load: async () => ({ data: (loads += 1), offset: null }) })
  function Screen() {
    return createElement('p', null, useLiveData(engine).status)
  }
  assert.equal(renderToString(createElement(Screen)), '<p>loading</p>')
  assert.equal(loads, 0)
})
