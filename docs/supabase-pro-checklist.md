# The day the school pays for Supabase Pro

_Saved 2026-12-19 at Nadim's request. Claude brings this list up as soon as Supabase Pro is mentioned (the school's answer is a blocker in `docs/STATUS.md`). Facts checked in Supabase's docs on 2026-12-19; check again before acting, since prices and plans change._

Pro is paid **per organization**: every project in that organization becomes Pro. Pro costs about $25 a month and includes enough compute credit for **one** small project. Each extra active project in the same organization costs about $10 more a month.

## Before paying
1. **Production goes in its own organization**, owned by the CPF owner account (`CLAUDE.local.md`). **Never upgrade « CIO CPF »** (the organization of `cio-dev`): `cio-dev` would then cost money for nothing. `cio-dev` stays on the free plan, with its keep-alive ping.
2. **The school's card must accept a US-dollar payment from Singapore**: Supabase bills from there. If a payment fails, Supabase **pauses the projects and goes back to the free plan**. Ask IT who watches the billing e-mails, and to note the card's expiry date.
3. Fill in the school's billing address (and tax ID, if it has one) on the organization's billing page.

## Right after paying (same day)
4. **Leave the « spend cap » ON** (it is on by default). Over the plan's limits, the app slows down or is restricted instead of sending a bill (rule 5: no surprise costs). The app is small; it should never come close.
5. **Don't buy extra compute or add-ons.** In particular, Point-in-Time Recovery costs about $100 a month and needs bigger compute; the daily backups are enough for us.
6. **Backups:** Pro keeps one backup per day for 7 days. The next day, check that the first one appears (Database → Backups).
7. **Do a restore test once, before the launch**, on a copy ("restore to a new project"), never on the live database: a restore stops the app while it runs. Write the steps in the runbook.
8. **Keep our own copy too:** Pro's backups can't be downloaded. A weekly `supabase db dump` from a GitHub Action, kept in a private place the school controls (never in this public repo: it holds students' names). It needs its own privacy check (`security-privacy-auditor`) before it is built.
9. **Two-step sign-in for everyone:** once every member has two-step sign-in (2FA) on, switch on "Require MFA to access organization" (organization → Security). Pro only. A member without it loses access straight away, so check first.
10. **Two owners:** the CPF owner account, plus one more person the school chooses, so nobody gets locked out. Who has access after June 2027 is the open Q8 in `docs/STATUS.md`.
11. **Pausing is gone** on Pro: no keep-alive ping for production (it would only add noise).
12. Run the Advisors on production (Security and Performance) and fix every warning.

## Not needed (cost money, no benefit for us)
- Supabase "branching" (a database per pull request): CI's throw-away database already does this for free.
- Bigger compute, read replicas, custom domain, log drains.
