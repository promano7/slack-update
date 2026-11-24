# Milestone 5 - Flatpak updates

This document is the design of Milestone 5 of the
[roadmap](../../ROADMAP.md): Flatpak joins the update check, and the cycle
updates the system installation and the invoking user's installation after the
slackpkg steps. It records decision D20, settled on 2026-11-21. Where it and
the roadmap differ, the roadmap is right.

## Intent

A Slackware user who has Flatpak applications sees one state for the whole
machine and updates everything with one run. A pending Flatpak update must not
leave the icon green, and an update must never give an application new
permissions without the user seeing them. Flatpak is optional: on a machine
without it, slack-update behaves as it does today.

## Goals

- `check`, `status`, `watch` and the tray count pending Flatpak updates, for
  the system installation and the invoking user's installation.
- Applications, runtimes and extensions all count as updates (D20), including
  the `.Locale` and `.Debug` extensions that Flatpak hides without `--all`.
- `slack-update upgrade` updates the system installation as root, as the last
  step of the root phase (D20).
- The same run then updates the invoking user's installation as that user.
- Flatpak's own confirmation is kept: the user sees the list of changes and any
  new permissions, and answers once per installation.
- The result of both steps is in the summary and in a journal.

## Non-goals

- Installations of other users. Each user's installation is updated by a run
  started by that user; root never acts inside another user's home.
- Extra system installations declared in `/etc/flatpak/installations.d/`. Only
  the default system installation (`--system`) is handled.
- Installing or removing anything: no `flatpak uninstall --unused`, no remote
  changes, no repair.
- `pkexec` or the Flatpak system helper as the way to update the system
  installation.
- A setting to turn Flatpak off. No configuration file is added.
- Upgrading the `flatpak` package itself. Here it is an SBo package
  (`flatpak-1.16.0-x86_64-2_SBo`), which belongs to Milestone 6.

## Anti-goals

The design has failed, even if it works, if any of these happens:

- The state is `no-new-updates` while a Flatpak query failed or Flatpak has
  pending updates.
- An application receives new permissions without the prompt being shown.
- A file owned by root is left in the user's home.
- A failed Flatpak step turns a completed slackpkg upgrade into a failed run, or
  hides the kernel and bootloader result.
- Flatpak runs after a failed or cancelled slackpkg step.
- `make check` or `make check-root` touches the real Flatpak installations.
- A machine without Flatpak sees any new warning, question or failure.

## D20 - decisions and approaches

**System installation: as root.** Considered:

- *Root phase (chosen).* Uses the password the run already asks for once (D12)
  and behaves the same from the tray, a console or SSH. The cost is that
  download and deployment run as root; the `flathub` remote verifies signatures
  (`gpg-verify=true`, `gpg-verify-summary=true`).
- *Polkit, through the Flatpak system helper.* The download runs as the user,
  and no password is needed in an active local session (`app-update` and
  `runtime-update` are `yes` for an active session). Any other session gets
  `auth_admin`, and the only admin identity on this system is `root`, so a run
  in a detached tmux session could wait for a root password or fail. It would
  also add a second way of obtaining privileges, which D12 and D17 kept out.

**Runtimes count.** On the test machine on 2026-11-21 all three pending updates
were runtimes or extensions (`GL.default` on branches `25.08` and
`25.08-extra`, and `codecs-extra`), and no application. Counting applications
only would have shown "no new updates" there.

**Flatpak asks.** `-y` and `--noninteractive` are not used. The manual says
`-y` answers yes to all questions, which would accept new permissions unseen.
At Flatpak's `[Y/n]` question Enter accepts (fact 113), so a user who presses
Enter accepts the update.

A step is silent during its query, for up to 120 seconds, and a key typed then
would stay queued and answer the question. So each step discards pending
terminal input immediately before it starts `script` (`cycle_flush_input`, only
when standard input is a terminal). A key typed between Flatpak's start and its
question can still answer it: that cannot be closed while Flatpak keeps its own
question (R6).

## What was measured (2026-11-21, Flatpak 1.16.0)

All without root, and without changing an installation.

| Command | Situation | Result |
| --- | --- | --- |
| `flatpak remote-ls --updates --system --columns=ref` | network, 3 pending | exit 0, one `runtime/...` ref per line, no header when piped |
| same, `--user` | no user remote or ref | exit 0, no output |
| same, `--system` | no network (`unshare -c -n`) | exit 1, `error: Unable to load summary from remote flathub` |
| same, `--user` | no network, no user remote | exit 0, no output |
| same, `--system --cached` | no network | exit 0, the stale list |
| `flatpak update --user` | nothing installed | exit 0, `Nothing to do.` |
| `flatpak list --system --columns=ref,active` | | one ref and its active commit per line; 7 refs |
| same, with `--all` | | 8 refs: adds `org.kde.Platform.Locale` |
| `flatpak remote-ls --updates --system --all --columns=ref,commit` | network | the same 3 refs; no `.Locale` update is pending now |
| `flatpak info -c` and `flatpak remote-info -c` on the 3 refs | network | installed and remote commits differ on all 3, so they are real updates |
| `flatpak mask --system`, `flatpak pin --system` | | exit 0, nothing masked or pinned |

So the exit code separates a failed query from an answered one, `--cached`
must not be used, and `--all` is needed to see every installed ref. These are
fact 112 of `docs/verified-facts.md`.

## The update check

### Query

After slackpkg's classification and `update_pending_apply`, `check` runs, when
`/usr/bin/flatpak` is executable:

```
LC_ALL=C timeout -k 10 120 flatpak remote-ls --updates --system --all --columns=ref
LC_ALL=C timeout -k 10 120 flatpak remote-ls --updates --user --all --columns=ref
```

Standard output and standard error are read apart, so a warning is never taken
for a ref. Each installation has one of these answers:

- `none`: exit 0 and no line on standard output;
- `available`: exit 0 and every line matches `^(app|runtime)/[^/]+/[^/]+/[^/]+$`;
- `failed`: any other exit, a timeout, or a line that does not match.

The two answers combine into one value for Flatpak: `failed` if either failed,
else `available` if either has updates, else `none`. It is `absent` when the
program is not there.

A ref the user holds back with `flatpak mask` does not count. `remote-ls
--updates` lists masked refs (fact 113), so the query always removes the ones
that match `flatpak mask --system` or `--user`; a failed `flatpak mask` makes
the answer `failed`.

### One state for the machine

| slackpkg | Flatpak | `state` | `reason` | `partial` |
| --- | --- | --- | --- | --- |
| updates (or `upgrade_pending`) | any | `updates-available` | | `flatpak-failed` or `flatpak-timeout` if Flatpak failed |
| no updates | `available` | `updates-available` | | |
| no updates | `none`, `absent` | `no-new-updates` | | |
| no updates | `failed` | `check-failed` | `flatpak-failed` or `flatpak-timeout` | |
| failed | any | `check-failed` | slackpkg's reason | |

A slackpkg failure always wins. With a failing mirror the run cannot reach the
Flatpak steps, so showing "updates available" would offer an update that fails
every time, and would reset the failure counters so that the "check failing"
notification never came. The `flatpak` key still records what Flatpak answered,
and `status` shows it.

`partial` names a Flatpak query that failed while slackpkg has updates. The run
can act on those, so the check counts as successful for the failure counters.
`status` prints the reason in words.

### Status file

The format stays 1. Readers already ignore keys they do not know. New keys, all
always written:

- `flatpak`: `absent`, `none`, `available` or `failed`;
- `flatpak_refs`: the number of pending refs of both installations;
- `partial`: empty, `flatpak-failed` or `flatpak-timeout`;
- `slackpkg_updates`: `0` or `1`, whether slackpkg's side has updates (or an
  `upgrade_pending`). Without it, "Flatpak only" and "both" cannot be told
  apart, and `status` would claim ChangeLog entries that do not exist. Under
  `updates-available`, `status` prints its ChangeLog line only when it is `1`.

`flatpak-failed` and `flatpak-timeout` are added to the known reasons in both
readers, `update_status_read` and `su_status_read`. A file without the new keys
stays valid and reads as `flatpak=absent`, `flatpak_refs=0`, `partial=`, and
`slackpkg_updates=1` when the state is `updates-available`, else `0`. Any other
value of a new key makes the file damaged.

### What the user sees

- `status` adds a line such as `Flatpak: 3 updates pending`, or says that the
  Flatpak query failed.
- Notification summary and body by source: "Slackware updates available"
  (today's text) when only slackpkg has updates; "Flatpak updates available" /
  "N Flatpak updates are pending." when only Flatpak has; "Slackware and Flatpak
  updates available" when both have.
- The notification rule does not change. In particular, a Flatpak update that
  appears while `notified=updates-available` sends no second notification.
- The tray keeps its five states and its icons.

### Timing

A check can now take up to three time limits plus their kill delays (390
seconds). `watch` waits for one wake (300 seconds) plus one check, so
`UPD_WATCH_LOCK_WAIT` goes from 450 to 720 seconds.

## The run

```
Phase 1 (user)  breakage check before
Phase 2 (root)  update, install-new, upgrade-all, clean-system, kernel,
                flatpak-system
Phase 3 (user)  flatpak-user, breakage check after, update check, summary
```

### Step `flatpak-system`

It runs in the root phase after `root_step_kernel`, with the phase's clean
environment (`HOME=/root`, `LC_ALL=C`), under `script` as slackpkg does, with
descriptor 7 closed and its log in `flatpak-system.log` of the run directory.

1. **Skip** when the run stopped (`RUN_STOP` set), when the kernel result is
   `failed` or `declined`, when `/usr/bin/flatpak` is missing, or when the phase
   runs on a separate root (`CY_ROOT` set) without a fake Flatpak.
2. Query the pending refs. A failed query is `failed`. No pending ref is
   `nothing`, and no prompt is shown.
3. Save `flatpak list --system --all --columns=ref,active`.
4. Run `flatpak update --system`, attached to the terminal.
5. Save the list again and judge.

### Step `flatpak-user`

It runs in phase 3, as the invoking user, before the breakage check, under
`script`, with its log in `flatpak-user.log` of the user's state directory. It
follows the same five steps with `--user`, and runs only when `run-state` says
`completed` or `completed-with-warnings`. When the root phase did not record
such an end, it is `skipped`. It is also `skipped`, with a reason naming the
system step, when `flatpak-system` was `cancelled`: the user asked to stop.

### Results

| Result | When | Effect on the run |
| --- | --- | --- |
| `done` | exit 0 and at least one active commit changed | none |
| `nothing` | no pending ref | none |
| `declined` | a non-zero exit with no commit changed, where the log holds `Proceed with these changes to the SCOPE installation?` and the text after the last such question holds neither `Updating` nor `error` (any case) | none; the updates stay pending |
| `unchanged` | exit 0, no commit changed, and not recognised as `declined` | none; the summary names the refs still pending |
| `skipped` | a skip condition above | none |
| `failed` | a non-zero exit that is not a recognised no, also when some refs changed before the failure | `completed-with-warnings` |
| `cancelled` | stopped by a signal, during the step or just before it | `completed-with-warnings` (exit 1), with `last_release_*` recorded; after a cancelled `flatpak-system`, `flatpak-user` is `skipped` |

A failed or cancelled Flatpak step does **not** go through `root_stop`:
`root_step_end` stops the run on `failed` and `cancelled`, so the step needs a
path that records the result and adds to `RUN_WARNINGS` instead. Every slackpkg
step and the kernel check are over by then, so a signal here must not report
them as a cancelled run, nor leave `last_release_*` unrecorded, which could
raise a false `release-changed` question on the next run (R7).

A ref that `remote-ls --updates` keeps listing and `flatpak update` does not
change ends as `unchanged`, with no warning and no exit 1 on every run. The
icon stays on "updates available", because Flatpak still says so: the tool does
not overrule it.

The `flatpak` binary may be broken by the slackpkg upgrade of the same run,
since it is a third-party package linked against system libraries. That ends as
`failed` with a warning, and the breakage check after it names the cause.

### Records

- `run-state` gains `result_flatpak_system` and `reason_flatpak_system`.
  Format 1 allows new keys, and `root_run_begin` clears them with the others.
- The root journal gets one `flatpak-system` line in its current seven fields.
- The user cannot write the root journal, and `run-state` holds the root phase
  only. `flatpak-user` writes the same seven fields, plus the run directory's
  name, to `flatpak-journal` in the user's state directory (mode 600), keeping
  the last 200 lines.
- The summary lists both steps after `kernel`, and "Next" gains a line when
  either failed, and another when a step left updates pending (`declined`,
  `cancelled` or `unchanged`, or `flatpak-user` skipped after a cancelled
  system step), so that it never says "nothing" while they remain. A failed
  user step makes the result at least `completed-with-warnings` (exit 1), as a
  breakage warning does.
- The tray shows "Update in progress" for the whole run in the tmux session,
  not only during the root phase. This replaces the first design, where the
  tray left that state when the root phase ended and showed the last check's
  state during `flatpak-user`; real run 18 showed the amber icon for a minute
  while the user installation was updated (fact 120). See "The user phase in
  the tray" below.

## The user phase in the tray

Settled with the author on 2026-11-24.

**Intent.** The icon stays blue from the click on "Update" until the summary
is printed, so that it never looks as if the run were over while
`flatpak-user`, the breakage checks or the last update check still run.

**Design.**

- `upgrade --in-session` holds an exclusive `flock` on `upgrade.lock` in the
  user's state directory for the whole run, from before the breakage check
  before the upgrade until `upgrade-exit` is written.
- The tray shows "Update in progress" when the root phase is in progress (the
  rule of Milestone 4), or when `upgrade.lock` in the user's state directory
  is held and `upgrade-exit` does not exist there. `upgrade` already removes
  `upgrade-exit` before it starts the session and writes it at the end of the
  run, so the state ends with that write, before "Press Enter to close", and
  a process that keeps the lock open after the run cannot keep the icon blue.
- The tray watches `upgrade-exit` in the state directory, as it watches
  `status`. A run that is killed releases the lock without an event; the
  timed read of the tray then corrects the icon.
- In this state "Update" attaches to the open session, as during the root
  phase.
- `attach` with no session, and `upgrade` before it starts a new session,
  remove `upgrade.lock`. The session exists from before the lock is taken
  until after it is released, so a lock with no session is stale: a process
  that a killed run left with the lock open would otherwise keep the icon
  blue, and "Show the running update" would lead nowhere.
- Only the user who started the run sees the user phase as "Update in
  progress"; another user's tray sees the root phase only, as before.

**Approaches.** The lock with `upgrade-exit` was chosen. A user copy of
`run-state` with its own format would say the same with more code. Asking tmux
whether the session exists gives the tray no event, and the session stays
open while it waits for Enter after the summary.

**Non-goals.** `watch` still runs its timed check during the user phase; the
icon stays blue whatever that check writes.

**Tests.** `make check`: the tray's state reader with the lock held or free and
`upgrade-exit` present or missing; `upgrade` holds the lock from the breakage
check before the upgrade until `upgrade-exit` is written.

## Overrides for tests

`SLACK_UPDATE_FLATPAK` replaces `/usr/bin/flatpak`, under the same rule as the
other `SLACK_UPDATE_` variables: `upgrade` refuses them outside test mode, and
the root phase never takes a path a normal user can write.

## Tests

`make check`, with a new `tests/fake-flatpak.sh` and no real Flatpak:

- every row of the table of states, and each answer of a query (exit code,
  timeout, malformed line, warning on standard error);
- a status file of the previous version still reads as valid;
- the tray reader accepts the new keys and reasons;
- every result of both steps, each skip condition, and the end state and exit
  code they produce;
- a failed Flatpak step leaves the slackpkg results and the kernel result as
  they were;
- no Flatpak installed: same output and same exit codes as before.

`make check-root`: the separate-root run never calls the real `flatpak`.

## Measured before the code

What the update prompt looks like, how it is answered, and what `remote-ls`
lists were measured with a private installation (`FLATPAK_USER_DIR` and a local
fixture repository); see fact 113 of `docs/verified-facts.md`.

Seen only on the real machine, in the first real run:

1. `flatpak update --system` as root in the phase's clean environment, inside
   `script` and tmux.
2. That the pending list is empty after the update. The design does not depend
   on it: a ref that stays listed ends as `unchanged`.

## Exit criteria

From the roadmap: five runs with real Flatpak updates, with system and user
installations both updated and no file owned by root left in the user's home
(`find ~ -xdev -user root -newermt START` prints nothing, where START is the
start of the run: `-xdev` keeps `find` out of the pCloud mount, and the
author's home already holds older root-owned files, fact 115).

Met on 2026-11-24 by real runs 14 and 16 to 19 (facts 115 and 118 to 121).

The test machine has no user installation today, so the author installs one
application with `--user` before these runs. The real runs follow the procedure
in `BUILD.md`, "Tests that need root", with a snapshot and a fresh bundle.

## Documentation

- `ROADMAP.md`: D20 in the decision log, the task "each user installation"
  worded as the invoking user's, boxes and status.
- `README.md`: the check, the states, the run, and the limits above.
- `docs/verified-facts.md`: the measurements and each real run.
- The support matrix: Milestone 5 on the rows where it was tested.

## Left to the builder

- How the code is split into functions, and whether the query code is shared
  between `check` and the two steps.
- The exact wording of messages, status lines and the "Next" entry.
- The layout of the fake Flatpak and of the local fixture repository.
