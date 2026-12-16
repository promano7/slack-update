# slack-update roadmap

slack-update is an update helper for Slackware: it tells the user when updates
exist, runs the update steps in order with safety checks, and reports
third-party packages that an update has broken. [README.md](README.md) describes
it, and [docs/manual.md](docs/manual.md) is its manual.

This file is the ordered plan. It records what is done and what comes next. It
is written for a reader who administers a Slackware system.

**Status (2026-12-16):** Milestones 0 to 9 and 11 are closed. Milestone 1 closed
on 2026-11-18: `slack-update broken` exists, five real upgrades are recorded
in the breakage journal with no breakage, and a removed library was reported
with the program that needs it. Milestone 2 (`check`, `status` and `watch`)
closed on 2026-11-14. Milestone 3 (`upgrade`, `attach` and the root phase;
design in `docs/design/milestone-3-slackpkg-cycle.md`) closed on 2026-11-18:
the guards were shown by `sudo make check-root` (facts 75 to 78), and ten real
runs on the test machine are recorded (facts 79 to 88), among them a closed
terminal attached again, a plain console with `--sudo`, a killed run, a
cancelled run, a failed step, the program replaced during a run, the
`clean-system` guard, and a kernel upgrade with slackpkg's `.new` prompt in
run 10. Milestone 4 (the tray icon; design in
`docs/design/milestone-4-tray-icon.md`, D11 and D17 settled) closed on
2026-11-21: the finished tray ran on Cinnamon, KDE Plasma and Xfce, each under
X11 and Wayland, and has its final icons (facts 98 to 108). Its real runs
brought two fixes to the cycle (facts 109 to 111). The tray keeps its own make
targets (D33).
Milestone 5 (Flatpak; D20 settled, design in
`docs/design/milestone-5-flatpak.md`) closed on 2026-11-24: `sudo make
check-root` passed (fact 114), and five real runs updated Flatpak, the system
installation in runs 14, 16, 17 and 19 and the user installation in runs 18
and 19, with no root-owned file left in the home (facts 115 and 118 to 121).
Run 18 brought a change to the tray, which now shows the whole run as in
progress (facts 120 and 121). The blue icon of a running update has been seen
on all six desktops, the last KDE Plasma under X11 in real run 20 (fact 144).
Milestone 6 (SBo; D21 and D22 settled, design in
`docs/design/milestone-6-sbo.md`) closed on 2026-11-27: `sudo make
check-root` passed (fact 143), and five real runs upgraded an SBo package
(runs 21, 23, 25 and 26, and run 22, whose build failed and was reported with
the package name while the rest of the run went on; facts 145 to 147, 149 and
150). Milestone 7 (rebuild advice; D23 settled, design in
`docs/design/milestone-7-rebuild-advice.md`) closed on 2026-11-27: the advice
in `slack-update broken` and in the summary of a run, and the notification for
SBo kernel-module packages after a restart. The one-line command form
`sbopkg -i "A B"` was kept after `sbopkg -i` was measured with two packages
(facts 155 and 156), `sudo make check-root` passed (fact 157), and in the exit
run the command that `broken` printed repaired a broken `_SBo` package (fact
158). Milestone 8 (csb; D24 settled on 2026-11-28, design in
`docs/design/milestone-8-csb.md`, plan in
`docs/superpowers/plans/2026-11-28-csb.md`) closed on 2026-11-28: the csb
check, the step `csb` of the run and the advice of `broken`. `sudo make
check-root` passed with its two csb runs (fact 168), real run 27 updated eight
csb packages (fact 170), and real run 28 rebuilt three that were broken on
purpose (fact 171), both from a text console. Milestone 9
(coexistence with slackpkg+; brief in
`docs/design/milestone-9-slackpkgplus-brief.md`) was agreed on 2026-11-29. Stage
9a (D28 settled, design in `docs/design/milestone-9a-stock-rule.md`) is built and
passes `make check`, and `sudo make check-root` passed (fact 173). slackpkg+
1.8.4 was measured on the test machine (facts 176 to 182). D29 to D32 were settled
the same day, and the design of stage 9b is
`docs/design/milestone-9b-check.md` (plan in
`docs/superpowers/plans/2026-11-29-milestone-9b.md`). It passes `make check`,
and the confirmation on the test machine with slackpkg+ 1.8.4 closed the milestone
on 2026-11-29 (fact 184). Milestone 10 (publication; D33 and D34 settled, design in
`docs/design/milestone-10-publication.md`, plan in
`docs/superpowers/plans/2026-11-29-milestone-10.md`) began the same day: the man
pages, the manual, the short README, the changelog and the release procedure were
written, and version 0.1.0 was published on 2026-11-29 (fact 191). What is left of it
waits for the Slackware 16.0 release and a second machine. Milestone 11 (ELILO, D35;
design in `docs/design/milestone-11-elilo.md`, plan in
`docs/superpowers/plans/2026-11-30-milestone-11.md`) began on 2026-11-30 and closed on
2026-12-05: ELILO was measured on a VirtualBox clone (facts 199 to 208), `sudo make
check-root` passed on each build (fact 210) and on the last one (fact 229), and the real runs on the clone upgraded the
kernel with the copy that the tool offers and with the commands pasted by hand, with a
Ctrl+C during the copy, with versions in the names and with an initrd of the author's
own, while a run on the test machine showed
GRUB unchanged (facts 211 to 219). Nine variants of `elilo.conf` showed what ELILO 3.16
itself does (facts 220 to 228); with them the tool understands more of `elilo.conf`
since 2026-12-06 (D40). Version 0.2.0 (ELILO, D40 to D42): its release commit `cd21328`
was checked on the test machine and on the ELILO clone on 2026-12-07 (facts 238 to 244),
and published the same day (fact 245). Milestone 12 (the breakage forecast, D6;
design in `docs/design/milestone-12-breakage-forecast.md`) was built and documented on
2026-12-09, and its build `f3a3c3a` was checked by the author on the test machine and on
the ELILO clone on 2026-12-11 and 2026-12-12 (facts 246 to 251). Version 0.3.0 (the
forecast): its release commit `4074caa` was checked on both on 2026-12-13 (facts 252 to
256), and published the same day (fact 257). D43 (with versions in the names of
`elilo.conf`, the edit made before the copy) was built on 2026-12-13 (fact 258) and
run by the author on the ELILO clone on 2026-12-15 (facts 259 to 263). The texts of a
file of the EFI partition that is not there yet were changed the same day (fact 264), and
run by the author on the clone on 2026-12-16 (facts 265 to 269). Version 0.3.1 (D43 and
those texts): its release commit `3af3393` was checked on both on 2026-12-16 (facts 270
to 273), and published the same day (fact 274).

## How to read this file

- Milestones are done in order, and the first public version contains Milestones 1
  to 9 (D33). Milestones 10 and 11 are the exception: what is left of 10 waits for
  Slackware 16.0, 11 and 12 are built meanwhile, and none holds another back (D35). A
  waiting period inside one milestone, such as "five real upgrades", does not block
  building the next one.
- A decision is settled by the author before the first task that depends on it.
  It then moves from "Open decisions" to the "Decision log".
- A box is ticked only when the task is done and its result is recorded: in a
  test, in [docs/verified-facts.md](docs/verified-facts.md), in
  [docs/breakage-journal.md](docs/breakage-journal.md), or in the decision log.
- A task that starts with "Author:" needs the author in person. Any other task
  can be done by the author or by an assistant working in the repository.
- Tasks of later milestones are less detailed on purpose. A milestone's task
  list is revised, and its design written under `docs/design/`, when that
  milestone starts.
- Where this file and [concepts_brief.md](concepts_brief.md) differ, this file
  is right. The brief records the design review that came before the plan.

Terms used by the rules:

- A **tag** is the suffix after a package's build number that names where the
  package came from: `_SBo` for SlackBuilds.org (SBo), `_csb` for Cinnamon
  SlackBuilds (csb). Most stock Slackware packages have no tag; a few have one
  (`emacs`, build `2_regular`), and so do the patches of a stable release.
- A **stock** package has its name and its tag on one stock line of Slackware's
  current package list (D28). A **former stock** package has no tag, its name is
  not in that list, and it is recorded as removed in Slackware's ChangeLog. Every
  other installed package is **third-party**.
- A **configuration** is one row of the [support matrix](#support-matrix).
- A milestone is **tested** on a configuration when it has met its exit criteria
  there.
- A version is **published** when it is tagged and pushed to the public
  repository.

## Rules that apply to every milestone

- No command that changes installed packages or boot files runs without the
  user's confirmation. slackpkg's own prompt counts as that confirmation, unless
  slackpkg is set to answer by itself.
- A result the tool does not positively recognise is a failure, not "nothing to
  do". For slackpkg, exit code 0 is not proof that a step did anything; its
  output is read as well (facts 1 to 5 and 15).
- The tool runs commands as root only on a configuration where that milestone is
  tested. Anywhere else it refuses and says why. The unprivileged checks and the
  notification work on any configuration.
- The tool itself never downgrades a package, never changes the source a
  package comes from, never edits `/etc/slackpkg/blacklist` and never resolves a
  `.new` file. What the user chooses in slackpkg's own prompts is the user's
  action.
- The breakage check never runs as root.
- Tests that need root run in a separate root directory whenever they can. A
  test that needs the real system as root runs on the test machine only after a
  VirtualBox snapshot has been taken, as `BUILD.md` describes. Real cycles with
  real updates run on the test machine once the guards they rely on have passed
  those tests.
- Required dependencies, at build time and at run time, are stock Slackware
  packages. Other tools (sbopkg, flatpak) are used only when they are installed.
- A published version contains only milestones that have met their exit
  criteria, and its support table lists only the configurations where they did.

## Milestone 0 - Groundwork

Goal: a clean test machine, checked facts, and an empty project that builds.
Closed on 2026-11-11.

- [x] Create the local git repository with the author identity
- [x] Write the concept brief and run the design review
- [x] Agree the milestone order and the publication rule
- [x] Author: restore `[0-9]+_SBo` and `[0-9]+_csb` in
      `/etc/slackpkg/blacklist` and cover the `_wsr` tag
- [x] Author: resolve the pending `slackpkg.conf.new`
- [x] Author: unify the installed Cinnamon under csb
- [x] Verify the three fixes above on the machine (facts 51 to 53: every tagged
      package matches a blacklist line; `slackpkg check-updates` runs as a
      normal user; no package in csb's `BUILD_ORDER` is installed with the
      `_SBo` tag)
- [x] Clone the virtual machine (2026-11-11)
- [x] Check the claims listed under "Claims to verify on the target machine" in
      the concept brief, and record each result in
      [docs/verified-facts.md](docs/verified-facts.md). Claims that could not be
      checked yet are listed there under "Not yet verified", each with the
      milestone that will check it.
- [x] Settle decisions D1 to D3
- [x] Add `COPYING` (GPLv3), `README.md` and `BUILD.md`
- [x] Add the build system and source layout, with an empty program that builds
      and installs into a staging directory
- [x] Add the lint and test tooling, with one passing test

Exit criteria, all met: the three machine fixes are verified; every claim in the
brief's list has a recorded result or is listed under "Not yet verified"; a
fresh checkout builds and its tests pass by following `BUILD.md` only.

## Milestone 1 - Read-only breakage check

Goal: a command, run without root, that reports which third-party packages an
upgrade has broken, and changes nothing. A package is broken when one of its
programs needs a library that no longer exists, or when its files sit in the
directory of a Python version the system no longer has.
Closed on 2026-11-18.

### 1a - Prototype

- [x] List third-party packages by comparing the installed package database with
      the stock package list
- [x] Write a report-only prototype that runs `ldd` over the ELF files of every
      third-party package and lists libraries that do not resolve
      (`prototype/check-broken.sh`)
- [x] Add a check for files installed under a versioned Python directory that no
      longer matches the system interpreter
- [x] Run the prototype on the test machine and record every finding and every
      false positive in [docs/breakage-journal.md](docs/breakage-journal.md)

### 1b - The command

This part does not wait for part 1c.

- [x] Settle D25, the contract of the command
      ([docs/design/milestone-1b-breakage-command.md](docs/design/milestone-1b-breakage-command.md))
- [x] Move the prototype's checks into the `slack-update` command as D25
      defines (`src/slack-update.in`, with tests in `tests/`)
- [x] Make the check fail closed: if the stock list is missing, a file cannot be
      read, or `ldd` fails for any reason other than "not a dynamic executable",
      the command exits 2 and says the check was not completed. It never reports
      a clean result for a check it could not finish.
- [x] Report each finding with the package, the file and the missing library.
      When a record in `/var/log/pkgtools/removed_packages` shows which stock
      package used to ship that library, name it (fact 27b).
- [x] Store a baseline. The exit code reflects the current findings; the
      difference from the baseline is shown as information.
- [x] Word a clean result as "no breakage detected by these checks" and list
      what is not checked
- [x] Make the package database and stock list paths overridable, and test the
      package classes and the report against fixture files. The `ldd` step runs
      on real files and is covered by the exit criteria, not by fixtures.
- [x] Document the command in `README.md`

### 1c - Evidence

- [x] Run the check before and after each real system upgrade, for at least five
      upgrades, and record each in the breakage journal: packages changed,
      findings before, findings after (5 of 5 recorded, the last on
      2026-11-18). Use the prototype until the command exists.
- [x] For each upgrade, record whether anything stopped working, and whether the
      check reported it. A breakage that the check missed adds a check for that
      kind of breakage (see the decision log, D5). (2026-11-18: nothing stopped
      working after any of the 5 upgrades, and the check reported nothing.)
- [x] With a snapshot taken, remove a library that a third-party program needs,
      and confirm that the command reports that program and that library
      (2026-11-18: `atkmm` removed, `gnome-system-monitor` and
      `libatkmm-1.6.so.1` reported; the date of the removal was wrong and was
      fixed, fact 27d)

Exit criteria: on the test machine every finding of the command is either a real
breakage or explained in the breakage journal; a check that cannot finish exits
2, shown by a test; the removed library was reported; five real
upgrades are recorded in the breakage journal.

All met on 2026-11-18. The only findings on the test machine were the `muffin`
plugin, explained in the breakage journal and not counted, and the removed
library. A check that cannot finish exits 2 in `tests/test-broken-cli.sh` and
`tests/test-broken-report.sh`.

## Milestone 2 - Update check and notification

Goal: without root, know whether stock updates exist and tell the user once.
Closed on 2026-11-14.

- [x] Measure the exit code and output of `slackpkg check-updates` with no
      updates, with an unreachable mirror, with a lock held and with an outdated
      `slackpkg.conf` (all exit 0; only the output tells them apart)
- [x] Measure the same with real updates pending (exit 100), with no mirror
      selected (exit 0 with a message) and with the GPG key missing (no change
      in exit code or output)
- [x] Settle D8 and D9
      ([docs/design/milestone-2-update-check.md](docs/design/milestone-2-update-check.md))
- [x] Write a fake `slackpkg` with programmable output and exit codes, for the
      tests of this milestone and of Milestone 3
- [x] Define the states: unknown, no new updates, updates available, check
      failed (with the reason)
- [x] Word the "no new updates" state as "no new ChangeLog entries since the
      last `slackpkg update`". It does not mean every package is up to date.
- [x] Implement a check command that writes a versioned status file, written to
      a temporary name and then renamed
- [x] Handle slackpkg's lock: the check holds it while it runs, and reports
      "check failed: slackpkg is running" when another process holds it (facts 4
      and 9 to 11)
- [x] Implement a status command that prints the state
- [x] Send one desktop notification per change of state, not one per check
- [x] Run the check on a timer inside the user's session, as D8 defines
- [x] Test the check logic with the fake `slackpkg`, without a graphical session
- [x] Make the status write fail when `status` is a directory (`mv -fT`);
      before, `mv` moved the file into it and the check notified on every run.
      The baseline files of `broken` had the same fault and got the same fix.

Exit criteria: each of these was produced on the test machine, reported with the
right state, and recorded in `docs/verified-facts.md`: no updates; real updates,
with exactly one notification; an unreachable mirror; a lock held by another
process; an outdated `slackpkg.conf`. In the Cinnamon session: the autostart
entry starts `watch`, shows in the startup applications settings and can be
turned off there; `watch` ends after logout; a new login less than a minute
after logout, also while a check runs, gets a running `watch`.

All met on 2026-11-13 and 2026-11-14 with the per-user entry in
`~/.config/autostart/` (facts 59 to 69). Turning off the system-wide entry of
`make install` needs root to set up and is checked in Milestone 3, with a
snapshot taken (met on 2026-11-14, fact 79).

## Milestone 3 - slackpkg cycle in a terminal

Goal: run `slackpkg update`, `install-new`, `upgrade-all` and `clean-system` in
order, in a terminal, with guards. slackpkg keeps its own dialogs. This is the
first milestone that runs as root. Closed on 2026-11-18.

- [x] Author: write down the snapshot and restore procedure in `BUILD.md`
      (2026-11-14; a bundle written to a cloud drive in the guest reached the
      server. No restore has been made yet.)
- [x] Settle D12 to D16, D18, D19, D26 and D27 (2026-11-14;
      `docs/design/milestone-3-slackpkg-cycle.md`)
- [x] Write the exit criteria of this milestone and complete its design
      (2026-11-14, approved by the author)
- [x] Build the gate for the root rule: read the configuration (Slackware
      release, bootloader, slackpkg variant), compare it with the table shipped
      with the tool, and refuse to run commands as root when no row matches
      (2026-11-14; `cycle_gate` in `src/cycle-common.sh`, tests in
      `tests/test-cycle-gate.sh`)
- [x] Build the test seam: every external command resolved through one table,
      and a test mode that a root run never takes from its environment. Cycle
      tests run as root only in a separate root directory, or on the test
      machine with a snapshot taken.
      (2026-11-14; `cycle_config`, `cycle_env_refusal` and the fakes in `tests/`)
- [x] Test whether slackpkg can run against a local mirror of dummy packages in
      a separate root (it can; the fixture is now in `tests/check-root.sh`)
- [x] Turn that fixture into the cycle tests: more packages, a `.new` file, a
      fake kernel package, a slackpkg self-upgrade, a tagged package and a
      former stock package (2026-11-14; `make check-root` in
      `tests/check-root.sh`; its first run as root passed on 2026-11-14, fact 75)
- [x] Implement the privilege model chosen in D12: an unprivileged front end and
      one root phase with a fixed command set, its own `PATH`, and a root-owned
      configuration that is parsed and never sourced (2026-11-14;
      `slack-update-root run` in `src/slack-update-root.in`, tested by
      `tests/test-cycle-root.sh`)
- [x] Implement the pre-flight checks chosen in D13, each marked block, warn or
      info (2026-11-14; `cycle_preflight` in `src/cycle-common.sh`, tested by
      `tests/test-cycle-preflight.sh`)
- [x] Record the installed package list and the slackpkg configuration files
      before the run (2026-11-14; `packages-before`, `kernel-before` and the
      copies in the run directory, `root_run_files`)
- [x] Show the new ChangeLog entries after `slackpkg update` and ask to continue
      (2026-11-14; `root_step_changelog`, with `less` and `LESSSECURE=1` on a
      terminal)
- [x] Handle each slackpkg exit code listed in facts 13 to 15, including
      "nothing to do" (20) and "slackpkg upgraded itself, run again" (50)
      (2026-11-14; `root_slackpkg`, `root_judge` and `root_update` in
      `src/slack-update-root.in`, tested by `tests/test-cycle-steps.sh`)
- [x] Guard `clean-system` at the point of use: get the removal candidates
      without acting (`-dialog=off -batch=on -default_answer=n`, fact 18b), and
      run the step only if every candidate is former stock. Otherwise skip it,
      name the candidates that are not, and name the blacklist line that would
      cover them.
      (2026-11-14; `root_guard`, `root_clean_candidates` and
      `root_former_stock` in `src/slack-update-root.in`, tested by
      `tests/test-cycle-guard.sh`)
- [x] Compare the slackpkg configuration files after `.new` handling with the
      copy from the start, and report lost blacklist lines (2026-11-14; the
      comparison is `root_blacklist_lost`, tested by
      `tests/test-cycle-guard.sh`; the run flow calls it after `upgrade-all`
      in `root_step_blacklist`, tested by `tests/test-cycle-root.sh`)
- [x] Detect a kernel change from the package database before and after
      (2026-11-14; `root_kernel_records` and `root_kernel_targets` in
      `src/slack-update-root.in`, tested by `tests/test-cycle-kernel.sh`)
- [x] After a kernel change with GRUB, check that `grub.cfg` names the new
      kernel and that its module directory exists (2026-11-14;
      `root_kernel_points`)
- [x] Run `update-grub`, with confirmation, only if that check fails. Stock
      -current already runs it from the kernel package when `AUTO_UPDATE_GRUB`
      is true (facts 38 to 40, read from the scripts and not yet observed).
      (2026-11-14; `root_kernel_check`)
- [x] Evaluate the kernel change and the bootloader check even when an earlier
      step failed (2026-11-14; `root_step_kernel`, tested by
      `tests/test-cycle-root.sh`)
- [x] Keep the run alive when the terminal or the session closes, as chosen in
      D15, and support running from a plain console without a graphical session
      (2026-11-14; `upgrade` runs in the tmux session `slack-update` of its own
      server, `attach` attaches again; tested with a fake tmux by
      `tests/test-upgrade.sh`, a real closed terminal is exit criterion 7)
- [x] Write the lock and the states "run in progress" and "run incomplete at
      step X" as D27 defines (2026-11-14; run lock and `run-state` in
      `src/cycle-common.sh`, tested by `tests/test-cycle-lock.sh`)
- [x] Make `check` and `watch` skip their check while a run holds the lock,
      and check again after a run has ended (D27) (2026-11-14; a check holds
      the run lock shared during its slackpkg call and returns 3 when it
      cannot take it; `update_due` counts a run that ended after `checked`;
      tested by `tests/test-check.sh` and `tests/test-watch.sh`)
- [x] Refuse the cycle when the installed release and the mirror target
      disagree, and ask for confirmation when they have changed since the last
      completed run (D16) (2026-11-14; the `release-mismatch` block and the
      `release-changed` warning of `cycle_preflight`, with `cycle_ask`)
- [x] Run the breakage check from Milestone 1 before and after the upgrade, as
      the invoking user, and report only the difference (2026-11-14;
      `upgrade_broken` and `upgrade_new_findings` in `src/slack-update.in`,
      tested by `tests/test-upgrade.sh`)
- [x] Write a run journal for each run: step, command, exit code, duration,
      packages changed (2026-11-14; `journal` in the run directory, one line
      per slackpkg call and per check, the last 50 runs kept)
- [x] End each run with a summary: each step done, skipped (with reason) or
      failed; leftover `.new` files; next action; run journal path
      (2026-11-14; `upgrade_summary`, from `run-state` and the run directory)
- [x] Make the script safe against being replaced while it runs (2026-11-14;
      both scripts run from `main "$@"; exit $?` on their last line; tested by
      overwriting both in place during a run in `tests/test-upgrade.sh`)
- [x] After a root phase that stopped without recording its end, wait while a
      slackpkg it started still runs in the window with its lock, and say so;
      mark the step it stopped at as interrupted (2026-11-14, found in real
      run 3, fact 83; tested by `tests/test-upgrade.sh`)
- [x] Run shellcheck over the tree once, on another machine, and make
      `make lint` pass with it (2026-11-14, shellcheck 0.11.0: one real fix,
      the free space read from `df` no longer expands wildcards; the checks
      that do not apply to the project are in `.shellcheckrc`)
- [x] Document in `README.md` every command the tool runs as root and every
      action it asks confirmation for (2026-11-14; the section "Upgrade" of
      `README.md`, and `BUILD.md` for `LIBEXECDIR` and `make check-root`)

Exit criteria (full list in `docs/design/milestone-3-slackpkg-cycle.md`):

- Each guard shown refusing: the tool run as root; the gate, for an unknown
  release, a mirror of another release, a lilo configuration and a slackpkg+
  file, in the front end and in the root phase; the run lock; the
  `clean-system` guard on the test machine with a snapshot taken (a dummy
  package with an untested tag skipped the step, a dummy former stock package
  let it run); a lost blacklist line reported; the kernel check offering
  `update-grub` only for a stale `grub.cfg`; test mode refused in a root run.
- A run survived a closed terminal and was attached again, and worked from a
  plain console; a killed run left "in progress" and the next run warned.
- Ten real runs on the test machine, recorded in run journals, each ending in
  the expected state. Together they include a kernel upgrade, a `.new` prompt,
  a failed step and a cancelled run. A slackpkg self-upgrade is included if one
  is published during the milestone; otherwise exit 50 is shown by
  `make check-root`. After each run, `status` was current.
- `su` and `--sudo` each started one root phase with the password typed by the
  author; no root-owned file was left in the author's home; the system-wide
  autostart entry turned off per user started no `watch`; replacing the
  installed program during a run did not change the run.

All met on 2026-11-14 and 2026-11-18. The guards: criteria 1, 2, 5, 6 and 9 of
the design by `sudo make check-root` (facts 75 to 78), the run lock and `watch`
in real run 5 (fact 84), the `clean-system` guard in runs 8 and 9 (fact 87).
The ten real runs and the other points: facts 79 to 88; the kernel upgrade and
the `.new` prompt in run 10 (fact 88), where the kernel package ran
`update-grub` by itself. No slackpkg upgrade was published, so exit 50 is shown
by `make check-root` only (fact 75). The root-owned files in the author's home
are the 8 older than run 1 and one left on 2026-11-15 by an SBo upgrade made by
hand outside any run (fact 88).

## Milestone 4 - Tray icon

Goal: show the state from Milestone 2 as an icon, and start the cycle of
Milestone 3 from its menu. The icon only displays; it holds no check logic.
Design: `docs/design/milestone-4-tray-icon.md` (D11 and D17).

- [x] Settle D11 and D17 (2026-11-18; the design above)
- [x] Add the C build and C test rules to the `Makefile` as the separate
      targets `tray`, `install-tray`, `uninstall-tray` and `check-tray`, outside
      `all` and `install`; `make check` runs `check-tray` when the libraries
      are found (2026-11-18, `eba0cba`, `b497ef5`)
- [x] Test a minimal StatusNotifier item (GDBus and libdbusmenu-glib) on
      Cinnamon under X11 with `enable-indicators` false and true, and record
      which host shows it in `docs/verified-facts.md` (2026-11-18, facts 89
      and 90: XApp's host shows it; the left click needs the appindicator path)
- [x] Author: install Xfce with `slackpkg install xfce` on the test machine
      (2026-11-18, fact 91)
- [x] Test the same item on Cinnamon under Wayland, and on KDE Plasma and Xfce
      under X11 and Wayland, all on the test machine (2026-11-20, facts 92 to
      97: both clicks open the menu on all five; Cinnamon under Wayland needs
      Muffin 6.8.0 or later, and Xfce under Wayland in the VirtualBox guest
      needs `WLR_RENDERER=pixman`)
- [x] Implement the tray in C: read `status` and `run-state`, show one icon per
      displayed state, with a status line as the first menu entry and as the
      tooltip (2026-11-18, `a17488b`, `d4d3fdf`, `e8ffdf7`, `5a7d95a`,
      `b9ef1e8`, `32b0a1f`; tested in `make check`)
- [x] Add the menu entries "Check now", "Show status" and "Update" ("Show the
      running update" during a run), and the wrapper that keeps the terminal
      open (2026-11-18, `4fb6746`, `f1f6666`)
- [x] Open the desktop's default terminal (D17), with `xterm` as the fallback
      (2026-11-18, `29802a2`, `f1f6666`)
- [x] Enforce a single instance per user (2026-11-18, `2316c57`)
- [x] Exit when no tray host appears, and register again when the host comes
      back (2026-11-18, `b9ef1e8`, `2316c57`)
- [x] Add the XDG autostart entry (2026-11-18, `b497ef5`)
- [x] Add the icon set (2026-11-21, the commit "Add the final tray icons"; a
      colored disc with one symbol per state, the look chosen by the author)
- [x] Document the tray in `README.md` and its build in `BUILD.md` (2026-11-18;
      the commit "Document the tray icon")

Exit criteria: on each of the six configurations (Cinnamon, KDE Plasma and
Xfce, each under X11 and Wayland), the icon showed each displayed state at
least once, and "Update" started the cycle in the configured terminal; a
configuration with no StatusNotifier host passes when the tray exits after its
wait with a log line, and is recorded as "no tray".

All met on 2026-11-21. On each of the six, the autostart entry started the
tray; "Check now" with the network off showed the failed state, a missing
status file the unknown state, and "Update" started a run in the desktop's
terminal, with the running state during it and "no new updates" after it
(facts 98 to 104, with the stand-in icons). Of the final icons, the available,
no-updates, failed and unknown ones were seen on all six (facts 107 and 108),
and the running one on KDE Plasma under Wayland (fact 109). Real runs 11 and 13
upgraded packages from the tray (facts 98 and 110). Every configuration tested
had a host, so none is recorded as "no tray"; the exit without a host is tested
in `make check`. The resident memory after an hour was 7696 KB (fact 106).
`sudo make check-root` passed with the fixes of fact 109 (fact 111).

## Milestone 5 - Flatpak updates

Goal: update flatpak applications at the end of the cycle, and include flatpak
in the update check.

- [x] Settle D20 (2026-11-21; design in `docs/design/milestone-5-flatpak.md`)
- [x] Measure how flatpak reports pending updates without root, and add flatpak
      to the update check when it is installed (2026-11-21; facts 112 and 113)
- [x] Update the system installation (2026-11-21)
- [x] Update the invoking user's installation as that user, not as root
      (2026-11-21)
- [x] Add the step to the cycle, after the slackpkg steps (2026-11-21)
- [x] Record the result in the run journal and the summary (2026-11-21)
- [x] Show the whole run in its tmux session as "Update in progress" in the
      tray, not only the root phase (2026-11-24; `upgrade.lock` in the user's
      state directory, design "The user phase in the tray"; after real run 18,
      fact 120). Seen in real run 19 on Xfce under Wayland (fact 121).

Exit criteria: five runs with real flatpak updates, with system and user
installations both updated and no file owned by root left in the user's home.

All met on 2026-11-24. The code was tested with a fake Flatpak in `make check`,
and `sudo make check-root` passed with the Flatpak assertion (fact 114); the
root phase has not changed since. Five real runs updated Flatpak: the system
installation in runs 14, 16, 17 and 19, the user installation in runs 18 and
19 (facts 115 and 118 to 121). Each asked one question for each installation
it updated, and none left a new root-owned file in the home. Run 17 was the
first with Flatpak updates and none from slackpkg, shown as "updates
available" (fact 119). Real run 15 had no Flatpak update pending and does not
count (fact 117).

## Milestone 6 - SBo upgrades

Goal: upgrade installed SlackBuilds.org packages through sbopkg, and include SBo
in the update check.

- [x] Settle D21 and D22 (2026-11-24; design in `docs/design/milestone-6-sbo.md`)
- [x] Check that the sbopkg repository branch matches the system (2026-11-25)
- [x] Obtain the list of installed packages with the `_SBo` tag that have a
      newer version available. Packages with any other tag are left alone.
      (2026-11-25)
- [x] Upgrade one package per sbopkg invocation, so a failure maps to a package
      (2026-11-25)
- [x] Report packages whose source archives need a manual download instead of
      failing (2026-11-25)
- [x] Record each build result in the run journal and the summary (2026-11-25)

Exit criteria: five runs with real SBo upgrades, including one failed build that
was reported with the package name and left the rest of the run intact.

All met on 2026-11-27. The code was tested with a fake sbopkg in `make check`,
and `sudo make check-root` passed (fact 143). Each real run had one SBo update
pending, made on purpose: `fastfetch` taken back to 2.66.0, a build by hand
with a `VERSION` override, outside a run. Runs 21, 23, 25 and 26 built and
installed `fastfetch` 2.66.1 (facts 145, 147, 149 and 150). In run 22 the build
failed (`CC=/bin/false` in `/root/.sbopkg.conf`): sbopkg exited 0, the package
was judged `failed` from the package database, the summary named `fastfetch`
under the sbo line and in "Next" with the path of its log (printed again from
the run's files, as the author had not read it on the screen), the Flatpak
steps still ran, and the next run built it (facts 146 and 147). None left a
new root-owned file in the home. Real runs 20 and 24 had no SBo update pending
and do not count (facts 144 and 148).

## Milestone 7 - Rebuild advice for broken packages

Goal: when the breakage check reports a broken SBo package, tell the user the
exact command that rebuilds it.

- [x] Settle D23 (2026-11-27; design in `docs/design/milestone-7-rebuild-advice.md`)
- [x] After the cycle, list each broken package with the `_SBo` tag and the
      command that rebuilds it (2026-11-27; the advice for `broken` in
      5cd12a4, 80d989a and ad61a28, the summary of a run in b54b5e2 and
      36a8625, the SBo kernel-module packages to rebuild after a restart in
      dca9978 to 7010b3b)
- [x] Run the breakage check again when the user asks, and report what remains
      (2026-11-27; the command that the advice shows is followed by "run
      slack-update broken again", in 80d989a and b54b5e2)
- [x] Add an offer to run the rebuild only if the breakage journal shows
      repeated breakage (2026-11-27; no offer built: the journal shows no
      repeated breakage, as the design records in "The third task of the
      roadmap": five real upgrades with none, the one made in Milestone 1c, and
      the 12 real runs whose facts record the check, which found only the known
      `bundled-lib` line)

Exit criteria: one real breakage, or one made as in Milestone 1c,
listed with a command that repaired it when the user ran it.

Met on 2026-11-27. The code was tested in `make check` with a fake sbopkg and
fake package databases, and `sudo make check-root` passed (fact 157). The
command form was measured first (facts 155 and 156). In the exit run the
library of `tepl-6.8.0-x86_64-1_SBo` was made to need ICU under sonames the
system no longer has; `slack-update broken` listed the package with
`sbopkg -i tepl`, the author ran that command as root, and `broken` then
reported no breakage (fact 158, and the entry of 2026-11-27 in the breakage
journal). The kernel-module part is tested in `make check` only: no `_SBo`
kernel-module package is installed on the test machine (fact 154).

## Milestone 8 - Cinnamon SlackBuilds (csb)

Goal: tell the user when csb has newer packages or when installed csb packages
are broken, and rebuild Cinnamon on request.

- [x] Settle D24 (2026-11-28, design in `docs/design/milestone-8-csb.md`)
- [x] Count installed `_csb` packages that have a newer version or build in csb,
      comparing versions and build numbers and not commits, as a normal user
      with a cache and no root sync; the branch is `master` on -current and the
      release's branch on a stable release, and csb is not supported when it has
      none (2026-11-28; a99d784 to 92ef404)
- [x] Put csb in `check`, `status`, `watch` and the tray: the state, the
      notification, the reasons `csb-failed` and `csb-timeout`, and the report of
      a conflict, a package installed with one tag that another source ships at a
      different version, without changing anything (2026-11-28; 332b9a2);
      `status` shows it only when the other source has the newer version, or
      when the versions cannot be compared (settled by the author, 2026-11-28)
- [x] Keep a root-owned checkout of the csb repository in
      `/var/lib/slack-update/csb`, show the packages to build and why, and ask for
      confirmation before building (2026-11-28; 3be21b5 and 6bf3a96)
- [x] Build and install the packages that csb changed, that the breakage check
      found broken, or that csb added, one at a time in the order of
      `BUILD_ORDER`, stop at the first failure, and record the commit last
      built (2026-11-28; 1e1a1e8, 9850133 and d457d06)
- [x] Skip the step in a run started from a graphical session, and say so in the
      summary and in "Next"; offer the rebuild of broken csb packages in the
      advice of `slack-update broken` (2026-11-28; 3be21b5 and d2ec4f6)
- [x] Document the check, the step and its limits in `README.md`, and cover the
      step in `make check-root` (2026-11-28; the fixture is a local csb
      repository, fake SlackBuilds and the fake `upgradepkg`)
- [x] Author: the measurements of Task 1 of the plan (a depth-1 clone, the tmux
      clients as root, one SlackBuild as root with its own `TMP` and `OUTPUT`,
      no question of `makepkg`; facts 163 and 165 to 167, 2026-11-28). The
      builds of run 27 took at most 228 MiB; the limit stays at 4 GiB, as the
      largest builds were not among them
- [x] Author: `sudo make check-root` passes with the csb runs (fact 168,
      2026-11-28)

Exit criteria: one upstream csb update and one breakage-driven rebuild completed
through the tool on the test machine, from a text console. A rebuild replaces
the desktop, so it cannot run from a terminal inside that desktop.

Met on 2026-11-28, both from a text console with Cinnamon logged out. In real
run 27 the tool built and installed the eight packages csb had changed or added
(fact 170). In real run 28 the library of `xdotool` was made to need a soname
the system does not have; `slack-update broken` listed `xdotool` and the two
packages linked to it, `cinnamon` and `cinnamon-screensaver`, the run rebuilt
the three in `BUILD_ORDER` order, and `broken` then reported no breakage (fact
171, and the entry of 2026-11-28 in the breakage journal). `sudo make
check-root` passed (fact 168). The branch of a stable release is tested in
`make check` only.

## Milestone 9 - Coexistence with slackpkg+

Goal: on a system with slackpkg+ installed, slack-update gives correct results,
shows which slackpkg+ repositories have news, and runs nothing as root.
`slack-update upgrade` goes on refusing there, its SBo, Flatpak and csb steps
included, and says that slackpkg+ is the reason and what still works. Brief:
[docs/design/milestone-9-slackpkgplus-brief.md](docs/design/milestone-9-slackpkgplus-brief.md).

- [x] Write the brief and run its review (2026-11-29)
- [x] Settle D28 (2026-11-29; design in
      [docs/design/milestone-9a-stock-rule.md](docs/design/milestone-9a-stock-rule.md))
- [x] 9a, no measurement needed: the stock rule of `broken` and the source named
      by a csb conflict (D28), `upgrade_pending` on a system where `upgrade`
      refuses, the text of the refusal, the csb advice of `broken`, and the README
      (2026-11-29)
- [x] Author: run `sudo make check-root` after 9a (2026-11-29, fact 173)
- [x] Reread slackpkg+ 1.8.4 without root (2026-11-29, fact 175; results in the
      brief) and confirm the measurement (the author, the same day)
- [x] Author: measure slackpkg+ on the test machine after a snapshot, with the
      steps of the brief, and record the facts (2026-11-29, facts 176 to 182)
- [x] Settle D29 to D32, and write the design from the measurement (2026-11-29;
      [docs/design/milestone-9b-check.md](docs/design/milestone-9b-check.md))
- [x] 9b, after the measurement: a check that can never become `slackpkg update`
      (D31, and a missing package list on any system), the reading of its output,
      and the repositories with news in `status` (D29 and D30) (2026-11-29)
- [x] Fixtures from the captured output in `make check` (2026-11-29, passed at
      `4b204ea`); `sudo make check-root` is not needed, as the shared files and the
      root phase have not changed
- [x] Author: confirm the build on the test machine with slackpkg+ 1.8.4, after a
      snapshot, and record the facts (2026-11-29, fact 184)

Exit criteria, settled with the design (2026-11-29): every captured output has its
expected result in `make check` and every changed copy gives `unrecognised`; the
tests of a plain system pass unchanged; the confirmation above shows the three
cases that the design names. All met on 2026-11-29 (fact 184).

Corrections after the milestone, not in 0.1.0; they wait for the next version:

- [x] A read error on `CHECKSUMS.md5.asc` is a file that cannot be read, as the design
      says, and not a file without the marker (2026-11-30; tests in
      `tests/test-check-plus.sh`)
- [x] Wrap the comment of `update_status_read` (2026-11-30)

## Milestone 10 - Publication

The first public version contains Milestones 1 to 9 (D33). The tray is in it with
make targets of its own. The design is
`docs/design/milestone-10-publication.md`.

- [x] Check that the name `slack-update` is free on SlackBuilds.org and in stock
      Slackware (fact 54)
- [x] Read the SlackBuilds.org rules on the Slackware version that submissions
      target (fact 55: the latest stable release; -current is not supported)
- [x] Choose the version scheme (2026-11-29, with the design: 0.1.0 first, tag
      `v0.1.0`; 1.0.0 is for a version tested on Slackware 16.0)
- [x] Fill the support matrix with dated results (2026-11-29; compared with the
      facts of the real runs and of the tray)
- [x] Complete `README.md`: support matrix, glossary, what the tool guarantees
      and what it does not, uninstall, troubleshooting (2026-11-29; its detail is in
      `docs/manual.md`, D34)
- [x] Write the man page (2026-11-29; `slack-update(1)` and `slack-update-tray(1)`,
      compared with `--help` in `make check`)
- [x] Write the release procedure and a changelog (2026-11-29; "Making a release" in
      `BUILD.md`, `CHANGELOG.md`)
- [x] Try the tarball of the release (2026-11-29, fact 185), and look for personal data
      in the whole history (fact 186)
- [x] Author: decide about the login name that fact 186 found (2026-11-29: it stays,
      in the texts and in the history)
- [x] Check the first release commit of 0.1.0, `9cc7b0d`: `make check`, its tarball,
      `sudo make check-root` and a real run (2026-11-29, facts 187 and 188). It was not
      tagged: the messages about the text console then got "(tty)", at the author's
      request
- [x] Check the new release commit of 0.1.0, `9f21118`, in the same way (2026-11-29,
      facts 189 and 190)
- [x] Author: tag `v0.1.0` and push it (2026-11-29, at `474bc13`; fact 191)
- [x] Author: make the repository public (2026-11-29)
- [x] Clone the public repository at `v0.1.0`, build it and install it in a staging
      directory (2026-11-29, fact 191)
- [x] Check the release commit of 0.2.0, `cd21328`, as "Making a release" says, on the
      test machine and on the ELILO clone (2026-12-07, facts 238 to 244)
- [x] Author: tag `v0.2.0` and push it (2026-12-07, at `0dd91b0`); clone the public
      repository at the tag, build it and install it in a staging directory (fact 245)
- [x] Check the release commit of 0.3.0 (Milestone 12, D6), `4074caa`, as "Making a
      release" says, on the test machine and on the ELILO clone (2026-12-13, facts 252
      to 256)
- [x] Author: tag `v0.3.0` and push it (2026-12-13, at `8dcef1a`); clone the public
      repository at the tag, build it and install it in a staging directory (fact 257)
- [x] Check the release commit of 0.3.1 (D43, and the texts of a file that is not there
      yet), `3af3393`, as "Making a release" says, on the test machine and on the ELILO
      clone (2026-12-16, facts 270 to 273)
- [x] Author: tag `v0.3.1` and push it (2026-12-16, at `edeae74`); clone the public
      repository at the tag, build it and install it in a staging directory (fact 274)
- [ ] Test the published milestones on Slackware 16.0, and add its row to the gate
      (`cycle_gate`). This needs the 16.0 release and a second machine, and it comes
      before the SlackBuilds.org submission. csb has no 16.0 branch (fact 159).
- [ ] Read the SlackBuilds.org rule on network access during a build
- [ ] Write the SlackBuild, `slack-desc` and `.info` files
- [ ] Submit to SlackBuilds.org

## Milestone 11 - ELILO

Goal: `slack-update upgrade` runs on Slackware -current with ELILO on EFI, and after a
kernel change it does not let the user restart into an EFI partition that still has the
old kernel without saying so. No stock script updates ELILO (the note after fact 42).
LILO is out of scope: it normally means BIOS, and would need another machine.

- [x] Read `eliloconfig`, the documentation of `elilo` 3.16 and the stock kernel and
      initrd scripts, and record the facts (2026-11-30, facts 192 to 198)
- [x] Settle D36 to D39, and write the design (2026-11-30;
      [docs/design/milestone-11-elilo.md](docs/design/milestone-11-elilo.md))
- [x] Write the plan (2026-11-30;
      [2026-11-30-milestone-11.md](docs/superpowers/plans/2026-11-30-milestone-11.md))
- [x] Author: make a full VirtualBox clone with the machine off. The tests of this
      milestone run there and not on the test machine, and not together with those of
      Slackware 16.0 (2026-11-30)
- [x] Author: set up ELILO on the clone, see it boot, and only then remove GRUB there;
      record the facts (2026-11-30, facts 199 to 208; the design was corrected with them)
- [x] Build it, with tests with fakes in `make check` and its part of
      `sudo make check-root` (2026-11-30 to 2026-12-01, Tasks 2 to 8 of the plan)
- [x] README, manual and man page (2026-12-01; corrected after the real runs on
      2026-12-05)
- [x] Author: run `sudo make check-root`, and real runs on the clone, one of them with a
      kernel change; record the facts (2026-12-05, facts 210 to 219). The runs brought
      three changes to the texts of the kernel check (Tasks 9a, 9b and 9c of the plan)
- [x] Author: with the real runs, measure what was left out on the clone (fact 208, Task 9
      of the plan) (2026-12-05, facts 220 to 228). Widening what the tool understands of
      `elilo.conf` with it was not part of this milestone: it was decision D40, settled and
      built on 2026-12-06
- [x] Add the ELILO row to the gate (`cycle_gate`) and to the support matrix (the gate on
      2026-12-01, Task 8; the row on 2026-12-05)
- [x] Later (the author, 2026-12-12; done on 2026-12-13, D43): with versions in the
      names of `elilo.conf`, the edit made before the copy. When the user edits `elilo.conf`, runs slack-update and
      only then copies the files, `run-state` loses the package that the entry followed,
      so no run says `ok` before a restart; the `cmp` commands of the advice still check
      the copy. D41 left it so, as the advice says to copy first. Doing it means taking
      the new names of the advice as followed before the files they name are copied
- [x] Author: a real run on the clone of D43: edit `elilo.conf` to the new names, run
      `slack-update upgrade` (it ends `failed`), copy the files, and run it again before
      the restart (it ends `ok`) (2026-12-15, facts 259 to 263)
- [x] Later (the author, 2026-12-13; done on 2026-12-15): the texts of a file that is not there yet. In the run
      between the edit and the copy of D43, a new file of the default entry that is not
      on the EFI partition yet is named as "... is not a copy of ..." and "slack-update
      does not copy the files: vmlinuz-7.3.8 is not a file of the EFI partition", and the
      advice warns to move it away "When vmlinuz-7.3.8 on the EFI partition is a link or
      a directory" (seen in the real run too, with 7.3.9: fact 261). Say instead that the file is not there yet, and leave out that
      warning when it is not there; the advice (`elilo_advice_text`) reads these points,
      so its parsing and its tests change with them. Now the point is "FILE is not there
      yet: it must be a copy of SOURCE" and, without a version in the name, the reason is
      "FILE is not there yet: slack-update only replaces files that are there"; with a
      version in it the reason is the version, so the advice copies to the new name and
      asks for the edit when the entry has the old one. No warning of a link or a
      directory then (fact 264). Run by the author on the ELILO clone on 2026-12-16, with
      the sequence of D43: the run between the edit and the copy gave the new texts
      (facts 265 to 269)

The exit criteria are those of the design. The row is added only after a real run.

## Milestone 12 - Breakage forecast

Goal: before the upgrade of a run is confirmed, say which third-party packages it is
expected to break and how each would be repaired, so that the user can postpone an
upgrade that leaves rebuilds to do by hand. Only a change of the Python version is
forecast (D6). The case that asked for it: Python 3.12 to 3.14 on 2026-12-07 (breakage
journal, facts 232 and 240 to 244).

- [x] Settle D6, and write the design (2026-12-09;
      [docs/design/milestone-12-breakage-forecast.md](docs/design/milestone-12-breakage-forecast.md))
- [x] Write the plan (2026-12-09;
      [2026-12-09-milestone-12.md](docs/superpowers/plans/2026-12-09-milestone-12.md))
- [x] Build it, with tests with fakes in `make check`: the record of the user side, the
      block of the ChangeLog step, and the forecast `_csb` packages in the build set of
      the step `csb` (2026-12-09; commits 5a2c927, 7f9df79, 7f577a4 and c097687)
- [x] README, manual and man page (2026-12-09; the commit "Document the breakage
      forecast (D6)"; the README is short by D34 and needed no change)
- [x] Author: run `sudo make check-root` (2026-12-11 and 2026-12-12, on both machines:
      facts 246 and 248)
- [x] Author: a real run on the ELILO clone restored to its snapshot with Python 3.12,
      from a text console (tty): the forecast before the question, a no that leaves the
      upgrade pending, then a yes; record the facts and a breakage journal entry
      (2026-12-12; facts 249 to 251, and the breakage journal)

The exit criteria are those of the design.

## Support matrix

The table has one row per configuration. The last column lists the milestones
tested there. A configuration that matches no row is untested: the tool refuses
to run commands as root on it.

| Slackware | Bootloader | slackpkg | Desktop | Milestones tested |
| --- | --- | --- | --- | --- |
| -current | GRUB (EFI) | plain | Cinnamon (X11) | 1 (2026-11-18), 2 (2026-11-14), 3 (2026-11-18), 4 (2026-11-21), 6 (2026-11-27), 7 (2026-11-27), 8 (2026-11-28), 12 (2026-12-11) |
| -current | GRUB (EFI) | plain | Cinnamon (Wayland), Muffin 6.8.0 or later | 4 (2026-11-21), 5 (2026-11-24) |
| -current | GRUB (EFI) | plain | KDE Plasma (X11) | 4 (2026-11-21), 6 (2026-11-27) |
| -current | GRUB (EFI) | plain | KDE Plasma (Wayland) | 4 (2026-11-21) |
| -current | GRUB (EFI) | plain | Xfce (X11) | 4 (2026-11-21), 5 (2026-11-24) |
| -current | GRUB (EFI) | plain | Xfce (Wayland) | 4 (2026-11-21), 5 (2026-11-24) |
| -current | ELILO (EFI) | plain | Cinnamon (X11) | 11 (2026-12-05), 12 (2026-12-12) |

The bootloader and the slackpkg variant matter from Milestone 3 on. The desktop
matters only for the tray; Milestones 5 to 8 are listed on the desktops of
their real runs that have the desktop recorded (runs 16 to 19 for Milestone 5,
runs 21 and 26 for Milestone 6, the exit run for Milestone 7; for Milestone 8
the desktop that runs 27 and 28 rebuilt; for Milestones 11 and 12 the desktop of each
machine, although the runs of Milestone 12 were started from a text console (tty)).
The ELILO row was tested on a VirtualBox clone with ELILO 3.16, not on other hardware.
Planned row: Slackware 16.0 (Milestone 10), not started. slackpkg+ has no row
(D32): the tool refuses to run as root there.

## Open decisions

The author settles each decision before the first task that depends on it. A
settled decision moves to the decision log.

No decision is open.

## Decision log

| Date | Decision |
| --- | --- |
| 2026-11-10 | The tray and any compiled helper are written in C; the terminal cycle is written in Bash. |
| 2026-11-10 | Licence is GPLv3+. All text, code and commit messages are in English. |
| 2026-11-10 | slackpkg keeps its own dialogs; the tool has no window of its own. |
| 2026-11-10 | Rebuilds are offered and never forced. |
| 2026-11-10 | The read-only breakage check is built first; the first version has no tray icon. |
| 2026-11-10 | The tool acts only on tested configurations and is advisory elsewhere. Replaced on 2026-11-11: it refuses instead. |
| 2026-11-10 | csb is the last milestone and is not in the first public version. |
| 2026-11-10 | The tool never downgrades a package and never changes its source automatically. This replaces an earlier rule that csb won over SBo for a package both ship. |
| 2026-11-10 | The breakage check does not look at Perl module directories: they carry no version, so a version change cannot be seen there. |
| 2026-11-10 | The update check reads slackpkg's output, not only its exit code: a failed check also exits 0. |
| 2026-11-10 | D1: "stock packages only" applies to building and running. Developer tools such as shellcheck are used when installed and skipped when not. |
| 2026-11-10 | D2: the build system is a plain `Makefile`. Sources are in `src/`, tests in `tests/`, and the default prefix is `/usr`. |
| 2026-11-10 | D3: `make check` runs a shell test runner written for this project. C test programs are added with the first C source. |
| 2026-11-10 | A wrong command line exits 64, so it cannot be confused with the low exit codes that commands use for their results. |
| 2026-11-11 | The roadmap went through a five-stage review and was revised. The entries below record what changed. |
| 2026-11-11 | The tray icon moves after the slackpkg cycle. The cycle is now Milestone 3 and the tray is Milestone 4. |
| 2026-11-11 | On a configuration where a milestone is not tested, the tool refuses to run commands as root and says why. It does not print the command for the user to run. |
| 2026-11-11 | The breakage command (1b) is built now and does not wait for the five real upgrades, which become an exit criterion. |
| 2026-11-11 | D4: the breakage check stays a Bash script that calls `ldd`. No C helper. |
| 2026-11-11 | D5: the check covers missing libraries and Python directories. Another kind of check is added only after a real breakage of that kind was missed. |
| 2026-11-11 | D7: the stock update check uses `slackpkg check-updates`. |
| 2026-11-11 | D10 is merged into D8. |
| 2026-11-11 | Packages are classed as stock, former stock or third-party. The `clean-system` guard allows only former stock candidates. |
| 2026-11-11 | "Tested" is recorded per milestone and per configuration. A published version lists only the configurations where its milestones are tested. |
| 2026-11-11 | Milestone 2 covers stock updates only. Flatpak and SBo join the update check in Milestones 5 and 6. The configuration file and the diagnostic command are dropped from it. |
| 2026-11-11 | Milestone 6 acts only on packages with the `_SBo` tag. Milestone 7 gives the rebuild command and does not run it. |
| 2026-11-11 | The first public version contains Milestones 1 to 3. The SlackBuilds.org submission waits for a test on Slackware 16.0, because SlackBuilds.org does not support -current. |
| 2026-11-11 | D25: the breakage command is `slack-update broken [--tsv]`. It lists every broken third-party package on each run, new or known; exit 0 none, 1 at least one, 2 check not completed, 64 usage. The baseline only marks findings as new or known and never changes the exit code. Full contract in `docs/design/milestone-1b-breakage-command.md`. |
| 2026-11-11 | D9, baseline part: the baseline lives in `$XDG_STATE_HOME/slack-update/` (default `~/.local/state/slack-update/`) as `broken-last` and `broken-reference`, plain text with a format number. The reference moves only when the installed package list has changed since the last check. |
| 2026-11-11 | Offering a rebuild stays in Milestones 7 and 8; the breakage command of 1b only reports. |
| 2026-11-12 | D8: an XDG autostart entry, installed for every user and turned off per user, starts `slack-update watch`, a loop that wakes every 5 minutes, 2 minutes after login. A check is due 6 hours after the last one; after a failure the wait grows 15 min, 30 min, 1 h, 2 h, 4 h, then 6 h. A notification is sent when updates become available, and when the check has been failing for 24 hours; never twice for the same state. Full rules in `docs/design/milestone-2-update-check.md`. |
| 2026-11-12 | D8, refined during the build after the final review: the "check failing" notification also needs 3 failed checks in a row, so a failure before a shutdown and a short outage at the next login do not notify; `watch` never starts a check less than 15 minutes after its last one; a new `watch` waits up to 450 s for the lock of the previous session's `watch`; slackpkg is run as `/usr/sbin/slackpkg`; `check.log` gets a sixth field with the notification result. |
| 2026-11-12 | D9, the rest: the status file `status` and the log `check.log` (last 1000 lines) live next to the baseline. `status` is `key=value` lines with a format number, written to a temporary file and renamed, and never sourced. |
| 2026-11-14 | Root tests no longer need a clone. A test runs in a separate root when it can; a test that needs the real system as root runs on the test machine after a VirtualBox snapshot, and the repository is copied out of the machine before a restore (procedure in `BUILD.md`). Real cycles run on the test machine once their guards have passed. No passwordless sudo: the author types the password in a terminal, which also exercises the password prompt of D12. |
| 2026-11-14 | D12: root is obtained once per run, for one root phase that runs every slackpkg step and the bootloader check. The breakage checks before and after run as the invoking user, outside that phase. The phase is started with `su` by default, which works on every stock install, or with `sudo` when the user passes `--sudo`; the phase clears its environment itself, whatever the command kept. `pkexec` is not used in Milestone 3. The phase is installed under `/usr/libexec/slack-update/`, is started by absolute path and never runs a file a normal user can write, so it is tested after `make install`, never from `build/`. |
| 2026-11-14 | D13: the pre-flight checks and their levels (block, warn, info) are listed in `docs/design/milestone-3-slackpkg-cycle.md`. Among them: the tool run as root is blocked, because the breakage check never runs as root; slackpkg set to answer by itself (`BATCH=on` or `DEFAULT_ANSWER=y`) is blocked; less than 5 GB free is blocked and less than 10 GB is a warning. |
| 2026-11-14 | D14: the bootloader is detected, not stored; only GRUB on EFI is recognised, and anything else is blocked as untested. A kernel change is a change in any package that ships `/boot/vmlinuz*`. After one, the tool checks `grub.cfg`, the module directory and the initrd, offers `update-grub` only if that check fails, and if it still fails tells the user not to restart. Details in `docs/design/milestone-3-slackpkg-cycle.md`. |
| 2026-11-14 | D15: the run is started inside a tmux session owned by the invoking user; the terminal only attaches to it, and `slack-update attach` attaches again after the window was closed. Ignoring the hang-up signal was rejected because slackpkg's dialogs then lose their terminal. |
| 2026-11-14 | D16: the installed release is read from `VERSION_CODENAME` in `/etc/os-release` (`current`), or from `VERSION_ID` when the codename is `stable`; anything else blocks. The mirror release is read from the mirror line as slackpkg does. A mismatch, or a change since the last run, blocks. `clean-system` is on by default, behind its guard; `--no-clean-system` skips it. |
| 2026-11-14 | D18: each step is confirmed by a separate check, not by its exit code alone: `update` by a following `check-updates` that reports no updates; the package steps by exit 20 or by a change in the package database. Exit 50 reruns the pre-flight and `upgrade-all` once. A failed step stops the slackpkg steps; a declined step does not. The run ends completed, completed with warnings, failed at a step or cancelled at a step. Table in `docs/design/milestone-3-slackpkg-cycle.md`. |
| 2026-11-14 | D19: the slackpkg variant is read from the files in `/usr/libexec/slackpkg/functions.d/`: only the stock files is `plain`, `slackpkgplus.sh` is slackpkg+, anything else is unknown. slackpkg+ and unknown variants block the root cycle as untested; the unprivileged check is unchanged. |
| 2026-11-14 | D26: a package is former stock only when it has no tag, its name is not in the stock list, and the local ChangeLog has a `Removed.` line for exactly that name, version, architecture and build. Without the record it is third-party: the guard skips `clean-system` and tells the user how to blacklist or remove it. |
| 2026-11-14 | D27: the root phase holds `/var/lib/slack-update/run.lock` and writes `/var/lib/slack-update/run-state`; run journals go to `/var/log/slack-update/` (last 50 kept). `check` and `watch` skip their check while the lock is held, and check again after a run has ended. The run ends with `slack-update check` as the user. A step that prints "Another instance of slackpkg is running" has failed. Details in `docs/design/milestone-3-slackpkg-cycle.md`. |
| 2026-11-14 | D16 and D18 amended after the builder check of the Milestone 3 design. D16: a release that differs from the last completed run, while installed and mirror releases agree, is a warning with confirmation, not a block; only a completed run stores the releases, read at its end. D18: Cancel or Esc in slackpkg's dialog, with no slackpkg error and no package change, ends the run as cancelled, not failed. |
| 2026-11-14 | D15 amended by the author: when the terminal is detached from the run and the run goes on, `upgrade` exits 4, not 0, so that a caller (the tray of Milestone 4, a script) can tell it from a completed run. |
| 2026-11-18 | D11: `watch` stays the timer and the notifier; the tray only reads `status` and `run-state`, and "Check now" runs `slack-update check`. The tray implements StatusNotifierItem itself with GDBus and exports its menu with libdbusmenu-glib; no GTK, no libappindicator, no X11 tray fallback. It waits 120 seconds for a watcher with a registered host and otherwise logs it and exits, so a desktop without a tray keeps `watch`. One tray per user, by a well-known bus name. Its autostart entry is system-wide, next to the one of `watch`. Sources in `src/tray/`; the tray has make targets of its own, outside `all` and `install`, until its version is published. On Cinnamon the XApp status applet must be on the panel; it is not made a dependency. Details in `docs/design/milestone-4-tray-icon.md`. |
| 2026-11-18 | D17: "Update" opens the terminal configured in the current desktop (Cinnamon: GSettings `org.cinnamon.desktop.default-applications.terminal`; KDE: `TerminalApplication` in `kdeglobals`; Xfce: `TerminalEmulator` in `helpers.rc`), falling back to `xterm -e` when it is unknown or cannot be started. The terminal runs a wrapper that keeps the window open until Enter. Root is obtained with `su` inside the terminal, as in Milestone 3; `pkexec` is not used. The tray learns that a run ended from `run-state` and `status`, not from the terminal. |
| 2026-11-21 | The final tray icons are a colored disc with one symbol per state (check mark, down arrow, two arrows in a circle, cross, question mark), drawn as vectors for this project and licensed under the GPL. The author first proposed the Slackware "S" on the same discs and chose these instead: the logo is a trademark of Slackware Linux, Inc., this project cannot license it under the GPL, and no public permission for such a use was found. Cinnamon SlackBuilds ships the logo with no license or permission recorded in its repository. |
| 2026-11-21 | After real run 12 (fact 109): the ChangeLog pager leaves only with `q`, and "Continue with the upgrade?" has no default and asks again until the answer is y or n. `run-state` gets `upgrade_pending`, set when a run brings new ChangeLog entries and cleared when `upgrade-all` ends as done or with nothing to do; while it is set, a check that finds nothing new reports `updates-available`, because `slackpkg check-updates` compares only the ChangeLog. |
| 2026-11-21 | D20: the Flatpak system installation is updated as root, as the last step of the root phase, and not through polkit: a session that is not active and local would need the root password again, and a run in a detached tmux session could wait for it. Applications, runtimes and extensions all count as updates. Flatpak keeps its own confirmation, so new permissions are never accepted unseen. Details in `docs/design/milestone-5-flatpak.md`. |
| 2026-11-24 | After real run 18 (fact 120): the tray shows the whole run in its tmux session as "Update in progress", not only the root phase. `upgrade --in-session` holds `upgrade.lock` in the user's state directory until `upgrade-exit` is written; a lock with no session is stale and is removed. Details in `docs/design/milestone-5-flatpak.md`, "The user phase in the tray". |
| 2026-11-24 | D21: the update check reads SBo without root from a small copy in the user's cache (`~/.cache/slack-update/sbo/`), fetched the way sbopkg fetches: `git ls-remote` and a depth-1 partial clone for a git repository, rsync of single files for an rsync one. The repository is the one `REPO_NAME` and `REPO_BRANCH` of `/etc/sbopkg/sbopkg.conf` name, and must be `SBo-git current` (Ponce's) on -current or `SBo <release>` on a stable release. Only a newer version or build counts; a package installed newer than the repository is never an update. Any other repository leaves the state unchanged, `status` says why, and a notification of its own is sent each time the matching repository has new changes (every 7 days when sbopkg has no line for it). Details in `docs/design/milestone-6-sbo.md`. |
| 2026-11-24 | D22: the run syncs with `sbopkg -r` as root, after the kernel check and before `flatpak-system`, then shows every package it will build and asks once. The tool orders the packages itself from `REQUIRES` and runs `sbopkg -B -e stop -d` then `-i` once per package, with an empty queue directory and with the terminal, so sbopkg's own questions are seen. The `_SBo` packages an upgraded package needs are rebuilt with it and missing ones are installed; a dependency from any other source, csb among them, is never touched and is named in the question and the summary; sqg is not used. A failed build skips only the packages that need it. Details in `docs/design/milestone-6-sbo.md`. |
| 2026-11-27 | D23: SBo upgrades come first, then the breakage check, then the rebuild advice, the order the run already has; broken packages are not added to the build set of `sbo`. `broken` adds, for the broken `_SBo` packages, one `sbopkg -i` command in dependency order, read from sbopkg's local copy of the repository, and says why a package gets none (older in the repository, not in it, blacklisted, kernel modules with a restart pending); `--tsv` and the exit codes do not change. The run's summary shows the same advice for the new findings. After a run that leaves a restart pending, `run-state` records the `_SBo` kernel-module packages; the summary gives their command for after the restart, and once the new kernel runs `watch` sends one notification per kernel and `status` names them until they are rebuilt. No new kind of finding (D5). Details in `docs/design/milestone-7-rebuild-advice.md`. |
| 2026-11-27 | D23, the command form: the advice keeps one quoted `sbopkg -i "A B"` for several packages, not one line per package. Measured (facts 155 and 156): the packages are built in the order given, the queue question is asked only for a name with a queue file (as separate commands would), the question to proceed is asked once, and a failed build stops on sbopkg's own question to continue, abort or retry, with a warning about dependencies. The advice adds no line about a failed build. |
| 2026-11-28 | D24: csb packages are rebuilt one at a time, in the order of `BUILD_ORDER`: the installed `_csb` packages that csb changed, the `_csb` packages the breakage check found broken before the run, and the names csb added since the last build; a name installed from another source is never built and is named. The tool runs each SlackBuild itself, not `build-cinnamon.sh`, and stops at the first failure. The rebuild is the last step of `slack-update upgrade`, after `flatpak-system`; it is skipped when the run was started from a graphical session or when a terminal that is not a text console is attached at its question. The checkout is a root-owned git clone in `/var/lib/slack-update/csb`, built in `/var/lib/slack-update/csb-work/`; the branch is `master` on -current and the release's branch on a stable release, and csb is not supported when that branch does not exist. No baseline is needed: each installed package is compared with its SlackBuild. Details in `docs/design/milestone-8-csb.md`. |
| 2026-11-29 | Milestone 9 is coexistence with slackpkg+, and Publication becomes Milestone 10. The author first proposed to integrate slackpkg+ in the cycle; that was dropped for now because slackpkg+ 1.8.4 (read in source, not run) accepts a repository without a signature, aborts the whole update on one bad signature, makes `clean-system` list the packages of an unreachable repository and refuses `ROOT`, and the tool cannot rebuild a broken binary package. Conflicts with the slackpkg+ repositories were part of the proposal and were removed after the review: nothing is installed there, so the warning would protect nothing. |
| 2026-11-29 | D28: a package is stock when its name and its tag (the build field without its leading digits) are on one stock line of `pkglist`, a line whose first field is `slackware`, `slackware64`, `extra`, `pasture`, `patches` or `testing`. This changes the rule by name of D25. On the test machine both rules give the same 1915 of 1976 installed packages. A repository package without a tag that has a stock name is still taken as stock. |
| 2026-11-29 | Stage 9a: `upgrade_pending` is not counted where no run could clear it (a slackpkg variant that is not plain, a known release other than current, lilo or elilo next to GRUB), and `status` says so. Any other mismatch of the gate, such as an EFI partition that is not mounted, can be a passing one and changes nothing. The refusal and the README say that `check`, `status`, `watch`, `broken` and the tray run with slackpkg+ and are not tested there; they do not say that they work. |
| 2026-11-29 | D29: news of a slackpkg+ repository is a line of `status` and changes neither the state, the exit code, the icon nor a notification. |
| 2026-11-29 | D30: only the `slackware` row of slackpkg+'s table decides the state. A repository listed as AVAILABLE UPDATES is shown as "changed or not reached since the last `slackpkg update`", because slackpkg+ 1.8.4 gives the same output for both. A mirror that fails is `mirror-unreachable`. |
| 2026-11-29 | D31: the marker line of the stored `CHECKSUMS.md5.asc` decides the call: without it slackpkg+ is left out with `SLACKPKGPLUS=off`, with it the variable is removed from the call. Where the marker is not understood, or the package list is missing or empty (also on a plain system), slackpkg is not called. A list of a slackpkg+ that was removed or turned off is a failed check, reason `update-needed`, and not "updates available". |
| 2026-11-29 | D32: the corrections of `broken` and `check` ship with the first public version. The support matrix gets no row for slackpkg+, as a row allows commands as root; the README gives the version and the date of the measurement. |
| 2026-11-29 | D33: the first public version contains Milestones 1 to 9, and the tray keeps make targets of its own. This replaces the decisions of 2026-11-10 (csb not in the first version) and 2026-11-11 (Milestones 1 to 3): the whole is what the real runs used, and a version without Milestones 4 to 8 would be a combination never run. |
| 2026-11-29 | D34: the README becomes short, its detail moves to `docs/manual.md`, and the man pages are short reference pages. |
| 2026-11-30 | D35 (the author's decision of 2026-11-29): slack-update will support ELILO, as Milestone 11. Its design comes before its code, and its row joins the gate only after a real run, on a full VirtualBox clone. It is built while the rest of Milestone 10 waits for Slackware 16.0; neither holds the other back, and their tests are not mixed. LILO stays out. |
| 2026-11-30 | The copyright lines of the source files, tests, icons, desktop entries, man pages and Makefile name the author, Pablo Romano Gómez, and not a user name. The history, the tag `v0.1.0` and the documents are not changed. |
| 2026-11-30 | The two corrections of stage 9b are not a 0.1.1: they wait for the next version. |
| 2026-11-30 | D36: with an ELILO configuration on the EFI partition, the EFI variables decide: `elilo-efi` when `BootCurrent` starts an `elilo*.efi` of the partition on `/boot/efi`, with no other ELILO or GRUB before it in `BootOrder`. A GRUB left on the disk does not matter; GRUB in use with an ELILO left stays `several`. A passing case, such as a `BootNext`, is `unknown`. Without an ELILO configuration nothing changes. |
| 2026-11-30 | D37: after a kernel change the default image of `elilo.conf` must have the content of the installed kernel of the package it follows, with its modules and initrd. Where the tool does not know what ELILO boots (hand-made files, a second system, an `elilo.conf` that it does not understand) the result is `unchecked`, a warning and not a failure (the author's choice). It is the one exception to the rule that a result the tool does not recognise is a failure. |
| 2026-11-30 | D38: when the check fails, the tool offers to copy the kernel and the initrd to the names that `elilo.conf` already has, with a question that defaults to no; a no leaves the commands. It never writes `elilo.conf`, a boot entry or `elilo.efi`, and does not run `eliloconfig`, which hides its copy errors. The author chose this over checking only and over offering `eliloconfig`. |
| 2026-11-30 | D39: the tool copies only over files whose SHA-256 it has recorded as those of an installed kernel or initrd of this system, under a temporary name, compared and then renamed. The previous kernel is not kept, as with GRUB; the manual explains `make-kernel-backup`. Full rules in `docs/design/milestone-11-elilo.md`. |
| 2026-11-30 | D37 and D39 after the measurement on the clone (facts 199 to 208): the tool takes charge of the default image only when `BOOT_IMAGE` of `/proc/cmdline` names it, and does not ask again of a package that it already follows. What was not measured, `%` and `&` in a value, an image without a label and labels that differ only in case are not understood, which is a warning; the points not measured are measured with the real runs, and the grammar is widened after them. |
| 2026-12-04 | After the real runs E2 and E2b on the clone: the commands file and the summary name the edit of `elilo.conf` before the copy, and say to run slack-update again before a restart (Task 9b). After `unchecked` with the files of the default entry found right, the text says what was found and gives the `cmp` commands to paste (option B, Task 9c). Giving `ok` there before a restart is left for later. |
| 2026-12-05 | Widening what the tool understands of `elilo.conf` after facts 220 to 228 is not part of Milestone 11: it is open decision D40 (the author's decision). |
| 2026-12-05 | Milestone 11 closes: the support matrix gets the row -current, ELILO (EFI), plain, Cinnamon (X11). |
| 2026-12-06 | D42 (fact 214): fixed now, and released with the next version (not as a 0.1.1). When the breakage check after the upgrade does not finish, the warning of the summary says that it did not finish, and "Next" says to run `slack-update broken`, as which packages the upgrade broke is not known yet; it no longer says that the check found problems or tells to rebuild them. The run stays completed with warnings (exit 1). |
| 2026-12-06 | D41 (option A): with versions in the names of `elilo.conf`, a run after the copy and the edit that slack-update gave, before a restart, checks the files of the edited entry: `ok` when they are right, `failed` when a line or a file is not. The entry still follows the package of `run-state` when each of its files is the old name or the new name of the advice (the directory of the old file, the name of the installed kernel or `initrd-VERSION.img`), and an old name had a version; a restart is not needed for that, as the package is in `run-state` only after an entry that followed it was seen booted, so `elilo.conf` was already read as ELILO reads it on this machine. Other names, or a new file that is not there, stay `unchecked`. Texts and tests now; a real run on the clone is the author's (done on 2026-12-07: fact 237). |
| 2026-12-06 | D40 (yes): the tool understands of `elilo.conf` what ELILO 3.16 was seen to do. An `elilo-x86_64.conf` alone is read as `elilo.conf` (fact 220; with both, `elilo.conf`, fact 206); an image without an `append` of its own has the global one, for its `root=` (fact 223); the initrd of the image wins over a global one (fact 224); CRLF line ends are read when they are on every line (fact 225), and a file that mixes them stays not understood (the author's option A). The texts that name the file name the one that was read (option A, the real name). Texts and tests now; a real run on the clone with one of these files is the author's (done on 2026-12-07: facts 230 to 236). |
| 2026-12-09 | D6: yes, inside a run. After `slackpkg update` and before "Continue with the upgrade?", the run forecasts the third-party packages that a change of the Python version in the new `pkglist` breaks (files under `pythonX.Y`, or a need of `libpythonX.Y`), grouped by how they are repaired, so that the user can postpone the upgrade. Libraries that the new packages no longer ship, the text of the ChangeLog, the tray and `check` are left out (the author chose this over the other two approaches of the design). The forecast `_csb` packages join the build set of the step `csb` of the same run. Design in `docs/design/milestone-12-breakage-forecast.md`; Milestone 12. |
| 2026-12-13 | D43 (option B): with versions in the names of `elilo.conf`, the edit made before the copy. When the default entry names the new names of the advice (elilo_renamed) and a file of it is not there yet, the run follows those names without sums, with the package of `run-state`, instead of following none (`elilo_to_copy`): only a file that is not there and has a new name counts, and a file that is there must be a regular file that can be read. That run ends `failed`, as the new files are missing (it was `unchecked`), and the run after the copy, before a restart, ends `ok` when the copy and the edit are right (it was `unchecked` until a restart). A copy with other content then is `unchecked`, not `failed`. Option A, keeping `run-state` as it was, would have needed the check of the run to know the new names too. Texts and tests now; `make check` and `make lint`: fact 258; the real run on the clone, on 2026-12-15: facts 259 to 263. |
