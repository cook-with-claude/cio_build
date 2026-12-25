# Prise de rendez-vous avec la conseillère d'orientation (CPF)

A web app for students of the Collège Protestant Français (Beirut) to book an orientation session with the school counselor online, instead of walking into her office. Built by two Terminale students, with the counselor and with the school's agreement.

- **Demo (fake data):** https://cio-cpf.vercel.app. Frozen at the git tag `demo-final`.
- **Status:** the real version is being built; a pilot is planned for January 2027. See `docs/STATUS.md`.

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
The users are minors. The app stores only the minimum (name, class, level, school e-mail, bookings and their topic), never session notes, and deletes bookings at the end of the school year. The full rules are in `docs/rules.md`.

This repository is public: it contains no secrets and no real student or staff data. To report a problem, see `SECURITY.md`.

## For contributors (and Claude Code)
Start with `CLAUDE.md`, then `docs/STATUS.md`.
