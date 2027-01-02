// Coming back from Google: what is left in the address bar (docs/foundation.md 4).
// Anyone can write a link with their own text in it: the text is compared with
// our codes and never shown.

// Refusals of the database (private.sign_in_refusal) -> which screen.
const REFUSALS = {
  not_school_account: 'notSchool',
  google_only: 'notSchool',
  testers_only: 'testers',
}

// null when this isn't a return, else { reason }: the screen to show if nobody
// ends up signed in.
export function readReturn(href) {
  const url = new URL(href)
  const parts = [url.searchParams, new URLSearchParams(url.hash.slice(1))]
  const get = (name) => parts.map((part) => part.get(name)).find(Boolean)
  const isReturn = ['code', 'error', 'error_code', 'error_description', 'access_token'].some(get)
  if (!isReturn) return null
  const text = get('error_description')
  return { reason: Object.hasOwn(REFUSALS, text ?? '') ? REFUSALS[text] : 'failed', hasCode: Boolean(get('code')) }
}
