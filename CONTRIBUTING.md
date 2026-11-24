# Contributing

Remedia is a small project with one maintainer. Bug reports and ideas are welcome, and so
are small pull requests.

## Bugs and ideas

Open an issue: there is a form for a bug and one for a feature request. Search first, in
case it is already there.

A security problem does not go in an issue. [SECURITY.md](SECURITY.md) says where it goes.

## Pull requests

Small ones are welcome without asking first:

- a fix for a bug
- a correction to a translation. Spanish, Italian, Dutch and Portuguese were translated by
  machine, and so were the newer screens in German, French and Greek. Nobody who speaks
  them has read them yet.
- a correction to the documentation (`docs-site/`, `README.md`, `CLAUDE.md`)

Anything larger starts as an issue: a new feature, a new setting, a change to how a screen
works, a new dependency. Say what you would change and why, and wait for an answer before
you write it. Remedia leaves things out on purpose, so a good change that does not fit is
still declined. What it leaves out is in [README.md](README.md).

The Apple TV app comes first. The iPhone and Mac apps are in the tree and on hold, so a
pull request for them may wait.

Every pull request is read for two things: whether it works, and whether it belongs in
Remedia. [CLAUDE.md](CLAUDE.md) says what both readings look for, under "PR Review
Standard" and "Design Philosophy". There is no promise that a pull request is merged, or
of when it is read.

### Before you open one

- Read the part of `CLAUDE.md` that covers the code you touch. It says how the code is
  laid out and which traps are already solved.
- Build the Apple TV app and run the tests of what you changed (`CLAUDE.md`, "Build &
  Run"). Nothing is built in the cloud, so no check runs on a pull request by itself.
- The tests run inside the app and rewrite its saved sign-ins and settings. Run them with
  `python3 Scripts/run-tests.py`, which makes simulators of its own, and never on a
  simulator where Remedia is signed in to your server.
- Run `swiftlint lint --strict` and `python3 Scripts/public-check.py`.
- A string a user reads goes through the String Catalog (`CLAUDE.md`, "UI text and
  localization"). A translation is corrected in `Scripts/translations/<language>.json`
  when the string is there, and in the String Catalog when it is not. Then run
  `python3 Scripts/translate.py` and `python3 Scripts/translate.py --check`.
- Keep a pull request to one change. Comments and commit messages say what the code does
  and why, and name nobody.
- Use made-up values everywhere: never a real server address, password or token, and no
  title from your own library.

### Your own work, under this license

Send only work that is your own. Do not copy code from another project: its license may
not allow it here, and the GPL does not. A change you send is offered under this
repository's license, the [PolyForm Noncommercial License 1.0.0](LICENSE).
