# Milestone 3 - slackpkg cycle in a terminal

This document is the design of Milestone 3 of the [roadmap](../../ROADMAP.md):
running `slackpkg update`, `install-new`, `upgrade-all` and `clean-system` in
order, in a terminal, with guards. It records decisions D12 to D16, D18, D19,
D26 and D27, all settled on 2026-11-14. Where it and the roadmap differ, the
roadmap is right.

## Intent

The user runs the whole stock update cycle with one command, from a terminal in
the desktop or from a plain console. slackpkg keeps its own dialogs. The tool
adds what slackpkg does not do: checks before it starts, a guard on
`clean-system`, a kernel and bootloader check, the breakage check before and
after, and a summary of what happened. A result the tool does not positively
recognise is a failure.

## Goals

- `slack-update upgrade`: one command that runs the stock cycle `update`,
  `install-new`, `upgrade-all`, `clean-system`, with the checks, guards and
  summary below.
- `slack-update attach`: attach again to a run whose terminal was closed.
- The run works the same from a terminal in the desktop and from a plain
  console with no X.
- Every guard fails closed, and every guard has a test or an exit criterion
  that shows it refusing.
- A root-owned record of each run, readable by every user, that the tray of
  Milestone 4 can read without running shell code.

## Non-goals

- Flatpak, SBo and csb (Milestones 5 to 8).
- The tray icon and the choice of a terminal emulator (Milestone 4, D11 and
  D17).
- lilo, elilo, slackpkg+ and Slackware 16.0. They are blocked as untested here;
  16.0 is tested before publication.
- Resolving `.new` files, editing the blacklist, removing a stale slackpkg
  lock, or choosing packages. These stay with slackpkg's own prompts and with
  the user.
- Predicting breakage before the upgrade (D6).
- A configuration file. Nothing in this milestone needs one: the bootloader is
  detected (D14) and the choices are command-line options. The root phase is
  written so that a future configuration is parsed as `key=value` and never
  sourced.

## Anti-goals

The milestone fails, even if every step works, if:

- the tool reports a step as done, or a run as completed, that it did not
  confirm (D18);
- `clean-system` removes a package that is not former stock;
- the root phase reads, runs or writes a file that a normal user can write, or
  writes anything in a user's home;
- a closed terminal leaves the upgrade half done with no record of the step;
- the tool asks for the password and only then says it cannot run.

## Privilege (D12)

A run has three phases:

1. As the invoking user: the pre-flight checks that need no root, and the
   breakage check before the upgrade.
2. One root phase: the pre-flight checks that need root, `update`,
   `install-new`, `upgrade-all`, `clean-system` with its guard, and the kernel
   and bootloader check.
3. As the invoking user again: the breakage check after the upgrade, and the
   summary.

Root is obtained once, at the start of phase 2.

- The default command is `su`. It works on every stock install and needs the
  root password. `su root -c`, without a login shell, sets `PATH` from
  `ENV_SUPATH`, which includes `/sbin` and `/usr/sbin` (fact 44b).
- With `--sudo`, the tool uses `sudo` instead. Stock Slackware does not set
  sudo up for any user, and whether a user may use it cannot be known without
  asking for the password, so the tool does not guess.
- `pkexec` is not used in this milestone. How it behaves in a terminal with no
  graphical agent is not verified. It is reconsidered with the tray, in
  Milestone 4.

The root phase:

- is installed under `/usr/libexec/slack-update/` and started by absolute
  path;
- clears its environment itself and sets its own `PATH`, whatever the elevating
  command kept;
- never reads, runs or writes a file that a normal user can write;
- reads a root-owned configuration that is parsed as `key=value` and never
  sourced.

So the root phase is tested after `make install`, never from `build/`.

## Pre-flight checks (D13)

Each check has a level:

- **block**: the run does not start, and the tool says why;
- **warn**: the tool shows the problem and asks whether to continue;
- **info**: the tool shows the fact and continues.

| Check | Level | Reason |
| --- | --- | --- |
| The tool is run as root | block | The breakage check never runs as root. The user is told to run the tool as a normal user. |
| The configuration matches no row of the support table | block | The root rule of the roadmap. |
| Another run of slack-update is in progress | block | The tool's own lock (D27). |
| A slackpkg lock exists in `/var/lock`, whether its process runs or not | block | slackpkg would do nothing and exit 0 (facts 9 and 10). |
| No mirror is selected, or more than one | block | Fact 8b. |
| The release of the mirror differs from the installed release | block | How the release is read is D16. |
| Both releases agree but differ from those of the last completed run | warn | The old and new releases are shown (D16, amended). |
| `slackpkg.conf` is outdated | block | Fact 5. |
| `BATCH=on`, or `DEFAULT_ANSWER=y` | block | slackpkg would answer its own prompts, and those prompts are the user's confirmation. |
| Less than 5 GB free in slackpkg's `TEMP` directory or in `/` | block | A large upgrade downloads and installs thousands of packages; upgrade 1 replaced 1854. |
| Between 5 and 10 GB free there | warn | |
| A tagged package that no line of `/etc/slackpkg/blacklist` covers | warn | The `clean-system` guard stops the removal anyway; this tells the user before the run. |
| The running kernel is not the installed kernel | warn | A reboot is pending; the modules of the running kernel are gone. |
| The previous run did not finish | warn | The step where it stopped is shown; details in D27. |
| `CHECKGPG=off` | warn | Package signatures are not checked. |
| A graphical session; no AC power; `.new` files left from before | info | |

On the test machine on 2026-11-14 every check passed: `BATCH=off`,
`DEFAULT_ANSWER=n`, `CHECKGPG=on`, 35 GB free, on AC power.

## Kernel and bootloader (D14)

The test machine has one kernel package, `kernel-generic`, which also ships the
modules. `/boot/grub/grub.cfg` is readable by root only, so everything below
runs in the root phase.

**The bootloader is detected, not stored.** GRUB on EFI is recognised when
`/boot/grub/grub.cfg` exists, a `grubx64.efi` is on the EFI partition, and
there is no `/etc/lilo.conf` and no elilo configuration. Anything else,
including two bootloaders found at once, is a configuration that is not in the
support table, so the run is blocked. A setting that names the bootloader is
added only when a lilo or elilo row joins the table.

**A kernel change** is a change, between the package database before and after
the run, in any package that ships a file matching `/boot/vmlinuz*`. This
covers `kernel-generic`, the `kernel-huge` of 16.0 and self-built kernels
without a list of package names.

**After a kernel change** the tool checks that:

- `grub.cfg` is newer than the installation of the new kernel package and names
  the new kernel version;
- `/lib/modules/<version>` exists;
- the initrd for that version exists.

If every point holds, nothing is run: the kernel package already ran
`update-grub` (facts 38 to 40). If one fails, the tool offers to run
`update-grub`, with confirmation, and checks again. If the check still fails,
or `update-grub` fails, the step is marked failed and the summary says plainly
not to restart the machine, what is missing, and the commands to fix it by
hand. The check runs even when an earlier step failed.

**A check that is owed is done again.** When the previous run did not finish
(it may have installed a kernel and stopped before the check), or its kernel
check failed or was declined, the next run checks every installed kernel with
the same points, offers `update-grub` in the same way, and a failure counts as
after a kernel change: the run fails at step `kernel` and the summary says not
to restart. A restart is then counted only when a kernel changed in that run
or the running kernel is not an installed one. (Added in the final review of
the milestone, 2026-11-14.)

## Surviving a closed terminal (D15)

The run is started inside a tmux session owned by the invoking user, and the
terminal only attaches to it. tmux is stock (3.8 on the test machine).

- Closing the terminal window detaches it. The run goes on; when it reaches a
  slackpkg prompt, such as the `.new` prompt, it waits there.
- `slack-update attach` attaches to the running session again, from any
  terminal or from a plain console.
- The tmux server does not depend on X or on the desktop session: a process
  left behind by a logout is moved under `init` and keeps running (fact 67).
  This matters most when the upgrade replaces the desktop it runs in.
- From a plain console with no X the run works the same way.

Ignoring the hang-up signal was rejected: after the window closes, slackpkg's
dialogs have no terminal, and the next prompt fails with "DIALOG ERROR" and
exit 1 (fact 17), leaving the upgrade half done. `screen` would work like tmux;
tmux was chosen because it is easier to drive from a script, which the tray of
Milestone 4 needs.

Known exposure, documented and accepted: any process running as the user can
type into a tmux session of that user, including the part that runs as root.
The same is true today of the user's own terminal when `su` is typed in it.

A `dialog` checklist works inside a detached tmux session (fact 71). slackpkg's
own dialogs in tmux, with a real terminal attached, detached and attached
again, are checked in a separate root before the cycle is built on them.

## Release and `clean-system` default (D16)

The release files of -current disagree with each other (fact 72), so only
these fields are read.

**Installed release**, from `/etc/os-release`:

- `VERSION_CODENAME=current`: the release is `current`;
- `VERSION_CODENAME=stable`: the release is the value of `VERSION_ID`, such as
  `16.0`;
- anything else, including a missing file or field: the release is unknown and
  the run is blocked.

**Mirror release**: read from the one mirror line in
`/etc/slackpkg/mirrors` by slackpkg's own rule (fact 61):
`slackware64-current/` gives `current`, `slackware64-16.0/` gives `16.0`.

The run is blocked when the two differ, and the message says what the user can
do: change the mirror, or run that upgrade by hand with slackpkg.

When the two agree but differ from the releases stored by the last completed
run, for example after the user changed the mirror on purpose, the tool warns,
shows the old and the new releases, and asks for confirmation. Only a run that
ends completed or completed with warnings stores the releases, and it reads
them at the end of the run, so a change made by an `aaa_base` upgrade during
the run is seen by the next run. (Amended on 2026-11-14 after the builder
check: the first version blocked on any change and had no way past it.)

Whether a 16.0 release has `VERSION_CODENAME=stable` is not verified; 15.0
had it. It is checked by the 16.0 test before publication.

**`clean-system` is on by default.** `--no-clean-system` skips the step. The
guard lets it run only when every candidate is former stock, and slackpkg still
shows its list and asks. On -current, packages are dropped often, and leaving
their old libraries in place can hide a breakage until much later.

## Step results (D18)

slackpkg's exit code proves little. `slackpkg update` exits 0 after a download
error, a failed GPG check or a declined prompt (fact 73), and the package steps
exit 0 both after their work and after a refusal (facts 15 and 17). So each
step is confirmed by a separate check.

| Step | Done | Nothing to do | Declined by the user | Failed |
| --- | --- | --- | --- | --- |
| `update` | Afterwards, `slackpkg check-updates` prints exactly the line of fact 1: the local copy matches the mirror. | - | Counted as failed: the lists are not up to date. | Anything else. |
| `install-new`, `upgrade-all`, `clean-system` | Exit 0 and the package database changed. | Exit 20. | Exit 0 and the package database did not change. | Exit 1 not caused by Cancel (below), or any other code. |

**Cancel or Esc in slackpkg's dialog** prints "DIALOG ERROR" and exits 1
(fact 17). When the output has that line, has no block of errors from
slackpkg's `error.log`, and the package database did not change, the run ends
as cancelled at that step, not failed. With tmux the terminal is never lost
(D15), so that line comes from the user's Cancel. To skip one step and go on,
the user confirms the dialog with nothing selected; the summary and the README
say so. (Amended on 2026-11-14 after the builder check.)

**Exit 50 from `upgrade-all`**: slackpkg upgraded itself. The pre-flight checks
run again, because a new slackpkg may bring a `slackpkg.conf.new`, and
`upgrade-all` runs once more. A second exit 50 is a failure.

**Effect on the rest of the run:**

- After a failed step, no further slackpkg step runs. The kernel and
  bootloader check and the breakage check after the upgrade still run.
- After a declined step the run goes on with the next step. Declining
  `upgrade-all` does not skip `clean-system`: removing dropped packages does not
  depend on the upgrade.
- Ctrl+C: slackpkg traps it and may exit 0, so the tool traps it too and
  records the run as cancelled at the current step.
- A step whose output contains "Another instance of slackpkg is running" has
  failed, whatever its exit code; it is never counted as declined (D27).

**Result of the run**, shown in the summary:

- completed;
- completed with warnings: `clean-system` skipped by its guard, `.new` files
  left, or a restart needed;
- failed at step X;
- cancelled at step X.

## slackpkg+ (D19)

slackpkg sources every `*.sh` file in `/usr/libexec/slackpkg/functions.d/`
(fact 74). slackpkg+ works by adding `slackpkgplus.sh` there, and so would any
local plug-in. The variant is therefore read from that directory, not from a
package name:

- only the files that the installed `slackpkg` package ships: `plain`;
- `slackpkgplus.sh` present: `slackpkg+`;
- any other file: unknown.

With `slackpkg+` or an unknown variant the configuration matches no row of the
support table, so the root cycle is blocked, and the message names the file
found. The unprivileged check of Milestone 2 is not changed: it already treats
any output it does not recognise as a failed check. Supporting slackpkg+ is a
later row of the support matrix, not part of this milestone.
*(Milestone 9, 2026-11-29: the refusal says what slackpkg+ means for `upgrade`, see
`milestone-9a-stock-rule.md`)*

## Former stock (D26)

The `clean-system` guard allows only former stock candidates. An installed
package is former stock only when all three hold:

1. it has no tag: its build field is digits only;
2. its name is not in the stock list `/var/lib/slackpkg/pkglist`;
3. `/var/lib/slackpkg/ChangeLog.txt` has a line of the form
   `<series>/<name>-<version>-<arch>-<build>.t?z:  Removed.` that matches the
   installed package exactly: name, version, architecture and build.

Comment lines such as "Removed: libavcodec.so..." do not count. The local
ChangeLog starts at the 15.0 release, so a package dropped before that has no
record.

**When the record is missing** the package is third-party. The guard skips
`clean-system`, names the package, and says what the user can do: add a line to
`/etc/slackpkg/blacklist` if the package is theirs (the tool shows the line),
or remove it with `removepkg` if they know it is an old stock package. The tool
never treats it as former stock without the record.

Accepted risk, documented: the ChangeLog has no signature of its own, so a
false mirror could add "Removed." lines to let the guard pass a third-party
package. slackpkg would still have to propose it and the user to confirm it,
and a false mirror can already serve altered packages.

## The check and the root cycle (D27)

Two problems this solves. After a run, the user's `status` still says
"updates available" until the next timed check (seen after upgrade 3). And a
`check-updates` started by `watch` at the moment a step starts holds slackpkg's
lock, so the step does nothing and exits 0 (fact 10), which D18 would read as
declined.

**The tool's own lock** is `/var/lib/slack-update/run.lock`, owned by root and
readable by everyone. The root phase holds it with `flock` for the whole run.
It is system-wide because every user of the machine has a `watch`.

- `check` and `watch` try to take it without waiting. When it is held they run
  no check and record no failure; they try again at the next wake.
- The front end tests the same lock before asking for the password, so the user
  is not asked for a password only to be told that a run is in progress.

**Who writes what:**

- The root phase writes `/var/lib/slack-update/run-state`: `key=value` lines
  with a format number, written to a temporary file and renamed, never sourced,
  like `status`. It holds the state (in progress, completed, completed with
  warnings, failed, cancelled), the step, the start and end times, the installed
  and mirror releases (D16), the path of the run journal, and whether new
  ChangeLog entries are still to be installed. Root writes it so
  that no user can forge it. A state "in progress" while nobody holds the lock
  means the run stopped at that step: the "previous run did not finish" warning
  of D13.
- Run journals go to `/var/log/slack-update/`, readable by everyone. The last 50
  are kept.
- The invoking user remains the only writer of `~/.local/state/slack-update/`.
  The root phase never writes in a user's home.

**After a run**, the last phase, as the invoking user, runs
`slack-update check`, so `status` is current at once. The `watch` of any other
user sees an end time in `run-state` newer than its own last check and runs a
check at its next wake.

## Command line

```
slack-update upgrade [--sudo] [--no-clean-system]
slack-update attach
```

`upgrade` starts a run. If the terminal is not already inside a tmux session of
this tool, it creates one and attaches to it (D15). `attach` attaches to the
running session; with no run in progress it says so and exits 3.

Exit codes of `upgrade`, in line with the other commands:

| Code | Meaning |
| --- | --- |
| 0 | Completed |
| 1 | Completed with warnings |
| 2 | Failed or cancelled at a step |
| 3 | Refused before anything ran: a block of the pre-flight, the gate, or a run already in progress |
| 4 | The terminal was detached and the run goes on in its tmux session (chosen by the author on 2026-11-14; it was 0 before, which a caller could not tell from "Completed") |
| 64 | Wrong command line |

## Flow of a run

1. **Front end, as the user.** Refuse if run as root (D13). Test the run lock
   (D27). Run every pre-flight check that needs no root, so that a block is
   reported before the password is asked for. Ask about warnings. Run
   `slack-update broken --tsv` and keep its result. Findings that already
   exist are shown as information. If the check cannot finish (exit 2) the
   tool warns that the difference after the upgrade cannot be computed, and
   asks whether to continue. (The builder's call, recorded here.)
2. **Root phase**, started once with `su` or `sudo` (D12) by absolute path,
   inside the tmux session. Take the run lock. Run the whole pre-flight again:
   the root phase trusts nothing the front end found. Warnings the user already
   confirmed in step 1 are passed by code (`--accepted=`) and not asked
   again; any other warning found here is asked. (The builder's call, recorded
   here.) Write `run-state`
   ("in progress"). Create the run directory and copy into it the package list
   and `/etc/slackpkg/{blacklist,mirrors,slackpkg.conf}`.
3. `update`, confirmed by `check-updates` (D18). Show the new ChangeLog
   entries: the lines above the old first line of the copy taken before (in
   `less`, whose prompt names Space, `b` and `q`; only `q` leaves it, so that
   a key too many cannot reach the question, fact 109). New entries set
   `upgrade_pending` in `run-state`, until `upgrade-all` ends as done or with
   nothing to do. Ask whether to continue, with no default: anything but y or
   n asks again; "n" ends the run as cancelled before any package changed.
4. `install-new`, then `upgrade-all` (with the exit 50 rule), each judged by
   D18. After `upgrade-all`, compare the slackpkg configuration files with the
   copies and report every blacklist line that is gone.
5. `clean-system` unless `--no-clean-system`: list the candidates without
   acting (fact 18b), run the step only if every candidate is former stock
   (D26), otherwise skip it and say why.
6. Kernel and bootloader check (D14), also when a step before failed.
7. Write `run-state` with the result, write the journal, release the lock, and
   return to the front end.
8. **Front end, as the user.** Run `slack-update broken --tsv` again and report
   only the findings that are new since step 1. A new finding makes the run
   "completed with warnings" and the exit code at least 1. `run-state` keeps
   the root phase's result only; the breakage result stays in the user's
   `broken-last`, where the tray can read it. (The builder's call, recorded
   here.) Run `slack-update check`
   (D27). Print the summary: each step done, nothing to do, declined, skipped
   (with the reason) or failed; leftover `.new` files; a restart needed; the
   next action; the path of the run journal.

## Files

| Path | Owner | Content |
| --- | --- | --- |
| `/usr/bin/slack-update` | root | The command, as today. |
| `/usr/libexec/slack-update/slack-update-root` | root | The root phase. |
| `/var/lib/slack-update/run.lock` | root, 0644 | The run lock (D27). |
| `/var/lib/slack-update/run-state` | root, 0644 | The state of the last run (D27). |
| `/var/log/slack-update/run-<date>/` | root, 0755 | One directory per run: `journal` (step, command, exit code, duration, packages changed), `packages-before`, and the copies of the slackpkg configuration files. The last 50 are kept. |

The support table of the gate is part of the root phase, not a separate file,
so it cannot be changed without replacing the program.

## Test seam

- Every external command the cycle runs (`slackpkg`, `su`, `sudo`, `tmux`,
  `flock`, `update-grub`, `df`, `uname`) is resolved through one table, and
  every system path (`/etc`, `/var/lib/pkgtools`, `/var/lib/slackpkg`,
  `/var/lib/slack-update`, `/var/log/slack-update`, `/boot`, `/lib/modules`)
  is prefixed by one root variable.
- The table and the root variable can be overridden only in test mode. Test
  mode is ignored, and the run is refused, when the effective user is root and
  the request came from the environment. So a test cannot point a real root
  run at a fake `slackpkg`, and a stray variable in root's environment cannot
  either.
- `make check` runs the cycle as a normal user, with the fake `slackpkg` of
  Milestone 2 extended to `update`, `install-new`, `upgrade-all` and
  `clean-system`, and with a fake package database in a test directory. No
  test in `make check` needs root.
- A second target, `make check-root`, runs the real slackpkg against the
  fixture mirror of `prototype/make-slackpkg-fixture.sh` in a separate root.
  It needs root, because `installpkg` does, and is run by the author by hand.
  It does not use the installed root phase. It builds a test copy of the root
  phase whose test root and command table are fixed when the copy is built,
  in a directory that `make check-root` creates as root, together with the
  separate root and the fixture. Every file that copy reads is then owned by
  root. `update-grub` is faked in that table, because the real one always
  writes `/boot/grub/grub.cfg` (fact 41). The test copy is never installed.
  (The builder's call, recorded here.)

## Tests

In `make check`, with fakes:

- each block of D13 blocks, each warning asks, and the run-as-root check comes
  first;
- the gate refuses each unknown value: release, mirror release, bootloader,
  slackpkg variant;
- the run lock: a second run is refused with exit 3 before any password;
  `check` and `watch` skip while it is held and check after a newer end time;
- every row of the D18 table, exit 50 once and twice, "Another instance",
  Ctrl+C;
- the `clean-system` guard: a tagged candidate, an untagged candidate with no
  ChangeLog record, a record with another build number, and a former stock
  candidate;
- a lost blacklist line is reported;
- the kernel rule: a change in a package shipping `/boot/vmlinuz*` is a kernel
  change, one in `kernel-headers` is not; each point of the GRUB check failing
  alone;
- `run-state` and the journal after each kind of end; "in progress" with no
  lock held gives the warning of D13;
- the breakage difference: a finding present before is not reported as new;
- the root phase refuses test mode from the environment when run as root.

In `make check-root`, in a separate root with the real slackpkg: a whole
cycle with a new package, an upgrade, a `.new` file, a fake kernel package, a
slackpkg self-upgrade (exit 50), a tagged package and a former stock package.

## Exit criteria

Each item is recorded in `docs/verified-facts.md` or in a run journal.

**Guards, shown refusing:**

1. Run as root: refused with exit 3 before anything else.
2. Gate: in a separate root, each of an unknown release, a mirror of another
   release, a lilo configuration and a `slackpkg+` file was refused, by the
   front end and by the root phase started directly.
3. Run lock: a second `upgrade` during a run was refused without asking for a
   password; `watch` ran no check while the run held the lock and checked
   after it ended.
4. `clean-system` guard, on the test machine with a snapshot taken: with a
   dummy package carrying an untested tag installed, the step was skipped and
   the package and the blacklist line were named; with a dummy untagged
   package matching a `Removed.` record as the only candidate, the step ran.
5. Lost blacklist line: in a separate root, a `.new` blacklist without one line
   was accepted at the prompt and the line was reported.
6. Kernel: in a separate root, a fake kernel package with a stale `grub.cfg`
   made the tool offer `update-grub`; with a current `grub.cfg` it offered
   nothing.
7. Closed terminal: during a real run the terminal window was closed; the run
   went on, `attach` from another terminal showed it waiting at a prompt, and
   it ended in the expected state. The same run from a plain console worked.
8. Interrupted run: a run whose root phase was killed left `run-state` "in
   progress"; the next run warned with the step.
9. Test mode: the root phase run as root with test variables in its
   environment refused to run.

**Real runs:** ten runs on the test machine, each recorded in its run journal
and each ending in the expected state. Together they include a kernel upgrade
(which also checks whether the kernel package ran `update-grub` by itself), a
`.new` prompt, a failed step and a cancelled run. A slackpkg self-upgrade is
included if one is published during the milestone; otherwise exit 50 is shown
by `make check-root`. Right after each run, `status` showed the state of a
check made at the end of the run.

**Other points carried into this milestone:**

- `su` with the root password typed by the author, and `--sudo` with the
  author's password, each started one root phase (the first item of "Not yet
  verified").
- After the ten runs, no file owned by root was found in the author's home.
- The system-wide autostart entry of `make install`, turned off in Cinnamon's
  startup applications settings, started no `watch` at the next login (carried
  from Milestone 2), with a snapshot taken.
- Replacing the installed program during a run did not change the run.

## Documentation

- `README.md`: the two commands, the options, what the tool runs as root and
  every confirmation it asks for, the exit codes, the files, and what the
  summary means.
- `BUILD.md`: `make check-root`, the libexec directory and the new install
  variables.

## Left to the builder

- The tmux session name, and how `upgrade` notices that it is already inside
  it.
- The exact wording of the messages and of the summary.
- How the script is protected against being replaced while it runs (for
  example by reading the whole program into functions before running
  `main`).
- The format of the journal, as long as it is plain text, readable by every
  user and never sourced.
- Which pre-flight checks the front end can run without root; every one of
  them also runs in the root phase.

## Left out of this milestone

- `/boot/make-kernel-backup` (from `pkgtools`) saves the current kernel and its
  modules as a package named `kernel-backup-...`, which would give GRUB a
  fallback kernel. That package has no tag and is not in the stock list, so
  `clean-system` would offer to remove it and the guard would skip
  `clean-system` on every run. It is an idea for later, not part of this
  milestone.
