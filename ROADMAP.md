# slack-update roadmap

This file is the ordered plan for slack-update. It records what is done and what
comes next. The reasoning behind the plan is in
[concepts_brief.md](concepts_brief.md).

## How to read this file

- Milestones are worked in order. A milestone starts only when the previous one
  has met its exit criteria and the open decisions listed for it are settled.
- A box is ticked only when the step is done and its result was checked on a
  real machine or by a test.
- Steps of later milestones are less detailed on purpose. Each milestone's task
  list is revised when the milestone before it closes.
- "Third-party package" means an installed package that is not in the stock
  Slackware package list, whatever its tag (`_SBo`, `_csb`, `_wsr`, or other).

## Rules that apply to every milestone

- Nothing destructive runs without the user's confirmation.
- Any result the tool does not positively recognise is treated as a failure, not
  as "nothing to do".
- The tool acts only on configurations listed as tested in the
  [support matrix](#support-matrix). On any other configuration it reports and
  prints the command, and does not run it.
- The tool never downgrades a package and never changes the source a package
  comes from (SBo, csb) on its own.
- The tool never edits `/etc/slackpkg/blacklist` or resolves `.new` files on its
  own.
- Dependencies at build time and run time are stock Slackware packages only.
- A milestone is published only after it has met its exit criteria on a tested
  configuration.

## Milestone 0 - Groundwork

Goal: a clean test machine, checked facts, and an empty project that builds.

- [x] Create the local git repository with the author identity
- [x] Write the concept brief and run the design review
- [x] Agree the milestone order and the publication rule
- [x] Author: restore `[0-9]+_SBo` and `[0-9]+_csb` in
      `/etc/slackpkg/blacklist` and cover the `_wsr` tag
- [x] Author: resolve the pending `slackpkg.conf.new`
- [x] Author: unify the installed Cinnamon under csb (no `_SBo` build of a
      package that csb ships)
- [x] Verify the three fixes above on the machine (2026-11-10: every installed
      third-party package matches a blacklist line; `slackpkg check-updates`
      runs as a normal user; no Cinnamon package is left with the `_SBo` tag)
- [x] Clone the virtual machine (2026-11-11)
- [ ] Author: write down the clone and restore procedure in `BUILD.md`
- [x] Check the claims in the concept brief that need no root, and record each
      result in [docs/verified-facts.md](docs/verified-facts.md)
- [x] Check the claims that need root, on the clone, and record each result
      there (what is still open is listed under "Not yet verified" in that file
      and belongs to later milestones)
- [x] Settle open decisions D1 to D3
- [x] Add `COPYING` (GPLv3)
- [x] Add `README.md` (what the project is, its status, how to install and run)
- [x] Add `BUILD.md` (how to build and how to run the tests)
- [x] Add the build system and source layout chosen in D2, with an empty
      program that builds and installs into a staging directory
- [x] Add the lint and test tooling chosen in D3, with one passing test
- [ ] Add the C build and C test rules to the Makefile when the first C source
      is added (Milestone 1b or Milestone 3)

Exit criteria: the three machine fixes are verified; every claim in the
verification list has a recorded result; a fresh checkout builds and its test
passes by following `BUILD.md` only.

## Milestone 1 - Read-only breakage check

Goal: a command, run without root, that reports which third-party packages are
broken and changes nothing. This is the part of the project aimed at "breakage
is noticed late".

### 1a - Prototype and evidence

- [x] List third-party packages by comparing the installed package database with
      the stock package list
- [x] Write a report-only prototype script that runs `ldd` over the ELF files of
      every third-party package and lists libraries that do not resolve
      (`prototype/check-broken.sh`)
- [x] Add a check for files installed under a versioned Python directory that no
      longer matches the system interpreter
- [x] Run the prototype on the test machine today and record every finding and
      every false positive in
      [docs/breakage-journal.md](docs/breakage-journal.md)
- [ ] Run the prototype before and after each real system upgrade, for at least
      five upgrades, and keep the journal: packages changed, findings before,
      findings after (0 of 5 recorded)
- [ ] For each real breakage seen in that period, record whether the prototype
      reported it
- [ ] Settle open decisions D4 to D6 from this evidence

### 1b - The command

- [ ] Implement the check as a command with exit codes: 0 no breakage found,
      1 breakage found, 2 the check itself failed
- [ ] Report each finding with the package, the file, what is missing, and the
      stock package that used to provide it
- [ ] Store a baseline and report the difference from it, so old findings are not
      blamed on the latest upgrade
- [ ] Add an ignore file for findings the user accepts
- [ ] Word a clean result as "no breakage detected by these checks" and list
      what is not checked
- [ ] Make every path overridable by a root prefix, and test the command against
      fixture directory trees
- [ ] Document the command in `README.md`

Exit criteria: the command agrees with `ldd` on every third-party ELF file on the
test machine; it has no unexplained false positive there; it reported at least
one real breakage, or a replayed one on a clone.

## Milestone 2 - Update check and notification

Goal: without root, know whether updates exist and tell the user once. No tray
icon yet.

- [x] Measure the exit code and output of `slackpkg check-updates` with no
      updates, with an unreachable mirror, with a lock held and with an outdated
      `slackpkg.conf` (all exit 0; only the output tells them apart)
- [x] Measure the same with real updates pending (exit 100), with no mirror
      selected (exit 0 with a message) and with the GPG key missing (no effect)
- [ ] Settle open decisions D7 to D10
- [ ] Define the state of each source: unknown, up to date, updates available,
      check failed (with reason), run in progress, run incomplete
- [ ] Implement a check command that writes a versioned status file, written to
      a temporary name and then renamed
- [ ] Implement a status command that prints the state of each source
- [ ] Check the stock source (slackpkg)
- [ ] Check the flatpak source when flatpak is installed
- [ ] Show SBo and csb as "unknown" until their milestones define a data source
- [ ] Send one desktop notification per change of state, not one per check
- [ ] Run the check on a timer inside the user's session, with a start delay,
      a jittered interval, and backoff after a failure
- [ ] Add the configuration file with the format and location chosen in D9
- [ ] Add a diagnostic command that prints versions, session type, mirror and
      settings, for bug reports
- [ ] Test the check logic without a graphical session

Exit criteria: over two weeks of use the reported state matched the real state
in every check, including at least one failed check that was reported as failed.

## Milestone 3 - Tray icon

Goal: show the state from Milestone 2 as an icon. The icon only displays; it
holds no check logic.

- [ ] Test a minimal libappindicator icon on Cinnamon with indicators off and
      on, and record the result in the support matrix
- [ ] Test the same icon on KDE Plasma and on Xfce when those machines exist
- [ ] Settle open decision D11
- [ ] Implement the tray program in C: read the status file, show one icon per
      overall state, with a status line as the first menu entry
- [ ] Add menu entries for "Check now" and for showing the status
- [ ] Enforce a single instance per user
- [ ] Define and implement the behaviour when no tray host exists
- [ ] Add the XDG autostart entry, as chosen in D11
- [ ] Add the icon set

Exit criteria: the icon showed the right state for two weeks on each
configuration that is marked tested for the tray.

## Milestone 4 - slackpkg cycle in a terminal

Goal: run `slackpkg update`, `install-new`, `upgrade-all` and `clean-system` in
order, in a terminal, with guards. slackpkg keeps its own dialogs. This is the
first milestone that runs as root.

- [ ] Settle open decisions D12 to D19
- [ ] Build the test seam: every external command resolved through one table, a
      fake `slackpkg` with programmable exit codes, and a test mode that is
      ignored when running as root from the environment
- [x] Test whether slackpkg can run against a local mirror of dummy packages in
      a separate root (it can; see `prototype/make-slackpkg-fixture.sh`)
- [ ] Turn that fixture into the cycle tests: more packages, a `.new` file, a
      fake kernel package, a slackpkg self-upgrade and a third-party tag
- [ ] Implement the privilege model chosen in D12: an unprivileged front end and
      one root phase with a fixed command set, its own `PATH`, and a root-owned
      configuration that is parsed and never sourced
- [ ] Implement the pre-flight checks chosen in D13, each marked block, warn or
      info
- [ ] Record the installed package list and the slackpkg configuration files
      before the run
- [ ] Show the new ChangeLog entries after `slackpkg update` and ask to continue
- [ ] Handle each slackpkg exit code from the verified table, including
      "nothing to do" and "slackpkg upgraded itself, run again"
- [ ] Guard `clean-system` at the point of use: get the removal candidates
      without acting (`-dialog=off -batch=on -default_answer=n`, checked on the
      clone), and skip the step if any candidate is not a stock package, naming
      the missing blacklist line
- [ ] Compare the slackpkg configuration files after `.new` handling with the
      copy from the start, and report lost blacklist lines
- [ ] Detect a kernel change from the package database before and after
- [ ] Implement the bootloader step chosen in D14: a stored setting asked once;
      for GRUB, check that `grub.cfg` names the new kernel (stock Slackware
      already runs `update-grub` after a kernel upgrade) and run `update-grub`
      with confirmation only if the check fails; for lilo and elilo, a blocking
      acknowledgement that shows the exact command
- [ ] Evaluate the kernel change and the bootloader step even when an earlier
      step failed
- [ ] Keep the run alive when the terminal or the session closes, as chosen in
      D15, and support running from a plain console without a graphical session
- [ ] Write a lock and the "run in progress" and "run incomplete at step X"
      states to the status file
- [ ] Refuse the automated cycle when the installed release and the mirror
      target disagree or have changed since the last run
- [ ] Apply the defaults for -current or stable chosen in D16
- [ ] Run the breakage check from Milestone 1 before and after the upgrade and
      report only the difference
- [ ] Write a journal for each run: step, command, exit code, duration, packages
      changed
- [ ] End each run with a summary: each step done, skipped (with reason) or
      failed; leftover `.new` files; next action; journal path
- [ ] Add the "Update" entry to the tray menu, launching a terminal as chosen in
      D17
- [ ] Make the script safe against being replaced while it runs
- [ ] Document every command the tool runs as root in `README.md`

Exit criteria: ten complete cycles on the test machine, which together include a
kernel upgrade, a `.new` prompt, a slackpkg self-upgrade, a failed step and a
cancelled run, each ending in the expected state; the `clean-system` guard was
shown to refuse on a clone with a third-party tag missing from the blacklist.

## Milestone 5 - Flatpak updates

- [ ] Settle open decision D20
- [ ] Update the system installation
- [ ] Update each user installation as that user, not as root
- [ ] Add the step to the cycle, after the slackpkg steps
- [ ] Record the result in the journal and the summary

Exit criteria: five cycles with real flatpak updates, with system and user
installations both updated and no file owned by root left in the user's home.

## Milestone 6 - SBo upgrades

- [ ] Settle open decisions D21 and D22
- [ ] Check that the sbopkg repository branch matches the system
- [ ] Obtain the list of installed SBo packages with a newer version available
- [ ] Skip, and report as a conflict, any package that is installed from another
      source or that another source also ships
- [ ] Upgrade one package per sbopkg invocation, so a failure maps to a package
- [ ] Report packages whose sources need a manual download instead of failing
- [ ] Record each build result in the journal and the summary

Exit criteria: five cycles with real SBo upgrades, including one failed build
that was reported with the package name and left the rest of the run intact.

## Milestone 7 - Rebuild offers for broken packages

- [ ] Settle open decision D23
- [ ] After the cycle, offer to rebuild each SBo package the breakage check
      reports, with the choices now, later and never
- [ ] Show an estimate or a warning of the build time before starting
- [ ] Keep a "rebuild pending" state and show it until it is resolved
- [ ] Run the breakage check again after the rebuilds and report what remains

Exit criteria: one real breakage, or one replayed on a clone, repaired through
the offer; one declined offer that stayed visible as pending.

## Milestone 8 - Cinnamon SlackBuilds (csb)

This milestone is not part of the first public version.

- [ ] Settle open decision D24
- [ ] Keep a root-owned checkout of the csb repository in a fixed location, and
      record the commit that was last built
- [ ] Detect upstream changes by comparing package versions and build numbers,
      not commits
- [ ] Show the upstream changes and ask for confirmation before building
- [ ] Offer a rebuild when the breakage check reports csb packages
- [ ] Report a package that exists in both SBo and csb with different versions
      as a conflict, without changing it

Exit criteria: one upstream csb update and one breakage-driven rebuild completed
through the tool on the test machine, from a console outside the Cinnamon
session.

## Publication

The first public version can be made once Milestone 4 has met its exit criteria.
Later milestones are added to the published version one at a time.

- [ ] Check that the name `slack-update` is free on SlackBuilds.org and in stock
      Slackware
- [ ] Choose the version scheme (0.x until all milestones are published)
- [ ] Fill the support matrix with dated results
- [ ] Complete `README.md`: support matrix, what the tool guarantees and what it
      does not, uninstall, troubleshooting
- [ ] Write the man page
- [ ] Write the SlackBuild, `slack-desc` and `.info` files
- [ ] Write the release procedure and a changelog
- [ ] Add a remote and push to GitHub (author's decision and action)
- [ ] Submit to SlackBuilds.org

## Support matrix

A configuration is "tested" only after a milestone met its exit criteria on it.
No configuration is tested yet. The first target is the author's machine.

| Slackware | Desktop | Bootloader | slackpkg | Status |
| --- | --- | --- | --- | --- |
| -current | Cinnamon (X11) | GRUB (EFI) | plain | first target, not tested yet |
| 16.0 | any | any | any | not tested, advisory only |
| any | KDE Plasma | any | any | not tested, advisory only |
| any | Xfce | any | any | not tested, advisory only |
| any | any | lilo or elilo | any | not tested, advisory only |
| any | any | any | slackpkg+ | not tested, advisory only |

## Open decisions

Each decision is settled before the milestone that needs it. The numbers in
brackets are the question numbers in the concept brief.

| # | Needed by | Decision |
| --- | --- | --- |
| D4 | M1 | Does the checker stay an `ldd` script or become a C helper? [5] |
| D5 | M1 | Which checks are in scope beyond missing libraries and interpreter directories: typelibs, Python imports, kernel modules? [29] |
| D6 | M1 | Is breakage also predicted before the upgrade, from the ChangeLog and the libraries third-party files need? [3] |
| D7 | M2 | Source of the stock check: `slackpkg check-updates` or a direct ChangeLog fetch [9] |
| D8 | M2 | Check interval, start delay, retry and notification policy; one default or one each for -current and stable [13] |
| D9 | M2 | Location and format of configuration, state and logs [12] |
| D10 | M2 | How the timer runs before the tray exists |
| D11 | M3 | Tray backend, behaviour with no tray host, autostart system-wide or per user [10] |
| D12 | M4 | How root is obtained: once or per step; order of sudo, `su` and `pkexec` [16] |
| D13 | M4 | The pre-flight list, with block, warn or info per item [20] |
| D14 | M4 | Bootloader setting, kernel-change rule, initrd policy, handling of an `update-grub` failure [18] |
| D15 | M4 | How the run survives a closed terminal: `screen` or `tmux`, ignoring hang-up, or a documented risk [19] |
| D16 | M4 | Rule for telling -current from stable, the defaults for each, and whether `clean-system` is on by default [17, 24] |
| D17 | M4 | Which terminal emulator is launched and how [26] |
| D18 | M4 | Exit-code table for each step and for the run [21] |
| D19 | M4 | Handling of slackpkg+ [24] |
| D20 | M5 | Flatpak system updates as root or through polkit; whether runtime updates count [27] |
| D21 | M6 | Data source for SBo updates without root, or SBo checked only inside the cycle [14] |
| D22 | M6 | Which sbopkg invocation; who handles dependency order and queue files [28] |
| D23 | M7 | Order of rebuilds relative to SBo upgrades; kernel-module rebuilds after a reboot [30] |
| D24 | M8 | csb checkout location, branch rule, baseline on first run, whole-set or single-package rebuild [31] |

## Decision log

| Date | Decision |
| --- | --- |
| 2026-11-10 | The tray and any compiled helper are written in C; the terminal cycle is written in Bash. |
| 2026-11-10 | Licence is GPLv3+. All text, code and commit messages are in English. |
| 2026-11-10 | slackpkg keeps its own dialogs; the tool has no window of its own. |
| 2026-11-10 | Rebuilds are offered and never forced. |
| 2026-11-10 | The read-only breakage check is built first; the first version has no tray icon. |
| 2026-11-10 | The tool acts only on tested configurations and is advisory elsewhere. |
| 2026-11-10 | csb is the last milestone and is not in the first public version. |
| 2026-11-10 | The tool never downgrades a package and never changes its source automatically. This replaces the earlier "csb wins" rule. |
| 2026-11-10 | The breakage check has no Perl directory rule: Perl's module directory carries no version, so the rule could never match. |
| 2026-11-10 | The update check reads slackpkg's output, not only its exit code: a failed check also exits 0. |
| 2026-11-10 | D1: "stock packages only" applies to building and running. Developer tools such as shellcheck are used when installed and skipped when not. |
| 2026-11-10 | D2: the build system is a plain `Makefile`. Sources are in `src/`, tests in `tests/`, and the default prefix is `/usr`. |
| 2026-11-10 | D3: `make check` runs a shell test runner written for this project. C test programs are added with the first C source. |
| 2026-11-10 | A wrong command line exits 64, so it cannot be confused with the low exit codes that commands use for their results. |
