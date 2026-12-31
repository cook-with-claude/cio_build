# The full project review (for later)

_Nadim's idea, 2026-12-30. **No date:** it starts when Nadim says so. Nadim and Claude do it together; Khaled's view is asked too. The list below is a starting point [PROPOSAL], to adjust on the day._

## Why
Step back from the daily tasks and look at the whole project. Two questions:
1. **The project:** is everything going to plan, and which small things would make it better or safer? Example: on 30 December, a simple question about the architecture showed that nothing automatic kept the student and counselor sides apart.
2. **How we work:** what went well, what went badly, what did we learn, and what do we change?

It doesn't replace `/ship-check` (the GO / NO-GO before the pilot and the launch) or the Codex checkpoints. Those ask « can we ship this? »; this one asks « are we building the right thing, in a good way? ».

## Part 1: the project
Each answer comes with proof (a file, a test, a number, a screen tried), never « it should be fine ».

- **Plan:** does what is built match `docs/v1-scope.md` and `docs/roadmap.md`? What is late, forgotten, or no longer useful? Are the promises made to the school kept?
- **The people who use it:** does it still give the counselor zero extra work? Can a student book in a few taps, on a real phone?
- **Safety and privacy:** who can read and change what, sign-in, what is stored and for how long, secrets, libraries to update. A recognised list to compare with: OWASP ASVS.
- **Code:** are the parts still separate? Anything duplicated, unused, or too complicated?
- **Tests:** what is not tested at all? Would the tests really turn red if an important rule broke?
- **When something goes wrong:** who is told, how do we go back to the previous version, do backups restore, what if Supabase, the e-mails or Google stop?
- **After June 2027:** could the school run it without us?
- **Documents:** do they contradict each other or the code? Which can be shortened or removed?

## Part 2: how we work
Look at the facts first (`docs/session-log.md`, `docs/decisions.md`, `docs/reviews/`, the pull requests, the night log), then at what each of us felt.

- **What went well,** and why, so that we keep it.
- **What went badly,** and why. We look for what in our way of working allowed it, never for who is to blame.
- **Where time was lost:** how long pull requests wait, and for what; the nights when nothing could be built; work done twice.
- **Reviews:** which one found the real problems (Claude's agents, Codex, a person trying the app)? Which problems got past all of them?
- **The tools:** night shifts, morning brief, verdicts, Codex, skills. For each one: keep, change or stop.
- **The rules:** which ones protect us, and which only slow us down?

A few numbers help to see a trend, not to judge anyone: days from opening to merging a pull request, how many fixes had to be fixed again, nights with and without a result.

## How it goes
1. Claude gathers the facts and prepares a short summary, in plain language. It changes nothing.
2. Nadim, and Khaled, each note what they think went well and badly **before** reading it, so that it doesn't influence them.
3. We talk it through, and rank what was found: must fix before the pilot, worth doing, later, or no.
4. **We keep three to five actions at most,** small and precise, each with a name and a date. The rest goes to `docs/roadmap.md`, Parked.
5. The result goes in `docs/reviews/`, the decisions in `docs/decisions.md`. The next review starts by checking whether these actions were done.

The repository is public: no names of students or staff, no school data, and no security hole described before it is fixed.
