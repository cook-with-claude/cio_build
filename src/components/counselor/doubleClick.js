// When a click changes what is under the pointer, the rest of a double-click lands
// on something else: the next student's « Accepter » once a request has left the
// list, or « Annuler et prévenir l’élève » where « Annuler » was (on phones).

const DOUBLE_CLICK_MS = 500 // Windows' own default
const SAME_SPOT_PX = 48 // about a fingertip: two taps never land on the same pixel

const isRepeat = (previous, next) =>
  next.detail > 0 && // 0: the keyboard
  next.timeStamp - previous.timeStamp < DOUBLE_CLICK_MS &&
  Math.hypot(next.clientX - previous.clientX, next.clientY - previous.clientY) <= SAME_SPOT_PX

// Call it with the click just handled: quick clicks that follow on the same spot
// do nothing, whatever is there now. The first other click works as usual.
export function ignoreRestOfDoubleClick(event, page = document) {
  if (event.detail === 0) return
  let previous = event
  const onClick = (next) => {
    if (!isRepeat(previous, next)) {
      page.removeEventListener('click', onClick, true)
      return
    }
    previous = next
    next.preventDefault()
    next.stopPropagation()
  }
  // true: before the click reaches the buttons (React listens further down).
  page.addEventListener('click', onClick, true)
}
