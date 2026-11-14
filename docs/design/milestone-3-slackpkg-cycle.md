# Milestone 3 - slackpkg cycle in a terminal

This document is the design of Milestone 3 of the [roadmap](../../ROADMAP.md):
running `slackpkg update`, `install-new`, `upgrade-all` and `clean-system` in
order, in a terminal, with guards. It is written while decisions D12 to D16,
D18, D19, D26 and D27 are settled, and is completed before the first task that
builds on them. Where it and the roadmap differ, the roadmap is right.

Status: every decision of this milestone (D12 to D16, D18, D19, D26, D27) is
settled. The goals, the exit criteria and the tests are written next.

## Intent

The user runs the whole stock update cycle with one command, from a terminal in
the desktop or from a plain console. slackpkg keeps its own dialogs. The tool
adds what slackpkg does not do: checks before it starts, a guard on
`clean-system`, a kernel and bootloader check, the breakage check before and
after, and a summary of what happened. A result the tool does not positively
recognise is a failure.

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
| The release of the mirror differs from the installed release, or has changed since the last run | block | A roadmap task of this milestone; how the release is read is D16. |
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

The run is blocked when the two differ. The release of each run is stored,
and a run whose installed or mirror release differs from the stored one is
blocked too.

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
| `install-new`, `upgrade-all`, `clean-system` | Exit 0 and the package database changed. | Exit 20. | Exit 0 and the package database did not change. | Exit 1, or any other code. |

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
  and mirror releases (D16) and the path of the run journal. Root writes it so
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

## Left out of this milestone

- `/boot/make-kernel-backup` (from `pkgtools`) saves the current kernel and its
  modules as a package named `kernel-backup-...`, which would give GRUB a
  fallback kernel. That package has no tag and is not in the stock list, so
  `clean-system` would offer to remove it and the guard would skip
  `clean-system` on every run. It is an idea for later, not part of this
  milestone.
