# Milestone 4 - tray icon

This document is the design of Milestone 4 of the [roadmap](../../ROADMAP.md):
a tray icon, written in C, that shows the state from Milestone 2 and starts the
cycle of Milestone 3 from its menu. It records decisions D11 and D17, settled
on 2026-11-18. Where it and the roadmap differ, the roadmap is right.

## Intent

The user sees at a glance whether Slackware updates exist, and starts the
update from the icon instead of typing a command. The icon only displays what
the commands of Milestones 2 and 3 write; it holds no check logic and never
runs anything as root. Everything the menu does is also a command, so a desktop
without a tray loses nothing.

## Goals

- `slack-update-tray`: one program per user session that shows an icon for
  the state, with a status line as the first menu entry and a tooltip with the
  same text.
- Menu entries "Check now", "Show status" and "Update". "Update" opens the
  desktop's default terminal and runs the cycle in it.
- The same program works on Cinnamon, KDE Plasma and Xfce, each under X11 and
  under Wayland.
- An XDG autostart entry for every user, turned off per user like the entry of
  `watch`.
- Tests that run in `make check` without a graphical session, against a private
  session bus and a fake tray host.

## Non-goals

- The update check and its timer. `watch` keeps both (D11 below).
- Notifications. `check` keeps sending them, by the rule of Milestone 2; the
  tray sends none.
- Obtaining root. The terminal runs `slack-update upgrade`, which asks for the
  password with `su` as in Milestone 3. `pkexec` is not used.
- The legacy X11 tray (XEmbed, `GtkStatusIcon`) and GTK itself.
- A configuration file. No setting is added.
- Flatpak, SBo and csb states (Milestones 5, 6 and 8).
- Left-click actions beyond opening the menu.

## Anti-goals

The design has failed, even if it works, if any of these happens:

- The tray makes a run of `slack-update upgrade` refuse to start, for example by
  holding the run lock at the moment the root phase takes it.
- The icon shows "no new updates" when the status file is missing, damaged or
  of a newer format.
- A process with no visible icon keeps running for the whole session.
- Two trays run for the same user in the same session.
- Anything runs as root, or the tray writes outside the user's state
  directory.
- A desktop without a tray stops the user from learning about updates.

## D11 - tray backend, no tray, autostart, files

### Who does what

`watch` stays the timer and the notifier, unchanged. The tray reads the status
file and changes the icon when the file changes. "Check now" runs
`slack-update check`, so the notification rule of Milestone 2 applies to a
check started from the menu too. The autostart entry of `watch`
(`/etc/xdg/autostart/slack-update-watch.desktop`) stays as it is.

Chosen because the icon then only displays, the case with no tray needs no
second timer, and the timer and its catch-up after a suspend, verified in
Milestone 2, are not rewritten in C. Rejected: the tray runs the checks on the
schedule and `watch` no longer starts. It saves one sleeping Bash process, but
needs a fallback to `watch` when there is no tray and a second implementation
of the schedule.

### Backend

The tray implements the StatusNotifierItem protocol itself, over D-Bus, with
GDBus from GLib (stock, `gio-2.0`). The menu is exported with
`libdbusmenu-glib` (stock, `dbusmenu-glib-0.4`). There is no GTK and no
libappindicator.

| Approach | Why not, or why |
| --- | --- |
| StatusNotifierItem with GDBus and libdbusmenu-glib | **Chosen.** Works the same under X11 and Wayland; no unmaintained library on the critical path; a small process; the whole protocol can be tested without a graphical session. Cost: more code of our own, and the quirks of each host are ours to handle. |
| libappindicator (stock, 12.10) | Least code, and falls back to the X11 tray. But it has not been maintained for years and may leave Slackware, it cannot deliver a left click, has no tooltip, pulls in GTK, and can only be tested with a desktop. |
| The chosen approach plus a `GtkStatusIcon` fallback under X11 | Only helps under X11 when no StatusNotifier host exists. None of the six configurations of this milestone is in that case. It brings back GTK and a deprecated API. |

Under Wayland the X11 tray does not exist, so StatusNotifier is required
there anyway. In the author's Cinnamon X11 session the session bus already
has `org.kde.StatusNotifierWatcher` (from `xapp-sn-watcher`), although
`org.cinnamon enable-indicators` is false; the concept brief had said that only
the X11 tray worked there. This is checked by the first task of the milestone
(Tests on the desktops, below).

The item is exported at the object path
`/org/ayatana/NotificationItem/slack_update` and registers itself with
`org.kde.StatusNotifierWatcher` by that path; the watcher takes the bus name
from the sender of the call. It sets `Category` to `SystemServices`, `Id` to
`slack-update`, `ItemIsMenu` to true (so a left click opens the menu), and
`Status` to `Active` for every state. The icon is given by `IconName`, from
the icon theme (Icon set, below).

The path is the one libappindicator uses, because the Cinnamon host (XApp's
`xapp-sn-watcher`) ignores `ItemIsMenu`: it opens the menu on a left click
only for items under `/org/ayatana/NotificationItem/`, and calls `Activate`
on the others. First seen on 2026-11-18 in Cinnamon X11, where the item
registered at `/StatusNotifierItem` opened its menu only on a right click.
(Decided by the author on 2026-11-18.)

### Single instance

At start the tray asks for the well-known name `io.github.promano7.SlackUpdate.Tray`
on the session bus, without replacing and without queueing. When the name is
already owned, another tray of this user runs in this session: it prints a note
and exits 0, as `watch` does when started twice. The name is released by the bus
when the process ends, so a killed tray never blocks the next one.

### When there is no tray host

The tray needs the session bus. When the bus does not answer at start, it exits
2 and says why.

After start it waits up to 120 seconds for `org.kde.StatusNotifierWatcher` to
appear on the bus, because the panel of the desktop may start after the
autostart entries. When the watcher appears it registers. When no watcher has
appeared after 120 seconds, it writes one line to its log ("no tray host on the
session bus; updates are still notified by watch") and exits 0.

When the watcher disappears while the tray runs (the panel was restarted), the
tray waits for it again, without a time limit, and registers again when it
comes back. It writes one line to its log each time. When the session bus
closes, the tray exits 0.

A watcher with no host (`IsStatusNotifierHostRegistered` false) counts as no
tray host: the 120-second wait, and the wait after the host is lost, are for a
watcher with a host registered, which the tray learns from the property and
the signal `StatusNotifierHostRegistered`. (The builder's call, recorded here.)
A host that is registered but draws nothing cannot be seen from the bus; the
desktop tests below find out whether that happens.

### Autostart

`make install` installs `/etc/xdg/autostart/slack-update-tray.desktop`, which
runs `slack-update-tray` at login for every user, next to the entry of `watch`.
A user turns it off in the desktop's startup applications settings, which write
a copy to `~/.config/autostart` (facts 66, 69 and 79 for the entry of `watch`).
A user who cannot become root sees the icon, and "Update" fails at the password
prompt; such a user turns the entry off.

The tray refuses to run as root (exit 2), as `watch` does.

### Files

| Path | Content |
| --- | --- |
| `src/tray/main.c` | Start, single instance, main loop, exit codes. |
| `src/tray/sni.c`, `sni.h` | The StatusNotifierItem object and the watcher handling. |
| `src/tray/menu.c`, `menu.h` | The menu, exported with libdbusmenu-glib. |
| `src/tray/state.c`, `state.h` | Reading `status` and `run-state`; no D-Bus and no GLib main loop, so it can be tested alone. |
| `src/tray/terminal.c`, `terminal.h` | Finding the terminal and building its command line (D17); pure functions plus one launcher. |
| `src/tray/log.c`, `log.h` | The log. |
| `src/slack-update-terminal.in` | The Bash wrapper the terminal runs (D17). |
| `data/slack-update-tray.desktop` | The autostart entry. |
| `data/icons/` | The icon set. |
| `tests/tray/` | C unit tests and the fake tray host. |

Installed:

| Path | Content |
| --- | --- |
| `/usr/bin/slack-update-tray` | The tray. |
| `/usr/libexec/slack-update/slack-update-terminal` | The wrapper. |
| `/etc/xdg/autostart/slack-update-tray.desktop` | The autostart entry. |
| `/usr/share/icons/hicolor/scalable/status/slack-update-*.svg` | The icons. |

The tray finds `slack-update` and the wrapper by absolute paths compiled in
from `BINDIR` and `LIBEXECDIR`, as the front end finds the root phase.

### The log

`$XDG_STATE_HOME/slack-update/tray.log`, next to `check.log`, one line per
event: start, host found or not, host lost and back, each menu action and the
command it ran with its exit code or launch error, exit. Same rules as
`check.log`: local time first, cut to the last 1000 lines past 1100, written by
temporary file and rename; a log that cannot be written gives a warning on
standard error and does not stop the tray. Standard error is also written,
although under autostart it is usually lost.

## What the icon shows

### Sources

- `$XDG_STATE_HOME/slack-update/status`, parsed by the rules of Milestone 2
  ("Reading" in `docs/design/milestone-2-update-check.md`): byte by byte in
  the C locale, unknown keys ignored, anything not valid gives `unknown`.
- `/var/lib/slack-update/run-state`, parsed the same way, only for its
  `state` key.
- `/var/lib/slack-update/run.lock`, probed only as described below.

### The run lock

The root phase takes `run.lock` exclusively without waiting
(`cycle_lock_take`), so any other process that holds the lock at that moment,
even a shared lock for a few microseconds, makes the run refuse with "another
run or an update check holds the run lock". The tray therefore probes the lock
only when `run-state` says `in-progress`. The root phase writes `in-progress`
after it has taken the lock, so a probe cannot disturb a run that has taken the
lock. After a run that stopped, `run-state` stays `in-progress` and the tray
probes once every 60 seconds, so the `flock -n -x` of a new run could meet a
probe in a window of microseconds. This is accepted; taking the lock with a
short wait in the root phase is noted as a possible follow-up for Milestone 3.
The probe opens the file read-only, takes a shared lock without
waiting and releases it at once (as `cycle_lock_held`); it never creates the
file.

- `in-progress` and the lock held: a run is going on.
- `in-progress` and the lock free: the last run stopped at a step (the "previous
  run did not finish" warning of D13). The icon shows the state of `status`.
- Any other value, a missing or damaged file: no run. The lock is not probed.

### States and icons

| Displayed state | When | Icon name | Status line |
| --- | --- | --- | --- |
| Run in progress | a run is going on (above) | `slack-update-running` | "Update in progress" |
| Updates available | `state=updates-available` | `slack-update-available` | "Updates available - checked HH:MM" |
| Check failed | `state=check-failed` | `slack-update-failed` | "Update check failing since DATE" |
| No new updates | `state=no-new-updates` | `slack-update-none` | "No new updates - checked HH:MM" |
| Unknown | no valid status file | `slack-update-unknown` | "No check result yet" |

The first row wins. The status line is also the tooltip title. Times are local;
a date is shown instead of `HH:MM` when the check was not today.

### When the tray reads again

It watches the state directory and `/var/lib/slack-update/` with
`GFileMonitor` (inotify), because `status` and `run-state` are replaced by
rename, and reads again on any change to those names. As a safety net it also
reads every 60 seconds; a read is a few hundred bytes. When the state
directory does not exist yet, it is watched from its parent once created, or
picked up by the 60-second read.

## Menu

| Entry | Enabled | Action |
| --- | --- | --- |
| Status line | never (a label) | - |
| Check now | not while a check started from the menu runs | Runs `slack-update check` as a child, with no terminal. The icon changes when `status` changes. A non-zero exit is written to the log only; `check` already records failures in `status`. |
| Show status | always | Opens the terminal with the wrapper running `slack-update status`. |
| Update | not while a check started from the menu runs | With no run going on: opens the terminal with the wrapper running `slack-update upgrade`. With a run going on, the entry reads "Show the running update" and runs `slack-update attach` instead. |

A left click opens the same menu (`ItemIsMenu`), so no root action starts from
a single click.

"Update" is disabled while a check started from the menu runs because `check`
holds the run lock shared for up to 120 seconds; an "Update" clicked then would
ask for the password and then refuse at the run lock, which the first
anti-goal forbids. A check started by `watch` at that moment is the race that
Milestone 3 already accepts; the tray cannot see it. (The builder's call,
recorded here.)

Clicking "Check now" while a terminal opened by "Update" waits for the password
can make that run refuse at the run lock, as with a check started by `watch`.
This is accepted and documented.

During a run of another user of the machine the tray also shows "Update in
progress", because the run lock is system-wide, and "Show the running update"
runs `attach`, which finds no session of this user, says so and exits 3; the
wrapper shows that message. This is accepted: the message is right and nothing
runs. (The builder's call, recorded here.)

## D17 - which terminal, and how

### Which terminal

The terminal configured in the current desktop, found from
`XDG_CURRENT_DESKTOP` (the first entry that matches):

| Desktop | Where the terminal is configured | Default when not set |
| --- | --- | --- |
| `X-Cinnamon` | GSettings `org.cinnamon.desktop.default-applications.terminal`: `exec` and `exec-arg` (on the test machine `gnome-terminal` and `--`) | the schema's default |
| `KDE` | `TerminalApplication` in group `[General]` of `kdeglobals` (`$XDG_CONFIG_HOME`, then `$XDG_CONFIG_DIRS`) | `konsole` |
| `XFCE` | `TerminalEmulator` in `$XDG_CONFIG_HOME/xfce4/helpers.rc`, then `$XDG_CONFIG_DIRS`; the value names a helper whose `.desktop` file in `xfce4/helpers/` gives the command | `xfce4-terminal` |

The GSettings schema is looked up first, so a missing schema is a fallback, not
a crash. For Cinnamon the program and its argument come from the settings. For
KDE and Xfce the argument that runs a command comes from a table of known
terminals; a value with more words keeps them before the argument:

| Program | Argument before the command |
| --- | --- |
| `gnome-terminal` | `--` |
| `konsole` | `-e` |
| `xfce4-terminal` | `-x` |
| `xterm` | `-e` |
| `urxvt`, `rxvt` | `-e` |

When the desktop is not one of the three, the program is not in the table or
not found in `PATH`, or the launch fails, the tray uses `xterm -e` (stock in
the X series) and writes the reason to its log. "The launch fails" means only
that the process could not be started (the spawn returned an error). The launch
result is written to the log; the terminal is not waited for, and its exit code
is never acted on: `konsole` and `xterm` return only when the window closes,
perhaps after a whole run, and starting `xterm` then would start a second
cycle. (The builder's call,
recorded here.) Under Wayland `xterm` runs
through Xwayland. When `xterm` cannot start either, the tray writes the error to
its log and the menu action does nothing else.

The command is always passed as separate arguments, never as a shell string.

### The wrapper

The terminal runs `/usr/libexec/slack-update/slack-update-terminal COMMAND`,
where COMMAND is `upgrade`, `attach` or `status`. The wrapper runs
`slack-update COMMAND`, then prints one line with what the exit code means and
"Press Enter to close this window", and waits for Enter. Without it, terminals
such as `gnome-terminal` close the window when the command ends and the summary
of the run is lost. With exit 4 of `upgrade` (detached) the window is already
gone and the wrapper ends with the tmux client. The wrapper runs as the user,
never as root.

### How the tray learns that the run ended

It does not wait for the terminal: `gnome-terminal` and others return at once,
because a server process owns the window. The tray learns from the files: the
root phase writes `run-state` at the end of the run, and the front end then runs
`slack-update check`, which writes `status` (D27). Both changes reach the tray
through the file monitor.

## Overrides for tests

The tray refuses root, so these environment variables are safe to honour. Users
do not need them.

| Variable | Replaces | Default |
| --- | --- | --- |
| `XDG_STATE_HOME` | the state directory | as in Milestone 2 |
| `SLACK_UPDATE_TRAY_CLI` | `slack-update` | `BINDIR/slack-update` |
| `SLACK_UPDATE_TRAY_WRAPPER` | the wrapper | `LIBEXECDIR/slack-update/slack-update-terminal` |
| `SLACK_UPDATE_TRAY_RUN_DIR` | `/var/lib/slack-update` | that path |
| `SLACK_UPDATE_TRAY_HOST_WAIT` | the 120-second wait for a host | `120` |
| `SLACK_UPDATE_TRAY_READ_EVERY` | the 60-second read | `60` |

## Build

The first public version contains Milestones 1 to 3 only, and its remaining
work is done on `main` after the tray code has landed. So the tray has targets
of its own and stays out of `all`, `install` and `uninstall` (decided by the
author on 2026-11-18):

| Target | Does |
| --- | --- |
| `make tray` | Builds `build/slack-update-tray` and the wrapper. |
| `make install-tray` | Installs the tray, the wrapper, its autostart entry and the icons. Depends on `tray`, not on `install`. |
| `make uninstall-tray` | Removes them. |
| `make check-tray` | Builds and runs the C tests and the bus tests. |

`make check` runs `check-tray` too when `pkg-config` finds `gio-2.0` and
`dbusmenu-glib-0.4`, and otherwise prints one line saying the tray tests were
skipped. So the SlackBuild of the first version, which runs `make` and
`make install`, does not know about the tray. Whether the tray joins `all` and
`install` is decided when its version is published.

The C target is built with `CC`, `CFLAGS` and `LDFLAGS` from the environment,
`-Wall -Wextra` and `pkg-config --cflags --libs gio-2.0 dbusmenu-glib-0.4`; the
wrapper is built like the other `.in` files (D3: C test programs come with the
first C source). `BUILD.md` lists the new build dependencies; all are stock
(fact 32).

## Tests

In `make check`, with no graphical session:

- `state.c`: each state of the table, a damaged, incomplete and `format=2`
  `status`, `run-state` with each value, and the rule that the lock is probed
  only for `in-progress` (the probe is a function the test replaces and
  counts).
- `terminal.c`: for each desktop, the settings read from fixture files and the
  command line built; unknown desktop, unknown program and program not in
  `PATH` fall back to `xterm`. GSettings is read through a function the test
  replaces.
- The wrapper: exit line and wait for Enter, with standard input from a file.
- With `dbus-run-session` and a fake tray host in `tests/tray/` (a small C
  program that owns `org.kde.StatusNotifierWatcher` and records registrations):
  the tray registers; a second tray exits 0; with no host the tray exits 0
  after the wait (set to 1 second) and logs it; the host goes and comes back
  and the tray registers again; `IconName` and the tooltip follow a `status`
  file changed by the test; the menu layout read with `gdbus` has the four
  entries; "Check now" runs the fake CLI once; the tray refuses root.

## Tests on the desktops

Recorded in `docs/verified-facts.md`, on the test machine. Xfce is installed
first with `slackpkg install xfce`.

1. The first task of the milestone: a minimal item (fixed icon, one menu entry)
   built from this design, in Cinnamon under X11 with `enable-indicators` false
   and true. Record which host shows it.
2. The same item in Cinnamon under Wayland, KDE Plasma under X11 and Wayland,
   and Xfce under X11 and Wayland.
3. The finished tray in each of the six: each displayed state seen at least
   once, "Update" started the cycle in the configured terminal, "Show status"
   and "Check now" worked, the autostart entry started one tray, turning it off
   started none.

A configuration whose desktop offers no StatusNotifier host passes when the
tray exits after the wait with its log line, and is recorded in the support
matrix as "no tray".

**Cinnamon.** The host in Cinnamon is the XApp status applet
(`xapp-status@cinnamon.org`) with `xapp-sn-watcher`; the applet ships in the
`cinnamon` package and is on the default panel (on the test machine, next to
`systray@cinnamon.org`). The tray needs that applet on the panel; the README
says so (decided by the author on 2026-11-18). If test 1 shows that the icon
also needs `enable-indicators` true, the README says that too and the support
matrix row names it. No dependency is added for it: `xapp` and the applet come
with Cinnamon itself (from csb, not SlackBuilds.org), and a KDE or Xfce user
does not need them. Under Wayland the menu is drawn by `xapp-sn-watcher`
through a layer-shell surface, which Muffin offers from 6.8.0 on; with Muffin
6.6.3 the icon showed and no menu opened (facts 92 and 93). The README states
that version; the tray does not check it.

Also measured and recorded: the resident memory of the tray after an hour
(fact 106: 7696 KB at the start and after 1 h 20 min).

## Icon set

Five SVG icons, named as in the table of states, installed in the `hicolor`
theme under `status`, so every icon theme falls back to them. Each is a colored
disc with one thick symbol, drawn as vectors on a 16-unit grid so that it reads
at 16 pixels:

| Displayed state | Disc | Symbol |
| --- | --- | --- |
| Run in progress | blue `#4962ae` | two arrows in a circle, white |
| Updates available | amber `#ffc107` | down arrow, dark |
| Check failed | red `#d5122a` | cross, white |
| No new updates | green `#0cb322` | check mark, dark |
| Unknown | gray `#767b81` | question mark, white |

The symbol tells the states apart without the color. It is dark on the two
brightest discs, where white has too little contrast. The icons do not use the
Slackware logo (decision log, 2026-11-21).

## Documentation

- `README.md`: the tray, its menu, the autostart entry and how to turn it off,
  how the terminal is chosen and how to change it (in the desktop's own
  settings), what happens without a tray, the XApp status applet in Cinnamon.
- `BUILD.md`: the C build dependencies, and the tray targets and why they are
  separate.
- `ROADMAP.md`: D11 and D17 move to the decision log. The task "Test a minimal
  libappindicator icon" becomes "Test a minimal StatusNotifier item"; the KDE
  and Xfce task is done on this machine; the support matrix gets the six rows.
- `docs/verified-facts.md`: the `pkexec` item of "Not yet verified" is closed
  as not needed (D17 uses `su` in the terminal).

## Left to the builder

- How the code is split into functions inside each file, and the C test
  harness (a plain `main` with checks is enough).
- The exact wording of the status lines, menu labels and log lines.
- How `GFileMonitor` is set up for a state directory that does not exist yet.
- How the fake tray host and its fixtures are laid out under `tests/tray/`.
