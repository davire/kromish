# AGENTS.md — Kromish

General guidance for AI agents. Details live in the documents below, not here.

## Project
Kromish gives KDE Plasma 6 a look and feel inspired by ChromeOS: themes, icons, a launcher, a task bar, a status area, and a small C++/QML plugin for what QML cannot do alone. The interface is in English, translated through `i18n()` (`po/`); code and comments are in English. It is a public open-source project: see `CONTRIBUTING.md`.

## Documents
| File | Role | When |
| --- | --- | --- |
| `DESIGN.md` | Choices approved by the user. They must not regress. | Read before changing behaviour or looks; update when a choice is approved. |
| `CONTRIBUTING.md` | Rules for contributors, tests and translations. | Follow it like any contributor. |
| `CHANGELOG.md` | What changed for users, by version. | Add a line under *Unreleased* for every user-visible change. |
| `DEVLOG.md`, `TODO.md` | Local only, not in the repository: project memory (dead ends included) and work to do. | When present, read before investigating and write as you go. |

Git records validated work only. `DEVLOG.md` records the path that led there, so never reduce it to a list of commits.

## Principles
- Nothing fake: a control does what it says, or it is not shown.
- Degrade gracefully when a tool, a service or a device is missing.
- Never block the shell: no slow or synchronous call in the interface thread.
- Support both light and dark themes; take colours from one shared place.
- Text from outside (clipboard, network names, window titles, files) is plain text.
- Prefer Plasma's own APIs to parsing command output.
- Look for the root cause. When observation contradicts the documentation or the source, trust observation and write it down.

## Workflow
1. Read the relevant parts of `DESIGN.md` and `DEVLOG.md`.
2. Reproduce the problem before fixing it, with a test in `tests/` whenever possible. `tests/run.sh` runs them all in isolated sessions, without touching the user's desktop.
3. Install with `./reinstall.sh`, which restarts the shell. `./install.sh --apply` also replaces the user's panels: ask first, and back up the Plasma configuration.
4. Verify: `tests/run.sh` passes, no new error in the shell's journal.
5. Capture a screenshot of every visual change, cropped to the relevant part. Analyse the screenshots and work more if the issue isn't solved.
6. If the visuals are ok, show them to the user. Say plainly what was not verified.
7. Update the documents, then commit: one logical change per commit.

## After a Plasma or Qt update
Kromish relies on private KDE modules, which may change without notice. Run `tests/run.sh` first: it rebuilds the plugin and tests it against the new version, without touching the desktop. Then run `./reinstall.sh`.

A check at login notices such an update and offers to run the tests. If the shelf is unusable, `./rescue.sh` puts the standard KDE panel in its place, and `./rescue.sh --restore` brings Kromish back.

## Git
Personal project of the GitHub account `davire`. Never push with another account, and push only when the user asks.
