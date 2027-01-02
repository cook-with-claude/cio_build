import assert from 'node:assert/strict'
import { test } from 'node:test'
import { isInAppBrowser } from './inAppBrowser.js'

const IPHONE = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko)'
const ANDROID = 'Mozilla/5.0 (Linux; Android 15; Pixel 8'

test('inside another app', () => {
  for (const name of [
    `${IPHONE} Mobile/15E148 Instagram 380.0.0.0 (iPhone16,1; iOS 18_5; fr_FR)`,
    `${IPHONE} Mobile/15E148 [FBAN/FBIOS;FBAV/500.0;]`,
    `${IPHONE} Mobile/15E148`,
    `${ANDROID}; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/140.0.0.0 Mobile Safari/537.36`,
  ]) assert.equal(isInAppBrowser(name), true, name)
})

test('an ordinary browser', () => {
  for (const name of [
    `${IPHONE} Version/18.5 Mobile/15E148 Safari/604.1`,
    `${IPHONE} CriOS/140.0.0.0 Mobile/15E148 Safari/604.1`,
    `${ANDROID}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36`,
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15',
    '',
  ]) assert.equal(isInAppBrowser(name), false, name)
})
