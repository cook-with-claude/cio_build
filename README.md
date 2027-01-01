# Counselor booking for a school in Beirut

Students at the Collège Protestant Français book a session with the school counselor from their phone, instead of walking into her office and interrupting someone else's.

**[Try the demo](https://cio-cpf.vercel.app)** (in French, fake data). Switch between « Élève » and « Conseillère » to see both sides.

![The counselor's week: open, booked and protected slots](docs/images/counselor.png)

<p>
  <img src="docs/images/student.png" alt="A student picks a day and an available slot" width="32%">
  <img src="docs/images/booking.png" alt="The student chooses a topic and confirms" width="32%">
</p>

## Status

The school has approved the project, and a pilot with the counselor is planned for January 2027. The demo is frozen; the live version, with real sign-in, a database and e-mails, is being built on `main`. Details: [`docs/STATUS.md`](docs/STATUS.md).

## What makes it interesting

- **No extra work for the counselor.** That is rule 1: anything that would add some is challenged before it gets built. The choices are in [`docs/decisions.md`](docs/decisions.md).
- **The users are minors,** so the app stores as little as possible, never stores session notes, and deletes bookings at the end of the school year.
- **The database enforces the booking rules.** School bells, holidays, cutoff times and one booking per student are checked on the server, never only on the screen.
- **A second opinion on risky code.** We build with Claude Code, and a second AI (Codex) reviews the risky parts. What it found is in [`docs/reviews`](docs/reviews).

**Built with** React, Vite, Tailwind and Supabase (Postgres).

## Who builds it

Two final-year students at the school: [Nadim Abdul Malak](https://github.com/cook-with-claude) and [Khaled](https://github.com/smoky0y). Both build, and each reviews the other's work.

## Run it locally
You need Node.js 24 (the version in `.nvmrc`; CI and the hosts use it too).

```
npm install
```

```
npm run dev
```

Then open http://localhost:5173. Tests: `npm test`. Lint: `npm run lint`.

Production build: `npm run build`. It needs `VITE_DATA=demo`, so that no build picks its data by accident. Either put the line `VITE_DATA=demo` in a file named `.env.local`, or set it for one terminal:

Windows PowerShell:

```
$env:VITE_DATA = "demo"
```

macOS, Linux or Git Bash:

```
export VITE_DATA=demo
```

## Privacy
The users are minors. The app stores only the minimum listed in `docs/rules.md` (rule 2), never session notes, and deletes bookings after the end of the school year.

This repository is public: it contains no secrets and no real student or staff data. To report a problem, see `SECURITY.md`.

## For contributors
Start with `CLAUDE.md`, then `docs/STATUS.md`.
