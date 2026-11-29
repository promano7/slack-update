# Milestone 2 - update check and notification

This document is the design of Milestone 2 of the [roadmap](../../ROADMAP.md):
the commands `slack-update check`, `slack-update status` and
`slack-update watch`. It records decision D8 (interval, start delay, retries,
notifications and the timer) and the rest of D9 (the status file and the log).
Where it and the roadmap differ, the roadmap is right.

## Intent

Without root, the user learns once that new Slackware updates exist, and can
ask at any time what the last check found. A check that could not finish is
never shown as "no updates". The tray icon of Milestone 4 will only read what
these commands write.

## Goals

- `slack-update check`: run `slackpkg check-updates`, classify the result into
  one state, store it, and send a desktop notification when the rule below says
  so.
- `slack-update status`: print the stored state, and exit with a code for it.
- `slack-update watch`: a loop, started at login by an XDG autostart entry, that
  runs the check when it is due.
- A versioned status file that the tray program can parse without running any
  shell code.
- Tests that run without network, without a graphical session and without
  waiting, using a fake `slackpkg`, a fake clock and a fake `notify-send`.

## Non-goals

- Flatpak and SBo. They join the check in Milestones 5 and 6.
- The tray icon (Milestone 4).
- The root cycle, the tool's own lock and the "run in progress" states (D27,
  Milestone 3). This milestone creates no file outside the user's state
  directory.
- Removing a stale slackpkg lock. The tool reports it and leaves it.
- A configuration file. The interval and the other values are fixed.

## Anti-goals

The design has failed, even if it works, if any of these happens:

- A check that did not get one of the two recognised answers from slackpkg is
  stored as "no new updates".
- The user gets a notification on every check, or again after logging in with
  nothing changed.
- A damaged, missing or newer status file stops the check or the loop.
- A short network outage at login produces a notification.
- Anything runs as root.

## States

| State | Meaning |
| --- | --- |
| `unknown` | No valid status file: no check has run yet, or the file is missing, damaged, or of a newer format. Never the result of a check. |
| `no-new-updates` | There are no new ChangeLog entries since the last `slackpkg update`. It does not mean that every package is up to date (see the concept brief: an `upgrade-all` cancelled after `update` leaves packages pending). |
| `updates-available` | The mirror has changed since the last `slackpkg update`, or a run brought new ChangeLog entries and their packages are not installed yet (`upgrade_pending` in `run-state`, fact 109; not counted where no run could clear it, see `milestone-9a-stock-rule.md`). |
| `check-failed` | The check did not get a recognised answer. A reason is stored with it. |

## `slack-update check`

```
slack-update check
```

Any argument is a usage error (exit 64).

The command refuses to run as root, like `broken`: it exits 2 and says to run
it as a normal user.

It takes `check.lock` in the state directory with `flock`, waiting for it, so a
manual check and the check of `watch` never run `slackpkg` at the same time.
Two concurrent runs of `check-updates` by the same user would otherwise see
each other's slackpkg lock and report a false "slackpkg is running".

It then runs `LC_ALL=C /usr/sbin/slackpkg check-updates` (by its full path,
because `/usr/sbin` is not in a normal user's `PATH`) under `timeout 120`, and
classifies the exit code and the output (standard output and standard error
together):

| slackpkg result | State | Reason |
| --- | --- | --- |
| exit 0 and the line `Slackpkg: No updated packages since last check.` (fact 1) | `no-new-updates` | |
| exit 100 and the line `Slackpkg: Updated packages are available since last check.` (fact 2) | `updates-available` | |
| output contains `Another instance of slackpkg is running` (facts 4 and 10) | `check-failed` | `stale-lock` when at least one file `/var/lock/slackpkg.*` exists and none of them names a running process; `slackpkg-running` otherwise |
| output contains `Your slackpkg.conf is outdated` (fact 5) | `check-failed` | `config-outdated` |
| output contains `You do not have any mirror selected` (fact 8b) | `check-failed` | `no-mirror` |
| output contains `Slackpkg only works with ONE mirror selected` (fact 8b) | `check-failed` | `several-mirrors` |
| exit 0 and the output is empty or only blank lines (fact 3) | `check-failed` | `mirror-unreachable` |
| killed by the timeout | `check-failed` | `timeout` |
| `slackpkg` cannot be run | `check-failed` | `no-slackpkg` |
| anything else | `check-failed` | `unrecognised` |

Milestone 9b ([milestone-9b-check.md](milestone-9b-check.md)) adds to this: slackpkg
may not be called at all (reason `update-needed`, whose code is in `detail`), the
first two rows are read differently where slackpkg+ has a part in the answer, and
exit 2 with its text about the mirror is `mirror-unreachable`. The status file gets
the keys `plus` and `plus_repos`, and field 5 of the log the names of repositories.

The exact lines of the first two rows are matched as whole lines. A process
named by a lock file is running when `/proc/<pid>` exists.

For `unrecognised`, the first non-blank line of the output is stored as the
detail. Only its printable ASCII characters are kept (tabs, control characters
and every other byte, such as invalid UTF-8, are removed), and the result is
cut to 200 characters.

The command then applies the notification rule, writes the status file, and
appends a line to the log. It prints one line with the result, for example
`Updates available.` or `Check failed: mirror unreachable.`

### Exit codes

The same numbers as `broken`:

| Code | Meaning |
| --- | --- |
| 0 | No new updates. |
| 1 | Updates available. |
| 2 | The check failed, or its result could not be stored. |
| 64 | Wrong command line. |

A notification that could not be sent does not change the exit code.

## `slack-update status`

```
slack-update status
```

Any argument is a usage error (exit 64). The command only reads; it writes
nothing and never runs `slackpkg`. It works as root and without a graphical
session.

It prints the state, what it means, and the time of the last check, for
example:

```
State: updates available
  There are new ChangeLog entries since the last `slackpkg update`.
Last check: 2026-11-12 16:40, succeeded
```

With `check-failed` it also prints the reason in words, the time the failure
started, and the time of the last successful check (or "never"). With
`unknown` it says that no valid check result is stored and why (no file,
damaged file, newer format).

Exit codes: 0 `no-new-updates`, 1 `updates-available`, 2 `check-failed`,
3 `unknown`, 64 wrong command line.

## `slack-update watch`

```
slack-update watch
```

Any argument is a usage error (exit 64). The command refuses to run as root
(exit 2).

- It takes `watch.lock` in the state directory with `flock -w 1030` (1160 since Milestone 8). The
  `watch` of a session that has just ended keeps the lock until its next wake
  finds the bus gone, or until its check ends, so a quick new login waits up
  to one wake plus one check for it. When another `watch` of the same user
  still holds the lock after 1030 seconds (1160 since Milestone 8), it prints a note and exits 0: being
  started twice is not an error.
- It needs the session bus. When the bus does not answer at start, it exits 2
  and says why. `check` and `status` work without a session.
- It waits 2 minutes after starting, so the network can come up after login,
  then wakes every 5 minutes.
- On each wake it first asks the session bus for its id
  (`dbus-send --session --print-reply --dest=org.freedesktop.DBus
  /org/freedesktop/DBus org.freedesktop.DBus.GetId`). When the bus does not
  answer, the session has ended and the loop exits 0. It also exits 0 on
  SIGTERM and SIGHUP.
- Then it reads the status file and runs the same code as `check` when the
  check is due.
- It keeps in memory the time it last started a check, and never starts one
  sooner than 900 seconds (15 minutes) after it, whatever the status file says.
  A status file that cannot be written stays due, and this keeps such a watch
  from running `slackpkg` on every wake. When the clock goes back, the 900
  seconds count from the new time.

### When a check is due

A check is due when the current time is at least `checked` plus the wait for
the current number of consecutive failures:

| `failures` | 0 | 1 | 2 | 3 | 4 | 5 | 6 or more |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Wait | 6 h | 15 min | 30 min | 1 h | 2 h | 4 h | 6 h |

A check is also due when there is no valid status file, and when `checked` is
later than the current time (the clock went back).

The comparison uses the wall clock, so after a suspend the loop runs a due
check within 5 minutes of waking. No random delay is added: each session counts
from its own login, so checks from different machines are already spread.

### Autostart

`make install` installs `/etc/xdg/autostart/slack-update-watch.desktop`, which
runs `slack-update watch` at login for every user. A user turns it off in the
desktop's startup applications settings, which write a hidden copy to
`~/.config/autostart`. In Milestone 4 the tray program takes over the timer;
D11 decides what then happens to this entry.

## Notifications

The rule is applied by the check, not by the loop, so a manual `check`, the
loop and the tray of Milestone 4 all follow it. The field `notified` in the
status file records the last state the user was told about, so nothing is
repeated after a new login.

After the check is classified:

| New state | Condition | Notification | `notified` becomes |
| --- | --- | --- | --- |
| `updates-available` | `notified` is not `updates-available` | "Slackware updates available" / "There are new ChangeLog entries since the last slackpkg update.", or "The last update run did not install the new packages." with `upgrade_pending` | `updates-available` |
| `check-failed` | failing for 24 hours or more (`failing_since`), at least 3 failed checks in a row (`failures`, this check included), and `notified` is not `check-failed` | "Slackware update check failing" / "Failing since DATE: REASON." | `check-failed` |
| `no-new-updates` | always | none | `none` |
| any other case | | none | unchanged |

- A failure shorter than 24 hours, or of fewer than 3 checks in a row, leaves
  `notified` alone. Going from updates available to a short failure and back
  does not notify twice. A machine that was off for days, whose first check
  after login fails, is not told that the check is failing.
- The notification is sent with `notify-send --app-name=slack-update`. When it
  fails (no session bus, program missing), the check prints a warning, records
  `failed` in the log, and leaves `notified` unchanged, so the next check tries
  again.
- The new result is written to the temporary status file (see "Writing" below)
  before the notification is sent. When that write fails, no notification is
  sent, the log records `-`, and `check` exits 2, so a state directory that
  cannot be written never repeats a notification. When the notification then
  fails, the temporary file is written again with the old `notified` before it
  is renamed over `status`.

## State directory (D9)

`$XDG_STATE_HOME/slack-update/`, by default `~/.local/state/slack-update/`, the
same directory as the baseline of `broken`. It is created with mode 700 when
missing. When neither `XDG_STATE_HOME` nor `HOME` is set, `check` and `watch`
exit 2 with a message that says so, and `status` reports `unknown`.

| File | Content |
| --- | --- |
| `status` | The last check result. |
| `check.log` | One line per check. |
| `check.lock` | `flock` lock that serialises checks. |
| `watch.lock` | `flock` lock that keeps one `watch` per user. |

Locks taken with `flock` are released by the kernel when the process ends, so a
killed check never leaves a lock behind.

### The status file

One `key=value` per line, no quoting, no spaces around `=`. It is parsed line
by line and never sourced.

```
format=1
state=check-failed
reason=mirror-unreachable
detail=
checked=1762962000
succeeded=1762940400
failures=3
failing_since=1762951200
notified=updates-available
```

| Key | Content |
| --- | --- |
| `format` | `1`. |
| `state` | One of the states above, except `unknown`. |
| `reason` | The reason for `check-failed`; empty otherwise. |
| `detail` | The stored output line for `unrecognised`, in printable ASCII; the code of the case for `update-needed`; empty otherwise. |
| `checked` | Time of the last check, in seconds since the epoch. |
| `succeeded` | Time of the last check that was not `check-failed`; `0` if none. |
| `failures` | Number of consecutive failed checks; `0` after a success. |
| `failing_since` | Time of the first of those failures; empty after a success. |
| `notified` | `none`, `updates-available` or `check-failed`. |

Times are seconds since the epoch so that no date format has to be parsed.
Values that can be computed, such as the time of the next check, are not
stored.

**Reading.** The file is matched byte by byte, in the C locale, so a byte
that is not valid in the user's locale does not make it damaged. Unknown keys
are ignored. A missing required key, a value that is
not valid, a `format` other than 1, or a file that cannot be read gives
`unknown`, with a warning on standard error. A check then writes a new file
from nothing, so `failures` and `notified` start over.

**Writing.** The whole file is written to `status.tmp.<pid>` in the same
directory, every write is checked, and the file is renamed over `status` with
`mv -fT`, so a `status` that is a directory makes the rename fail instead of
receiving the file. When any step fails (a full disk, for example), the
temporary file is removed, the old `status` is left as it was, and `check`
exits 2.

### The log

`check.log` has one tab-separated line per check:

| Field | Content |
| --- | --- |
| 1 | Local time, `YYYY-MM-DDTHH:MM:SS` |
| 2 | State |
| 3 | Reason, or `-` |
| 4 | Exit code of `slackpkg`, or `-` when it did not run to the end |
| 5 | First non-blank line of its output, cleaned as for `detail`, or `-` |
| 6 | Notification: `sent`, `failed`, or `-` when none was due |

When the log has more than 1100 lines it is cut to the last 1000, written with
the same temporary file and rename. A log that cannot be written produces a
warning and does not fail the check.

## Overrides for tests

`check` and `watch` never run as root, so these environment variables are safe
to honour. `status` honours only `XDG_STATE_HOME`. The test suite uses them;
users do not need them.

| Variable | Replaces | Default |
| --- | --- | --- |
| `SLACK_UPDATE_SLACKPKG` | slackpkg | `/usr/sbin/slackpkg` |
| `SLACK_UPDATE_NOTIFY` | notify-send | `notify-send` |
| `SLACK_UPDATE_BUS_PROBE` | the session bus question | the `dbus-send` call above |
| `SLACK_UPDATE_CLOCK` | the current time | `date +%s` |
| `SLACK_UPDATE_SLEEP` | the wait of `watch` | `sleep` |
| `SLACK_UPDATE_LOCK_DIR` | the slackpkg lock directory | `/var/lock` |
| `SLACK_UPDATE_TIMEOUT` | the slackpkg time limit, in seconds | `120` |
| `SLACK_UPDATE_WATCH_LOCK_WAIT` | the wait of `watch` for `watch.lock`, in seconds | `1030` (1160 since Milestone 8) |

## Tests

In `tests/`, run by `make check`:

- `tests/fake-slackpkg.sh`, a programmable `slackpkg`, also meant for
  Milestone 3. For a subcommand SUB it prints `SUB.stdout` and `SUB.stderr` from
  `FAKE_SLACKPKG_DIR` and exits with `SUB.status`. For the Nth call it uses
  `SUB.N.stdout` and the like when they exist, so a test can script a sequence.
  It runs `SUB.run` first when present, can sleep for a set time, and appends
  each call (arguments and `LC_ALL`) to `calls.log`.
- A fake clock that reads the time from a file, a fake sleep that adds its
  argument to that file and returns at once, a fake bus probe that answers N
  times and then fails, and a fake `notify-send` that records its arguments.
- Classification: each row of the table in `check`, including a stale lock and
  the timeout; `LC_ALL=C` is passed.
- Status file: written by rename; damaged, incomplete and `format=2` files read
  as `unknown`; a write that fails leaves the old file and exits 2; the log is
  cut at 1100 lines.
- Notifications: one per change of state; a failure of 23 hours does not
  notify and one of 24 hours does; an old failure notifies only at its third
  check in a row; no repeat after a simulated new login; a
  failing `notify-send` keeps the exit code and leaves `notified`.
- `status`: text and exit code for each state.
- `watch`: the start delay, the wait table, one instance per user, exit when the
  bus stops answering, a clock that goes back.
- The command line: usage and exit 64 for each new command; `check` and
  `watch` refuse root.

## On the test machine

These are covered by the exit criteria of the roadmap, not by `make check`, and
are recorded in `docs/verified-facts.md`: no updates; real updates with exactly
one notification; an unreachable mirror; a lock held by another process; an
outdated `slackpkg.conf`. In addition: the autostart entry starts `watch` in
Cinnamon, and `watch` ends when the session ends. Cases that need root to set
up are produced on a clone.

## Documentation

- `README.md`: the three commands, the states and what "no new updates" does
  not mean, exit codes, the autostart entry and how to turn it off, the state
  directory.
- `ROADMAP.md`: D8 and D9 move to the decision log; the Milestone 2 boxes are
  ticked as they land.

## Left to the builder

- How the code is split into functions inside `src/slack-update.in`.
- The exact wording of messages and of `status`, within the items above.
- How the fake programs and their fixtures are laid out under `tests/`.
