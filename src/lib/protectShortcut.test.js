import assert from 'node:assert/strict'
import { test } from 'node:test'
import {
  DEFAULT_SHORTCUT,
  SHORTCUTS,
  SHORTCUT_STORAGE_KEY,
  isProtectClick,
  readShortcut,
  saveShortcut,
  shortcutLabel,
} from './protectShortcut.js'

const click = (...keys) => ({
  ctrlKey: keys.includes('ctrl'),
  metaKey: keys.includes('meta'),
  altKey: keys.includes('alt'),
  shiftKey: keys.includes('shift'),
})
const storageWith = (value) => ({ getItem: (key) => (key === SHORTCUT_STORAGE_KEY ? value : null) })

test('only the chosen key makes a click protect the slot', () => {
  for (const shortcut of ['ctrl', 'alt', 'shift'])
    for (const key of ['ctrl', 'alt', 'shift'])
      assert.equal(isProtectClick(click(key), shortcut), key === shortcut, `${key} with ${shortcut}`)
})

test('a plain click never does, whatever the choice', () => {
  for (const shortcut of SHORTCUTS) assert.equal(isProtectClick(click(), shortcut), false)
})

test('⌘ stands for Ctrl on a Mac', () => {
  assert.equal(isProtectClick(click('meta'), 'ctrl'), true)
  assert.equal(shortcutLabel('ctrl', true), '⌘ + clic')
  assert.equal(shortcutLabel('ctrl', false), 'Ctrl + clic')
})

test('switched off, no key does anything', () => {
  assert.equal(isProtectClick(click('ctrl', 'meta', 'alt', 'shift'), 'none'), false)
})

test('the choice is saved and read back; anything else gives the default', () => {
  const data = {}
  const storage = { getItem: (key) => data[key] ?? null, setItem: (key, value) => (data[key] = value) }
  assert.equal(readShortcut(storage), DEFAULT_SHORTCUT)
  saveShortcut(storage, 'alt')
  assert.equal(readShortcut(storage), 'alt')
  assert.equal(readShortcut(storageWith('toString')), DEFAULT_SHORTCUT)
  assert.equal(readShortcut(null), DEFAULT_SHORTCUT)
})

test('a blocked storage never breaks the page', () => {
  const blocked = {
    getItem() {
      throw new Error('blocked')
    },
    setItem() {
      throw new Error('blocked')
    },
  }
  assert.equal(readShortcut(blocked), DEFAULT_SHORTCUT)
  assert.doesNotThrow(() => saveShortcut(blocked, 'alt'))
})
