import assert from 'node:assert/strict'
import { test } from 'node:test'
import { DOUBLE_CLICK_MS, ignoreRestOfDoubleClick } from './doubleClick.js'

// A stand-in for `document`: `click` answers true when the click goes through.
function makePage() {
  const listeners = new Set()
  return {
    addEventListener: (_type, fn) => listeners.add(fn),
    removeEventListener: (_type, fn) => listeners.delete(fn),
    click(event) {
      let through = true
      for (const fn of [...listeners]) {
        fn({ ...event, preventDefault() {}, stopPropagation: () => (through = false) })
      }
      return through
    },
    listeners,
  }
}
const at = (timeStamp, clientX = 100, clientY = 100, detail = 1) => ({ timeStamp, clientX, clientY, detail })

test('the second click of a double-click does nothing', () => {
  const page = makePage()
  ignoreRestOfDoubleClick(at(1000), page)
  assert.equal(page.click(at(1150)), false)
})

test('nor does the third, counted from the second', () => {
  const page = makePage()
  ignoreRestOfDoubleClick(at(1000), page)
  assert.equal(page.click(at(1400)), false)
  assert.equal(page.click(at(1800)), false)
})

test('a finger that moves a little is still a double tap', () => {
  const page = makePage()
  ignoreRestOfDoubleClick(at(1000), page)
  assert.equal(page.click(at(1200, 110, 92)), false)
})

test('a later click, or one elsewhere, goes through and ends the watch', () => {
  for (const next of [at(1000 + DOUBLE_CLICK_MS), at(1100, 300), at(1100, 100, 160)]) {
    const page = makePage()
    ignoreRestOfDoubleClick(at(1000), page)
    assert.equal(page.click(next), true)
    assert.equal(page.listeners.size, 0)
  }
})

test('the keyboard is left alone', () => {
  const page = makePage()
  ignoreRestOfDoubleClick(at(1000, 0, 0, 0), page)
  assert.equal(page.listeners.size, 0)
  ignoreRestOfDoubleClick(at(1000), page)
  assert.equal(page.click(at(1100, 100, 100, 0)), true)
})
