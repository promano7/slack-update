# Verified facts

This file records what was checked on the test machine, so that design decisions
rest on observed behaviour and not on memory. Each fact says how it was checked:

- **run**: a command was run and its result observed.
- **source**: the installed script was read; the behaviour was not triggered.
- **web**: read from the upstream page on the date shown.

Checked on 2026-11-10, as a normal user, without root, on Slackware64 -current
(kernel 6.18.45, slackpkg 16.0.1, pkgtools 15.1, sbopkg 0.38.3).

Facts marked **run (clone)** were checked on 2026-11-11 in a clone of that
machine, with root.

Facts that still need a graphical test or an outside source are listed at the
end as not yet verified.

## slackpkg: the update check

| # | Fact | How |
| --- | --- | --- |
| 1 | `slackpkg check-updates` with no updates exits 0 and prints `Slackpkg: No updated packages since last check.` on stdout. | run |
| 2 | With updates it prints `Slackpkg: Updated packages are available since last check.` on stderr, prints nothing on stdout, and exits 100. The same as root and as a normal user. | run (clone) |
| 3 | With an unreachable mirror it exits 0 and prints nothing but an empty line. | run |
| 4 | With a lock file present it exits 0 and prints "Another instance of slackpkg is running". | run |
| 5 | With a `slackpkg.conf` older than the installed slackpkg it exits 0 and prints "Your slackpkg.conf is outdated". | source, and seen earlier the same day |
| 6 | It downloads one file, `CHECKSUMS.md5.asc` (232 bytes), and compares it with the copy stored by the last `slackpkg update`. It does not download the ChangeLog. | source |
| 7 | Commands allowed without root: `check-updates`, `search`, `file-search`, `show-changelog`, `info`, `help`. | source |
| 8 | Every file in `/var/lib/slackpkg` is world-readable, including `ChangeLog.txt`, `PACKAGES.TXT`, `CHECKSUMS.md5` and `pkglist`. | run |
| 8b | With no mirror selected it exits 0 and prints "You do not have any mirror selected" on stdout. With two mirrors selected it exits 0 and prints "Slackpkg only works with ONE mirror selected". | run (clone) |
| 8c | A missing Slackware GPG key does not affect `check-updates`: with an empty keyring it still reports updates and exits 100. A normal user's keyring does not hold the key. | run (clone) |
| 8d | The configuration directory can be replaced with the `CONF` environment variable, also for a normal user. | run (clone) |

Consequence: exit code 0 does not mean "no updates". Only the exact line in
fact 1 means that. Exit 100 means updates. Anything else is a failed check.

## slackpkg: locks and signals

| # | Fact | How |
| --- | --- | --- |
| 9 | The lock is a file `/var/lock/slackpkg.<pid>`. `/var/lock` is world-writable with the sticky bit. | source, run |
| 10 | Any user can create a file matching `/var/lock/slackpkg.*`. While it exists, every slackpkg command except `search`, `file-search` and `help` exits 0 with a message and does nothing. | source, run |
| 11 | `check-updates` run by a normal user creates the lock for its duration and removes it on exit. | source, run |
| 12 | slackpkg cleans up on SIGINT, SIGALRM and SIGTERM only. SIGHUP is not trapped, so a closed terminal leaves the lock file and the temporary directory behind. | source |

Consequence: a timed check can make a root run exit with "another instance", and
a stale lock makes every later check look like "no updates" unless the output is
read.

## slackpkg: exit codes and prompts

| # | Fact | How |
| --- | --- | --- |
| 13 | Exit 20 means "nothing to do" for `install`, `reinstall`, `upgrade`, `download`, `remove`, `clean-system`, `upgrade-all` and `install-new`. Seen for `install-new`, `upgrade-all` and `clean-system`; each also exits 0 after doing its work. | source, run (clone) |
| 14 | Exit 50 means slackpkg upgraded itself during `upgrade-all` and stopped; the command must be run again. | source |
| 15 | Exit 1 means an error was logged during the run. Any other end is exit 0, including a refusal at a prompt. | source |
| 16 | With `DIALOG=on`, every list is a checklist with all entries preselected. This includes the `clean-system` removal list. | source |
| 17 | Cancel or Esc in the dialog is reported as "DIALOG ERROR" and exits 1. Confirming with nothing selected exits 0. | source |
| 18 | With `DIALOG=off`, slackpkg prints the list and asks `(Y/n)`. With `-batch=on` the answer is `DEFAULT_ANSWER`. `slackpkg -dialog=off -batch=on -default_answer=n clean-system` prints the candidates, one per line between "Looking for packages to remove" and "Total package(s): N", removes nothing and exits 0. | run (clone) |
| 18b | With the real configuration that command listed one candidate, `grantlee`. With a copy of the configuration whose blacklist lacked `_csb`, it listed 40: the 39 `_csb` packages and `grantlee`. The package database was unchanged after both runs. | run (clone) |
| 18c | The same list-only form works for `install-new` and `upgrade-all`. | run (clone) |
| 19 | At the `.new` prompt, "Overwrite" replaces all old files at once. The old files are kept with the suffix `.orig` when `ORIG_BACKUPS` is on. | source, and seen on this machine |
| 20 | `upgrade-all` upgrades slackpkg first, then `sed`, `readline`, `aaa_elflibs`, `aaa_libraries`, `glibc-solibs`, `aaa_glibc-solibs` and `pkgtools`, and `kernel-generic` last. | source |
| 21 | After a kernel upgrade slackpkg prints a message about lilo or "your boot manager (like GRUB)". It runs nothing. | source |

## slackpkg: mirrors and test options

| # | Fact | How |
| --- | --- | --- |
| 22 | Mirrors starting with `file://`, `cdrom://` or `local://` are treated as local paths. | source |
| 23 | The mirror can be set on the command line with `-mirror=<url>`. | source, run |
| 24 | The `ROOT` environment variable is honoured for the configuration directory, the work directory and the package database. | source |
| 25 | `slackpkg download` fetches packages without installing them. | source |
| 25b | slackpkg completes a whole cycle with `ROOT` set to a separate directory and a `file://` mirror of dummy packages: `update`, `install-new` (installed the package marked "Added." in the ChangeLog), `upgrade-all` (1.0 to 2.0) and `clean-system` (removed the package absent from the mirror). The real package database and `/var/lib/slackpkg` were unchanged. | run (clone) |
| 25c | A mirror needs these files for `update` to succeed: `ChangeLog.txt`, `FILELIST.TXT` (first line a date in the C locale), `CHECKSUMS.md5`, `CHECKSUMS.md5.asc` (any text containing "PGP" when run with `-checkgpg=off`), and per package set `MANIFEST.bz2` and `PACKAGES.TXT`. `tests/check-root.sh` builds such a mirror. | run (clone) |
| 25d | The lock in `/var/lock` is not affected by `ROOT`: a run in a separate root still blocks, and is blocked by, a run on the real system. | source |

## Package database

| # | Fact | How |
| --- | --- | --- |
| 26 | Installed packages are in `/var/lib/pkgtools/packages`; `/var/log/packages` is a symlink to it. | run |
| 27 | Replaced and removed packages are in `/var/log/pkgtools/removed_packages`, world-readable. Entries are named `<package>-upgraded-<date>,<time>`. There were 856 entries. | run |
| 27b | Each entry in `removed_packages` keeps the full file list of the replaced package, including its libraries. The library a replaced package used to ship can be read from there. | run |
| 27c | 53 installed packages have a name that is not in the stock list `/var/lib/slackpkg/pkglist`: the 52 tagged ones and `grantlee`, an untagged former stock package. | run |
| 27d | `removepkg` moves the record of a package from `packages` to `removed_packages` with `mv` (`/sbin/removepkg` line 456), so the record keeps its modification time, the time the package was installed or last upgraded; only its change time is the time of the removal. Seen on 2026-11-18: `atkmm-2.28.5-x86_64-2`, removed at 17:09, had the modification time 2026-11-11 18:23 and the change time 2026-11-18 17:09. A record named `-upgraded-` carries the date of the upgrade in its name. | run, source |
| 28 | Stock packages have no tag after the build number. The installed tags were `_SBo`, `_csb` and `_wsr`. | run |
| 29 | `_wsr` is the tag of the `sbopkg` package downloaded from sbopkg.org. It is not a repository. | run |

## Stock tools and libraries

| # | Fact | How |
| --- | --- | --- |
| 30 | These are stock packages: `screen`, `tmux`, `efibootmgr`, `meson`, `binutils` (`readelf`), `elfutils` (libelf), `util-linux` (`script`), `dialog`, `xterm`. | run |
| 31 | `lilo`, `elilo` and `grub` are all installed as stock packages on a full install. The presence of a package or of its files in `/boot` does not show which bootloader is in use. | run |
| 32 | Development files are present for gtk+-3.0 3.24.52, appindicator3-0.1 12.10.0, libnotify 0.8.8, libelf 0.196 and dbusmenu-gtk3. ayatana-appindicator is not present. | run |
| 33 | In the Cinnamon session the setting `org.cinnamon enable-indicators` is false. | run |

## Interpreters and libraries

| # | Fact | How |
| --- | --- | --- |
| 34 | Perl's vendor directory is `/usr/lib64/perl5/vendor_perl`, with no version in the path. A path check cannot detect a Perl version change. | run |
| 35 | Python's module directories carry the version: `/usr/lib64/python3.12/site-packages` and `/usr/lib/python3.12/site-packages`. | run |
| 36 | `aaa_libraries` keeps older library versions next to current ones, for example `libreadline.so.6` and `.so.7` next to `.so.8`. A package linked to an old version can keep working after the upgrade. | run |
| 37 | The ChangeLog uses fixed phrases: "Shared library .so-version bump." (280 times in the stored file), "Recompiled against" (1795 times) and "Removed." (137 times). | run |

## Kernel and bootloader

| # | Fact | How |
| --- | --- | --- |
| 38 | The install script of `kernel-generic` runs `/usr/sbin/geninitrd`. | source |
| 39 | `geninitrd` calls `/var/lib/pkgtools/setup/setup.01.mkinitrd`, which generates the initrd, removes orphaned initrds, and runs `/usr/sbin/update-grub` when `AUTO_UPDATE_GRUB` is true. | source |
| 40 | `AUTO_UPDATE_GRUB` defaults to true and is true in `/etc/default/geninitrd` on this machine. | source, run |
| 41 | `update-grub` is a two-line script: `exec grub-mkconfig -o /boot/grub/grub.cfg`. | source |
| 42 | This machine boots through EFI with GRUB (`/boot/efi/EFI/GRUB`). There is no `/etc/lilo.conf` and no elilo configuration on the EFI partition. | run |

Consequence: on -current with GRUB, a kernel upgrade already regenerates the
initrd and `grub.cfg`. The tool's bootloader step should check the result and
run `update-grub` only if the check fails. lilo and elilo are not updated by any
stock script.

## Privilege

| # | Fact | How |
| --- | --- | --- |
| 43 | `/etc/login.defs` sets `ENV_SUPATH` with `/sbin` and `/usr/sbin`, and `ENV_PATH` without them. `ALWAYS_SET_PATH` is not set. | run |
| 44 | The test user is in the `sudo` group and sudo asks for a password. | run |
| 44b | `su` is the one from the `shadow` package. `su root -c COMMAND`, without a login shell, sets `PATH` to `ENV_SUPATH`, which includes `/sbin` and `/usr/sbin`, whatever the caller's `PATH` was. It keeps the caller's other variables. Checked with root as the caller. | run (clone) |
| 44c | `su - root -c COMMAND` gives the full login environment of root and drops the caller's variables. | run (clone) |
| 44d | `sudo` sets `PATH` from `secure_path`, which includes `/sbin` and `/usr/sbin`, sets `SUDO_USER`, and keeps `DISPLAY`. | run (clone) |
| 44e | `pkexec` (polkit 127) gives the command a fixed `PATH` with `/usr/sbin` and `/sbin`, sets `PKEXEC_UID`, keeps `TERM`, and drops `DISPLAY` and other caller variables. | run (clone) |
| 44f | `pkexec` run by a normal user with a graphical session waits for the session's polkit agent to ask for a password. | run (clone) |

## SBo and csb

| # | Fact | How |
| --- | --- | --- |
| 45 | The SBo repository (branch `current`) carries `cinnamon-desktop`, `libgnomekbd`, `xapp`, `nemo` and `nemo-fileroller`, but not `cinnamon`, `muffin` or `cjs`. Cinnamon cannot be installed from SBo alone. | run |
| 46 | `sbotools` is on SBo. Its README says it does reverse dependency rebuilds and checks for missing shared object dependencies. It is prior art for the breakage check. | run |
| 47 | csb `master` has a `BUILD_ORDER` file with 39 entries. Each entry is a package name. | web |
| 48 | `nemo-fileroller` is not in csb's `BUILD_ORDER`; SBo is its only source. | web, run |
| 49 | The 39 installed `_csb` packages match the 39 entries of `BUILD_ORDER` exactly. Earlier the same day five leftovers from older csb versions were installed (`caribou`, `clutter`, `cogl`, `pytz`, `zenity`) and `gtk4-layer-shell` was missing: csb does not remove packages it has dropped. | web, run |
| 50 | The SlackBuilds.org guidelines say `REQUIRES` lists other SlackBuilds.org packages and must not list anything that is part of Slackware. Dependencies on other SBo packages are therefore allowed. | web |

## Checked for the roadmap review

Checked on 2026-11-11 on the test machine, as a normal user.

| # | Fact | How |
| --- | --- | --- |
| 51 | On 2026-11-10 every installed package with a tag matched one of the three lines of `/etc/slackpkg/blacklist` (`[0-9]+_SBo`, `[0-9]+_csb`, `[0-9]+_wsr`). One other non-stock package matched no line: `grantlee`, which has no tag and is former stock. `clean-system` removed it on 2026-11-11. | run |
| 52 | With no pending `slackpkg.conf.new`, `slackpkg check-updates` runs as a normal user and prints the "no updated packages" line. | run |
| 53 | No package named in csb's `BUILD_ORDER` is installed with the `_SBo` tag. | run, web |
| 54 | The local copy of the SBo repository (branch `current`) has no entry named `slack-update`, and the stock package list has none either. The closest names on SBo are `slackpkg-update-notify` and `slackupdr`. Other places, such as GitHub, were not searched. | run |
| 55 | The SlackBuilds.org FAQ says its scripts are written for the most recently released Slackware version, tested on a full install with the latest patches, and that -current is not supported. | web |
| 56 | `libgirepository` is shipped by the stock packages `glib2` and `gobject-introspection`. | run |
| 57 | No installed `_SBo` package ships a file under a Perl module directory, so where SBo Perl modules are installed could not be observed here. | run |
| 58 | The csb README says its packages can be built one at a time in the order of `BUILD_ORDER`, as an alternative to `build-cinnamon.sh`. Each package has its own directory. | web (2026-11-10) |

## Exit criteria of Milestone 2

Checked on 2026-11-13 on the test machine (kernel 7.3.4, slackpkg 16.0.1), as
a normal user, with `build/slack-update` built from commit `660aab0`. Nothing
was installed system-wide. The changed configurations were copies of
`/etc/slackpkg` passed with `CONF` (fact 8d). Each run of `check` was followed
by `status`; both gave the same state, and `check.log` got one line per run.

| # | Fact | How |
| --- | --- | --- |
| 59 | No updates: right after the author's `slackpkg update` of 18:52, `check` printed "No new updates." and exited 0; `status` showed "no new updates" with the warning that this does not mean every package is up to date, and exited 0. The check took under one second. | run |
| 60 | Unreachable mirror: with a copy whose only mirror is `http://unreachable.invalid/slackware64-current/`, `check` printed "Check failed: the mirror could not be reached." and exited 2 (reason `mirror-unreachable`); `status` exited 2. | run |
| 61 | slackpkg takes the release of the mirror from its URL: the text after the last `-`, without the final character (`core-functions.sh` line 292). Before that, `/usr/sbin/slackpkg` trims blanks from each `mirrors` line, drops lines with a blank inside, keeps only lines starting with `file://`, `cdrom://`, `local://`, `http(s)://` or `ftp(s)://`, and ends each with exactly one `/` (lines 58-71, read 2026-11-14). For a mirror that does not end in `-current/` it runs `rm -f /var/lib/slackpkg/current`, which as root silently drops the marker of the "-current mirror" question. As a normal user the `rm` fails and prints "rm: cannot remove '//var/lib/slackpkg/current': Permission denied"; `check` did not recognise that line and reported the check as failed (reason `unrecognised`), which is the fail-closed rule. Seen with the mirror `http://unreachable.invalid/`; the file was not changed. | run, source |
| 62 | Outdated configuration: with `SLACKCFVERSION=1.0` set in a copy of `slackpkg.conf` (slackpkg uses the variable only to compare it with its own version, `core-functions.sh` lines 194 to 210), `check` printed "Check failed: slackpkg.conf is outdated." and exited 2 (reason `config-outdated`). | run |
| 63 | Lock held: with `/var/lock/slackpkg.PID` naming a running process (a `sleep`), `check` printed "Check failed: slackpkg is running." and exited 2 (reason `slackpkg-running`). After that process ended, with the file left in place, it printed "Check failed: a slackpkg lock file names a process that is not running." and exited 2 (reason `stale-lock`). With the file removed, the next check gave "no new updates" again. | run |
| 64 | None of the failed checks above sent a notification: the run of failures reached 5 checks in a row but was under 24 hours old, and the field `notified` stayed `none`. | run |
| 65 | Real updates: on 2026-11-14 the mirror had new ChangeLog entries since the `slackpkg update` of 2026-11-13. The `watch` started by the per-user autostart entry at the 09:11 login ran its first check two minutes later (09:13:47): slackpkg exited 100, the state became `updates-available`, `notified` became `updates-available`, and `check.log` recorded the notification as `sent`. The author saw the notification "Slackware updates available" on the desktop. Four later logins and the check of fact 68 sent no second one (facts 67 and 68). | run |
| 66 | Autostart in Cinnamon: with `data/slack-update-watch.desktop` copied to `~/.config/autostart/` and `Exec=` set to the absolute path of `build/slack-update watch`, every login of 2026-11-13 and 2026-11-14 started one `watch`, also after a restart of the machine. The entry shows as "slack-update watch" in Cinnamon's startup applications settings and stayed turned on across logouts and the restart. The system-wide entry in `/etc/xdg/autostart/` was not tried, because installing it needs root. | run |
| 67 | Logout and a new login in under a minute: the `watch` of the old session (started 09:11:45) was not ended by the logout. It was moved under `init` (parent PID 1) and was still running 55 seconds after the new `watch` had started (09:19:25). By 09:31:58 only the new `watch` was left: the old one ended at a later wake, when the session bus no longer answered. The new login did not send a second notification; no check was due, so none ran. | run |
| 68 | Logout during a check and a new login in under a minute. For this test the entry's `Exec=` set `SLACK_UPDATE_SLACKPKG` to a wrapper that waits 100 seconds and then runs `/usr/sbin/slackpkg`, and `checked` in the status file was moved 7 hours back, keeping `notified`, so the next wake ran a check. The check of the old session started at 09:42:47; the author logged out during its wait and logged in again; the new `watch` started at 09:43:05. At 09:43:51 both were running, the old one inside its check. The old check was not ended by the logout: slackpkg ran at 09:44:27 and exited 100, the state stayed `updates-available`, and `check.log` recorded no notification, because `notified` was already `updates-available`. By 09:52:09 only the new `watch` was left. | run |
| 69 | Turning the entry off in Cinnamon's startup applications settings rewrites `~/.config/autostart/slack-update-watch.desktop` in place with `X-GNOME-Autostart-enabled=false`; it writes no `Hidden=` line. The rewritten file keeps the keys and drops the comment lines, including the licence header. The next login (09:53) started no `watch`. The `watch` of the previous session, moved under `init`, ended at its next wake, at 09:56:29, three and a half minutes after the logout. Turning the entry on again wrote `X-GNOME-Autostart-enabled=true`; it takes effect at the next login and starts nothing in the current session. | run |

## Observed in real upgrades

| # | Fact | How |
| --- | --- | --- |
| 70 | Stock -current can replace a package with a lower version. On 2026-11-14 the ChangeLog entry of Fri Nov 13 22:45:28 UTC 2026 listed `d/flex-2.6.4-x86_64-6.txz: Rebuilt.` and said the newer flex was reverted. `slackpkg upgrade-all` replaced the installed `flex-2.6.10-x86_64-1` with it, as it did the 78 real upgrades of the same run. A version that goes down in a stock upgrade is therefore normal, and it is slackpkg following the mirror, not a downgrade made by the tool. | run |
| 71 | `dialog --checklist` runs inside a detached tmux session (tmux 3.8, `tmux new-session -d -x 100 -y 30`): `tmux capture-pane` showed the box with both entries checked; keys sent with `tmux send-keys` (Space, Enter) unchecked the first entry and confirmed; `dialog` exited 0 and printed the remaining tag. Checked as a normal user on 2026-11-14, without slackpkg. | run |
| 72 | On this -current machine the release files disagree. `/etc/os-release` (from `aaa_base-16.0`) has `VERSION_ID=16.0` and `VERSION_CODENAME=current`, but `PRETTY_NAME` says "Slackware 15.0 x86_64 (post 15.0 -current)" and `CPE_NAME` ends in `15.0`. `/etc/slackware-version` says "Slackware 15.0+". So `VERSION_ID` alone would take -current for 16.0; only `VERSION_CODENAME` tells them apart. The mirror is `https://mirrors.slackware.com/slackware/slackware64-current/`, and `/var/lib/slackpkg/current` exists. | run |
| 73 | `slackpkg update` ends through `cleanup`, which exits 0 unless an error was written to slackpkg's `error.log`. So it exits 0 after "Error downloading from ... Please check your mirror", after a failed GPG check of `CHECKSUMS.md5`, and after the user answers no to "No changes in ChangeLog.txt ... download all other files" or to "FILELIST.TXT seems to be older than the last one" (`updatefilelists` and `cleanup` in `core-functions.sh`, slackpkg 16.0.1). | source |
| 74 | `/usr/sbin/slackpkg` sources every `/usr/libexec/slackpkg/functions.d/*.sh` (line 310). The stock directory holds `dialog-functions.sh` and `post-functions.sh`, both shipped by the `slackpkg` package. slackpkg+ is not installed on this machine. | source, run |

## The cycle in a separate root (make check-root)

Run by the author on 2026-11-14 on the development machine (slackpkg 16.0.1),
with `sudo make check-root` at commit `ca0b639`, and again at `cffae85` after
the fixes of the final review (`script` under `LC_ALL=C`, the run lock closed
for children): all 42 checks passed both times. A third run, at `cd95bfb`
with the refusals of fact 78 added, passed all 61 checks. It extends facts
18b, 25b and
25c from the clone to the real slackpkg driven by the root phase itself.

| # | Fact | How |
| --- | --- | --- |
| 75 | A test copy of the root phase (built with its paths in a separate root and a fake `update-grub`), run as root in a tmux pane with the real slackpkg and the real `script`, completed two whole cycles against a `file://` mirror; all 42 checks passed. Run 1: the new ChangeLog entries were shown in `less`; `install-new` installed the package marked "Added."; `upgrade-all` upgraded the package named `slackpkg` first and exited 50, the pre-flight ran again and `upgrade-all` ran a second time; the `blacklist.new` it shipped was overwritten at slackpkg's `.new` prompt and the lost line `[0-9]+_csb` was reported; the guard skipped `clean-system` for the package tagged `_sut` and named its blacklist line `[0-9]+_sut`; the kernel check offered `update-grub` for the stale `grub.cfg` and the fake ran. The run ended "completed with warnings" (exit 1). Run 2, after the tagged package was removed: `clean-system` removed only the untagged package that the ChangeLog marks "Removed.", and the run ended "completed" (exit 0). No `/var/lock/slackpkg.*` was left, and the listings (name, type, size, mtime, mode, owner) of the real `/var/lib/pkgtools`, `/var/log/pkgtools`, `/var/lib/slackpkg`, `/etc/slackpkg`, `/boot`, `/var/cache/packages`, `/var/lib/slack-update` and `/var/log/slack-update` were unchanged. | run |
| 76 | `slackpkg update` runs `get_gpg_key && import_gpg_key` whenever `GPGFIRSTTIME` is 0 (`/usr/sbin/slackpkg` lines 352-353), whatever `CHECKGPG` says. `GPGFIRSTTIME` counts the Slackware key in `gpg --list-keys` (`core-functions.sh` line 409). `get_gpg_key` (line 580) pings www.slackware.com and downloads the key, or asks whether to take it from the mirror; `import_gpg_key` (line 613) runs `mkdir -p ~/.gnupg` and imports it into the keyring of `$HOME`, root's real keyring, not one under `ROOT`. `make check-root` therefore refuses when root's keyring lacks the key. | source |
| 77 | After `install`, `upgrade`, `upgrade-all` and `install-new`, slackpkg runs `lookoldpkgfiles` (`/usr/sbin/slackpkg` line 633, when `POSTINST` is not off). When `KEEP_N_LAST_PKG_METADATA` is set above 0 (`post-functions.sh` line 358) it deletes old entries from `removed_packages` and `removed_scripts` under `/var/lib/pkgtools`, or `/var/log` when that directory is missing (lines 362-364 and 397). It ignores `ROOT`, so a run in a separate root would delete on the real system. `make check-root` writes its own `slackpkg.conf` for that reason. | source |
| 78 | Run as root by `sudo make check-root` on 2026-11-14 (exit criteria 1 and 2 of Milestone 3). The normal build of the front end, `slack-update upgrade` with an empty environment and empty standard input, exited 3 with "must be run as a normal user, not as root", and said nothing of a run in progress although the test held the run lock. The test copy of the root phase, started directly with `run` in the separate root left by the second run of fact 75, exited 3 with "the run was not started" and left `run-state` as that run wrote it, for each of: an `os-release` without `VERSION_CODENAME` ("installed release is unknown"), a mirror line ending in `slackware64-15.0/` ("mirror release is 15.0"), an `/etc/lilo.conf` next to GRUB ("bootloader is several") and a `slackpkgplus.sh` in `functions.d` ("slackpkg variant is slackpkg+"). The front end refuses the same four cases before asking for a password; that is tested by `make check` (`tests/test-upgrade.sh`). | run |

## Exit criteria of Milestone 3 on the test machine

Checked on the test machine after `sudo make install` at commit `e420805`, with
the VirtualBox snapshot `before-install-2026-11-14` taken.

| # | Fact | How |
| --- | --- | --- |
| 79 | The system-wide autostart entry, turned off per user, starts no `watch`. On 2026-11-14 the per-user entry of fact 66 (which has the same file name and pointed at `build/`) was moved out of `~/.config/autostart/`. At the next login (18:45) the system-wide entry `/etc/xdg/autostart/slack-update-watch.desktop` started `/usr/bin/slack-update watch`; the `watch` of the old session, from `build/`, ended at 18:50 when its session bus no longer answered (as in fact 67). The entry was then turned off in Cinnamon's startup applications settings: they created `~/.config/autostart/slack-update-watch.desktop` (18:52:35) with the keys of the system-wide entry and `X-GNOME-Autostart-enabled=false`, and no `Hidden=` line. After a logout and a login at 18:56, no `slack-update watch` was running at 19:00; the one of the session before had ended. | run |
| 80 | Real run 1 (2026-11-14, 19:06:50 to 19:10:17; journal `/var/log/slack-update/run-2026-11-14T19-07-11/journal`). `slack-update upgrade` was started by the author in a Cinnamon terminal window; `su` asked for the root password and started one root phase, `/usr/libexec/slack-update/slack-update-root run` (exit criterion: `su` with the password typed by the author). While `slackpkg update` waited at "Do you really want to download all other files (y/N)?" the window was closed: the tmux session lived on with no client, `run-state` said `in-progress` at step `update`, and the processes of `su`, the root phase and slackpkg were still there. Meanwhile a second `slack-update upgrade` exited 3 with "another run of slack-update is in progress" and the hint to attach, and asked for no password; `slack-update check` exited 2 with "A run of slack-update upgrade is in progress; no check was made", and left `status` and `check.log` as they were. `slack-update attach` from a new window showed the same prompt. Answered n: `update` was judged done by the following `check-updates`; "No new ChangeLog entries since the last update", "Continue with the upgrade?" answered y; `install-new` and `upgrade-all` exited 20 (nothing), `clean-system` found no candidate, no kernel package changed. The run ended "completed with warnings" because 49 `.new` files are left in `/etc`, the expected state. The check at the end of the run (19:10:29) wrote `no-new-updates` and `status` showed it. No `/var/lock/slackpkg.*` was left. No file in the author's home is owned by root and newer than the run; the 8 that root owns there are older (the newest from 2026-11-11) and are the baseline for the check after the ten runs. | run |
| 81 | `su root -c env`, run on 2026-11-14 by the author as a normal user in a Cinnamon terminal, with the root password typed (`su` from `shadow`, no login shell). It set `HOME=/root`, `USER=root`, `LOGNAME=root` and `PATH=/usr/local/sbin:/usr/local/bin:/sbin:/usr/sbin:/bin:/usr/bin` (`ENV_SUPATH`), and `XAUTHORITY` pointed at a new `/root/.xauth*` file (from `pam_xauth`). It removed nothing else that was printed: among others `DISPLAY`, `DBUS_SESSION_BUS_ADDRESS`, `XDG_RUNTIME_DIR` (the author's `/run/user/1000`), `SESSION_MANAGER`, `XDG_SESSION_ID`, `PKG_CONFIG_PATH`, `LANG`, `LC_COLLATE`, `TERM`, `LESSOPEN`, `INPUTRC` and `PWD` (the author's home) reached the command. This is fact 44b with the password step exercised, and it is why the root phase starts itself again under `env -i` and changes to `/`. | run |
| 82 | Real run 2 (2026-11-14, 19:20:26 to 19:20:57; journal `/var/log/slack-update/run-2026-11-14T19-20-26/journal`), from a plain console with no X: the author logged in on tty2 (19:19, shown by `last`) and ran `slack-update upgrade --sudo`; `sudo` asked for the author's own password and started the root phase: `/var/log/secure` has `sudo: promano : TTY=pts/2 ; PWD=/home/promano ; USER=root ; COMMAND=/usr/libexec/slack-update/slack-update-root run` at 19:20:25, the pane of the tmux session (exit criteria: a plain console, and `--sudo` with the author's password). On this machine the prompt of `sudo` reads "Contraseña:", the same as the one of `su`. Answered n to slackpkg's "download all other files" and y to "Continue with the upgrade?". `update` done, `install-new` and `upgrade-all` exit 20, no `clean-system` candidate, no kernel change; the run ended "completed with warnings" (the 49 `.new` files of fact 80), the expected state. The check at the end (19:21:08) wrote `no-new-updates`; the tmux server ended with the session; no `/var/lock/slackpkg.*` was left and no file in the author's home is owned by root and newer than run 1. | run |
| 83 | Real runs 3 and 4 (2026-11-14), a killed run and the run after it (exit criterion 8). Run 3 (`run-2026-11-14T19-27-43`) was started with `slack-update upgrade` and `su`; while `slackpkg update` waited at "download all other files (y/N)?", the root phase (`slack-update-root --clean-env run`) was sent SIGKILL. `run-state` stayed `in-progress` at step `update`, the run lock was free at once (the children do not hold it), and the journal stayed empty. `su` ended and the front end printed "The run did not finish: the root phase stopped at step update without recording its end", with every step "not run". But slackpkg, its `script` and its shell lived on in the pane, still waiting at the prompt, with `/var/lock/slackpkg.<pid>` and `/tmp/slackpkg.*`; so the check at the end of the run wrote "check failed: slackpkg is running". `/var/lock` is on disk, not on a tmpfs, so a lock left there survives a restart. slackpkg was then sent SIGTERM: it removed its lock and its temporary directory. Run 4 (`run-2026-11-14T19-33-04`), with `su`: the front end showed the pre-flight warning that the previous run did not finish at step `update` and the author answered yes (the text was not copied; the root phase, which runs the same check and asks again for any warning not passed to it as accepted, asked nothing). The root phase checked every installed kernel again because the previous run did not finish ("ok": each is in `grub.cfg` with its modules and initrd). The run ended "completed with warnings" (the 49 `.new` files), and the check at the end wrote `no-new-updates`. | run |
| 84 | Real run 5 (2026-11-14, `run-2026-11-14T19-56-23`, with commit `0dade19` installed), a cancelled run, and `watch` during a run (exit criterion 3). Started with `slack-update upgrade` and `su`. While `slackpkg update` waited at its prompt and the run held the run lock, `checked` in the author's `status` was moved 7 hours back (19:56:54), so that a check was due. The `watch` of the session (started 19:01:54) woke at 19:59:12 (the start of its next `sleep 300`) and made no check: `check.log` got no line and `checked` did not change until the run ended. Then n to "download all other files" and n to "Continue with the upgrade?": the run ended "cancelled at step update: the upgrade was not confirmed after the new ChangeLog entries", `install-new`, `upgrade-all` and `clean-system` "not run", the kernel check "none"; the session recorded exit 2. The check at the end of the run (20:06:05) wrote `no-new-updates` and a new `checked`. | run |
| 85 | Real run 6 (2026-11-14, `run-2026-11-14T20-08-18`, commit `0dade19` installed), a failed step. Started with `slack-update upgrade` and `su`; while `slackpkg update` waited at "download all other files (y/N)?", the network was turned off in the guest with `nmcli networking off`, and the prompt was answered n. `slackpkg update` exited 0; the `check-updates` that confirms it printed only an empty line and exited 0 (as in fact 3), so `update` was judged failed: "check-updates did not confirm that the package lists match the mirror (update exited with code 0)". The later package steps were not run, the kernel check ran ("none"), and the run ended "failed at step update" with exit 2. The check at the end of the run wrote `check-failed` with the reason `mirror-unreachable`, which `status` showed. The network was then turned on again. | run |
| 86 | Real run 7 (2026-11-14, `run-2026-11-14T20-14-31`, commit `0dade19` installed): replacing the installed program during a run did not change the run. While `slackpkg update` waited at its prompt, with `/bin/bash /usr/bin/slack-update upgrade --in-session` and `/bin/bash -p /usr/libexec/slack-update/slack-update-root --clean-env run` running, both files were overwritten in place with `cp` (the same inodes, now a few bytes longer) by copies whose summaries carry a mark: "(replaced copy)" in the heading of the front end's summary and "REPLACED" before the root phase's "The run completed with warnings". The prompts were answered n and y; the run went through every step and ended "completed with warnings" (the 49 `.new` files) with exit 1, and neither mark appeared anywhere in the session. The programs were then installed again with `make install`. | run |
| 87 | Real runs 8 and 9 (2026-11-14, `run-2026-11-14T20-21-59` and `run-2026-11-14T20-25-29`, commit `0dade19` installed), the `clean-system` guard on the real system (exit criterion 4), with the VirtualBox snapshot `before-clean-system-guard-2026-11-14` taken. Two dummy packages were built for it, each installing only one README under `/usr/doc`. Run 8, with `slack-update-dummy-1.0-noarch-1_sut` installed (the tag `_sut` is in no blacklist line): the guard skipped `clean-system` without starting slackpkg's dialog and named the package and the line that covers it, `[0-9]+_sut`; the run ended "completed with warnings: clean-system skipped by its guard; 49 .new file(s) left in /etc", exit 1. Run 9, after that package was removed and `grantlee-5.3.1-x86_64-2` was installed (the exact name, version, architecture and build of a `Removed.` line in the local ChangeLog, and a name not in the stock list): the guard let the step run, slackpkg's dialog offered that package alone, and once it was confirmed `clean-system` removed it ("done (1 package(s) changed)"); the run ended "completed with warnings" (the `.new` files), exit 1. Both dummies are now recorded in `/var/log/pkgtools/removed_packages`. | run |
| 88 | Real run 10 (2026-11-18, 16:24:26 to 16:35:44; journal `/var/log/slack-update/run-2026-11-18T16-24-26/journal`, commit `d9706e9` installed), a kernel upgrade and a `.new` prompt, with a VirtualBox snapshot taken. Started with `slack-update upgrade` and `su` in a terminal window of the system; while the run waited at the tool's own prompt "Continue with the upgrade? [y/N]" (after the ChangeLog in `less`, not a dialog of slackpkg), the window was closed and the run was attached again with `slack-update attach` from a new window; it showed the same prompt and went on. The mirror's newest ChangeLog entry was `Wed Nov 18 01:23:10 UTC 2026`. `update` done; `install-new` exit 20 (nothing); `upgrade-all` done, 43 packages changed, among them `kernel-generic` 7.3.4 to 7.3.5 and `grub` 2.16 build 4 to 5. The install script of `kernel-generic` made `/boot/initrd-7.3.5.img`, removed the orphaned `/boot/initrd-7.3.4.img` and ran `/usr/sbin/update-grub` by itself ("Found linux image: /boot/vmlinuz-7.3.5"), as `AUTO_UPDATE_GRUB=true` in `/etc/default/geninitrd` says (fact 39, now seen in a real run). Then slackpkg's `.new` prompt listed 48 files and the author answered K (keep). `clean-system` found no candidate. The kernel check said "ok: the new kernel is in grub.cfg, with its modules and initrd" and offered no `update-grub`. `run-state` says `completed-with-warnings`, "49 .new file(s) left in /etc; a restart is needed for the new kernel"; the session recorded exit 1. The check at the end of the run (16:35:59) wrote `no-new-updates` and `status` showed it. No file in the author's home is owned by root and newer than run 1: root owns 9 files there, the 8 of fact 80 and `~/Descargas/claude-desktop/claude-desktop_5.11492.5_amd64.deb`, created on 2026-11-15 at 09:06 by an SBo upgrade the author ran by hand, outside any run. A run started a few minutes before (`run-2026-11-18T16-19-56`) from the terminal panel of the Claude desktop app is not counted: tmux got no window size there (`script` recorded `COLUMNS="-1" LINES="-1"`) and text the author did not type showed in the pane (`YwStDtP9`), most likely the replies of that terminal to queries of tmux. It stopped advancing after `update`, with no slackpkg dialog on screen, and the author killed its window; the root phase recorded `update` and the kernel check ("none") and changed no package, and the front end, whose session ended without a result, printed "the run recorded no result" and exited 2, as designed. | run |

## The tray icon on the test machine

| # | Fact | How |
| --- | --- | --- |
| 89 | Cinnamon under X11 (Cinnamon 6.6.9 and XApp 3.4.0 from csb), 2026-11-18, with the minimal item of Milestone 4 (commit `b9ef1e8`, item at `/StatusNotifierItem`) started by the author from a terminal of the system with `org.cinnamon enable-indicators` false: `tray.log` says "registered with the tray host", the icon showed in the panel and a right click opened the menu with its four entries; a left click did nothing. The cause is in XApp's `xapp-sn-watcher` (source of 3.4.0): it ignores `ItemIsMenu`, gives the menu to the left click only for items whose object path starts with `/org/ayatana/NotificationItem/` (`xapp-sn-watcher.c`, the `is_ai` test), and calls `Activate` for the others. For a registration argument that starts with `/` it takes the bus name from the sender (`create_key`). | run, source |
| 90 | The same test with the item at `/org/ayatana/NotificationItem/slack_update`, registered by that path (commit `32b0a1f`), 2026-11-18 at 22:25 and 22:26: with `enable-indicators` false and then true, the icon showed and both the left and the right click opened the menu with its four entries. `enable-indicators` makes no difference here. | run |
| 91 | Xfce was installed on the test machine by the author with `slackpkg install xfce` on 2026-11-18. | run |
| 92 | Cinnamon under Wayland (Cinnamon 6.6.9, Muffin 6.6.3 and XApp 3.4.0 from csb; the session started from `/usr/share/wayland-sessions/cinnamon-wayland-dbus.desktop`, which runs `dbus-run-session cinnamon-session-cinnamon --wayland`), 2026-11-19 at 18:00 and 18:02, with the minimal item of fact 90 (`~/slack-update-tray-prueba`, built 2026-11-18 at 22:29, item at `/org/ayatana/NotificationItem/slack_update`) started by the author from a terminal of the session: `tray.log` says "registered with the tray host" twice, `IsStatusNotifierHostRegistered` of `org.kde.StatusNotifierWatcher` is true, and the icon showed in the panel, but neither the left nor the right click opened a menu. The cause is in the host, not in the item. The watcher is `xapp-sn-watcher` running as a Wayland client; it builds the menu from the item's dbusmenu and shows it itself (fact 89). XApp 3.4.0 is linked with gtk-layer-shell 0.10.1 and, under Wayland, anchors the menu to an invisible layer-shell surface placed over the icon (`build_wayland_layer_host` in `libxapp/xapp-status-icon.c`), but only when `gtk_layer_is_supported()` is true; otherwise it falls back to a child of the root window (`synthesize_event`), which a Wayland client cannot use as the parent of a popup. `wayland-info` in this session lists no `zwlr_layer_shell_v1` among the globals of Muffin 6.6.3, so the fallback is taken and no menu can show. Another item in the same session, pCloud Drive (`/opt/pCloudDrive/pcloud.bin`, an item at `/StatusNotifierItem` with a dbusmenu at `/com/canonical/dbusmenu`), showed no menu on a right click either. Muffin's source tree on GitHub (2026-11-19) has no layer-shell at tag 6.6.3 and has `src/wayland/meta-wayland-layer-shell.c` and `src/wayland/protocol/wlr-layer-shell-unstable-v1.xml` at tag 6.8.4; csb moved to Muffin 6.8.4 on 2026-11-18, XApp 3.4.2 on 2026-11-17 and Cinnamon 6.8.3 on 2026-11-19. | run, source, web |
| 93 | The test of fact 92 again on 2026-11-20 at 16:59, after the author upgraded the csb packages (Cinnamon 6.8.3, cinnamon-session 6.8.0, Muffin 6.8.4, XApp 3.4.2). The session was started from the stock entry "Cinnamon (Wayland)" (`/usr/share/wayland-sessions/cinnamon-wayland.desktop`), whose `Exec=startcinnamon-wayland` is a script of the cinnamon package that runs `exec dbus-run-session cinnamon-session --session=cinnamon-wayland`; it started with no extra entry, and showed only a notice that there is no hardware acceleration (the VirtualBox guest). `wayland-info` lists `zwlr_layer_shell_v1` version 5. `tray.log` says "registered with the tray host", `IsStatusNotifierHostRegistered` is true, and the author reported that both the left and the right click on the icon opened the menu, and that the menu of pCloud Drive opened too. | run |
| 94 | KDE Plasma under X11 (Plasma 6.7.6 from stock -current: `plasma-workspace`, `kwin-x11` and `libplasma` 6.7.6, `kstatusnotifieritem` 6.32.0), 2026-11-20 at 17:06, with the minimal item of fact 90 started by the author from a terminal of the session: the watcher `org.kde.StatusNotifierWatcher` is owned by `kded6`, `IsStatusNotifierHostRegistered` is true, `tray.log` says "registered with the tray host", and the author reported that both the left and the right click on the icon opened the menu. | run |
| 95 | KDE Plasma under Wayland (the same Plasma 6.7.6, `kwin_wayland` with Xwayland), 2026-11-20 at 17:12, the same test: the watcher is owned by `kded6`, `IsStatusNotifierHostRegistered` is true, `tray.log` says "registered with the tray host", and the author reported that both the left and the right click on the icon opened the menu. | run |
| 96 | Xfce under X11 (Xfce 4.20 from stock -current: `xfce4-panel` 4.20.8, `xfwm4` 4.20.0, `xfce4-session` 4.20.4), 2026-11-20 at 17:16, the same test: the watcher `org.kde.StatusNotifierWatcher` is owned by the panel's "Status Tray" plugin (`wrapper-2.0` running `libsystray.so`), `IsStatusNotifierHostRegistered` is true, `tray.log` says "registered with the tray host", and the author reported that both the left and the right click on the icon opened the menu. | run |
| 97 | Xfce under Wayland, 2026-11-20. The entry "Sesión de Xfce (Wayland)" (`/usr/share/wayland-sessions/xfce-wayland.desktop`, `Exec=startxfce4 --wayland`) runs `dbus-run-session -- labwc --config-dir ~/.config/xfce4/labwc ... --session xfce4-session` (labwc 0.20.3, wlroots 0.20.2). At the first try the session did not start: `~/.xsession-errors` showed EGL failing ("DRI2: failed to create screen"), then "Could not match drm and vulkan device" and "unable to create renderer", since the VirtualBox guest has no 3D acceleration. With `WLR_RENDERER=pixman` added to `~/.config/xfce4/labwc/environment` (and the keyboard set there to `es`, `winkeys`, `pc105`, because `startxfce4` takes it only from `/etc/vconsole.conf`, which Slackware does not have, and the file said `en`), the session started. At 17:24 the minimal item of fact 90 was run: the watcher is owned by `xfce4-panel`, `IsStatusNotifierHostRegistered` is true, `tray.log` says "registered with the tray host", and the author reported that both the left and the right click on the icon opened the menu. Muffin's source tree on GitHub has layer-shell from tag 6.8.0 on (checked 2026-11-20; fact 92 has 6.6.3 without it). | run, web |
| 98 | The finished tray on Cinnamon under X11 (Cinnamon 6.8.3, XApp 3.4.2), 2026-11-20, installed at 18:45 with `sudo make install-tray` (commit `b44909c`). At login the autostart entry started one tray (`tray.log`: "slack-update-tray 0.0.1 started" at 18:46:56, registered at 18:46:58). The panel showed an empty space instead of the icon, in every state. The cause is in the stand-in SVGs: their license comment came before the `<svg>` tag, which started at byte 765, and shared-mime-info finds an SVG only by `<svg` (or its DOCTYPE) in the first 256 bytes, so `g_content_type_guess` said `application/xml` and gdk-pixbuf refused the file ("Couldn't recognize the image file format"), although its SVG loader (librsvg 2.63.4) is registered; the same file without the comment loaded. The menu worked: "Updates available - checked 16:58"; with `status` moved away, "No check result yet", and back again after it was restored; with `nmcli networking off`, "Check now" (`check`: exit 2, `check-failed` `mirror-unreachable`) gave "Update check failing since ...", and with the network on again exit 1 and "Updates available"; "Show status" opened gnome-terminal twice. "Update" (18:55:19) started real run 11 (`run-2026-11-20T18-55-47`): while it waited at "Continue with the upgrade? [y/N]" the entry was "Show the running update" and opened a second terminal on the same run (`attach`, 18:56:04). Before that question the new ChangeLog entries (155 lines) were shown in `less`; the author pressed Enter line by line and left with q. The run answered y: `update` done, `install-new` exit 20 (nothing), `upgrade-all` done with 30 packages changed (among them `kernel-generic` 7.3.5 build 1 to 2), `clean-system` nothing, the kernel check "ok"; `run-state` `completed-with-warnings` ("49 .new file(s) left in /etc; a restart is needed for the new kernel"), exit 1; the check at the end (19:02:00) wrote `no-new-updates` and the menu showed "No new updates". At logout `tray.log` says "host lost" and "ended: the session bus closed". With "slack-update tray" switched off in Cinnamon's startup applications, the login at 19:05 started no tray (no line in `tray.log`); switched on again, the login after the reboot started one (19:06:19), and no copy of the entry is left in `~/.config/autostart`. | run |
| 99 | The same session after `sudo make install` and `sudo make install-tray` of commit `bb8b8d7` (19:36), 2026-11-20, Cinnamon under X11: the tray started at login (19:37:52) and the author saw each icon as the state changed. "No new updates" (the state left by real run 11); "No check result yet" with `status` moved away; "Update check failing since ..." after "Check now" with the network off (19:39:25, exit 2), then "No new updates" with it on (exit 0); "Update in progress" during the run started by "Update" (`run-2026-11-20T19-40-13`), which had no new ChangeLog entries, so `less` was not shown, and was cancelled at the question ("the upgrade was not confirmed (no new ChangeLog entries)"); its check at the end wrote `no-new-updates`. | run |
| 100 | The finished tray (commit `bb8b8d7` installed) on Cinnamon under Wayland (Cinnamon 6.8.3, Muffin 6.8.4, XApp 3.4.2, the stock entry "Cinnamon (Wayland)"), 2026-11-20; the author reported every step as working. Logins on `tty/8` at 20:45, 20:51 and 20:52. At 20:45 the autostart entry started one tray (20:45:10). "No new updates", "No check result yet" with `status` moved away, "Update check failing since ..." with the network off ("Check now" at 20:47:41, exit 2), and "No new updates" with it on (exit 0). "Show status" opened gnome-terminal (20:48:09). "Update" (20:48:44) started `run-2026-11-20T20-49-05`; at its question "Show the running update" opened a second terminal (`attach`, 20:49:23); with no new ChangeLog entries `less` was not shown, and the run was cancelled at the question; its check at the end wrote `no-new-updates` (20:50:00). With the entry switched off, the login at 20:51 started no tray; switched on again (the copy in `~/.config/autostart` removed at 20:51:46), the login at 20:52 started one (20:52:08). A short X11 session on `tty7` at 20:44 also started a tray, which ended with that session (20:44:55). | run |
| 101 | The finished tray (commit `bb8b8d7` installed) on KDE Plasma under X11 (Plasma 6.7.6, konsole 26.08.3), 2026-11-20; the author reported steps 1 to 6 as working. The autostart entry started one tray at login (22:04:17; a short session before it, at 22:03:25, also started one). "Check now" with the network off (22:07:16, exit 2) and on (22:07:28, exit 0), "Show status" (22:07:48), and "Update" (22:08:08), which started `run-2026-11-20T22-08-33`, where "Show the running update" opened a second terminal (`attach`, 22:08:47); with no new ChangeLog entries the run was cancelled at the question, and its check at the end wrote `no-new-updates`. Step 7: the author found no entry for the tray in Plasma's "Autostart" settings (`kcm_autostart.so`, which imports `QStandardPaths::writableLocation` and no other lookup of the standard paths, so it lists only `~/.config/autostart`). A copy of `/etc/xdg/autostart/slack-update-tray.desktop` with `Hidden=true` added, written to `~/.config/autostart` at 22:14:51, made the login at 22:15 start no tray (no line in `tray.log` after 22:15:17). | run, source |
| 102 | The finished tray (commit `bb8b8d7` installed) on KDE Plasma under Wayland (Plasma 6.7.6), 2026-11-20; the author reported every step as working. Logins on `tty/8` at 22:18, 22:22 and 22:23. With the hidden copy of fact 101 removed, the login at 22:18 started one tray (22:18:45). "Check now" with the network off (22:20:25, exit 2) and on (22:20:38, exit 0), "Show status" (22:20:45), and "Update" (22:20:56), which started `run-2026-11-20T22-21-16`, where "Show the running update" opened a second terminal (`attach`, 22:21:25); with no new ChangeLog entries the run was cancelled at the question, and its check at the end wrote `no-new-updates`. With the hidden copy written again, the login at 22:22 started no tray; with it removed (22:23:19), the login at 22:23 started one (22:23:36). | run |
| 103 | The finished tray (commit `bb8b8d7` installed) on Xfce under X11 (Xfce 4.20, xfce4-terminal), 2026-11-20; the author reported every step as working. Logins on `tty7` at 22:26, 22:31 and 22:32. The login at 22:26 started one tray (22:26:21). "Check now" with the network off (22:28:30, exit 2) and on (22:28:44, exit 0), "Show status" (22:28:59), and "Update" (22:29:16), which started `run-2026-11-20T22-29-30`, where "Show the running update" opened a second terminal (`attach`, 22:29:45); with no new ChangeLog entries the run was cancelled at the question, and its check at the end wrote `no-new-updates`. "slack-update tray" is listed in Xfce's "Session and Startup", "Application Autostart"; switched off there, the login at 22:31 started no tray; switched on again, the login at 22:32 started one (22:32:21). Unlike Cinnamon, Xfce does not copy the entry: it leaves `~/.config/autostart/slack-update-tray.desktop` with only the two lines `[Desktop Entry]` and `Hidden=false` (30 bytes, written at 22:32:04), with no `Exec`. | run |

## Not yet verified

These need a password typed by the user, a real upgrade, a graphical test or an
outside source. Each names the milestone of the roadmap that will check it.

- Exit code 50 from a real `upgrade-all` when slackpkg upgrades itself. No
  slackpkg was published during Milestone 3; the exit is shown in a separate
  root (fact 75). The `.new` prompt, a kernel upgrade and `update-grub` run by
  the kernel package were seen in real run 10 (fact 88). (The first real run
  after a slackpkg upgrade is published)
- The finished tray on the six desktops (each displayed state, "Update",
  "Show status", "Check now", the autostart entry). The minimal item showed
  its menu on both clicks on all six: Cinnamon under X11 (facts 89 and 90,
  with Cinnamon 6.6.9 and XApp 3.4.0, not yet repeated with 6.8.3) and
  Wayland (fact 93; fact 92 has no menu with Muffin 6.6.3), KDE Plasma
  (facts 94 and 95) and Xfce (facts 96 and 97). (Milestone 4, task 12)
- slackpkg's own dialogs inside tmux, with a real terminal that is attached,
  closed and attached again during a run. Fact 71 covers `dialog` alone; in
  real runs 1 and 10 the window was closed at a prompt of slackpkg `update`
  and at the tool's own question, not at a dialog (facts 80 and 88). (The next
  real run that shows the package list of `upgrade-all`)
- That a released Slackware 16.0 has `VERSION_CODENAME=stable` and
  `VERSION_ID=16.0` in `/etc/os-release`. -current has `current` (fact 72).
  (Publication, the 16.0 test)
- What `slackpkg check-updates` prints and returns with slackpkg+ installed.
  (The slackpkg+ row of the support matrix)
- The SlackBuilds.org rule on network access during a build. Neither the
  guidelines page nor the FAQ states it. (Publication)
