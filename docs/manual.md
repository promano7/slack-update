# slack-update manual

This is the reference of slack-update: what each command does, what it asks, what
it runs as root, the files it keeps and its limits. The [README](../README.md)
says what the program is and how to install it.

## Contents

- [Test record](#test-record)
- [Update check](#update-check)
  - [States](#states)
  - [SlackBuilds.org](#slackbuildsorg)
  - [Cinnamon SlackBuilds (csb)](#cinnamon-slackbuilds-csb)
  - [Exit status](#exit-status)
  - [When `watch` checks, and when it notifies](#when-watch-checks-and-when-it-notifies)
  - [Autostart](#autostart)
  - [State directory](#state-directory)
- [Upgrade](#upgrade)
  - [What it does](#what-it-does)
  - [The breakage forecast](#the-breakage-forecast)
  - [Every command run as root](#every-command-run-as-root)
  - [Every question it asks](#every-question-it-asks)
  - [Flatpak](#flatpak)
  - [SlackBuilds.org (sbopkg)](#slackbuildsorg-sbopkg)
  - [Cinnamon SlackBuilds (csb)](#cinnamon-slackbuilds-csb-1)
  - [Pre-flight checks](#pre-flight-checks)
  - [Skipping a step, and stopping](#skipping-a-step-and-stopping)
  - [The `clean-system` guard](#the-clean-system-guard)
  - [Kernel and boot loader](#kernel-and-boot-loader)
  - [ELILO](#elilo)
  - [If the terminal closes](#if-the-terminal-closes)
  - [Exit status](#exit-status-1)
  - [The summary](#the-summary)
  - [Files](#files)
  - [Limits](#limits)
- [Breakage check](#breakage-check)
  - [New and known findings](#new-and-known-findings)
  - [Rebuild advice](#rebuild-advice)
- [slackpkg+](#slackpkg)
- [Tray icon](#tray-icon)
  - [The icon and the menu](#the-icon-and-the-menu)
  - [Which terminal](#which-terminal)
  - [When there is no tray](#when-there-is-no-tray)
  - [Autostart](#autostart-1)
  - [Log](#log)

## Test record

`upgrade` runs commands as root, so it runs only on Slackware -current with GRUB
or ELILO on EFI and plain slackpkg. It was tested on two machines of the author,
both VirtualBox machines (see [BUILD.md](../BUILD.md)). The first, the test machine, has
GRUB on EFI: everything else was tested there, and this version also ran there,
with its runs with GRUB the same as before (measured; see
[the verified facts](verified-facts.md), fact 219). The second is a full VirtualBox
clone of the first, with ELILO 3.16 on EFI; ELILO never ran on the first. On the
clone there were real runs (kernel upgrades with the copy, a Ctrl+C during the
copy, versions in the names, an initrd of one's own, GRUB left on the disk; facts
210 to 218 and 220 to 228), and later ones with an `elilo-x86_64.conf` alone, the line
ends of Windows, a global `append` and `initrd`, and the edit of versions in the names
checked before the restart (facts 230 to 237). ELILO is also tested in `make check`, with a fake
EFI partition in a directory, fake EFI variables and a fake mount table, and in
`make check-root`. Nothing was measured on real hardware, with another ELILO
version, or with LILO.

What has been tested so far: `make check`, with fakes for slackpkg, su, sudo, tmux
and update-grub, and `make check-root`, which runs a test copy of the root phase as
root with the real slackpkg and `script` on dummy packages in a separate root (first
passed on 2026-11-14). The front end, `slack-update upgrade` with the real tmux, su and
sudo, has done real runs on the first machine: the 28 numbered ones, and those of
facts 190 and 219 (recorded in [verified-facts.md](verified-facts.md)). Flatpak updates are in the
check and in the cycle, and are tested in `make check` with a fake Flatpak and
in five real runs (facts 115 and 118 to 121). SlackBuilds.org (SBo) updates are
in the check and in the cycle, through sbopkg, and are tested in `make check`
with a fake sbopkg and in real runs (facts 145 to 150). Cinnamon SlackBuilds
(csb) updates are in the check and in the cycle, and are tested in `make check`
with a fake csb repository, fake SlackBuilds and a fake `upgradepkg`; two real
runs, from a text console (tty), updated and rebuilt csb packages (facts 170 and 171).
The tray icon (`slack-update-tray`, see "Tray icon") is tested in `make check`
and ran on Cinnamon, KDE Plasma and Xfce, each under X11 and Wayland.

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

When Flatpak is installed (`/usr/bin/flatpak`), the check counts its pending
updates too, for the system installation and for your own (`--user`)
installation. Applications, runtimes and extensions all count, including the
`.Locale` and `.Debug` extensions that Flatpak hides unless it is asked for
`--all`. A ref you hold back with `flatpak mask` does not count. The check asks
Flatpak with `flatpak remote-ls --updates`, never from its cache, with a limit
of 120 seconds for each installation. Without Flatpak, slack-update prints
nothing about it.

When sbopkg is installed (`/usr/sbin/sbopkg`) and at least one installed
package has the tag `_SBo`, the check counts the SBo packages that have a newer
version in the repository sbopkg is set to use. See "SlackBuilds.org" below.
Without sbopkg, or with no `_SBo` package, slack-update prints nothing about
SBo.

When at least one installed package has the tag `_csb` (Cinnamon SlackBuilds),
the check counts the csb packages that have a newer version or build in the csb
repository. See "Cinnamon SlackBuilds (csb)" below. With no `_csb` package,
slack-update prints nothing about csb.

`check` and `watch` never run as root: they refuse and exit with 2. Run them as
a normal user. They run `slackpkg` as `/usr/sbin/slackpkg`, so `/usr/sbin`
need not be in your `PATH`.

### States

| State | Meaning |
| --- | --- |
| `unknown` | No valid result is stored: no check has run yet, or the file is missing, damaged or of a newer format. A check never ends in this state. |
| `no-new-updates` | There are no new ChangeLog entries since the last `slackpkg update`, no run left the packages of earlier entries uninstalled (not counted on a system where no run could install them, see "What it does" under "Upgrade"), and Flatpak, SBo and csb have no pending update (or are not installed, or SBo or csb is not checked, see below). |
| `updates-available` | The mirror has changed since the last `slackpkg update`, or a run brought new ChangeLog entries and their packages are not installed yet (not counted on a system where no run could install them, see "What it does" under "Upgrade"), or Flatpak, SBo or csb has a pending update. |
| `check-failed` | The check did not get a recognised answer from `slackpkg`, or from Flatpak, SBo or csb when slackpkg has nothing. The reason is stored with it. |

"No new updates" does **not** mean that every package is up to date. It means
that the ChangeLog has not changed since the last `slackpkg update`. If you ran
`slackpkg update` and then cancelled `slackpkg upgrade-all`, packages are still
waiting, and the check says "no new updates". A check that could not finish is
always `check-failed`, never "no new updates".

There is one state for the whole machine, and it is decided in this order:

| slackpkg | Flatpak, SBo or csb | State |
| --- | --- | --- |
| failed | any | `check-failed`, with slackpkg's reason |
| updates | any | `updates-available`; when Flatpak, SBo or csb failed, `status` says that its query failed |
| nothing | any has updates | `updates-available` |
| nothing | none, not installed, or SBo or csb not checked | `no-new-updates` |
| nothing | one failed, none has updates | `check-failed`, with the reason `flatpak-failed`, `flatpak-timeout`, `sbo-failed`, `sbo-timeout`, `csb-failed` or `csb-timeout` (Flatpak's first, then SBo's, when several failed) |

A failure of slackpkg always wins: the run could not get past it, so offering
an update that fails every time would be wrong. A failed Flatpak, SBo or csb query is
never shown as green. When an update hides a failed query, the status file
names it in `partial`, with the reasons separated by commas when several
failed. `status` also prints lines such as `Flatpak: 3 updates pending` and
`SBo: 2 updates pending (SBo-git current)` and `csb: 1 update pending
(master)`, and the notification says, for example, "Slackware updates
available", "SBo updates available", "Slackware and csb updates available" or
"Slackware, SBo and Flatpak updates available", according to where the updates
are. A Flatpak, SBo or csb update that appears while updates are already available sends
no second notification.

The reasons of a failed check are: `slackpkg-running` (another slackpkg is
running), `stale-lock` (a slackpkg lock file names a process that is not
running; the tool reports it and leaves the file), `config-outdated`,
`no-mirror`, `several-mirrors`, `mirror-unreachable`, `timeout` (no answer
after 120 seconds), `no-slackpkg`, `unrecognised` (the first line of the
output is kept with it), `update-needed` (see below), `flatpak-failed` (Flatpak exited with an error, or
printed a line that is not a ref), `flatpak-timeout` (no answer after 120
seconds), `sbo-failed` (a git or rsync command failed, printed something that
is not recognised, or is missing), `sbo-timeout` (a command was stopped by
its limit, or by the 300-second limit of the whole SBo query), `csb-failed`
(a git command failed, printed something that is not recognised, or is missing)
and `csb-timeout` (a command was stopped by its limit, or by the 120-second
limit of the whole csb query). The last six
are the reason of a failed check only when slackpkg had nothing; otherwise they
are only noted as the Flatpak, SBo or csb part of an available update.

`update-needed` means that slackpkg was not called, or that its answer says nothing
about Slackware. The status file keeps which case it is:

| `detail` | Case | What clears it |
| --- | --- | --- |
| `no-list` | `/var/lib/slackpkg/pkglist` is missing or empty; slackpkg would update its lists instead of checking | a `slackpkg update` as root |
| `old-list` | the stored lists were made with slackpkg+, which is removed or turned off | the same |
| `unknown-marker` | `/var/lib/slackpkg/CHECKSUMS.md5.asc` does not say clearly whether slackpkg+ made it; or it is missing, empty or not readable by you while slackpkg+ is installed | the same; for a file you cannot read, its permissions |
| `other-directory` | slackpkg+ is installed and `WORKDIR` in `slackpkg.conf` is not `/var/lib/slackpkg` | removing slackpkg+, or the standard `WORKDIR` |

On a system without slackpkg+ that has another `WORKDIR`, the check does not look at
the lists and calls slackpkg as usual.

The status file also keeps what is known of the slackpkg+ repositories: `plus` is
`absent` (nothing to say), `none` (no change seen), `changed` or `unknown`, and
`plus_repos` holds the names, separated by commas, when `plus` is `changed`.

### SlackBuilds.org

The check asks which installed `_SBo` packages have a newer version in the
repository that sbopkg is set to use, without root and without running
sbopkg (every option of sbopkg needs root).

**Which repository.** sbopkg's own setting is read from
`/etc/sbopkg/sbopkg.conf` (`REPO_NAME` and `REPO_BRANCH`; the file is read, not
run, and a value in a form that is not understood counts as not readable) and
from `/etc/sbopkg/repos.d/`. It must match the installed release:

| Installed release | The setting of sbopkg must be | Read with |
| --- | --- | --- |
| Slackware -current | `SBo-git current` (Ponce's repository) | `git` |
| Slackware 15.0, 16.0, ... | `SBo <release>` (the official repository) | `rsync` |

The match matters because the official SBo repository is for the stable
release, and -current packages are built from Ponce's, which he updates after
the official weekly update. A package compared with the wrong repository would
be offered an update that does not build, or that downgrades it. When the
setting does not match (another repository such as `SBo master`, no line for
it, another tool, a tag that is not `_SBo`, or an unreadable value), SBo is
`unsupported`: it does not count, the state is not changed, and `status` says
why (`SBo: not checked; ...`). A run skips SBo for the same reason. The check
cannot read root's own `/root/.sbopkg.conf`; the run does, and skips SBo if it
changes the pair.

**The notification for a wrong repository.** So that you do not forget, the
check sends a notification of its own, "SBo updates not checked", whose body
names the repository sbopkg uses and the release, and tells you to set
`REPO_NAME` and `REPO_BRANCH` in `/etc/sbopkg/sbopkg.conf`. It is sent when SBo
first becomes unsupported, and then each time the repository that matches the
release has new changes (the head of Ponce's `current`, or the `ChangeLog.txt`
of the official one), which is about once a week. When sbopkg has no line for
the matching repository at all (for example `SBo 16.0` before sbopkg ships it),
there is nothing to compare, and the notification repeats every 7 days. A
marker that could not be read sends nothing and changes nothing. A
notification that could not be sent is tried again at the next check. It does
not change the state notification.

**What counts as an update.** Only installed packages whose build field ends
exactly in `_SBo`, minus the names in `/etc/sbopkg/blacklist`. A package is an
update only when the repository has a newer version (compared with `sort -V`)
or, at the same version, a newer build. Never a downgrade, so these are listed
by `status` and never counted: a package installed newer than the repository
(`Installed newer than the repository`), a package that is not in the
repository (`Not in the repository`), and a package whose version cannot be
compared, for example one the SlackBuild writes differently in the package
name than in its `.info` file (`Not compared`). Packages with another tag
(`_csb`, `_wsr`, or none) are not looked at.

**Where the data comes from.** A small copy in your own cache,
`~/.cache/slack-update/sbo/` (or under `$XDG_CACHE_HOME`; it must be an
absolute path, mode 700), one directory for each repository. For the git
repository the check runs `git ls-remote` for the head and, when it changed, a
depth-1 partial clone (the server may send the whole tree once). For the rsync
repository it reads the size and time of `ChangeLog.txt` and, when they changed,
fetches `SLACKBUILDS.TXT.gz` and the `.SlackBuild` of each installed package.
When nothing changed it reuses its last answer and runs only the first command.
Every network command runs with `LC_ALL=C` and a limit of 120 seconds, and the
whole SBo query has a limit of 300 seconds; the check never writes outside your
home. A cache that cannot be written, or a network that does not answer, gives
`failed`, never the cached answer. A damaged cache is removed and fetched
again. The rsync repository's GPG signatures are not checked here: the check
only decides whether to notify, and what is built comes from sbopkg's own copy.

### Cinnamon SlackBuilds (csb)

The check asks which installed `_csb` packages have a newer version or build in
the csb repository, `https://github.com/CinnamonSlackBuilds/csb`, without root.
csb has no package index: it has a file `BUILD_ORDER` (the names it builds, in
the order to build them) and one `NAME/NAME.SlackBuild` for each, whose
`VERSION` and `BUILD` lines are read as text and never run.

**Which branch.** The branch follows the installed release:

| Installed release | Branch of csb |
| --- | --- |
| Slackware -current | `master` |
| Slackware 15.0, 16.0, ... | the branch of that name |

When the repository has no such branch (today there is none for 16.0), or the
installed release is not known, csb is `unsupported`: it does not count, the
state is not changed, no notification is sent, and `status` says why (`csb: not
checked; csb has no branch for Slackware 16.0`). The run skips the csb step for
the same reason.

**What counts as an update.** Only installed packages whose build field ends
exactly in `_csb`. A package is an update when its SlackBuild in csb has a newer
version (compared with `sort -V`) or, at the same version, a newer build. Never
a downgrade, so `status` lists and never counts: a package installed newer than
csb (`Installed newer than csb`), a package that csb no longer builds, because
it is not in `BUILD_ORDER` (`Not in csb`), and a package whose version cannot
be read (`Not compared`). A name that csb has added since the last build also
counts as an update, and `status` lists it under `New in csb`; see "Cinnamon
SlackBuilds (csb)" under "Upgrade" for when a name is new.

**Other sources and conflicts.** A name of `BUILD_ORDER` that is installed with
another tag, or with no tag, is not an update and is never built; `status` lists
it under `Installed from another source`, for example `xapp (_SBo)`. When csb
has a newer version than the installed one, it is reported as a conflict
instead:

```
  Conflict: xapp 3.4.0 (_SBo) and 3.4.2 (csb)
```

The same line, the other way round, is shown for an installed `_csb` package
that Slackware itself, or SlackBuilds.org, ships at a newer version (the stock
version is read from the stock lines of the package list of the mirror in
`/var/lib/slackpkg/pkglist`, see "Breakage check"; the SBo version from the cache of the SBo check). A
source that has an older version is not shown. Versions that cannot be compared,
because a build is not a number, are shown. A conflict changes no state, sends
nothing and changes nothing on the system: it is shown for you to decide.

**Where the data comes from.** A small copy in your own cache,
`~/.cache/slack-update/csb/BRANCH/` (or under `$XDG_CACHE_HOME`; it must be an
absolute path, mode 700). The check runs `git ls-remote` for the head of the
branch and, when it changed, a depth-1 fetch; when nothing changed it reuses its
last answer. Every network command runs with `LC_ALL=C` and a limit of 60
seconds, and the whole csb query has a limit of 120 seconds; the check never
writes outside your home and never runs a SlackBuild. A cache that cannot be
written, or a network that does not answer, gives `failed`, never the cached
answer. A damaged cache is removed and fetched again. A `BUILD_ORDER` with a
name that is not a package name (it has a `/`, or starts with a dot) ignores
that name.

The check is not given the packages that the breakage check finds broken: those
are reported by `slack-update broken` and by the run.

### Exit status

| Code | `check` | `status` | `watch` |
| --- | --- | --- | --- |
| 0 | No new updates | No new updates | Normal end, or another `watch` of the same user is already running |
| 1 | Updates available | Updates available | |
| 2 | The check failed, or its result could not be stored; also when run as root, or while an `upgrade` run holds the run lock (no check is made, and a message says so) | The last check failed | Refused: run as root, no state directory (or it cannot be created), the lock cannot be opened, or no session bus |
| 3 | | Unknown: no valid result | |
| 64 | Wrong command line | Wrong command line | Wrong command line |

A notification that could not be sent does not change the exit status of
`check`.

While `slack-update upgrade` is running, a check would take slackpkg's lock and
make a step of the run do nothing. So `check` and `watch` do not check then
(see "Files" under "Upgrade").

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
desktop has no such setting, or does not list the entry (KDE Plasma's
"Autostart" settings show only the entries in `~/.config/autostart`; fact 101),
create the file `~/.config/autostart/slack-update-watch.desktop` with these two
lines:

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
| `check.log` | One line per check: time, state, reason, slackpkg exit code, first output line (after the names of the slackpkg+ repositories that changed or were not reached, if any), and the notification result (`sent`, `failed` or `-`). It is cut to its last 1000 lines when it passes 1100. |
| `check.lock` | Lock that keeps two checks from running `slackpkg` at the same time. |
| `watch.lock` | Lock that keeps one `watch` per user. |
| `modules-notified` | The kernel for which `check` or `watch` last sent the notification about SBo kernel modules to rebuild (see "The summary" under "Upgrade"). |
| `upgrade-exit`, `upgrade-summary.txt`, `upgrade.lock`, `upgrade-broken-before`, `upgrade-python-use`, `upgrade-broken-after`, `flatpak-journal`, `flatpak-user.log` | Files of the last `upgrade` run, described under "Upgrade". |

The locks are released by the system when the process ends, so a killed check
leaves none behind. Deleting `status` is safe: the state becomes `unknown`
until the next check. The SBo cache is in `~/.cache/slack-update/sbo/` and the csb cache in
`~/.cache/slack-update/csb/`, not here; they can be deleted too.

## Upgrade

`slack-update upgrade` runs the stock Slackware update cycle for you, in order,
with checks before it and a summary after it: `slackpkg update`,
`install-new`, `upgrade-all`, `clean-system`, then a check of the kernel and
of the boot loader, then the installed SlackBuilds.org packages when sbopkg is
installed, then the Flatpak installations when Flatpak is installed, and last
the installed Cinnamon SlackBuilds packages when a run is started from a text
console (tty). slackpkg, sbopkg and Flatpak keep their own dialogs: every package
change is still confirmed by you, in their own prompts and in one question of
the tool's own for SBo and one for csb.

```sh
slack-update upgrade [--sudo] [--no-clean-system]
slack-update attach
```

Run it as a normal user, in a terminal of your desktop or on a plain console (tty).
It refuses to run as root.

| Option | Meaning |
| --- | --- |
| `--sudo` | Get root with `sudo` instead of `su`. |
| `--no-clean-system` | Do not run `slackpkg clean-system`. |

This is the first command of slack-update that runs as root, so it runs only
on the configurations that it knows: Slackware -current, GRUB or ELILO on EFI,
and plain slackpkg (no `slackpkg+` and no other plug-in in
`/usr/libexec/slackpkg/functions.d`). On anything else it refuses before it
asks for a password, and says which value it found. Slackware 16.0 is not
supported yet, and LILO is not supported. "ELILO" below says how that boot loader
is recognised; "Test record" says what was tested. See "slackpkg+" for a system
that has it.

The tool is written so that nothing it does not recognise counts as success: a
step is "done" only when the result can be seen, not because slackpkg exited
with 0.

### What it does

A run has three parts.

1. **As you.** The pre-flight checks that need no root (below), then the
   breakage check (`slack-update broken`) as it is before the upgrade.
2. **One root phase.** Root is obtained once, with `su` (the root password) or,
   with `--sudo`, with `sudo` (your password). The root phase is the program
   `/usr/libexec/slack-update/slack-update-root`. It clears its environment,
   sets its own `PATH`, takes the run lock, runs the pre-flight checks again
   (it trusts nothing the first part found), and then runs the steps.
3. **As you again.** The update of your Flatpak installation, the breakage
   check after the upgrade, a `slack-update check` so that `status` is current
   at once, and the summary.

The steps of the root phase, in order:

1. `update`: `slackpkg update`, then `slackpkg check-updates`. The step is done
   only when `check-updates` says that the local copy matches the mirror.
   Then the new ChangeLog entries are shown, then the breakage forecast (see
   "The breakage forecast"), and you are asked whether to continue. Until a
   run finishes `upgrade-all`, `check` and the tray keep
   saying that updates are available. On a system where no run could finish it
   any more (slackpkg+ or another plug-in was installed, the release is not
   -current, or more than one boot loader may be the one used), the packages are
   not counted, and `status` says so.
2. `install-new`: `slackpkg install-new`.
3. `upgrade-all`: `slackpkg upgrade-all`. When slackpkg upgrades itself (exit
   code 50), the pre-flight checks run again and `upgrade-all` runs once more.
   A second exit 50 is a failure.
4. `clean-system`: `slackpkg clean-system`, only when the guard allows it (see
   "The `clean-system` guard"). `--no-clean-system` skips it.
5. The kernel and boot loader check, also when an earlier step failed.
6. `sbo`: the SBo packages that have an update, through sbopkg. See
   "SlackBuilds.org (sbopkg)" below.
7. `flatpak-system`: `flatpak update --system`. See "Flatpak" below.
8. `csb`: the installed `_csb` packages that csb has changed or that the
   breakage check found broken, built from source one at a time, the last step
   of the root phase. See "Cinnamon SlackBuilds (csb)" below. It runs only from
   a text console (tty).

After the root phase, as you, comes `flatpak-user`: `flatpak update --user`.

After the package steps the tool compares `/etc/slackpkg/blacklist` with the
copy taken before the run, and reports every line that is gone.

### The breakage forecast

The forecast is a block of text in the step `update`. It appears after the new
ChangeLog entries (when you leave `less` with `q`) and right before the question
`Continue with the upgrade? [y/n]`, so that you can read it before you decide. It
is made by the root phase, which compares two versions of Python.

- The first comes from the breakage check before the upgrade (`slack-update
  broken`), which runs as you. It asks the first `python3` in your `PATH` for its
  version, and lists the third-party packages that use that version: those with
  files in its directory (`/usr/lib64/python3.12`, for example), and those with a
  program or library that needs its library `libpython3.12`. The version and the
  list are the "Python data" that the root phase gets.
- The second is the version of `python3` in the package list that `slackpkg
  update` has just fetched.

The first `python3` in your `PATH` is normally the one of the installed `python3`
package. It can be another one, from conda, pyenv or `~/.local/bin` for example.
So the root phase first checks that the version found is the version of the
installed `python3` package; when it is not, no forecast is made.

Why it matters: when Python goes from 3.12 to 3.14, a third-party package that
installed its Python files under `python3.12` stops working, and nothing in the
upgrade rebuilds it. Without the forecast you see that only after the upgrade, in the
breakage check. With it you can say `n` and postpone the upgrade until you are ready
to rebuild.

**Only a change of the Python version is forecast.** A library that the new packages
no longer ship, or any other breakage, is not: the breakage check after the upgrade
still finds those. The forecast makes no time estimate and has no part in `check`,
`watch` or the tray. It can also name a package that will not break: `ldd` lists the
libraries a program needs through other libraries too, so a program that only needs
a Slackware library which itself needs `libpython3.12` (such as `liblldb` of LLVM)
is named, although that library keeps its name when Slackware rebuilds it for the
new Python.

If the version of `python3` in the new package list is the same, or if
`python3` is blacklisted in `/etc/slackpkg/blacklist` (slackpkg does not upgrade
it), one line says so. If Python changes and no third-party package uses the old
version, one line says that too. Otherwise the block names the old and the new
version, says how many packages are expected to break, and lists them in up to three
groups, each with what you do after the upgrade:

- **SBo** (tag `_SBo`, from SlackBuilds.org): "To rebuild by hand after the upgrade
  (SBo)", with the command to run as root when sbopkg is installed, and the names
  alone when it cannot be given. When SlackBuilds.org has a new version of one of
  them, the step `sbo` of the same run updates it after the upgrade, and that
  repairs it: the summary at the end of the run then leaves it out of its command.
  The forecast still lists it, because the SBo updates are known only at that step.
- **csb** (tag `_csb`, from Cinnamon SlackBuilds): "Rebuilt by the step csb of this
  run (from a text console (tty))": when you answer `y`, the step `csb` of the
  same run rebuilds them, with the other csb packages, after a `y` of its own to
  `Build and install these packages? [y/n]`. It runs only from a text console (tty):
  the full-screen text login that `Ctrl+Alt+F2` opens (in a virtual machine the keys
  may be taken by the host; the README says how). When the run was started from a
  graphical session the group says "Not rebuilt by this run, started from a graphical
  session: run slack-update upgrade again from a text console (tty) after it".
  When a terminal attached to the run is not a text console, such as an ssh
  login, it says "Not rebuilt by this run, as a terminal attached to it is not a
  text console (tty)", as the step `csb` is then skipped at its question.
- **Others** (any other tag, or none): "To rebuild from their source after the
  upgrade". slack-update does not build them.

An example, for a run from a text console (tty):

```
Breakage forecast: python3 goes from 3.12 to 3.14 if it is upgraded.
These 2 third-party packages use Python 3.12 and are expected to break.

To rebuild by hand after the upgrade (SBo):
  libpeas

Rebuilt by the step csb of this run (from a text console (tty)):
  cinnamon

Only a change of the Python version is forecast; libraries that the new packages
no longer ship are not.
```

Answering `n` ends the run as cancelled at the step `update` with nothing installed;
the new ChangeLog entries stay pending, so `status` and the tray still say that
updates are available, and the next `slack-update upgrade` shows the forecast
again. The forecast `_csb` packages join the build set of the step `csb` only after a
`y`. The block is also saved as `breakage-forecast` in the run directory.

When no forecast could be made, one line says "not made" and why, and the question
follows as before. The reasons are:

- the front end gave no Python data;
- the breakage check before the upgrade did not finish, or its Python data could not
  be read;
- the Python version that the breakage check found is not the version of the
  installed `python3` package (another `python3` comes first in your `PATH`);
- no `python3` package is installed, `python3` is installed at more than one
  version, or the version of the installed one cannot be read;
- the new package list cannot be read, has no `python3`, has `python3` at more than
  one version, or its version of `python3` cannot be read.

### Every command run as root

All of them run inside the root phase, with `LC_ALL=C`, in the order below.
`slackpkg` is run as `/usr/sbin/slackpkg`, inside `script`, so that its dialogs
keep a terminal while its output is recorded.

| Command | When |
| --- | --- |
| `su root -c ...` or `sudo -- ...` | Once, to start the root phase. |
| `slackpkg update` | Step `update`. |
| `slackpkg check-updates` | Right after `update`, to confirm it. |
| `less` | Shows the new ChangeLog entries, when output goes to a terminal. It runs with `LESSSECURE=1`, so it has no shell escape. Its bottom line names the keys: Space for the next page, `b` to go back, `q` to go on to the question. At the end it shows `(END)`. Only `q` goes on, so a key pressed once too often cannot answer the question. |
| `slackpkg install-new` | Step `install-new`. |
| `slackpkg upgrade-all` | Step `upgrade-all`; a second time after exit 50. |
| `slackpkg -dialog=off -batch=on -default_answer=n clean-system` | The guard of `clean-system`. It only lists the candidates and removes nothing. |
| `slackpkg clean-system` | Step `clean-system`, only when the guard says every candidate is former stock. This is the one you answer. |
| `sbopkg -r` | Step `sbo`: syncs root's local copy of the SBo repository. |
| `git ls-remote`, or `rsync` of `ChangeLog.txt` | Step `sbo`, after the sync: reads whether the local copy is at the state of the remote repository. Which of the two depends on the repository of sbopkg. |
| `sbopkg -B -e stop -d NAME` | Step `sbo`, once for each package in the build set: downloads its sources. |
| `sbopkg -B -e stop -i NAME` | Step `sbo`, once for each package in the build set: builds and installs it. |
| `flatpak update --system` | Step `flatpak-system`, only when Flatpak has pending updates for the system installation. Flatpak asks its own question (see "Flatpak"). |
| `git clone`, `git fetch`, `git reset --hard`, `git clean -dfx`, `git ls-remote` | Step `csb`: bring root's own copy of csb, `/var/lib/slack-update/csb`, to the head of its branch, and read that head. They run as root with `LC_ALL=C`, and a transfer slower than 1000 bytes a second for 60 seconds is given up. |
| `sh ./NAME.SlackBuild` | Step `csb`, once for each package in the build set, in its directory of that copy. The SlackBuild downloads its source itself, as root (see "Cinnamon SlackBuilds (csb)"). |
| `upgradepkg --install-new --reinstall FILE` | Step `csb`, once for each package built, with the one package its SlackBuild wrote. |
| `update-grub` | Only when you answer yes to "Run update-grub now?" (see "Kernel and boot loader"). The tool does not run it with ELILO. |
| `rm`, `cp`, `sync` and `mv` on the EFI partition, and `cmp` of the copies | Only with ELILO, and only when you answer yes to "Copy these files to the EFI partition now?" (see "ELILO"). `rm` is only for files called `NAME.slack-update`, where `NAME` is that of the kernel or the initrd of the default entry. |

The root phase also reads `df`, `uname -r` and `find` to check the free space,
the running kernel and the `.new` files, and asks Flatpak which refs are pending
and which are installed. It runs `grep` on the package database to find the
installed kernel packages. Before `clean-system`, to tell the former stock packages, it
runs `awk` on the package list and `grep` on the ChangeLog, and after `update` it runs
`awk` on the new ChangeLog to write the new entries that it shows. In the step `csb`
it also runs `tmux list-clients` on the socket of the run's tmux server, and `pgrep -x cinnamon`, both only to read.
When the EFI partition has an ELILO configuration it also reads the EFI variables
with `od`. With ELILO, every run whose `elilo.conf` is understood reads the kernels and the
initrds of `/boot` and of the default entry on the EFI partition with `cmp`, and the
latter with `sha256sum` too. To find them it also runs `stat` and `readlink` for the
mounts and the disks, `head` and `tr` on `elilo.conf`, and `awk` on the package list
to tell a stock kernel package. The pre-flight does so as you, where you can read them.
That writes nothing.
`flatpak update --user` does not run as root: it runs in the third part, as you.

What the root phase writes itself: `/var/lib/slack-update/run.lock` and
`run-state`, and the run directory under `/var/log/slack-update`. In the run
directory it copies three files (`blacklist`, `mirrors` and `slackpkg.conf` of
`/etc/slackpkg`) and writes `packages-before`, `kernel-before`,
`ChangeLog-first-line`, `breakage-forecast`, the journal and the logs, and
`kernel-by-hand.txt` when the kernel check needs something from you. After the
run it removes the
oldest `run-*` directories of `/var/log/slack-update` beyond the last 50, and
nothing else there. With ELILO, and after your yes, it replaces the kernel and the
initrd of the default entry on the EFI partition, those that differ. It never
writes in a user's home.
slackpkg and pkgtools write what they always write: the package database,
`/var/lib/slackpkg`, `/etc` (the `.new` files), the packages and, in `update`,
root's GnuPG keyring (see below).

`slackpkg update` also imports the Slackware key into root's keyring whenever
the keyring lacks it, whatever `CHECKGPG` says. It then contacts
www.slackware.com, may ask whether to take the key from the mirror, and writes
`~/.gnupg` of root. This happens once, in `update`, and only when the key is
missing.

### Every question it asks

| Question | From | When | No means |
| --- | --- | --- | --- |
| `Continue anyway? [y/N]` | you | For each pre-flight warning | The run does not start (exit 3). |
| `Continue without the comparison? [y/N]` | you | The breakage check before the upgrade did not finish | The run does not start (exit 3). |
| The root password (`su`) or your password (`sudo`) | su, sudo | Once, when the root phase starts | |
| `Continue anyway? [y/N]` | root phase | A warning that only the root phase found, or found after slackpkg upgraded itself | The run does not start; after a self-upgrade it ends as cancelled. |
| `Continue with the upgrade? [y/n]` | root phase | After `update`, once the new ChangeLog entries were shown, and just after the breakage forecast (see "The breakage forecast") | With `n`, the run ends as cancelled at step `update`, and nothing was installed yet. There is no default: anything but `y` or `n` asks again. |
| Whether to take the Slackware key from the mirror (when slackpkg cannot reach www.slackware.com) | slackpkg | In `update`, only when root's keyring lacks the key | slackpkg does not import the key; see slackpkg's own message. |
| slackpkg's own dialogs and prompts | slackpkg | In `install-new`, `upgrade-all` and `clean-system` | See "Skipping a step, and stopping". |
| `Build and install these packages? [y/n]` | root phase | In `sbo`, after the table of the packages, when at least one can be built | With `n`, the step is "declined" and the SBo updates stay pending. There is no default: anything but `y` or `n` asks again. |
| sbopkg's own questions | sbopkg | In `sbo`, rarely: see "SlackBuilds.org (sbopkg)" | See sbopkg's message. |
| `Build and install these packages? [y/n]` | root phase | In `csb`, after the table of the packages, when at least one can be built and every terminal attached to the run is a text console (tty) | With `n`, the step is "declined" and the csb updates stay pending. There is no default: anything but `y` or `n` asks again. |
| `Proceed with these changes to the system installation? [Y/n]` (and `... to the user installation? [Y/n]`) | Flatpak | In `flatpak-system` and `flatpak-user`, when updates are pending | No (or end of input) leaves the updates pending; the step is "declined". **Enter means yes.** |
| `Run update-grub now? [y/N]` | root phase | The check of the kernel failed on something `update-grub` can fix | The kernel check is "declined" and the run fails at step `kernel`. |
| `Copy these files to the EFI partition now? [y/N]` | root phase | With ELILO: after a kernel change, or when the check is owed, its default entry does not boot the installed kernel, and the copy can be made (see "ELILO") | Nothing is written on the EFI partition. The kernel check is "declined" and the run fails at step `kernel`; the next run asks again. |
| `Press Enter to close.` | session | At the very end, so that the summary stays on the screen | |

A warning you confirmed in the first part is passed to the root phase and not
asked again. Only `y` or `Y` means yes; anything else, or the end of the input,
means no.

### Flatpak

Flatpak is updated after the slackpkg steps, and only when `/usr/bin/flatpak`
exists. Without it, slack-update prints nothing about Flatpak: no step, no
question and no line in the summary.

- `flatpak-system` is the last step of the root phase and updates the system
  installation as root.
- `flatpak-user` runs next, as you, before the breakage check after the
  upgrade, and updates your own installation.

Neither step runs after a failed or cancelled slackpkg step, or when the check
of the kernel failed; they are then `skipped`. `flatpak-user` also runs only
when the root phase ended as completed or completed with warnings and
`flatpak-system` was not cancelled. Each step first asks Flatpak which refs are
pending (masked refs are not counted). When none is, the result is `nothing`
and no question is shown.

Flatpak keeps its own question. The tool never uses `-y` or `--noninteractive`,
so you see the list of changes and any new permissions an application would get
(for example `New ... permissions: network`) before anything is installed. The
question is `[Y/n]`: **Enter means yes**, unlike the questions of slack-update,
none of which takes Enter as yes. Read the list before you press Enter. `n`, or
the end of the input, declines. Keys typed while the step is still querying are
discarded before Flatpak starts, but a key typed in the moment between Flatpak's
start and its question can still answer it, so do not type during this step
until the question is on the screen.

The results of a Flatpak step are `done` (at least one installed ref changed),
`nothing`, `declined` (you answered no), `unchanged` (Flatpak exited with 0 but
changed nothing, and the summary names the refs still pending), `skipped`,
`failed` and `cancelled`. A failed Flatpak step does not turn the run into a
failed one and does not hide the result of the kernel check: the run is
"completed with warnings". Ctrl+C in a Flatpak step cancels that step only: the
slackpkg steps are over, so the run is "completed with warnings" (exit 1). After
a cancelled `flatpak-system`, `flatpak-user` is `skipped`, because you asked to
stop.

The system step is in the journal of the run (`flatpak-system.log` in the run
directory holds what Flatpak printed). The user step cannot write there, so its
journal is `flatpak-journal` in your state directory, with the same fields and
the name of the run directory added, and its log is `flatpak-user.log`; the
journal keeps its last 200 lines.

Only the default system installation and your own installation are updated.
The installations of other users, and extra system installations declared in
`/etc/flatpak/installations.d/`, are not; each user updates their own with a
run of their own.

### SlackBuilds.org (sbopkg)

SBo packages are upgraded after the slackpkg steps and the kernel check, so
that each is built against the libraries the run has just installed, and before
Flatpak, so that the SBo packages Flatpak needs (`flatpak`, `ostree`,
`bubblewrap`) are current when it runs. Without `/usr/sbin/sbopkg`, or with no
installed `_SBo` package, slack-update prints nothing about SBo: no step, no
question and no line in the summary.

The step is skipped (and says why) after a failed or cancelled slackpkg step,
when the kernel check failed or was declined, on a separate root, and when the
configuration of sbopkg does not fit: the root phase reads sbopkg's setting as
root sees it (`/etc/sbopkg/sbopkg.conf`, then `/root/.sbopkg.conf`) and applies
the same table of repository and release as the check ("SlackBuilds.org" under
"Update check"). A fixed `QUEUEDIR=` in either file also skips the step,
because the run must give sbopkg an empty queue directory of its own.

What the step does:

1. **Sync.** `sbopkg -r`, with the terminal. The step goes on only when root's
   local copy then equals the head of the remote repository (git) or its
   `ChangeLog.txt` (rsync), read as the check reads it; otherwise it fails and
   builds nothing. Another sbopkg running (its lock file is
   `/var/run/sbopkg.pid`) fails the step and no later package is tried; the tool
   never removes that file. sbopkg's sync deletes files left inside its own
   tree (`git clean`), so keep nothing there.
2. **The build set.** The packages that have an update, and the SBo packages
   they need (the `REQUIRES` of the `.info` files, read recursively, in
   dependency order, each once). The table below says what happens with each
   dependency. When no update remains, the step is `nothing` and asks nothing.
3. **Table and question.** A table lists each package to build, with its
   installed and new version-build and why it is built (an update, rebuilt as a
   dependency of another, or new and needed by another), then "Notes" lines for
   what is not built or not touched. Then one question, `Build and install these
   packages? [y/n]`, with no default: anything but `y` or `n` asks again. Input
   typed before it is discarded.
4. **Download.** `sbopkg -B -e stop -d NAME` for each package, one at a time. A
   source that is not in `SRCDIR` (`/var/cache/sbopkg`) with the right MD5 sum
   afterwards makes the package `source-missing`, whatever sbopkg's exit code
   was; the summary then gives its URL and the directory, so that you put the
   file there by hand. Packages that need it are skipped.
5. **Build and install.** `sbopkg -B -e stop -i NAME` for each package, in
   order, one invocation each, with `QUEUEDIR` set to an empty directory of the
   run, so that sbopkg's queue question can never appear and none of your queue
   files is used. `-B` is safe because you confirmed at step 3. Your sbopkg
   build options (`options.sbopkg`) apply as they always do.
6. **Judge.** A package is `done` only when `/var/log/packages` holds
   `NAME-NEWVERSION-ARCH-NEWBUILD_SBo` (for a kernel-module package,
   `NAME-NEWVERSION_KERNEL-ARCH-NEWBUILD_SBo`) and that entry was written by
   this invocation; the exit code of sbopkg is not used. Any other outcome is
   `failed` (its log is `sbo-NAME.log` in the run directory), and every package
   that needs a failed one, directly or not, is `skipped` with its name; the
   others go on.

| Dependency of an update | What happens |
| --- | --- |
| Installed with `_SBo`, repository version not older | Rebuilt before the package that needs it, even at the same version. |
| Installed with `_SBo`, repository version older | Not rebuilt (it would be a downgrade); listed as held. |
| Not installed, in the repository | Installed new before the package that needs it. |
| Installed from another source (stock, `_csb`, any other tag, or no tag) | Never touched; listed as skipped with its source in the notes under the table, so that you know the update is built against that build. What it needs itself is not looked at. |
| In `/etc/sbopkg/blacklist` and installed | Never touched; listed as blacklisted. |
| In the blacklist and not installed | The package that needs it is not built. |
| Not installed and not in the repository | The package that needs it is not built; the missing name is listed. |
| Not installed, in the repository, with a version or build that is not recognised | Not built, listed as "version not recognised"; the package that needs it is not built. |
| `%README%` | Listed as "see the README of NAME". |

What only a package that is not built needed is not built either. A dependency
loop fails the step before anything is built and names the packages in it. A
package whose download is `UNSUPPORTED` or `UNTESTED` for this architecture is
listed as not for this architecture and not built, and the packages that need it
are skipped.

**Kernel modules.** While a restart is pending for a new kernel, installed by
this run or by an earlier one (the running kernel is not an installed one), a
package of the set with files under `lib/modules/` is not built: it would be
built for the running kernel. The notes say "restart first", and the packages
that need it are not built either. After the restart the next run builds it.
When every update is blocked in this way (or for any of the reasons above),
the step shows the table of the notes, asks nothing, and is `skipped`; it comes
back at each run until the repository changes or the cause is gone.

**sbopkg keeps the terminal.** In the download and build steps sbopkg runs under
`script`, attached to your terminal, as slackpkg does, and its output is
recorded in `sbo-NAME.log`. sbopkg 0.38.3 still asks a question in three cases
even with `-B -e stop` (a download marked `UNSUPPORTED` or `UNTESTED`, a built
package not owned by root, and a missing directory when `MKDIR_PROMPT` is on),
and each question waits forever without an answer. They are shown, and the run
waits for you. A package whose download is marked `UNSUPPORTED` or `UNTESTED`
never reaches the first one, as above.

The results of a package are `done`, `failed`, `source-missing` and `skipped`.
The results of the step:

| Result | When | Effect on the run |
| --- | --- | --- |
| `done` | Every package of the set is `done`. | None. |
| `nothing` | No SBo package has an update. | None. |
| `declined` | You answered no. | None; the updates stay pending. |
| `incomplete` | Some packages are `done`, others are not. | Completed with warnings. |
| `failed` | No package is `done` because of a failure, or the sync or the set failed. | Completed with warnings. |
| `skipped` | A skip condition above, or every update blocked. | None. |
| `cancelled` | A signal (`Ctrl+C`) during the step. | Completed with warnings; `flatpak-system` and `flatpak-user` are skipped. |

A failed SBo step does not turn the run into a failed one and does not hide the
result of the kernel check, like a failed Flatpak step: the slackpkg steps are
over. After the run, the update check counts SBo again.

The step has a line in the journal, and one `sbo:NAME` line for each package;
`sbo-results` in the run directory holds the result of each package and note.

### Cinnamon SlackBuilds (csb)

The csb packages are rebuilt last, after everything else in the run, because a
rebuild of Cinnamon replaces the files of the desktop that may be running. The
step is meant for a run started from a **text console (tty)**: the full-screen
text login, not a terminal window of the desktop (`Ctrl+Alt+F2`, log in,
`slack-update upgrade`; the README has the steps). Without an installed `_csb`
package, slack-update prints nothing about csb: no step, no question and no
line in the summary.

**When the step is skipped,** and says why in the summary:

- The run was started from a graphical session (`DISPLAY` or `WAYLAND_DISPLAY`
  is set), and so always when it was started from the tray icon: everything
  else is done. When csb packages are pending (the update check after the run
  found csb updates, or the breakage check before it found broken `_csb`
  packages), "Next" says "csb updates are pending: run slack-update upgrade
  from a text console (tty)".
  When it is known that there was nothing to do, the summary at the end of the
  run says `nothing` ("no csb update is pending; csb packages are built only
  from a text console (tty)") instead of `skipped`: the update check after the run
  found no csb update, and the breakage checks before and after it finished and
  found no broken `_csb` package. The summary of the root phase, printed before
  those checks, and the recorded result (`result_csb`) say `skipped` in both
  cases.
- A terminal that is not a text console (tty) is attached to the run's tmux session
  at the question, for example `slack-update attach` from a terminal of the
  desktop, or from an ssh login: the tool cannot tell those apart, and any
  pseudo-terminal counts as not a console. When nobody is attached it is skipped
  too, because someone could attach from the desktop and answer; and when tmux
  cannot list the attached terminals, with its exit code and its messages in
  `csb-tmux.log` of the run directory. Once you have answered yes, the step goes
  on even if a terminal attaches later. "Next" then says what it says for a
  graphical session.
- csb has no branch for the installed release (see "Cinnamon SlackBuilds (csb)"
  under "Update check"), or there is less than 4 GiB free in
  `/var/lib/slack-update` while there is something to build.
- The run stopped or a slackpkg step failed or was cancelled, the kernel check
  failed or was declined, or you stopped the SBo or Flatpak step.
- On a separate root without a csb repository of its own (tests only).

**What the step does:**

1. **Sync.** Root keeps its own copy of csb in `/var/lib/slack-update/csb`, a
   `git clone` made and owned by root. The step clones it, or fetches the branch,
   resets it to the fetched head and runs `git clean -dfx`, so that nothing left
   by an earlier build stays. It goes on only when the head of the copy equals
   the head that `git ls-remote` reports in the same step. Everything that is
   built comes from that copy, never from a download in your home or in `/tmp`.
2. **The build set,** worked out again from that copy, in the order of
   `BUILD_ORDER`:
   - each installed `_csb` package that csb has newer (an update);
   - each `_csb` package that the breakage check before the run found broken (a
     `missing-lib` or `python-dir` finding in `upgrade-broken-before`), rebuilt
     at the version csb has when that is the installed one; a package that is
     both an update and broken is listed once, as an update;
   - each name that csb has added: a name of `BUILD_ORDER` that was not in the
     `BUILD_ORDER` of the last build (recorded in
     `/var/lib/slack-update/csb-built`) and is not installed from any source, so
     that an update that brings a new dependency can complete. On the first
     run, with no record, a name is new when it is not installed and no package
     of that name was ever removed or upgraded away (a package you removed on
     purpose stays out). A new name whose SlackBuild gives no version in the
     usual form is not built, and `status` lists it as not compared.
3. **Table and question.** A line names the branch and the commit of the copy
   (`csb master at 0123abc`). A table lists each package with its installed and
   new version-build and why (update, broken or new), then a "Not built" list, then
   the commits of csb since the last build when they are known, then one
   question, `Build and install these packages? [y/n]`, with no default. When a
   Cinnamon session is running, the table says to close it first: the build
   replaces its files. It does not refuse. Input typed before the question is
   discarded.
4. **Build and install.** For each package, in order: `sh ./NAME.SlackBuild`
   in its directory of the copy, with `TMP` and `OUTPUT` in a work directory of
   the run, `/var/lib/slack-update/csb-work/run-<time>/`, owned by root, mode
   700; then `upgradepkg --install-new --reinstall` of the one package
   `NAME-VERSION-ARCH-BUILD_csb` that the SlackBuild wrote there. The tool runs
   the SlackBuilds itself, not csb's `build-cinnamon.sh`. Nothing is built in
   `/tmp` or in a home directory.
5. **Judge.** A package is `done` only when `/var/log/packages` holds
   `NAME-VERSION-ARCH-BUILD_csb`, written by this invocation, at the version and
   build of csb; the exit code of the SlackBuild is not used. A SlackBuild that
   exits 0 and writes no package, or one with another version, is `failed`
   (its log is `csb-NAME.log` in the run directory).
6. **Stop at the first failure.** csb has no list of what a package needs, so
   the tool cannot tell which later packages need the failed one: every later
   package is `skipped`, with the name of the failed one, as `build-cinnamon.sh`
   does.

After a step with at least one package `done`, the head is recorded in
`/var/lib/slack-update/csb-built`: the commit and the time, then the names of
`BUILD_ORDER` at that head, less the new names that were not built, so that a
new package left out by a failure stays new for the next run. The work
directory is removed when every package was `done`; after a failure it is kept
until the next csb step, and "Next" names it.

**What is never built.** Only a package installed with the tag `_csb` is built
over. A name of `BUILD_ORDER` installed with another tag (`xapp` and
`libgnomekbd` from SBo, on the test machine), or from stock Slackware, is not
touched: the table names it under "Not built" with its source. So are a package
installed newer than csb, a package csb no longer builds, a package that
`broken` named that is not an installed `_csb` package, and a name of
`BUILD_ORDER` that is not installed and is not new. Never a downgrade.

**The sources are downloaded as root, without a checksum.** Each csb SlackBuild
downloads its own source with `wget` while it runs, as root, and csb gives no
MD5 or SHA sum to check it against: the source is trusted as downloaded.
This is the one place where slack-update runs something fetched from the
network as root: the SlackBuilds come from the csb head that the step synced,
and the sources from the URLs they name. Read
`https://github.com/CinnamonSlackBuilds/csb` and decide whether you trust it
before you answer yes.

The results of a package are `done`, `failed` and `skipped`. The results of the
step are those of the table under "SlackBuilds.org (sbopkg)" (`nothing`: no
csb package needs a build), with `incomplete` when some packages are `done`
and others are not, and the same effect on the run. A failed csb step does not
turn the run into a failed one, does not hide the result of the kernel check,
and leaves the breakage check after the run as it is. `declined` leaves the
csb updates pending. A package broken by this very run's slackpkg upgrade is
found only by the breakage check after the root phase: "Next" then says to run
`slack-update upgrade` again from a text console (tty), and that run's check before it
finds the package and the step rebuilds it.

The step has a line in the journal, and one `csb:NAME` line for each package;
`csb-results` in the run directory holds the result of each package and note.

### Pre-flight checks

Each check is a **block** (the run does not start), a **warn** (you are asked)
or **info** (shown, the run goes on). The first part runs the checks that need
no root and refuses before the password is asked for; the root phase runs all
of them again.

| Check | Level |
| --- | --- |
| The command is run as root | block |
| The root phase, or a directory above it, is not owned by root or can be written by group or others (tested before the password only) | block |
| The configuration is not a supported one (release, boot loader, slackpkg variant) | block |
| Another run is in progress (the run lock) | block |
| A slackpkg lock exists in `/var/lock`, whether its process runs or not | block |
| No mirror is selected, or more than one | block |
| The mirror release differs from the installed release | block |
| `slackpkg.conf` is outdated (`slackpkg new-config`) | block |
| `BATCH=on` or `DEFAULT_ANSWER=y` in `slackpkg.conf` | block |
| Less than 5 GB free in slackpkg's `TEMP` directory or in `/` | block |
| Between 5 and 10 GB free there | warn |
| The releases changed since the last completed run | warn |
| A tagged package that no line of `/etc/slackpkg/blacklist` covers | warn |
| The running kernel is not the installed kernel (a reboot is pending) | warn |
| The previous run did not finish | warn |
| `CHECKGPG=off` | warn |
| A graphical session; no AC power; `.new` files left from before | info |
| The kernel check is owed, with GRUB and with ELILO: do not restart the machine before this run has checked the kernel and the boot loader again, and why (see "Kernel and boot loader"). Not when ELILO boots an old kernel, which the next row says | info |
| With ELILO: `elilo.conf` is not understood; do not restart the machine yet, as ELILO does not boot the installed kernel of the package that its default entry follows; what ELILO boots is not the kernel of an installed package with its modules and initrd; after a kernel change the copy to the EFI partition is yours, and why (see "ELILO") | info |

The mirror is the one line of `/etc/slackpkg/mirrors` that slackpkg itself
uses, read by slackpkg's own rule: blanks at both ends are removed, a line with
a blank inside is dropped, only a known URL scheme counts, and a final `/` is
added when it is missing. So a line without the final `/` is fine, but a line
with a blank or a `# comment` after the URL is not a mirror for slackpkg, and
so not for this tool.

**Settings of `slackpkg.conf`.** slackpkg reads its configuration as a shell
script. This tool does not run it: it reads `BATCH`, `DEFAULT_ANSWER`,
`CHECKGPG`, `TEMP` and the version of the file (`SLACKCFVERSION`) line by line,
and understands only the plain forms `KEY=value`, `KEY='value'` and
`KEY="value"`, with an optional `export ` in front and an optional `# comment`
after. A value without quotes may hold only letters, digits and `_ . / : @ %
+ , = -`; a value in double quotes may not hold `$`, a backquote or a
backslash. Any other form that assigns one of these keys (`BATCH+=on`,
`BATCH=$MODE`, `BATCH=on; ...`) makes the check **fail closed**. You see a
line such as `slack-update: BATCH in slackpkg.conf is set in a form this tool
cannot read`, as a block (for `CHECKGPG` as a warning). Nothing was run.
Rewrite that setting in a plain form, for example `BATCH=off`, and run again.
A key that is not set at all is fine: the default is used.

### Skipping a step, and stopping

In the dialog of slackpkg, **confirm with nothing selected** to skip that one
step. slackpkg then changes nothing, the tool records the step as "declined",
and the run goes on with the next step. Declining `upgrade-all` does not skip
`clean-system`.

**Cancel** or `Esc` in the dialog, or `Ctrl+C`, stops the whole run: it ends as
**cancelled** at that step, and no further slackpkg step runs. (A Cancel counts
as cancelled only when slackpkg reported no error and changed nothing; else the
step has failed.) The kernel check
and the breakage check after the upgrade still run, and the summary is shown.
When you cancel by mistake, the summary says how to skip a step instead, and
`slack-update upgrade` can be run again.

A step that fails also stops the slackpkg steps after it; the kernel check and
the summary still follow. A step whose output says "Another instance of
slackpkg is running" has failed, whatever slackpkg's exit code was; it is never
counted as declined.

### The `clean-system` guard

`clean-system` is on by default: on -current, packages are dropped often, and
their old libraries can hide a breakage until much later. Before it runs, the
tool lists the candidates with slackpkg's dry run (the `-dialog=off -batch=on
-default_answer=n` line above). The step runs only when every candidate is
**former stock**: it has no tag, its name is not in the stock list, and the
ChangeLog says `Removed.` for exactly that name, version, architecture and
build. If a candidate is not, or if the list is not what the tool expects, the
step is skipped, the run is "completed with warnings", and the tool names each
package and the line that would keep it from being removed:

```
slack-update: clean-system was skipped: it would remove packages that are not known to be former stock:
slack-update:   foo-1.2-x86_64-1_SBo (the blacklist line that covers it: [0-9]+_SBo)
slack-update: If a package is yours, add its line to /etc/slackpkg/blacklist; if you know it is an old stock package, remove it with removepkg.
```

A line of the blacklist is an extended regular expression, so a `+` that
belongs to the name or to the tag is written `\+` in the line the tool shows.
The `+` of the `[0-9]+` quantifier stays as it is. For the package
`libfoo++-1.0-x86_64-1` the line is `libfoo\+\+`; for a tag `_c++` it is
`[0-9]+_c\+\+`. Copy it as it is shown.

`--no-clean-system` skips the step too, but it is your choice, so it does not by
itself make the run "completed with warnings".

### Kernel and boot loader

A kernel change is a change, between the package databases before and after the
run, in a package that ships a file `/boot/vmlinuz*`. After one the tool checks
that `/boot/grub/grub.cfg` is newer than the new kernel package and has a
`linux` line for its version, that `/lib/modules/<version>` exists, and that
`/boot/initrd-<version>.img` exists. The kernel package normally runs
`update-grub` itself, and then nothing more is done. This is the check with GRUB;
"ELILO" below has the other one.

- When only `grub.cfg` is wrong (too old, or no `linux` line for the version),
  the tool offers `update-grub`, asks `Run update-grub now?`, and checks again.
- When the modules directory or the initrd is missing, `update-grub` could not
  fix it, so it is **not** offered. The step fails at once, and the summary says
  not to restart the machine and prints the commands to fix it by hand:
  `update-grub`, `geninitrd` for the initrd, and reinstalling the kernel
  package for its modules.
- When you answer no, or `update-grub` fails, or the check still fails after it,
  the step fails the same way.

The commands are also in a file (see "The file with the commands").

A new kernel that passes the check makes the run "completed with warnings",
because the machine must be restarted to use it.

A kernel check that failed or was declined is not forgotten, and neither is a
run that did not finish (it may have installed a kernel and stopped before the
check): the next run checks every installed kernel in the same way, even when
no kernel package changes in it, offers `update-grub` in the same way, and
fails at step `kernel` in the same way. A restart is then counted only when a
kernel changed in that run or the running kernel is not an installed one.

So when you have fixed it by hand, **run `slack-update upgrade` again before you restart**
(with `--sudo` when you use sudo), as yourself and not as root: it checks the kernel again
even when you deselect every package or nothing is left to upgrade, and says `ok` when
it is right (with ELILO and versions in the names of its files, it says `ok` when the copy
and the edit of `elilo.conf` that its texts gave are right; see "ELILO"). The texts of the run say so after what
to do, in the file of the commands and in the line after the session.

Before that run asks anything, a `Note:` says so, in both parts: "do not restart the
machine before this run has checked the kernel and the boot loader again", with why, and
what that run said when it is short (which can be put right since). When a warning then asks whether to go on although a
reboot is pending, answer yes: the restart is what has to wait. The note comes also when
you have put the files right by hand since: the run sees it, and the note is gone in the
next one.

### ELILO

With ELILO the kernel and the initrd that the firmware can read are copies on the EFI
partition (`/boot/efi`). `eliloconfig` made them once, and nothing of Slackware copies a
newer kernel there. After a kernel upgrade the copies would still be the old kernel, whose
modules are gone. This section says what slack-update does about it.

**When ELILO is accepted.** Files on the disk do not tell which boot loader is used, so
the tool reads the EFI variables (no root is needed; `efibootmgr -v` shows the same). It
accepts ELILO when all of this holds:

- the entry that the machine was booted from starts an `elilo*.efi` (not
  `elilo-ia32.efi`) in a directory below `EFI/` other than `EFI/BOOT`, and has no
  optional data (arguments for ELILO);
- that directory has an `elilo.conf` or an `elilo-x86_64.conf`;
- the file is on a GPT partition, the one that is mounted as vfat on `/boot/efi`;
- the entry is in `BootOrder`, no active entry before it there starts another
  `elilo*.efi` or a `grub*.efi`, and the next boot is not set to another entry
  (`BootNext`);
- there is no `/etc/lilo.conf`.

A GRUB left on the disk does not matter when its entry does not come first. Otherwise
`upgrade` refuses, and nothing is changed:

| Refusal | What it means | What to do |
| --- | --- | --- |
| `bootloader is several` | More than one boot loader may be the one used: GRUB was booted and an `elilo.conf` is on the EFI partition, a GRUB or another ELILO comes before the booted ELILO in `BootOrder`, there are no EFI variables and GRUB's files are on the disk, or there is an `/etc/lilo.conf`. | Decide which one boots the machine. For ELILO, put its entry first (below). When GRUB boots the machine and ELILO is not used any more, move its `elilo.conf` away from the EFI partition. Remove or rename an `/etc/lilo.conf` that is not used. |
| `bootloader is unknown` | None was recognised: `/boot/efi` is not mounted, your user cannot read it, the machine was booted from another entry (a rescue disk, for example), `BootNext` is set to another entry, there are no EFI variables and GRUB's files are not on the disk, ELILO lies in `EFI/BOOT` or is started by another boot manager, or an entry could not be read. | Mount `/boot/efi`, or restart the machine in its usual way, and try again. The other cases are not supported. |

To put the entry of ELILO first, as root, look at the order and write **all** of it again:

```
# efibootmgr
BootCurrent: 0003
BootOrder: 0003,0004,0000
Boot0000* ...
Boot0003* GRUB ...
Boot0004* Slackware ...
# efibootmgr -o 0004,0003,0000
```

`-o` sets the whole order: give the same numbers, only reordered. One that is left out is
not tried any more, and the entry after ELILO is what starts the machine when ELILO fails.
Then restart, as `BootCurrent` stays what was booted, and run `slack-update upgrade` again.
When the entry of ELILO is first already and `BootCurrent` is GRUB, GRUB was chosen by hand
or ELILO failed: watch the screen when the machine starts.

**What the tool looks at.** In this section `elilo.conf` is the file that ELILO reads:
`elilo.conf` in the directory of the `elilo.efi` that was booted, or `elilo-x86_64.conf`
there when there is no `elilo.conf` (measured; see [the verified facts](verified-facts.md),
facts 206 and 220). The texts of the tool name the one that it read. `elilo.conf` can have
several entries (`image=`). Only the **default entry** counts: the one that `default=`
names, else the first. Its kernel and its initrd are compared byte by byte with the
installed kernels of `/boot`. An entry without an `append` or an `initrd` of its own has
the one above the images, as with ELILO (measured, facts 201 and 223); its own one wins
(facts 205 and 224).

At the start of a run, before anything is changed, the tool decides whether the default
entry **follows** a kernel package, normally `kernel-generic`. The first time, it does when

- its kernel is the same as the `/boot/vmlinuz...` of an installed package, whose modules
  are in `/lib/modules`, and its initrd is the same as `/boot/initrd-VERSION.img` (or it
  names no initrd);
- its `root=` is the root file system of the running system;
- and the running system was booted from it: `BOOT_IMAGE=` in `/proc/cmdline` is its
  kernel. This shows that the tool reads `elilo.conf` as ELILO does. After you change
  the names in `elilo.conf`, following starts again only after a restart.

The name of the package, and the names and the SHA-256 of both files, are kept in
`run-state`. From then on the entry follows that package as long as its files have the same
names, and each of them is the one that the tool saw or that of the installed package. With
a file that you replaced with your own it follows nothing, and the file is not touched.

**After a kernel change** the kernel check looks at what ELILO boots instead of
`grub.cfg`, and ends with one of these results:

| Result | Meaning |
| --- | --- |
| `none` | No kernel package changed in the run, and no check was owed. |
| `ok` | The default entry boots an installed kernel with its modules, and with its initrd when it names one. The reason names the version. With "and does not follow a package", no copy is offered while that is so. |
| `fixed` | The files that differed were copied to the EFI partition after your yes, and the check was good afterwards. Restart when you can. |
| `declined` | You answered no. Nothing was copied. **Do not restart** before the copy is made. |
| `failed` | The copy could not be offered, or failed, or the check was not good after it. **Do not restart** before it is fixed. |
| `unchecked` | The tool does not know the kernel that ELILO boots, because the entry follows no package and does not boot an installed kernel that ELILO was seen booting, or because `elilo.conf` was not understood. This is a warning and not a failure: your own files may be just right. Before you restart, look at what the summary names. When the files of the default entry are those of an installed kernel and this system was only not booted from it, the summary says so, with the `cmp` commands that show it: then restart from that entry. |

With `declined` and `failed` the run fails at step `kernel`, and the summary and the last
lines of the root phase say what to do, with the real paths, and give the commands when
they are known, with `sync` and one `cmp` for each copy, which shows that it is right. They
are also in a file (see "The file with the commands"). The next run checks again,
also without a kernel change, and offers the copy again when it can be made: so, when
you have done it by hand, run `slack-update upgrade` again **before you restart**, as the
texts say; it ends `ok` when the files are right and their names are the same as before.
When the names have a version in them, so that `elilo.conf` was edited too, a run before
the restart checks the new names too, when they are the ones that the texts gave (the same
directory, with the name of the new kernel and `initrd-VERSION.img`): it ends `ok` when the
copy and the edit are right, so only the restart is left, and `failed` when they are not,
for example when only the `image=` line was edited, a file was not copied whole, or a new
file is not there yet. The order does not matter: when you edit `elilo.conf` first and run
slack-update before the copy, that run ends `failed`, as the new files are missing, and the
run after the copy ends `ok`. With names of your own it ends `unchecked`: when the files of
the entry are those of an installed kernel,
the point says "this system was not booted from the default entry", names the files and
that kernel, and the texts give the `cmp` commands that show it (when one of these paths
has a blank, the point is the short one, "this system was not booted from the default
entry of FILE", with the general rule and no `cmp` commands); else it is "what the default
entry of ... boots is not the kernel of an installed package ...". After `failed` or
`unchecked`, as the texts say, run the `cmp` commands again (they must print nothing) and
check that the `image=` and `initrd=` lines of the default entry name the new files.
After a check that did not finish (a Ctrl+C at the question, for example), running
`slack-update upgrade` again is the simplest way, and the texts say it first. When
`elilo.conf` is not understood by then, each run ends `failed` and says so until you put it
right; the copy is offered after that. `unchecked` is not checked again until a kernel
changes.

A kernel that you upgrade outside of a run, with slackpkg by hand for example, is not copied
by anything. Run `slack-update upgrade` before you restart, and answer yes to its warning
that a reboot is pending: a `Note:` before it says not to restart yet (when your user
cannot read the files, the root phase says so). At its start it sees that the kernel of an
entry that follows a package is neither the installed one of that package nor another
installed kernel with its modules and initrd (a `kernel-backup`, for example). Then it
checks what ELILO boots, with "what ELILO boots is not the installed kernel of the package
NAME" as the reason, and offers the copy, also when there is nothing to upgrade. It does
not do so for an initrd alone, for an entry that follows no package, or when the package is
not installed, is installed twice or has no kernel in `/boot`: then copy by hand before you
restart (the commands are at the end of "What is not followed").

**The question.** When the copy can be made, the root phase asks:

```
The default entry of /boot/efi/EFI/Slackware/elilo.conf does not boot the installed kernel 7.3.7.
  /boot/vmlinuz-7.3.7     -> /boot/efi/EFI/Slackware/vmlinuz
  /boot/initrd-7.3.7.img  -> /boot/efi/EFI/Slackware/initrd.gz
Copy these files to the EFI partition now? [y/N]
```

Nothing is written on the EFI partition without a yes. Only the files that differ are
listed. After a yes:

1. A file `NAME.slack-update` that an earlier copy left is removed, such as
   `vmlinuz.slack-update`. The tool removes nothing there but files with such a name.
2. The free space is checked: the size of the files to copy plus 1 MiB. The old files stay
   until the end.
3. Each file, the initrd first, is copied to `NAME.slack-update` in the same directory
   and compared with its source. When anything fails here, the tool removes the copies, and
   it replaces nothing.
4. The copies are renamed over the old files, the initrd first, and the check runs again.

"Copying ..." with the names of the new files is printed when step 1 begins, and "Checking
what ELILO boots now ..." when the check begins. **Ctrl+C after the yes** (or a closed
terminal) replaces nothing when it comes before the renames: the result is `failed`, with
"nothing was copied: stopped by a signal" or "no file was replaced: stopped by a signal".
From the renames on it does not interrupt the copy or the check, which takes a few seconds,
and the result is what the files are: `fixed` when they are right. The run still notes the
Ctrl+C, and no further step runs.

The tool never changes `elilo.conf`, `elilo.efi`, the EFI variables or the boot entries,
and never runs `eliloconfig`. The earlier kernel is not kept on the EFI partition (see
"A kernel to fall back on").

The copy is **not** offered, and the result is `failed`, when for example

- the new kernel, its modules or its initrd are not in place in `/boot` and
  `/lib/modules` (the summary names `geninitrd` for a missing initrd);
- one of the files on the EFI partition is not the one that the tool saw at the start of
  the run, or is not a regular file;
- `/boot/efi` is mounted read-only, or is not mounted any more;
- one of the names has a version in it (`vmlinuz-7.3.6`): then copying is not enough,
  and `elilo.conf` has to be edited too. The first line of what to do says so, with the old
  and the new names and their lines, before the commands: without the edit ELILO starts
  the old kernel, whose modules are gone, and the machine may not start properly. A run
  after the copy and the edit, before the restart, ends `ok` when both are right: then
  restart. When the copy or the edit is missing it ends `failed`, also when the edit was
  made first and a new file is not there yet: run the `cmp` commands again;
- another entry of `elilo.conf` names one of the files together with a different one;
- `NAME.slack-update` is a directory, or an entry of `elilo.conf` names it;
- the package that it follows is not installed any more, is installed twice, or its
  version cannot be told;
- `elilo.conf` changed during the run, so that its default entry names other files or
  another root, or it is not understood.

**When a copy failed.** Do not restart the machine. The commands of the summary are also in
`kernel-by-hand.txt`, which can be copied without typing them (see "The file with the
commands"). The last point of the reason says what happened:

- "no file was replaced" or "nothing was copied": the copy replaced nothing (with "stopped
  by a signal", because of Ctrl+C or a closed terminal after the yes). Run
  `slack-update upgrade` again, or copy by hand with the commands of the summary. A
  `NAME.slack-update` that could not be removed is removed by the next copy; you can also
  remove it.
- A reason that begins with "slack-update does not copy the files:" can come instead of
  the question and also after a yes, when something changed meanwhile. Nothing was replaced
  then either. What follows is one of these: "/boot/efi is mounted read-only", "it is not
  known whether /boot/efi can be written", "FILE is not a file of the EFI partition" (a
  link, a directory, or a file on another device), "FILE is not there yet: slack-update
  only replaces files that are there", "FILE has a version in its name, so ELILO.CONF
  must name the new ones", "another entry of
  NAME has one of its files with another one", "FILE changed since the beginning of
  this run", "FILE cannot be read", "FILE is in the way", "an entry of NAME names
  FILE", "the kernel and the initrd are one file". NAME is `elilo.conf` or
  `elilo-x86_64.conf`, the file that was read.
- "mv failed: ... is the new one and ... is still the old one": the new initrd and the old
  kernel do not fit. Run `slack-update upgrade` again: it lists the file that is left and
  offers it. Or copy it by hand with the command of the summary.
- "the files were replaced, but sync -f ... failed": run `sync` before you restart.
- "the kernel check did not finish", for example after Ctrl+C at the question: run
  `slack-update upgrade` again, which checks what ELILO boots.
- After a power failure between the two renames it is the same, and no summary says so.
  The time between them is very short. The files are compared as the system reads them,
  which can be from memory and not from the disk.

When the machine does not start any more, boot the Slackware installation medium, mount
the root partition on `/mnt` and the EFI partition on `/mnt/boot/efi`, and copy the kernel
and the initrd of one version, whose modules are in `/mnt/lib/modules`, to the names that
`elilo.conf` has:

```sh
cp /mnt/boot/vmlinuz-7.3.7 /mnt/boot/efi/EFI/Slackware/vmlinuz
cp /mnt/boot/initrd-7.3.7.img /mnt/boot/efi/EFI/Slackware/initrd.gz
umount /mnt/boot/efi
```

**When there is no room.** The reason says how many KiB are needed and how many are free.
`df -h /boot/efi` shows the space, and `ls -lR /boot/efi/EFI` what takes it. What can go is
a kernel or an initrd in your ELILO directory that no entry of your `elilo.conf` names, such
as an old copy of your own. Upper and lower case are the same there: `VMLINUZ` is the file
that `image=vmlinuz` names. Leave `elilo.efi`, `elilo.conf` and every file that `elilo.conf`
names, and the directories of other systems. Then run `slack-update upgrade` again.

**A kernel to fall back on.** An upgrade removes the old kernel and its modules, so a copy
on the EFI partition alone is not enough. `make-kernel-backup` of Slackware, run as root
**before** an upgrade, registers a package `kernel-backup-VERSION` that keeps the kernel of
`/boot/vmlinuz-generic` and its modules. It puts nothing on the EFI partition. To boot it,
copy it there under names of its own, with your version, and add an entry at the end of
`elilo.conf` by hand. The two files take about 33 MB, and this copy is yours: nothing checks
that they fit, so look first with `df -h /boot/efi`, and leave room for the next copy too.

```sh
make-kernel-backup
cp /boot/vmlinuz-7.3.6 /boot/efi/EFI/Slackware/vmlinuz.old
cp /boot/initrd-7.3.6.img /boot/efi/EFI/Slackware/initrd.old
```

```
image=vmlinuz.old
        label=old
        initrd=initrd.old
        read-only
        append="root=/dev/sda2 ro"
```

Take `root=` from the entry that works. `eliloconfig` writes `delay=1` and `timeout=1`, in
tenths of a second, so there is no time to choose another entry: raise them, and try the
new entry once while the other one still works. The tool looks at the default entry only, so
it neither updates nor checks this one, and once the default entry follows a package, the
backup does not change that. When you do not need the backup any more, remove all of it: the
entry `old` from `elilo.conf`, then `vmlinuz.old` and `initrd.old` from the EFI partition,
then the package, with `removepkg` and its whole name (`ls -d
/var/lib/pkgtools/packages/kernel-backup-*` shows it). With the package alone removed, the
entry would stay and boot a kernel without modules.

**What is not followed.** Then no copy is offered, and after a kernel change the copy is
yours. The pre-flight says so in a `Note:` when it can tell. The check after a kernel change
ends `unchecked`, or `ok` when the default entry is an installed kernel that ELILO booted:

| Case | What to do by hand |
| --- | --- |
| You come with an old kernel on the EFI partition, or a kernel or an initrd of your own (with the microcode in front, for example) | When the entry should follow the kernel of Slackware, copy its kernel and initrd (the commands are below, and in the summary of an `unchecked` run when they are known) and restart. The next run follows it when no other row is true. Else keep them, and see that the modules of your kernel are there. |
| The machine was not booted from the default entry, or its names changed in `elilo.conf` since, to names other than those that the texts of slack-update gave | Restart from the default entry, and run `slack-update upgrade` again. When the files of the entry are those of an installed kernel, with its modules, the point names them and that kernel, and the summary gives the `cmp` commands that show it; the run after the restart follows it. |
| The entry gives no `root=`: none in the `append` that it uses (its own, else the one above the images), and no `root` line in the entry | Put `root=/dev/...` (or `UUID=`, `PARTUUID=`, `LABEL=`) in the `append` that the entry uses, and test it with a restart. An `append` of its own replaces the one above the images, so a `root=` up there does not count for it. |
| The entry has a `literal` | Nothing makes the tool follow it while that line is there. Replace the line with an `append` of the same words, with a `root=`, and test it with a restart. Or copy by hand after each kernel change. |
| Its `root=` is not the root of the running system | It is the entry of another system: update that system there. Or correct it. |
| The root file system is a btrfs subvolume or a bind mount (a part of a file system), or an overlay | The tool cannot tell that it is this system and not another one on the same device: copy both files yourself after each kernel change. |
| Several packages have the same kernel and not exactly one is stock | Remove a backup that you do not need any more (see above), or copy by hand. |

The commands of a copy by hand are these, as root and before the restart, with the
version that is installed and the names of your `elilo.conf`. After a kernel check that
needs them, the summary and `kernel-by-hand.txt` have them with the real paths: take them
from there, as one wrong letter can leave a machine that does not start. `cmp` prints nothing
when two files are the same. When it prints something, do not restart: copy again:

```sh
cp /boot/vmlinuz-7.3.7 /boot/efi/EFI/Slackware/vmlinuz
cp /boot/initrd-7.3.7.img /boot/efi/EFI/Slackware/initrd.gz
sync
cmp /boot/vmlinuz-7.3.7 /boot/efi/EFI/Slackware/vmlinuz
cmp /boot/initrd-7.3.7.img /boot/efi/EFI/Slackware/initrd.gz
```

**An `elilo.conf` that is not understood.** The tool accepts less than ELILO does. The file
is `elilo.conf` in the directory of the `elilo.efi` that was booted, or `elilo-x86_64.conf`
there when there is no `elilo.conf`. For what is in the list
below the pre-flight and the check say that it is not understood, with the line when there
is one, and the reason. With that the tool follows nothing (after a check that `failed` or
was `declined` it keeps what it followed); your `elilo.conf` can still be right. These are
the forms, the last two when it was understood at the start of the run and
followed a package (the result is then `failed`):

- `FILE line N is not understood (REASON)`
- `FILE is not understood (REASON)`
- `FILE changed meanwhile: line N is not understood (REASON)`
- `FILE changed meanwhile: it is not understood (REASON)`

What the tool does not accept:

- no `elilo.conf` and no `elilo-x86_64.conf`; one that cannot be read or is not a regular
  file;
- any option other than `default`, `timeout`, `delay`, `prompt`, `verbose`, `root`,
  `read-only`, `append`, `initrd`, `chooser` (`simple` or `textmenu`), `message`, `f1` to
  `f12`, `debug`, `noedd30` and `checkalt` above the first `image`, and `label`, `root`,
  `read-only`, `append`, `literal`, `initrd`, `description` and `text-mode` below an
  `image`; an option twice in one entry or above the images; an option with a value that it
  does not take, or without one that it needs;
- no `image`, an `image` without a `label`, two labels that differ only in upper and lower
  case, or a `default` that is not exactly a label;
- a backslash, `%` or `&` in a value (write the names with `/`); a value with a blank, `=`
  or a quote that is not in double quotes; a `#` or a tab in double quotes; text after
  the closing quotes;
- a file name with `:`, `;`, `..`, a `/` at its end, or an empty or `.` part; a blank in the
  value of `root`;
- a value that is too long for ELILO; a file of more than 64 kB;
- outside of comments: the line ends of Windows on some lines only (a file with them on
  every line is read, as ELILO boots with it: measured, fact 225), a control character,
  a character that is not ASCII; anywhere: a NUL or a byte `ff`.

To be followed, change the line that it names, for example as `eliloconfig` writes it, and
test it with a restart: the next run follows it when nothing of the table above is true. Or
leave it, and copy by hand after each kernel change.

### If the terminal closes

The run is started inside a tmux session (the tmux server is named
`slack-update`, and the session too), and your terminal only attaches to it.
When the window closes, the run goes on, and waits at the prompt it has
reached. To get it back, from any terminal or from a plain console (tty):

```sh
slack-update attach
```

To leave the session without ending the run, detach with `Ctrl+b d`. `upgrade`
then ends with status 4 and tells you how to attach again. When you run
`upgrade` while a run holds the lock, it refuses and tells you to use `attach`.
It attaches to the session itself only when the session exists and no run holds
the lock: before the root phase started, after it ended, or at "Press Enter to
close.". `attach` with no session says `No run is in progress.` and exits
with 3.

Any process of your user can type into that tmux session, including the part
that runs as root. This is the same as typing `su` in your own terminal.

### Exit status

| Code | `upgrade` | `attach` |
| --- | --- | --- |
| 0 | Completed | Attached |
| 1 | Completed with warnings | |
| 2 | Failed or cancelled at a step; or the run recorded no result | |
| 3 | Refused before anything ran: a block, a warning you declined, a run in progress, no root phase started (`su` or `sudo` failed), or a missing program | No run in progress |
| 4 | The terminal was detached and the run goes on in its tmux session | |
| 64 | Wrong command line | Wrong command line |

A run is **completed with warnings** when `clean-system` was skipped by its
guard, the SBo or csb step ended `incomplete`, `failed` or `cancelled`, a Flatpak step
failed or was cancelled, `.new` files are left in `/etc`, a restart is needed
for a new kernel, blacklist lines were lost, the journal could not be written,
the kernel check with ELILO ended `unchecked` (a restart is then no warning of its
own), or the breakage check after the upgrade found a new problem or did not finish.
It **failed** when a step failed or the kernel check failed. It was
**cancelled** when you cancelled at a slackpkg step, pressed `Ctrl+C` before the
SBo and Flatpak steps, or declined to continue after the ChangeLog.

### The summary

At the end the tool prints the result of the run, one line for each step, and
what needs your attention:

```
==> Summary of the run
The run completed with warnings: a restart is needed for the new kernel.
  update        done (check-updates confirms that the package lists match the mirror)
  install-new   nothing (nothing to do)
  upgrade-all   done (212 package(s) changed)
  clean-system  skipped (--no-clean-system was given)
  kernel        ok (the new kernel is in grub.cfg, with its modules and initrd)
```

With sbopkg and at least one `_SBo` package installed, a line `sbo` follows
`kernel`, and under it one line for each package, such as `foo 1.2-1 ->
1.3-1  done`, with its result and the reason when it did not build; then a
line for each dependency that was not touched (`skipped NAME: ...`) and each
README to read (`note: ...`). With Flatpak installed, two more lines follow,
`flatpak-system` and `flatpak-user`. The names are aligned one column further
in both cases. With at least one `_csb` package installed, a line `csb` follows
`flatpak-system`, with one line under it for each package, such as `muffin
6.8.4-1 -> 6.8.6-1  done`, and for each package not touched (`skipped NAME:
...`).

| Result of a step | Meaning |
| --- | --- |
| `done` | The step ran and the package database changed (for `update`: `check-updates` confirmed the lists). |
| `nothing` | slackpkg had nothing to do (exit code 20), or the guard found no candidate. For `csb`, in the summary at the end of the run only: the step was skipped because the run was not on a text console (tty), and nothing was pending. |
| `declined` | slackpkg exited 0 and nothing changed: you declined in its dialog. For Flatpak, `sbo` and `csb`: you answered no to the question. |
| `unchanged` | Flatpak only: it exited with 0 and changed nothing. The refs still pending are named. |
| `skipped` | `clean-system` was not run: `--no-clean-system`, or its guard. The `sbo`, a Flatpak or the `csb` step was not run: an earlier step failed, the kernel check failed, there is no sbopkg or Flatpak, the configuration of sbopkg does not fit, or (for `sbo`) every update is blocked, or (for `csb`) the run was started from a graphical session or a terminal that is not a text console (tty) is attached. The reason says which. |
| `incomplete` | `sbo` and `csb` only: some packages were built, others were not. |
| `failed` | Anything else; the reason gives the exit code or what was missing. |
| `cancelled` | You cancelled, or a signal came. |
| `interrupted` | The root phase stopped at this step without recording its end, for example because it was killed. |
| `not run` | An earlier step failed or was cancelled, or the root phase stopped before it. |

For `kernel` the results are `none` (no kernel package changed), `ok`, `fixed`
(`update-grub` ran, or with ELILO the files were copied), `declined`, `failed`, and
with ELILO `unchecked` (see "ELILO").

After the steps come, when they apply: the points of a failed kernel check and
the commands to fix it, with "Do not restart the machine"; for an `unchecked` one,
"slack-update does not know the kernel that ELILO boots", what to look at before
you restart and, when they are known, the commands of a copy. When the files of the
default entry are those of an installed kernel and this system was only not booted from
it, the line is "slack-update confirms the kernel that ELILO boots only after a restart
from its default entry" (also the warning of the run), the heading is "What slack-update found about the kernel that ELILO boots:", with what
was found and the `cmp` commands that show it, and "Next" says to restart from that entry
(or, when the kernel of Slackware differs, to copy it there first, as the commands show).
After a Cancel in
slackpkg's dialog, the hint to skip a step instead of cancelling; the blacklist
lines lost during the run; the number
of `.new` files left in `/etc`; "A restart is needed to use the new kernel";
the result of the breakage check, which reports only the findings that are new
since before the upgrade; a "Next:" list, which after a `clean-system` skipped
by its guard says what to do with the packages it named, and after the SBo step
names a package that did not build (with the path of its log), a source to
download by hand (its URL and `SRCDIR`), a package that was not built because
of another, and SBo updates left pending (declined, cancelled, every update
blocked, or the configuration of sbopkg), and after the csb step a package
that did not build (with the path of its log and the work directory kept),
"csb updates are pending: run slack-update upgrade from a text console (tty)" when
the step was skipped for a graphical session, "log out and log in again" when a
running Cinnamon was replaced, and a rebuild from a text console (tty) for `_csb`
packages broken after the upgrade; and the paths of the journal and of the saved summary.
When the breakage check after the upgrade did not finish (as after `Ctrl+C`), "Next"
says to run `slack-update broken`: which packages the upgrade broke is then not known.

When a new finding of the breakage check is in an `_SBo` package, the rebuild
advice of `slack-update broken` follows it (see "Rebuild advice" under
"Breakage check"), for the packages of the new findings only, and "Next" says
to rebuild them with that command and then run `slack-update broken`. The
advice changes neither the result nor the exit status of the run. For a
new finding in a `_csb` package it is one line, "To rebuild the broken csb
packages, run slack-update upgrade from a text console (tty)", as the step `csb`
builds them.

**The saved summary.** What the summary printed is also in
`~/.local/state/slack-update/upgrade-summary.txt`, as its last line says: the tmux session
and what was on its screen are gone after "Press Enter to close.". Once the session has
closed, `upgrade` prints the path in your terminal. Before it, after a kernel check that
`failed` or was `declined`, it prints "Do not restart the machine yet", and after an
`unchecked` one "Before you restart the machine, check what ELILO boots", or, when only the
restart from the default entry is left, "Restart the machine from the default entry of
ELILO: its files are those of an installed kernel", with the path of the file below. A summary that cannot be saved is a warning, and changes nothing else.

**The file with the commands.** After a kernel check that `failed`, was `declined` or ended
`unchecked`, with GRUB or ELILO, what to do by hand is also in `kernel-by-hand.txt` in the
directory of the run, and the root phase and the summary give its path. Read it, for example
with `less`, before you use it. Every line that is not a command begins with `#`, so it can be
copied into a shell of root, as it is or a part of it, from any terminal. A command that asks
questions (`slackpkg`) has a comment right before it that says so: run it **alone**, and
paste what is below it only after it has ended, as the rest would be taken for the answers.
The same holds for `cp` when it asks before it overwrites, as with an alias `cp -i`: paste one
line at a time. What has to be known before a file is replaced is right above the commands:

```
# What to do by hand about the kernel and the boot loader, written by slack-update upgrade.
# The run: /var/log/slack-update/run-2026-12-01T18-30-05
# Its kernel and bootloader check: declined
# Read all of this before you use it. The commands need root: they are for a shell of root.
# A line that begins with # is text, which a shell passes over. Every other line is a command.
# When you are done, and before you restart the machine, run slack-update upgrade again, as yourself and not as root (with --sudo when you use sudo): it checks the kernel again.
# Do not restart the machine before this is fixed:
# - /boot/efi/EFI/Slackware/vmlinuz is not a copy of /boot/vmlinuz-7.3.7
# - /boot/efi/EFI/Slackware/initrd.gz is not a copy of /boot/initrd-7.3.7.img
# What to do:
cp /boot/vmlinuz-7.3.7 /boot/efi/EFI/Slackware/vmlinuz
cp /boot/initrd-7.3.7.img /boot/efi/EFI/Slackware/initrd.gz
sync
cmp /boot/vmlinuz-7.3.7 /boot/efi/EFI/Slackware/vmlinuz
cmp /boot/initrd-7.3.7.img /boot/efi/EFI/Slackware/initrd.gz
# cmp prints nothing when the files are the same. When it prints something, do not restart the machine: copy again.
# When you are done, and before you restart the machine, run slack-update upgrade again, as yourself and not as root (with --sudo when you use sudo): it checks the kernel again.
```

`slack-update upgrade` is never a command there: run it as yourself. With a version in
the names of the files, the first line of what to do says what to replace in `elilo.conf`,
then the commands copy the new files under their new names, a line says the edit again, and
the last one says what the next run can tell: `unchecked` because this system was not
booted from the default entry when both are right, so that only the restart is left, and
`failed`, or `unchecked` for another reason, when the copy or the edit is missing. The
sentence to run it again is then only at the end. After that `unchecked`, the file has "The
kernel check says:" over the point and "What slack-update found about the kernel that ELILO
boots:" over what was found, as comments, and the two `cmp` commands that show it as
commands; they must print nothing. After a check that did not finish, the
first line after the points says that the simplest is to run `slack-update upgrade` again,
and the rule for a copy by hand follows. After `unchecked` nothing says to run it again: that run checks again only
after a kernel change. Where no command is known there are only comments. When the file cannot be written, the root phase says so, and nothing else
changes.

**SBo kernel modules after a restart.** A package such as `virtualbox-kernel`
is built for the running kernel, so a run that leaves a restart pending does
not build it (see "SlackBuilds.org"). At the end of such a run the root phase
records the installed `_SBo` packages that have kernel modules but none for at
least one of the new kernels (the installed kernels that are newer than the
running one, so that an older kernel kept as a fallback does not count; when
none is newer, the other ones), and the summary lists them under the restart
line, "After the restart, rebuild these SBo kernel-module packages for the new
kernel", with the command and the notes and reasons of the advice above; "Next"
gets an item for it. The record covers every such package, whether or not it
has an update. It needs sbopkg. Packages in `/etc/sbopkg/blacklist` are left
out. After the restart the record is carried while the running kernel is one of
its kernels, and it keeps the packages that still have no module for it. The
summary of a run made then lists those under "These SBo kernel-module packages
have no module for the running kernel K yet; rebuild them, as root:", with the
same command, notes and reasons. Both headers stay when no package has a
command, or when the local copy of the repository cannot be used; then they end
in a colon instead of ", as root:", as there is no command to run.

Once the new kernel runs, `slack-update watch` (on each wake, not only when a
check is due) or `check` sends one notification for that kernel, "SBo kernel
modules to rebuild", with the packages and the command. It is never sent while
a run is in progress, and not again for the same kernel; when it cannot be
sent, the next wake tries again, and `watch` writes the warning once for each
kernel and reason. `slack-update status` prints one more line with the packages
that have a command, and a line for each note, until they are rebuilt for the
running kernel. Packages that cannot be rebuilt with a command (not in the
repository, older there) are named in the notification only. A package leaves
the record when it is rebuilt for the running kernel, no longer installed with
the tag `_SBo`, or no longer has kernel modules. Only the root phase of a run
writes the record, so a kernel changed outside a run, with slackpkg by hand for
example, is not covered.

### Files

| Path | Owner | Content |
| --- | --- | --- |
| `/var/lib/slack-update/run.lock` | root, 0644 | The run lock, held by the root phase for the whole run. |
| `/var/lib/slack-update/run-state` | root, 0644 | The state of the last run, `key=value` lines. |
| `/var/log/slack-update/run-<time>/` | root, 0755 | One directory per run, named like `run-2026-11-14T18-30-05`. The last 50 are kept. |
| `~/.local/state/slack-update/upgrade-summary.txt` | you, 0600 | The summary of your last run that had one, as it was printed. The next summary replaces it. |
| `~/.local/state/slack-update/upgrade-exit` | you | The exit code of your last run, whether its summary was saved, the result of its kernel check with the path of `kernel-by-hand.txt` when that check `failed`, was `declined` or ended `unchecked`, `sudo=1` when the run used `--sudo`, `edit=1` when what to do was about an edit of `elilo.conf`, and `found=1` after `unchecked` when only the restart from the default entry is left, read by the command that started the session and by the tray, which watches it and `upgrade.lock` to show the whole run as in progress. |
| `~/.local/state/slack-update/upgrade.lock` | you | Held by your run in its tmux session from the breakage check before the upgrade until the summary is printed; the tray reads it. |
| `~/.local/state/slack-update/flatpak-journal` | you, 0600 | One line per run for `flatpak-user`: the seven fields of the root journal and the name of the run directory. The last 200 lines are kept. |
| `~/.local/state/slack-update/flatpak-user.log` | you | What `flatpak update --user` printed in the last run. |
| `/var/lib/slack-update/csb/` | root, 0755 | Root's own copy of the csb repository, made by the step `csb`; nothing in it is yours to change, and each step resets it. |
| `/var/lib/slack-update/csb-work/run-<time>/` | root, 0700 | The build and output directories of one csb step. Removed when every package was built; kept after a failure until the next csb step. |
| `/var/lib/slack-update/csb-built` | root, 0644 | The commit of the last csb step that built something, the time, and the names of `BUILD_ORDER` at that commit, less the new names that were not built. Read by the check, as you, to tell which names are new. |
| `~/.local/state/slack-update/upgrade-broken-before` and `-after` | you | The breakage check before and after the last run, tab-separated, as `broken --tsv` prints it. They are rewritten by each run. |
| `~/.local/state/slack-update/upgrade-python-use` | you | The Python data of the breakage check before the last run: the line `python=X.Y`, then the full names of the third-party packages that use that version. The root phase gets it from the command line, and the breakage forecast uses it. Rewritten by each run. |

`check` and `watch` try to take the run lock without waiting. While a run holds
it, `slack-update check` makes no check, says `A run of slack-update upgrade is
in progress; no check was made.` and exits with 2. `watch` skips that wake and
records nothing; it checks again at a later wake, and a run that ended after
its last check makes the next check due at once. At its end the run itself does
`slack-update check`, so `status` is current right after it.

`run-state` is written by the root phase to a temporary file and renamed, so
that it is never half written, and it is never run as a script. It is readable
by everyone, and only root can change it. Its first line is `format=1`; the
other keys appear when they have a value:

| Key | Content |
| --- | --- |
| `state` | `in-progress`, `completed`, `completed-with-warnings`, `failed` or `cancelled`. |
| `step` | The step running, or the step where the run failed or was cancelled. |
| `started`, `ended` | Seconds since 1970 (`date +%s`). |
| `journal` | The path of the journal of the run. |
| `reason` | Why the run ended as it did. |
| `result_STEP`, `reason_STEP` | The result and the reason of each step; STEP is `update`, `install_new`, `upgrade_all`, `clean_system`, `kernel`, `sbo`, `flatpak_system` or `csb`. |
| `sbo_counts` | The packages of the SBo step by result: done, failed, source-missing, skipped, comma separated. |
| `sbo_skip` | `config` when the configuration of sbopkg skipped the SBo step, `blocked` when every update was blocked; the summary uses it to tell these skips apart. |
| `csb_counts` | The packages of the csb step by result: done, failed, skipped, space separated. |
| `csb_skip` | `graphical` when the step csb was skipped because the run was not started from, or is not attached to, a text console (tty) only; `config` when csb has no branch for the release. The summary uses it to tell these skips apart. |
| `restart_needed` | 1 when a restart is needed to use an installed kernel: a kernel changed in the run, or a kernel checked again after an earlier run is not the running one. |
| `dotnew` | The number of `.new` files in `/etc` at the end. |
| `blacklist_lost` | The number of blacklist lines lost during the run. |
| `upgrade_pending` | 1 from the moment a run brings new ChangeLog entries until a run ends `upgrade-all` as done or with nothing to do. It is kept from one run to the next. |
| `modules_kernels`, `modules_packages` | The kernels of the record, and its `_SBo` kernel-module packages, space separated. While a restart is pending the kernels are the installed ones newer than the running one (the other ones, when none is newer) and the packages have no module for at least one of them; after the restart the kernels are those recorded before, the running one among them, and the packages have no module for the running one; see "The summary". A run keeps them from the run before until the end of its own root phase writes them again. |
| `bootloader` | The boot loader of the run, `grub-efi` or `elilo-efi`. A run that stops before it has written it keeps that of the run before. A file without it is of a run of 0.1.0, with GRUB. |
| `elilo_package` | With ELILO: the name of the package that the default entry of `elilo.conf` follows. It and the two keys below have no value when it follows none, and stay as they were when `elilo.conf` is not understood and the check before `failed` or was `declined`; they are kept from one run to the next until a run writes them again. |
| `elilo_sums` | The SHA-256 of its kernel and of its initrd on the EFI partition, with `:` between them, and `-` for no initrd. Written at the start of a run, and again after a copy. |
| `elilo_files` | Their names from the root of the EFI partition, in the same form, such as `/EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz`. |
| `last_release_installed`, `last_release_mirror` | The releases at the end of the last completed run. A different release at the next run is a warning. |

A state `in-progress` while no run holds the lock means that the run stopped at
that step without recording its end (a power failure, a killed process). The
next run warns about it.

When the root phase stops that way while slackpkg waits at a prompt, slackpkg
goes on running in the same window, with its lock held. The tool then says so
and waits until slackpkg has ended: answer its question, or end it. Do not
close the window first: slackpkg does not trap the hang-up signal, so it would
leave its lock in `/var/lock`, and every later run and check would be refused
until the lock is removed.

The directory of a run holds, as far as the run got:

| File | Content |
| --- | --- |
| `journal` | One line per step, tab-separated: the time (ISO 8601), the step, the command, the exit code of slackpkg (`-` when none), the duration in seconds, the result, and the number of packages changed (`-` when it does not apply). Plain text, readable by everyone. |
| `packages-before`, `kernel-before` | The package list and the kernel packages before the run. |
| `blacklist`, `mirrors`, `slackpkg.conf` | Copies of the slackpkg configuration files taken before the run. |
| `ChangeLog-first-line`, `changelog-new` | The first line of the local ChangeLog before `update`, and the new entries shown after it. |
| `breakage-forecast` | The breakage forecast shown before `Continue with the upgrade? [y/n]` (see "The breakage forecast"). |
| `update.log`, `update.log.check`, `install-new.log`, `upgrade-all.log`, `upgrade-all-2.log`, `clean-system-list.log`, `clean-system.log` | What slackpkg printed in each call, as `script` recorded it. |
| `sbopkg-sync.log`, `sbo-check.log`, `sbo-NAME.log`, `sbo-results` | The SBo step: what `sbopkg -r` printed; what the check of the remote marker printed; what each sbopkg call printed for a package, as `script` recorded it; and the result of each package and note, tab-separated, which the summary reads. |
| `csb-git-clone.log`, `csb-git-fetch.log`, `csb-git-reset.log`, `csb-git-clean.log`, `csb-check.log`, `csb-NAME.log`, `csb-results` | The csb step: what each git command printed; what the read of the remote head printed; what the SlackBuild and `upgradepkg` printed for a package, as `script` recorded it; and the result of each package and note, tab-separated, which the summary reads. |
| `flatpak-system.log` | What `flatpak update --system` printed, as `script` recorded it. |
| `blacklist-lost` | The blacklist lines lost during the run. |
| `kernel-by-hand.txt` | Only after a kernel check that `failed`, was `declined` or ended `unchecked`: what to do by hand, as the summary has it (see "The file with the commands"). Readable by everyone, not executable. |

When the directory of a run already exists, the next one is named
`run-<time>-2`, `-3` and so on.

### Limits

- The cycle covers stock packages, SlackBuilds.org packages, Flatpak and
  Cinnamon SlackBuilds.
- SBo: only packages with the tag `_SBo` are read, compared or built; a package
  with any other tag, and every stock package, is never passed to sbopkg. Only
  two repositories are supported, `SBo-git current` on -current and `SBo
  <release>` on a stable release (not `SBo master`, `local` or a custom one).
  Packages that depend on an upgraded one are not rebuilt (reverse
  dependencies); the breakage check names them. A kernel-module package
  (`virtualbox-kernel`, `nvidia-kernel`), whose version ends in the kernel it
  was built for, is compared without that suffix, and is built for the running
  kernel. The tool does not edit sbopkg's
  configuration, blacklist, queue files or build options, and does not install
  an SBo package that is not installed, except a missing dependency of an
  update. slackpkg+, sbotools, sboui and slpkg are not used.
- csb: only packages with the tag `_csb` are read, compared or built. Only the
  packages that csb changed, that were found broken, or that csb has added are
  built, one at a time; the whole set is never rebuilt, and a package that
  depends on a rebuilt one is not rebuilt (the breakage check names it). A
  package that csb has dropped is not removed; `status` lists it. A name
  installed from another source is never moved to csb, or back. The step runs
  only from a text console (tty), never from a terminal in a graphical session. csb
  has no 16.0 branch yet, so on 16.0 csb is not supported. The sources are
  downloaded as root with no checksum (see "Cinnamon SlackBuilds (csb)" under
  "Upgrade"). The binary packages of slackware.uk and the `extra/` directory of
  csb are not used.
- Rebuild advice: it is given for `_SBo` packages only, read from sbopkg's local
  copy of the repository, and never run by the tool; there is no offer to run
  it. A broken `_csb` package gets one line of advice, with no command; other
  tags get none. The notification about kernel modules
  after a restart does not cover a kernel changed outside a run.
- Flatpak: only the default system installation and the invoking user's
  installation are updated. The tool itself asks for no install or removal
  beyond what `flatpak update` does, which can pull related or dependent refs.
  The `flatpak` program may itself be broken by the slackpkg upgrade of the
  same run; the step then fails with a warning, and the breakage check names
  the cause.
- ELILO: only on EFI, with the EFI partition mounted as vfat on `/boot/efi`, and only
  the default entry of `elilo.conf`. `elilo.conf`, the EFI variables, the boot entries
  and `elilo.efi` are never written, and `eliloconfig` is never run. The first copy, a
  kernel or an initrd of your own, a root on a btrfs subvolume and every `elilo.conf`
  that is not understood stay with you (see "ELILO"). LILO is not supported.
- `.new` files are not resolved, and the blacklist is not edited. These stay
  with slackpkg's prompts and with you.
- The tool replaces nothing that slackpkg decides: a package that slackpkg
  proposes is still yours to confirm.

## Breakage check

`slack-update broken` reports installed third-party packages that look broken,
for example after a system upgrade. Run it as a normal user: it reads only
world-readable files, changes nothing on the system, and refuses to run as
root.

A package is stock when its name and its tag are on one stock line of the
package list (`/var/lib/slackpkg/pkglist`, written by `slackpkg update`). A stock
line begins with `slackware`, `slackware64`, `extra`, `pasture`, `patches` or
`testing`: a line of a slackpkg+ repository is not one. The tag is what follows
the digits of the build number; a few stock packages have one (`emacs`, build
`2_regular`). Every other package is third-party, also one that has the name of a
stock package and another tag. For each third-party package it checks:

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
missing or has no stock line, when a file of a third-party package cannot be read, or when `ldd`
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

### Rebuild advice

A package built against a library that was replaced is repaired, most often,
by building it again. When the people report of `broken` lists a `missing-lib`
or `python-dir` finding in a package with the tag `_SBo`, and sbopkg is
installed, a block follows the findings and tells how to rebuild those
packages. The tool never runs the command: you read it and run it as root.

```
To rebuild the broken SBo packages, run as root:
  sbopkg -i "libfoo foo"
  foo: sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P
No command for:
  baz: not in the repository SBo-git current
Then run slack-update broken again to see what remains.
```

The advice is read from files only. The repository is the one sbopkg is set to
use (`SBo-git current` on -current, `SBo <release>` on a stable release, as
under "SlackBuilds.org"), and the data comes from the copy that sbopkg keeps
under `/var/lib/sbopkg` (or the `REPO_ROOT` of `/etc/sbopkg/sbopkg.conf`). The
tool does not sync it and does not fetch anything, so the advice is as new as
your last `sbopkg -r`. When the repository is not a supported one, or the copy
is missing, the block is one line, `No rebuild command: REASON`, for example
that the local copy is missing and `sbopkg -r` must be run as root. Packages
with any other tag, and `--tsv`, are not touched: the advice is only in the
report for people, and `broken` ends with the same exit status as without it.

There is one command, `sbopkg -i "A B"`, with the packages in dependency order:
a package that another one needs, directly or through the `REQUIRES` of other
packages in the repository, comes first. A loop in the dependencies is broken
by name order and named in one line. A package gets no place in the command,
and a line with its reason under "No command for:", when:

- the repository has an older version or build than the installed one (a
  rebuild would downgrade it);
- it is not in the repository;
- its files cannot be read from the repository (`cannot read the repository`);
- the version in the repository is not recognised;
- it is in `/etc/sbopkg/blacklist`;
- it has kernel modules (files under `lib/modules/`) and a restart is pending:
  rebuild it after the restart (see "The summary" under "Upgrade").

A package with a command may have a note under it: the repository has a newer
version, so the rebuild upgrades it; a queue file with its name exists, so
sbopkg asks `Use (Q)ueuefile, (P)ackage, or (A)bort?` and you answer P; or its
SlackBuild does not build the kernel module by default, so you read its README.
A package whose own dependency has no command is still listed with its
command, since its own rebuild may repair it.

Only the packages that `broken` lists are rebuilt, never the packages that
depend on them or that they depend on and that are not broken themselves. Run
`slack-update broken` again after the rebuild: it shows what remains.

For a `missing-lib` or `python-dir` finding in a package with the tag `_csb`, the
report has one line instead of a command: "To rebuild the broken csb packages,
run slack-update upgrade from a text console (tty)." The run builds them in its step
`csb` (see "Cinnamon SlackBuilds (csb)" under "Upgrade"); the tool gives no
command because it is the run that builds. Where `upgrade` refuses, the line is
"The broken csb packages are not rebuilt here: slack-update upgrade does not run
on this system." `--tsv` and the exit status do not change.

## slackpkg+

slack-update does not use slackpkg+. `check`, `status`, `broken` and the refusal of
`upgrade` were measured with slackpkg+ 1.8.4 and slackpkg 16.0.1 on 2026-11-29, on
Slackware64 -current (facts 176 to 182 of
[docs/verified-facts.md](verified-facts.md)); `check` and `status` were then
changed from that measurement. The changes are tested with the captured output, and
were confirmed on the same versions (fact 184).
Not measured: any other version, a system without the 32-bit loader, `watch` and the
tray (they use the same check).

- **`upgrade` refuses** while slackpkg+ is installed (the file
  `/usr/libexec/slackpkg/functions.d/slackpkgplus.sh` exists), with its SBo,
  Flatpak and csb steps, before it asks for a password. Turning slackpkg+ off in
  its configuration does not change this; removing the package does. The reason
  is that slackpkg+ changes what `slackpkg` does as root, and that a repository
  package cannot be rebuilt by this tool.
- **`check`, `watch` and the tray** run without root. slackpkg+ would turn the call
  of the check into a `slackpkg update` when the stored lists were not made with it
  (just installed, or turned off during the last update), and would change your GPG
  keyring. The check then leaves slackpkg+ out of the call, and the Slackware answer
  is right. Only what slackpkg+ says of Slackware itself decides the state and the
  notification. The tool still counts SBo, Flatpak and csb updates, although
  `upgrade` does not install them there.
- **`status`** has one line about the repositories:

  ```
  slackpkg+: changed or not reached since the last `slackpkg update`: one, two
  slackpkg+: no change seen in the repositories since the last `slackpkg update`
  slackpkg+: the repositories are not known; the last `slackpkg update` did not use slackpkg+
  ```

  A repository that changed and one that does not answer look the same in the
  output of slackpkg+. A repository that did not answer in the last `slackpkg
  update` and still does not is not named. A change in a repository does not mean
  that a package you have installed has an update.
- **After slackpkg+ is removed or turned off**, the stored lists still hold its
  lines, and slackpkg answers "updates" whatever the mirror has. The check says
  that it cannot answer (`update-needed`) until the next `slackpkg update`. Once
  slackpkg+ is removed, `slack-update upgrade` runs that update.
- **A repository that never answers** makes the check fail after 120 seconds, and
  keeps slackpkg locked during them: another slackpkg started meanwhile does
  nothing.
- slackpkg+ writes `~/.slackpkg/` in your home when the check calls it.
- **`broken`** checks the packages of the repositories, also one that replaces a
  stock package under the same name, when it has a tag of its own. **A repository
  package that has the name of a stock package and no tag is taken as stock and is
  not checked.** The tool gives no advice to rebuild a repository package.
- A conflict of csb with stock Slackware looks at the stock lines only. What the
  repositories offer is not looked at; a repository package that is installed
  under a name that csb builds is listed like one of any other source.

## Tray icon

`slack-update-tray` shows the state of the update check as an icon in the
tray, and starts `slack-update upgrade` from its menu. It only displays what
`check` and `upgrade` write: it checks nothing itself, never runs as root (it
refuses and exits with 2), never sends a notification and writes only in
`~/.local/state/slack-update/`. `watch` still makes the checks and sends the
notifications. Everything the menu does is also a command, so a desktop with no
tray loses nothing.

The tray is built and installed on its own: `make` and `make install` do not
include it:

```sh
make tray
make install-tray   # as root
```

See [BUILD.md](../BUILD.md) for what it needs. The tray is tested in
`make check`, on a private session bus with a fake tray host. On the author's
machine it ran on Cinnamon, KDE Plasma and Xfce, each under X11 and Wayland:
it started at login, showed its states, and "Check now", "Show status" and
"Update" worked from its menu on both the left and the right click (facts 98
to 104 in [docs/verified-facts.md](verified-facts.md)). It used about
7.5 MB of memory, the same after an hour (fact 106). Under Wayland, Cinnamon
shows the menu from Muffin 6.8.0 on: older versions show the icon but no menu
(fact 92). The final icons were seen on all six (facts 107 and 108), the one
of a running update on KDE Plasma under Wayland (fact 109).

### The icon and the menu

| Shown | When | Icon name | First line of the menu and the tooltip |
| --- | --- | --- | --- |
| Run in progress | The root phase of any user's `upgrade` run, or the whole of your own run in its tmux session until its summary | `slack-update-running` | Update in progress |
| Updates available | State `updates-available` | `slack-update-available` | Updates available - checked 14:05 |
| Check failed | State `check-failed` | `slack-update-failed` | Update check failing since 2026-11-18 14:05 |
| No new updates | State `no-new-updates` | `slack-update-none` | No new updates - checked 14:05 |
| Unknown | No valid result stored | `slack-update-unknown` | No check result yet |

The first row wins. Times are local; a date replaces the time when the check was
not made today. The states are those under "Update check", and "No new updates"
means the same as there. The icons are installed in the `hicolor` theme, in
`/usr/share/icons/hicolor/scalable/status/`.

A left click and a right click open the same menu:

| Entry | Does |
| --- | --- |
| First line | The text above. It is a label, not an action. |
| Check now | Runs `slack-update check`, with no terminal. The icon follows the result. |
| Show status | Opens a terminal that runs `slack-update status`. |
| Update | Opens a terminal that runs `slack-update upgrade`. While a run is going on the entry reads "Show the running update" and runs `slack-update attach`. |

"Check now" and "Update" are switched off while a check started from the menu
runs, because `upgrade` would refuse at the run lock. A run of another user of
the machine also shows "Update in progress" during its root phase; "Show the
running update" then says that you have no such session. Clicking "Check now" while a terminal
opened by "Update" waits for the password can make that run refuse at the run
lock, as with a check started by `watch`; this is accepted.

In the terminal, `upgrade` asks for the root password with `su`, as described
under "Upgrade". The tray does not obtain root itself. A user who cannot become
root can see the icon, but "Update" fails at the password prompt.

When a command ends, the terminal shows one line with what the exit status
means and waits for Enter, so that the summary stays on the screen. The tray
learns that a run has ended from `run-state` and `status`, not from the
terminal.

### Which terminal

The tray uses the terminal that your desktop is set to, found from
`XDG_CURRENT_DESKTOP`:

| Desktop | Where the terminal is set |
| --- | --- |
| Cinnamon | The GSettings key `org.cinnamon.desktop.default-applications.terminal` (`exec` and `exec-arg`) |
| KDE Plasma | `TerminalApplication` in `kdeglobals` |
| Xfce | The preferred terminal in `xfce4/helpers.rc` |

To change the terminal, change it in the settings of your desktop. The tray has
no setting of its own. When the desktop is none of these, the terminal is not
known to the tray or is not found, or it cannot be started, the tray uses
`xterm -e` and writes the reason to its log. The tray never runs a command
through a shell.

### When there is no tray

The tray needs the session bus; without it, it exits with 2 and says why. It
then waits up to 120 seconds for a tray host (a panel that shows
StatusNotifier items) to appear. If none appears, it writes one line to its
log and exits with 0; `watch` goes on checking and notifying. If the host goes
away later, for example when the panel restarts, the tray waits for it again
and registers again when it comes back.

Only one tray runs for each user in each session (the bus name is per
session). A second one prints a note and exits with 0.

On Cinnamon the host is the XApp status applet (`xapp-status@cinnamon.org`),
which comes with Cinnamon and is on its default panel. It must be on your panel
for the icon to show. On the tested Cinnamon, under X11, the minimal item (fact
90) showed with `org.cinnamon enable-indicators` false and true alike, so that
setting need not be changed (facts 89 and 90).

### Autostart

`make install-tray` installs `/etc/xdg/autostart/slack-update-tray.desktop`,
which starts `slack-update-tray` at login for every user, next to the entry of
`watch`. To turn it off for yourself, open the startup applications settings of
your desktop and switch off "slack-update tray", as described under "Update
check". On Cinnamon, under X11 and Wayland, switching it off there started no
tray at the next login, and switching it on again started one (facts 98 and
100). KDE Plasma's "Autostart" settings do not list the entry, because they
show only the entries in `~/.config/autostart` (Plasma 6.7.6, fact 101); there,
make a hidden copy by hand, which was tested:

```sh
mkdir -p ~/.config/autostart
{ cat /etc/xdg/autostart/slack-update-tray.desktop; echo 'Hidden=true'; } \
    > ~/.config/autostart/slack-update-tray.desktop
```

Remove the copy to turn the tray on again.

Xfce's "Application Autostart" lists the entry, and its switch worked (facts
103 and 104), but it does not copy the whole entry: it leaves a file with only
`[Desktop Entry]` and `Hidden=true` or `Hidden=false` in `~/.config/autostart`.
Xfce and Cinnamon still start the tray with that file. KDE Plasma reads it as
an entry with no `Exec` and starts nothing, even with `Hidden=false` (fact
105). If you also log in to Plasma, remove the file after switching the tray
on again in Xfce:

```sh
rm ~/.config/autostart/slack-update-tray.desktop
```

The entry of `watch` is written the same way by Xfce; that was not tested.

### Log

The tray writes `tray.log` in the state directory, next to `check.log`: one
line per event (start, host found or lost, each menu action, end). "Check now"
logs the exit code of `check`; the actions that open a terminal log whether the
terminal started, not an exit status. It is cut to its last 1000 lines when it passes
1100. A log that cannot be written gives a warning on standard error and does
not stop the tray.
