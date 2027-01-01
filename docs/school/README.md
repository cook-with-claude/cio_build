# Documents for the school

_Written 2027-01-01. Drafts: nothing here was sent. Nadim checks and sends; the answers go to `docs/decisions.md`, names to `CLAUDE.local.md` only._

| File | What | For |
|---|---|---|
| `fiche-donnees.html` | One page on the students' data (roadmap, R5) | the proviseur or the censeure |
| `test-telephones.md` | The test on real phones (roadmap, R1) | the volunteers, and whoever runs the session |

To get the PDF: open the page in Chrome, Ctrl + P, « Enregistrer au format PDF », A4. It must fit on one page.

## Before sending the « Fiche données »
The sheet describes the app as designed for the pilot (`docs/rules.md`, rule 2; `docs/architecture.md`, section 15). These lines are promises, not yet true in the code. **If one is dropped, correct the sheet and send it again.**

| The sheet says | Today |
|---|---|
| The data is erased by itself at year end | designed, not built (`docs/sections.md`, `[C]` step 5) |
| The e-mails leave from a school mailbox | agreed by IT (2026-12-17); the mailbox isn't connected |
| « L’application n’en garde pas de copie » | true of the app, but that mailbox's « Messages envoyés » keeps one unless IT sets a deletion rule (`docs/architecture.md`, 10). Ask IT |
| Backups keep the data a few days more | Supabase Pro keeps 7 days. Not paid for yet |
| Technical sign-in data: date, IP address, browser | kept by Supabase. How long its logs keep a name or an address is still to check on `cio-dev` (`docs/architecture.md`, 15) |

Who may open the production database is an open question (Q8), so the sheet asks it.

Not legal advice: the school decides which rules apply to it, in Lebanon and as a French school abroad.
