# Brand: Rendez-vous d’orientation (CPF)

_Last updated: 2026-12-02. Text copy of the project's brand guidelines (13-brand-guidelines in the Claude project; visual reference: the design system « Rendez-vous d’orientation — CPF »). **The app's code (`src/index.css`) is the source of truth for colours and fonts:** if you change a token there, tell Nadim so the guidelines and the design system get updated too._

## When to use this file
- **App UI:** rule 8 still wins: match `demo-final` exactly. This file explains the system behind it; never add a colour or font that isn't in `src/index.css` without Nadim's OK.
- **Everything that isn't the app:** e-mails the app sends, PDFs, slides, videos, social posts, posters, QR codes. Follow the block below.

## Brand block (paste into any prompt for a design or video tool)
```
BRAND — Rendez-vous d’orientation (CPF). Follow strictly.
- Feel: calm, trustworthy, a well-run school office. Mostly white (~80%), colour only with meaning.
- Colours: action #1767b1 · available/confirmed #198451 (text #146c43) · waiting #fada3f (dark text only) · today #f26535 (never text; orange text #c2461b) · decoration blue #0a84d0 · text #101c28 · muted text #505c69 · background #f8fafd · borders #dde4e9 · dark/title cards #091018.
- Signature: the four-colour band (blue #0a84d0, orange #f26535, green #198451, yellow #fada3f, equal widths, that order), once per surface, thin, full width, top or bottom.
- Font: Geist (Google Fonts), fallback Inter. 400 text, 500 labels, 600 titles. Big text letter-spacing −0.02em.
- Shapes: 12px corners, pills for badges, hairline borders, little shadow. Motion: calm springs, no flashy effects.
- Language: French, « vous », French typography (« », ’, É). Use the app’s words: Disponible, Confirmé, En attente, Fermé, créneau, rendez-vous, la conseillère.
- Never: gradients, neon, emoji walls, stock photos, AI people, students’ faces or real names, the CPF crest, a made-up brand name.
- In the app repo: src/index.css already holds these tokens; reuse them, add no new colours or fonts without Nadim’s OK.
```

## Rules that matter most in code
- **States are never told apart by colour alone:** always a word (« Disponible », « Confirmé », « En attente », « Fermé »).
- **Contrast:** white text only on #1767b1, #198451, #c2461b; never text in #f26535; dark text only on #fada3f.
- **E-mails the app sends:** light background, Geist with Inter/system fallback, the band once at the top, « vous », signed « La conseillère d'orientation », no emoji, no images of people.
- **Logo:** the app mark only (`src/components/Logo.jsx`, `public/favicon.svg`); a redesign is planned before launch. **No CPF crest** until the administration approves.
- **App name:** « Rendez-vous d’orientation » for now. Nadim proposes « RDV-CIO » (2026-12-25); the CPF has not validated a name or a logo yet.
- **Imagery:** real app screenshots on fake data. No students' faces, voices or names. One exception: the signed-out screens show a photo of the school's courtyard, with nobody on it (Nadim, 2026-12-26; the school agreed).
