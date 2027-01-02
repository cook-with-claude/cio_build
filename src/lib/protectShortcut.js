// The counselor's shortcut: hold a key and click a slot to make it « Temps
// protégé », whatever the tool. She picks the key in Réglages.
// Kept in this browser, like the theme: it depends on her keyboard, not on her data.

export const DEFAULT_SHORTCUT = 'ctrl'
export const SHORTCUT_STORAGE_KEY = 'cio-protect-shortcut'

// On a Mac, Ctrl + click is the right click: ⌘ takes its place.
const isPressed = {
  ctrl: (event) => event.ctrlKey || event.metaKey,
  alt: (event) => event.altKey,
  shift: (event) => event.shiftKey,
  none: () => false,
}
export const SHORTCUTS = Object.keys(isPressed)

export const isProtectClick = (event, shortcut) => isPressed[shortcut](event)

export function shortcutLabel(shortcut, isMac) {
  if (shortcut === 'none') return 'Aucun raccourci'
  const key = { ctrl: isMac ? '⌘' : 'Ctrl', alt: isMac ? '⌥' : 'Alt', shift: 'Maj' }[shortcut]
  return `${key} + clic`
}

// The saved choice, or the default when nothing valid is saved.
export function readShortcut(storage) {
  try {
    const saved = storage?.getItem(SHORTCUT_STORAGE_KEY)
    return SHORTCUTS.includes(saved) ? saved : DEFAULT_SHORTCUT
  } catch {
    return DEFAULT_SHORTCUT
  }
}

// If storage is blocked, the choice still applies until the page is reloaded.
export function saveShortcut(storage, shortcut) {
  try {
    storage?.setItem(SHORTCUT_STORAGE_KEY, shortcut)
  } catch {
    // Nothing to do: see above.
  }
}
