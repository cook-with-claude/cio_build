// Free text a student or the counselor types (« Autre », a longer-time reason,
// a name for an in-person meeting): the twins of the database's
// private.trim_text and private.is_clean_text (Codex #4 S7). Shared examples in
// test/text-cases.json run on both sides, so the screen never accepts what
// the server refuses, nor the reverse.

// Counted like the database counts (char_length): one per Unicode code point,
// so an emoji counts 1, not the 2 of JavaScript's .length.
export const charCount = (text) => [...text].length

// Removes spaces and line breaks at both ends, the ones String.prototype.trim
// removes (the database's private.trim_text removes the same).
export const trimText = (text) => (text ?? '').trim()

// Spaces that may not open or close the text.
const EDGE_SPACE = /^[\s\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]|[\s\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]$/u
// Control and invisible characters, refused anywhere (zero-width spaces,
// direction marks, tag characters, variation selectors, blank fillers...),
// and half an emoji (a lone surrogate, e.g. one cut by a field's maxLength),
// which the database could never store.
// Matching control and combining characters is the point here, hence the
// two lint rules switched off for these two lines.
// oxlint-disable-next-line no-control-regex, no-misleading-character-class
const HIDDEN = /[\u0001-\u001F\u007F-\u009F\u00AD\u034F\u0600-\u0605\u061C\u06DD\u070F\u0890\u0891\u08E2\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F\u2028-\u202E\u2060-\u206F\u2800\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0-\uFFFB\u{110BD}\u{110CD}\u{13430}-\u{1343F}\u{1BCA0}-\u{1BCA3}\u{1D173}-\u{1D17A}\u{E0000}-\u{E0FFF}\uD800-\uDFFF]/u
// Three combining accents in a row ("stacked" text; French needs one).
// oxlint-disable-next-line no-misleading-character-class
const STACKED = /[\u0300-\u036F\u1AB0-\u1AFF\u1DC0-\u1DFF\u20D0-\u20FF\uFE20-\uFE2F]{3}/u

// 1 to max characters, nothing hidden, no space at either end.
export function isCleanText(text, max) {
  if (typeof text !== 'string') return false
  const n = charCount(text)
  return n >= 1 && n <= max && !EDGE_SPACE.test(text) && !HIDDEN.test(text) && !STACKED.test(text) && !text.includes('\u0000')
}
