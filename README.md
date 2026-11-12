# slack-update

slack-update is an update helper for Slackware, modelled on
[Arch Update](https://github.com/Antiz96/arch-update). Its goal is to tell the
user when updates exist, run the update steps in order with safety checks, and
report third-party packages that an update has broken.

## Status

The project is at its second milestone. The installed command can report
third-party packages that an upgrade has broken (`slack-update broken`) and
tell when new Slackware updates exist (`slack-update check`, `status` and
`watch`, below). **It does not install any update yet.**

[ROADMAP.md](ROADMAP.md) lists what is done and what comes next.

## What it will cover

- Stock Slackware packages, through `slackpkg`.
- SlackBuilds.org packages, through `sbopkg`, when it is installed.
- Flatpak applications, when flatpak is installed.
- The Cinnamon desktop built from
  [Cinnamon SlackBuilds](https://github.com/CinnamonSlackBuilds/csb), when it is
  installed.

It is developed and tested on Slackware -current. Slackware 16.0 is a target
that is not tested yet; the support matrix in [ROADMAP.md](ROADMAP.md) shows
what has been tested. It depends only on packages that are part of Slackware.

## Install

```sh
make
make install        # as root
```

This installs `/usr/bin/slack-update` and the autostart entry
`/etc/xdg/autostart/slack-update-watch.desktop` (see "Update check"). To
install somewhere else, or to remove it, see [BUILD.md](BUILD.md).

## Run

```sh
slack-update check
slack-update status
slack-update watch
slack-update broken
slack-update --help
slack-update --version
```

## Update check

Three commands tell you whether the mirror has new updates. None of them
installs anything.

- `slack-update check` runs `slackpkg check-updates` once, stores the result,
  and prints one line, for example `Updates available.`
- `slack-update status` prints the stored result and the time of the last
  check. It only reads: it runs nothing, works as root and needs no graphical
  session.
- `slack-update watch` runs the check now and then and sends a desktop
  notification. It is meant to be started at login (see "Autostart").

`check` and `watch` never run as root: they refuse and exit with 2. Run them as
a normal user. They run `slackpkg` as `/usr/sbin/slackpkg`, so `/usr/sbin`
need not be in your `PATH`.

### States

| State | Meaning |
| --- | --- |
| `unknown` | No valid result is stored: no check has run yet, or the file is missing, damaged or of a newer format. A check never ends in this state. |
| `no-new-updates` | There are no new ChangeLog entries since the last `slackpkg update`. |
| `updates-available` | The mirror has changed since the last `slackpkg update`. |
| `check-failed` | The check did not get a recognised answer from `slackpkg`. The reason is stored with it. |

"No new updates" does **not** mean that every package is up to date. It means
that the ChangeLog has not changed since the last `slackpkg update`. If you ran
`slackpkg update` and then cancelled `slackpkg upgrade-all`, packages are still
waiting, and the check says "no new updates". A check that could not finish is
always `check-failed`, never "no new updates".

The reasons of a failed check are: `slackpkg-running` (another slackpkg is
running), `stale-lock` (a slackpkg lock file names a process that is not
running; the tool reports it and leaves the file), `config-outdated`,
`no-mirror`, `several-mirrors`, `mirror-unreachable`, `timeout` (no answer
after 120 seconds), `no-slackpkg` and `unrecognised` (the first line of the
output is kept with it).

### Exit status

| Code | `check` | `status` | `watch` |
| --- | --- | --- | --- |
| 0 | No new updates | No new updates | Normal end, or another `watch` of the same user is already running |
| 1 | Updates available | Updates available | |
| 2 | The check failed, or its result could not be stored; also when run as root | The last check failed | Refused: run as root, no state directory (or it cannot be created), the lock cannot be opened, or no session bus |
| 3 | | Unknown: no valid result | |
| 64 | Wrong command line | Wrong command line | Wrong command line |

A notification that could not be sent does not change the exit status of
`check`.

### When `watch` checks, and when it notifies

`watch` waits 2 minutes after it starts, so that the network can come up, and
then wakes every 5 minutes. A check is due when the time since the last one is
at least the wait for the number of failed checks in a row:

| Failed checks in a row | 0 | 1 | 2 | 3 | 4 | 5 | 6 or more |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Wait | 6 h | 15 min | 30 min | 1 h | 2 h | 4 h | 6 h |

A check is also due when no valid result is stored, or when the clock has gone
back. `watch` ends, with exit status 0, when the session bus stops answering
(the session has ended) and on SIGTERM and SIGHUP.

You get one notification when updates become available, and one when the check
has been failing for 24 hours or more and for at least 3 checks in a row;
nothing is repeated after a new login while the state is the same, and a short
failure does not notify. When the notification cannot be sent, the next check
tries again.

### Autostart

`make install` installs `/etc/xdg/autostart/slack-update-watch.desktop`, which
starts `slack-update watch` at login for every user. To turn it off for
yourself, open the startup applications settings of your desktop and switch
off "slack-update watch". The settings write a hidden copy of the entry to
`~/.config/autostart`; the file in `/etc/xdg/autostart` stays as it is. If your
desktop has no such setting, create the file
`~/.config/autostart/slack-update-watch.desktop` with these two lines:

```
[Desktop Entry]
Hidden=true
```

### State directory

The commands keep their files in `~/.local/state/slack-update/` (or
`$XDG_STATE_HOME/slack-update/`), created with mode 700. It is the same
directory as the files of `broken`.

| File | Content |
| --- | --- |
| `status` | The last check result, one `key=value` per line. |
| `check.log` | One line per check: time, state, reason, slackpkg exit code, first output line, and the notification result (`sent`, `failed` or `-`). It is cut to its last 1000 lines when it passes 1100. |
| `check.lock` | Lock that keeps two checks from running `slackpkg` at the same time. |
| `watch.lock` | Lock that keeps one `watch` per user. |

The locks are released by the system when the process ends, so a killed check
leaves none behind. Deleting `status` is safe: the state becomes `unknown`
until the next check.

## Breakage check

`slack-update broken` reports installed third-party packages that look broken,
for example after a system upgrade. Run it as a normal user: it reads only
world-readable files, changes nothing on the system, and refuses to run as
root.

A package is third-party when its name is not in the stock package list
(`/var/lib/slackpkg/pkglist`, written by `slackpkg update`). For each one it
checks:

- every ELF program and library, with `ldd`: a needed library that no longer
  exists makes the package broken;
- files installed under a Python directory (`/usr/lib64/python3.11`, for
  example) of another version than the system `python3`.

Every broken package is listed on every run, whether it broke now or earlier:

```
slack-update: 1 broken third-party package

foo-1.2-x86_64-1_SBo (tag _SBo) - new since the check of 2026-11-11 18:12
  /usr/bin/foo needs libicuuc.so.78: not found
    it was shipped by icu4c-78.3-x86_64-1, replaced on 2026-11-11

Checked: 52 third-party packages, 150 ELF files.
Not checked: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python
imports, kernel modules.
```

The tag tells where the package came from (`_SBo` for SlackBuilds.org, `_csb`
for Cinnamon SlackBuilds), and so which tool rebuilds it. The package that used
to ship a missing library is named when `/var/log/pkgtools/removed_packages`
records it. A library that does not resolve but is shipped by the same package
is listed under "Not counted as broken". When nothing is broken the report says
"No breakage detected by these checks.": the list under "Not checked" is what
these checks cannot see.

`slack-update broken --tsv` prints one tab-separated line per finding, for
programs: kind (`missing-lib`, `python-dir` or `bundled-lib`), package, path,
the missing library or `python=X.Y`, the package that shipped the library or
`-`, and `new`, `known` or `unknown`.

Exit status:

| Code | Meaning |
| --- | --- |
| 0 | No broken package found |
| 1 | At least one broken package, new or known |
| 2 | The check was not completed; nothing is reported as clean |
| 64 | Wrong command line |

The check is not completed, for example, when the stock package list is
missing, when a file of a third-party package cannot be read, or when `ldd`
fails for a reason other than "not a dynamic executable". The message says why.

### New and known findings

The command keeps two small files in `~/.local/state/slack-update/` (or
`$XDG_STATE_HOME/slack-update/`): `broken-last`, the last check that finished,
and `broken-reference`, the check that findings are compared with. The
reference moves to the last check only when the installed packages have
changed since it, so every run after an upgrade compares with the check made
before that upgrade. Run the command once before an upgrade and once after it
to see what the upgrade broke.

These files only decide whether a finding is shown as new or known. They never
change the exit status and never hide a finding. Deleting them is safe; the
next run says there is no earlier check to compare with.

## Documents

- [ROADMAP.md](ROADMAP.md): the ordered plan and its progress.
- [BUILD.md](BUILD.md): how to build, test and install.
- [docs/design/milestone-2-update-check.md](docs/design/milestone-2-update-check.md):
  the design of the update check.
- [docs/verified-facts.md](docs/verified-facts.md): behaviour of Slackware's
  tools as checked on a real machine.
- [concepts_brief.md](concepts_brief.md): the design review behind the plan.

## Licence

slack-update is free software, released under the GNU General Public License,
version 3 or later. See [COPYING](COPYING).
