// The only file that talks to Supabase (docs/foundation.md, section 1).
// The client is made elsewhere and passed in; screens and stores never import
// Supabase. Nothing here logs: parameters and answers are about students.

import { KNOWN_CODES } from './errorMessages.js'

// kind: 'refused' (the server said no, nothing was written), 'signedOut', or
// 'noAnswer' (we don't know if it was written). The stores add 'changed': after
// a lost answer, the data shows something else (state/liveData.js). Never carries the server's
// message, details or hint.
export class ApiError extends Error {
  constructor(kind, code) {
    super(`${kind}:${code}`)
    this.kind = kind
    this.code = code
  }
}

const call = (fn, ...params) => ({ fn, params })

// Each method's database function and its parameters, in the SQL's order
// (api.test.js compares them with supabase/migrations).
export const CALLS = {
  myRole: call('my_role'),
  daysOff: call('list_days_off', 'p_from', 'p_to'),
  listClasses: call('list_classes'),
  chooseClass: call('choose_my_class', 'p_class'),
  bookableSlots: call('list_bookable_slots'),
  myBookings: call('my_bookings'),
  saveTimetable: call('save_my_timetable', 'p_weeks', 'p_request_id'),
  deleteTimetable: call('delete_my_timetable', 'p_request_id'),
  book: call('book_slot', 'p_slot_id', 'p_topic', 'p_topic_other', 'p_long_reason', 'p_long_reason_other', 'p_request_id'),
  cancelMine: call('cancel_my_booking', 'p_booking_id', 'p_reason'),
  counselorSlots: call('counselor_slots', 'p_from'),
  counselorBookings: call('counselor_bookings', 'p_from'),
  setCell: call('set_cell', 'p_date', 'p_start', 'p_kind', 'p_request_id'),
  openDay: call('open_day', 'p_date', 'p_request_id'),
  closeDay: call('close_day', 'p_date', 'p_request_id'),
  copyWeek: call('copy_previous_week', 'p_week_start', 'p_batch_id'),
  undoCopy: call('undo_copy', 'p_batch_id'),
  answer: call('answer_request', 'p_booking_id', 'p_answer'),
  cancel: call('cancel_booking', 'p_booking_id', 'p_close_slot'),
  addMeeting: call('add_in_person_booking', 'p_date', 'p_start', 'p_name', 'p_topic', 'p_request_id'),
  cancelDay: call('cancel_day', 'p_date', 'p_request_id'),
  updateSettings: call('update_settings', 'p_request_id', 'p_slot_minutes', 'p_cutoff_time', 'p_approval_mode'),
}

// These take one object, with the parameters' names in camelCase
// (p_slot_id -> slotId). The others take them in order.
const TAKES_OBJECT = ['book', 'setCell', 'addMeeting', 'updateSettings']
const argumentName = (param) => param.slice(2).replace(/_(\w)/g, (_, c) => c.toUpperCase())

// Table reads: the database's row-level security picks the row, so no filter
// (and nothing about anyone) goes in the address.
const READS = {
  settings: ['settings', 'slot_minutes, cutoff_time, approval_mode, booking_horizon_weeks'],
  myProfile: ['profiles', 'id, full_name, class_name, level, class_year'],
  myTimetable: ['timetables', 'school_year, weeks'],
}

// The database refused the token before running anything. A school's filter can
// answer 401 too, with a page of its own and no code.
const isTokenRefused = ({ error, status }) => status === 401 && /^(PGRST\d+|42501)$/.test(error?.code)

function failure({ error, status }) {
  // 403 with 42501: the database took this account's rights away. Any other 403 may
  // come from a filter on the way.
  const isRightless = status === 403 && error.code === '42501'
  if (isTokenRefused({ error, status }) || isRightless || error.message === 'not_signed_in') return new ApiError('signedOut', 'not_signed_in')
  // Below 400 with an error: a body we can't read (captive portal, proxy), so
  // the write may have been done. Likewise 408, and a 401 that isn't the database's.
  if (!status || status < 400 || status === 401 || status === 408 || status >= 500) return new ApiError('noAnswer', 'no_answer')
  const known = status === 400 && error.code === 'P0001' && KNOWN_CODES.has(error.message)
  return new ApiError('refused', known ? error.message : 'unknown')
}

// `accessToken`: required, one api per account (null: only for a test without one). Asked before every
// request, it gives that account's access token, or null once the session is over
// or someone else's. The request carries this token itself, so on a shared
// computer a button of the student before can never act as the next one, even if
// the client's session changes at that very moment. (supabase-js 2.121.0 keeps an
// Authorization header that is already there.)
// A refused token (a phone whose clock is slow sends it too late) is asked for
// again once, as accessToken({ stale }): nothing had run, so it is sent again.
export function createApi(client, { timeoutMs = 15000, accessToken } = {}) {
  if (accessToken === undefined) throw new Error('createApi needs accessToken, the token of its own account')
  async function withToken(request, signal) {
    if (!accessToken) return request(signal)
    const sendWith = async (options) => {
      const token = await accessToken(options)
      if (signal.aborted) throw new Error('timeout') // too late: not sent any more
      if (!token) throw new ApiError('signedOut', 'not_signed_in')
      return { token, result: await request(signal).setHeader('Authorization', `Bearer ${token}`) }
    }
    const { token, result } = await sendWith()
    return isTokenRefused(result) ? (await sendWith({ stale: token })).result : result
  }

  // Sends one request, waiting timeoutMs at most.
  async function send(request) {
    const controller = new AbortController()
    let timer
    const tooLong = new Promise((_, reject) => {
      timer = setTimeout(() => {
        reject(new Error('timeout'))
        controller.abort()
      }, timeoutMs)
    })
    let result
    try {
      result = await Promise.race([withToken(request, controller.signal), tooLong])
    } catch (error) {
      throw error instanceof ApiError ? error : new ApiError('noAnswer', 'no_answer')
    } finally {
      clearTimeout(timer)
    }
    if (result.error) throw failure(result)
    return result.data
  }

  const api = {}
  for (const [method, { fn, params }] of Object.entries(CALLS)) {
    api[method] = (...args) => {
      const values = TAKES_OBJECT.includes(method) ? params.map((p) => args[0]?.[argumentName(p)]) : args
      const body = Object.fromEntries(params.map((p, i) => [p, values[i] ?? null]))
      return send((signal) => client.rpc(fn, body).abortSignal(signal))
    }
  }
  for (const [method, [table, columns]] of Object.entries(READS)) {
    // No automatic retry: the screen's own reload does that.
    api[method] = () =>
      send((signal) => client.from(table).select(columns).retry(false).abortSignal(signal).maybeSingle())
  }
  return api
}
