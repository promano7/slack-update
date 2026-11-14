# Milestone 3 - slackpkg cycle in a terminal

This document is the design of Milestone 3 of the [roadmap](../../ROADMAP.md):
running `slackpkg update`, `install-new`, `upgrade-all` and `clean-system` in
order, in a terminal, with guards. It is written while decisions D12 to D16,
D18, D19, D26 and D27 are settled, and is completed before the first task that
builds on them. Where it and the roadmap differ, the roadmap is right.

Status: D12 and D13 are settled. The other decisions are open.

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
