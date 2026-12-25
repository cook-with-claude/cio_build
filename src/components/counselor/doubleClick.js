// When a click removes what it was on (a request she answers leaves the list),
// the page moves up and something else slides under the pointer. The rest of a
// double-click would then land on it, e.g. on the next student's « Accepter ».

export const DOUBLE_CLICK_MS = 500 // Windows' own default
const SAME_SPOT_PX = 24 // a finger never lands twice on exactly the same pixel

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
  page.addEventListener('click', onClick, true)
}
