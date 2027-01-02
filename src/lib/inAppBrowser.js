// Is this page open inside another app (Instagram, WhatsApp...)? Google refuses
// to sign anyone in there. A guess from the browser's name: when in doubt, false.
// For the « Ouvrez cette page dans Safari ou Chrome » screen ([A] step 4).

export function isInAppBrowser(userAgent) {
  if (/\bInstagram\b|\bFBA[NV]\b|\bFB_IAB\b/.test(userAgent)) return true
  if (/Android/.test(userAgent)) return /; wv\)/.test(userAgent)
  // Safari, and Chrome or Firefox on an iPhone, all say « Safari/ ».
  return /iPhone|iPad|iPod/.test(userAgent) && !/Safari\//.test(userAgent)
}
