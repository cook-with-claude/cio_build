import assert from 'node:assert/strict'
import { test } from 'node:test'
import { ignoreRestOfDoubleClick } from './doubleClick.js'

// A stand-in for `document`, as strict as the real one: only « click » listeners
// that run before the buttons (capture) can stop a click, and a listener is only
// removed with the same three arguments. `click` answers true if it goes through.
function makePage() {
  let listeners = []
  return {
    addEventListener: (type, fn, capture) => listeners.push({ type, fn, capture }),
    removeEventListener: (type, fn, capture) =>
      (listeners = listeners.filter((l) => l.type !== type || l.fn !== fn || l.capture !== capture)),
    click(event) {
      let stopped = false
      let prevented = false
      const sent = { ...event, stopPropagation: () => (stopped = true), preventDefault: () => (prevented = true) }
      for (const l of listeners) if (l.type === 'click' && l.capture === true) l.fn(sent)
      assert.equal(prevented, stopped)
      return !stopped
    },
    count: () => listeners.length,
  }
}
const at = (timeStamp, clientX = 100, clientY = 100, detail = 1) => ({ timeStamp, clientX, clientY, detail })
const afterClick = (first = at(1000)) => {
  const page = makePage()
  ignoreRestOfDoubleClick(first, page)
  return page
}

test('the second click of a double-click does nothing, up to half a second', () => {
  assert.equal(afterClick().click(at(1150)), false)
  assert.equal(afterClick().click(at(1499)), false)
  assert.equal(afterClick().click(at(1500)), true)
})

test('nor does the third, counted from the second', () => {
  const page = afterClick()
  assert.equal(page.click(at(1400)), false)
  assert.equal(page.click(at(1800)), false)
  assert.equal(page.click(at(2300)), true)
})

test('a thumb that moves a little is still a double tap', () => {
  assert.equal(afterClick().click(at(1150, 130, 100)), false)
  assert.equal(afterClick().click(at(1150, 100, 148)), false)
  assert.equal(afterClick().click(at(1150, 100, 149)), true)
})

test('the first other click ends the watch', () => {
  const page = afterClick()
  assert.equal(page.count(), 1)
  assert.equal(page.click(at(1100, 300)), true)
  assert.equal(page.count(), 0)
})

test('the keyboard is left alone', () => {
  assert.equal(afterClick(at(1000, 0, 0, 0)).count(), 0)
  assert.equal(afterClick().click(at(1100, 100, 100, 0)), true)
})
