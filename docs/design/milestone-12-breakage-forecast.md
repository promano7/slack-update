# Milestone 12 - Breakage forecast (D6)

Status: design, agreed with the author and approved on 2026-12-09. Settles D6.

## Why

On 2026-12-07 a real upgrade of -current took Python from 3.12 to 3.14. The
breakage check after the upgrade named two `_SBo` packages (`libpeas`, `xapp`)
and eleven `_csb` packages left with files for Python 3.12 (breakage journal,
entries of 2026-12-07; facts 232, 235, 240, 241, 243 and 244). The advice
repaired them all, but only after the upgrade, and the SBo ones had to be
rebuilt by hand.

The author wants to know before confirming an upgrade that it will break
third-party packages and leave rebuilds to do by hand, so that the upgrade can
be postponed to a moment with enough time to compile. The forecast serves one
decision: continue now, or postpone.

## Goals

- Before the upgrade is confirmed, say which third-party packages the upgrade
  is expected to break, why, and how each would be repaired afterwards.
- Make the cost visible: which packages need a rebuild by hand (SBo, other
  third-party), and which the step `csb` of the run rebuilds by itself.
- One run from a text console (tty) repairs the forecast `_csb` packages,
  whether or not csb has new builds of them.
- Postponing costs nothing: answering no to the existing question cancels the
  run before any package is installed.

## Non-goals

- Forecasting libraries that the new stock packages no longer ship (option 2
  below). Added only after a real breakage of that kind is recorded in the
  breakage journal, by the same reasoning as D5.
- Reading the text of the ChangeLog (option 3 below).
- A forecast in the tray or in `slack-update check` before a run starts. The
  author chose the run (2026-12-09).
- An estimate of the time a rebuild takes.
- A forecast for SBo kernel-module packages on a kernel upgrade. Milestone 7
  already tells the user after the restart. It fits the same purpose and may
  become its own decision later.
- Any change to what `slack-update broken` prints.

## Known limitations

- `ldd` lists indirect needs too, so a third-party ELF file that needs only a
  stock library which itself needs `libpythonX.Y` (such as `liblldb.so.23`) is
  forecast broken, although that library keeps its soname when Slackware
  rebuilds it for the new Python (found in the final review, 2026-12-09).
- An `_SBo` package with a new version on SlackBuilds.org is updated by the step
  `sbo` of the same run, after the upgrade, which repairs it; the forecast still
  lists it to rebuild by hand, because the SBo updates are known only after
  `sbopkg -r` in that step (`xapp` 3.4.3 to 3.4.4 in the real run of 2026-12-12).

## Anti-goals

- A forecast that warns on upgrades that break nothing. A warning that is
  usually wrong is ignored. The forecast is exact or it says nothing.
- A forecast that decides for the user or blocks the upgrade. It only adds
  information before the existing question.
- Running `ldd`, or any part of the breakage check, as root.
- A forecast that looks complete when it is not. It says what it does not
  forecast, as `broken` does.
- A forecast that could not be made and reads as "nothing will break". A
  forecast the tool could not make is said to be missing (rule "a result the
  tool does not positively recognise is a failure").

## Constraints found in the code

- `/var/lib/slackpkg/pkglist` describes the new tree only after
  `slackpkg update`, which runs in the root phase (`root_step_update`).
  `slackpkg check-updates` downloads only `CHECKSUMS.md5.asc`, to a temporary
  directory, so nothing outside the run sees the new versions.
- The breakage check never runs as root. In a run it runs as the user, before
  the root phase (`upgrade_session`, phase 1, `upgrade-broken-before`) and
  after it (phase 3).
- The root phase already shows the new ChangeLog entries and then asks
  "Continue with the upgrade?" (`root_step_changelog`). Answering no stops the
  run as cancelled, and the upgrade stays marked as pending.
- The user's side already passes facts to the root phase as validated
  arguments (`--csb-broken=NAME,...` in `root_run_args`).
- `slackware64-filelist.gz` can lag behind `pkglist` (on 2026-12-09 the
  filelist had `python3-3.14.10-x86_64-1`, `pkglist` had build 2). The chosen
  approach does not read the filelist.

## Approaches

1. **Python version change only (chosen).** Compare the major.minor version of
   the installed `python3` with the one in the new `pkglist`. When they
   differ, every third-party package that has files under
   `usr/lib(64)/pythonX.Y/` of the installed version, or an ELF file that
   needs `libpythonX.Y.so.*` of the installed version, is forecast broken.
   This is exact, needs only `pkglist` and what the breakage check already
   reads, and covers the only real breakage on record.
2. **Python plus libraries that disappear.** For each library a third-party
   ELF file needs today, check whether the new version of the stock package
   that ships it still ships a file of that name, from the filelist. Rejected
   for now: the filelist lacks the symlinks made by `doinst.sh`, so names
   match only by prefix; the filelist can lag behind `pkglist`; and no real
   breakage of this kind is on record (the library cases in the journal were
   made on purpose).
3. **Parsing the ChangeLog text** for lines such as "Shared library
   .so-version bump". Rejected: the text is written by a person, its wording
   varies, and it does not name the library.

The author chose approach 1 on 2026-12-09.

## The design

### Two halves

The forecast is split between the two sides of a run, because the side that
can run `ldd` (the user) runs before the side that has the new `pkglist`
(root).

1. **User side, phase 1.** Together with the breakage check before the
   upgrade, and without root, record which third-party packages use the
   installed Python version X.Y, and how: a directory `/usr/lib(64)/pythonX.Y`
   in the package's file list, or an ELF file whose needed library
   `libpythonX.Y.so.*` resolves now. X.Y is the version of the `python3`
   that the breakage check finds (`BROKEN_PYTHON_VERSION`), the first one in
   the user's `PATH`, which may not be the system's (conda, pyenv,
   `~/.local/bin`); the root side checks it, step 3.
2. **Pass it to the root phase** as validated arguments, in the manner of
   `--csb-broken`: the version X.Y and the full package names, each checked
   against a strict pattern. Root treats them as text to show and to compare,
   never as paths to open or commands to run.
3. **Root side, in `root_step_changelog`.** After the new ChangeLog entries
   and before "Continue with the upgrade?", check X.Y against the major.minor
   of the installed `python3` package record (record names only); when they
   differ, no record is installed, or the records give more than one
   major.minor or one that cannot be read, the forecast is not made. Then read
   the version of `python3` in the new `pkglist` and compare its major.minor
   with X.Y. Print the forecast block, then ask the existing question.

### What the block says

When the version changes and packages use it (example from the case of
2026-12-07; wording is the builder's within these lines):

```
Breakage forecast: python3 goes from 3.12 to 3.14 if it is upgraded.
These 13 third-party packages use Python 3.12 and are expected to break:

To rebuild by hand after the upgrade (SBo):
  libpeas, xapp            sbopkg -i "libpeas xapp"
Rebuilt by the step csb of this run (from a text console (tty)):
  cinnamon, pexpect, polib, ... (11)

Only a change of the Python version is forecast; libraries that the new
packages no longer ship are not.

Continue with the upgrade?
```

- Packages are grouped by how they are repaired, with the same advice the
  breakage check gives after an upgrade (Milestones 7 and 8): the `sbopkg`
  command for `_SBo` packages, the step `csb` for `_csb` packages, and "rebuild
  it from its source" for any other third-party package.
- **The forecast `_csb` packages join the build set of the step `csb`.**
  Today the step `csb` rebuilds an installed `_csb` package when csb has a
  newer build, or when the breakage check before the run found it broken
  (`--csb-broken`; design of Milestone 8). A package that the forecast names
  is not broken yet before the run, so without this change it would be
  rebuilt in the same run only if csb had a newer build. On 2026-12-07 csb
  had: the file `csb-results` of the clone's run `run-2026-12-07T22-56-55`
  (fact 243) classes the eleven as `update`, each with its build number
  raised (for example `python3-pyinotify` 0.9.6-1 to 0.9.6-2), and the
  summary of the clone's run of 10:46 (fact 232), where the check before the
  run had already found them broken, shows the same raised builds, because a
  newer build wins over "broken" in `root_csb_set`. The author decided on
  2026-12-09 that the forecast `_csb` packages are rebuilt at the same version
  by the step `csb` of the same run, as `--csb-broken` packages are, whether
  or not csb has new builds. They are added only when the Python version
  really changes in the new `pkglist`, which root knows at the ChangeLog step.
  The same rules apply to them as to `--csb-broken` names: each must be an
  installed `_csb` package, or it is ignored with a line in the journal.
- The `csb` line reads "Rebuilt by the step csb of this run (from a text
  console (tty))". When the run was started from a graphical session the step
  `csb` is skipped: the line says so, and that a run from a text console
  (tty) rebuilds them. The same when a terminal attached to the run is not a
  text console, such as an ssh login, as the step `csb` checks that at its
  question (found in the final review, 2026-12-09; fixed 2026-12-12).
- Every user text that says "text console" follows it with "(tty)", as in
  the rest of the tool (author's rule, 2026-12-09).
- Each package appears once, even when it has both a Python directory and a
  `libpython` need.
- When the version does not change: one line, such as "Breakage forecast:
  none (python3 stays at 3.12; only a change of the Python version is
  forecast)."
- When the version changes and no third-party package uses it: one line
  saying so.
- When the forecast cannot be made, one line that says it was not made and
  why, never "none". Cases: the breakage check before the upgrade did not
  finish (the run already asks "Continue without the comparison?"); its Python
  data cannot be read; the user side passed no Python data; the Python the
  check found is not the installed `python3` package, or no `python3` package
  is installed, or the installed records give more than one major.minor or
  one that cannot be read; `pkglist` cannot be read, has no `python3` line, its
  version cannot be read, or it has `python3` at more than one major.minor.
- When `python3` is blacklisted in `/etc/slackpkg/blacklist`, slackpkg will
  not upgrade it: the block says so and forecasts nothing. Blacklisted means
  what slackpkg 15 reads in its blacklist: the lines are matched against every
  `pkglist` line of `python3` and the installed `python3` records.
- The block is part of what the run shows on its terminal and is kept in the
  run directory with the other step files, so the summary or a later reader
  can find it.

### What does not change

- The question "Continue with the upgrade?" and what a no does.
- `slack-update broken` and its output.
- The tray and `slack-update check`.

## Evidence (exit criteria)

- `make check`: fixtures for the user-side record (fake package database,
  fake `ldd`) and for the root-side block (fake `pkglist` with and without a
  Python change, a missing `python3` line, a blacklisted `python3`, no data
  from the user side, a mix of `_SBo`, `_csb` and untagged packages, a
  graphical run), and for the build set of the step `csb` with forecast
  packages that csb has no new build of.
- `sudo make check-root`, run by the author.
- A real run on the ELILO clone restored to its snapshot with kernel 7.3.6 and
  Python 3.12, from a text console: the forecast names `libpeas`, `xapp` and
  the eleven `_csb` packages before "Continue with the upgrade?". The author
  answers no first and confirms nothing was installed and the upgrade is still
  pending; then runs again, answers yes, and the breakage check after the
  upgrade finds no package outside the forecast. Recorded in
  `docs/verified-facts.md` and in the breakage journal. If the mirror has
  moved on since 2026-12-07, the forecast and the findings are compared with
  each other, not with the list above.

## Roadmap changes

- D6 moves from "Open decisions" to the decision log, with the choice of
  approach 1 and the place in the run.
- A new Milestone 12 with the tasks of this design.
- The manual and `slack-update(1)` describe the forecast in the section of
  the run, in words a novice can follow.

## Left to the builder

- The exact format of the arguments from the user side to the root phase.
- How the user side gets the `libpython` needs: from the `ldd` output the
  breakage check already reads, or from a separate pass, as long as `broken`
  prints the same as before and `ldd` runs once per file.
- The exact wording of the block, within the lines above.

## Calls made by the assistant

These were not asked of the author and can be corrected:

- The forecast is a new Milestone 12, not a task inside an existing one.
- A blacklisted `python3` gives "no forecast, python3 is blacklisted".
- When the user may deselect `python3` in slackpkg's dialog, the block says
  "if it is upgraded" instead of trying to know the choice in advance.
- The design file lives in `docs/design/`, like the other milestones, instead
  of `docs/superpowers/specs/`.
- At the question, root does not know whether the later steps will run (the
  step `csb` needs a text console, enough space, and the steps before it not
  cancelled). The `csb` line names those conditions in words and makes no
  per-package claim about csb's new builds; root does no network work in the
  ChangeLog step.
- Every forecast `_SBo` package is listed under "rebuild by hand", even if the
  step `sbo` of the same run might upgrade it because SBo has an update. This
  can only overstate the work, never hide it. It keeps the Milestone 7
  decision: the tool prints the `sbopkg` command and does not rebuild broken
  SBo packages itself. The breakage check after the upgrade shows what is
  really left.
- The summary of the run does not change. The block is kept as a file in the
  run directory, and the comparison of the exit criterion (findings after the
  upgrade against the forecast) is made by hand from that file and the
  summary.
