# Breakage journal

This journal collects evidence for Milestone 1 (part 1c) of the
[roadmap](../ROADMAP.md).
The prototype `prototype/check-broken.sh` is run before and after each real
system upgrade. Each run is recorded here, together with any breakage the user
noticed, whether or not the prototype reported it. The final breakage check is
specified from these results.

## Procedure for each upgrade

The prototype needs no root and changes nothing on the system. Snapshots are
kept outside the repository, because they list the packages installed on one
machine.

1. Before the upgrade, save a snapshot:

   ```sh
   prototype/check-broken.sh scan --save ~/.local/state/slack-update/snapshots
   ```

2. Run the upgrade as usual.

3. After the upgrade, save another snapshot with the same command.

4. Compare the two snapshots, using the directory names the two runs printed:

   ```sh
   prototype/check-broken.sh compare OLD_SNAPSHOT NEW_SNAPSHOT
   ```

5. Add an entry below with the date, the packages that changed, the findings
   that appeared, and anything that stopped working, including what the
   prototype did not report.

## What the prototype checks

- Every installed package whose name is not in the stock package list
  (`/var/lib/slackpkg/pkglist`) counts as third-party, whatever its tag.
- For each ELF file of those packages, `ldd` is asked which needed libraries do
  not resolve.
- Files installed under a Python directory of another version than the system
  `python3` are reported.

It does not check: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python imports,
JavaScript modules, or kernel modules.

## Known false positives

| Seen | Case | Handling |
| --- | --- | --- |
| 2026-11-10 | `muffin`: the plugin `/usr/lib64/muffin/plugins/libdefault.so` needs `libmuffin-clutter-0.so.0`, which lives in the private directory `/usr/lib64/muffin`. The plugin has no search path of its own; the `muffin` program that loads it has already loaded that library. `ldd` on the plugin alone reports "not found". | A library that does not resolve but is shipped by the same package is reported as `bundled-lib`, which is informational and does not count as breakage. The package lists the real file (`.so.0.0.0`) while the needed name (`.so.0`) is a symlink made by the install script, so the match accepts a file name that extends the needed name. |

## Entries

### 2026-11-10 - baseline

- System: Slackware64 -current, kernel 6.18.45, Python 3.12.
- No upgrade was run for this entry. It records the starting state.
- Third-party packages: 53. These are 39 `_csb`, 12 `_SBo`, 1 `_wsr` and
  `grantlee`, which has no tag: it is a former stock package that is no longer
  in the stock list.
- ELF files checked: 156. The scan took about 9 seconds.
- Findings: 0.
- Informational: 1 (`bundled-lib`, the `muffin` plugin described above).
- Breakage noticed by the user: none reported.

### 2026-11-11 - upgrade 1

Snapshots: `2026-11-11T18-12-27` (before), `2026-11-11T20-07-37` (after the
slackpkg cycle), `2026-11-11T20-11-53` (after one SBo upgrade and a flatpak
update). A fourth snapshot taken a minute later is identical to the third.

Stock upgrade (`update`, `install-new`, `upgrade-all`, `clean-system`):

- 1854 stock packages were replaced; 30 stayed as they were.
- Among them: glibc 2.42 to 2.44, gcc 15.3.0 to 16.2.0, glib2 2.88.3 to 2.90.1,
  icu4c 78.3 to 79.1, mozjs140 140.14.0esr to 140.17.0esr, openssl 3.5.7 to
  3.5.9, aaa_libraries 15.1 to 16.0, kernel-generic 6.18.45 to 7.3.4.
- Python stayed at 3.12 and Perl at 5.44.0; both were rebuilt.
- `clean-system` removed `grantlee`. Third-party packages went from 53 to 52
  and ELF files checked from 156 to 150.
- The slackpkg blacklist still had its three lines after the run.
- Findings that appeared: none. Findings that went away: none.
- Informational: unchanged (the `muffin` plugin).

SBo and flatpak step:

- `claude-desktop` 4.23118.1 to 5.1231.2. Flatpak updates do not show in the
  package database.
- Findings that appeared: none.

Extra check made by hand after the upgrade: no third-party ELF file resolves a
library that only `aaa_libraries` still ships. So no package is being kept
working by an old library that a later upgrade would remove.

The machine was restarted into kernel 7.3.4 after the snapshots and the Cinnamon
session started.

Breakage noticed by the user: none. The author confirmed that everything works
after the upgrade and the restart.

What this entry does and does not show: a very large upgrade, with a new glibc,
a new compiler and a library version change in icu4c, broke nothing and produced
no finding. The prototype agreed with reality and raised no false alarm. It is
not evidence that the prototype detects real breakage, because none happened.

Upgrades recorded so far: 1 of the 5 the roadmap asks for.

### 2026-11-11 - first run of the command

No upgrade was run for this entry. The command `slack-update broken` of
Milestone 1b was run on the test machine, as the normal user, right after it
was built, and compared with the prototype on the same system.

- Command: exit 0, "No breakage detected by these checks.", 52 third-party
  packages and 150 ELF files checked, the `muffin` plugin listed under "Not
  counted as broken". The scan took about 10 seconds.
- Prototype: 52 third-party packages, 150 ELF files, 0 findings, 1
  informational, 0 files not readable. The two agree.
- `ldd` exited non-zero for 3 files, all static programs of `claude-desktop`
  reported as "not a dynamic executable"; the command does not count them as a
  failure.
- A second run with no package change left the baseline reference unset, as
  designed.
- The refusal to run as root was checked by reading the code only: it is the
  first test of the preflight, and neither the tests nor this run use root.

The prototype stays in use for the procedure above until part 1c decides
otherwise.

### 2026-11-13 - upgrade 2

Snapshots: `2026-11-13T18-51-51` (before `slackpkg update`) and
`2026-11-13T18-57-32` (after the upgrade). The mirror's newest ChangeLog entry
was `Thu Nov 12 23:50:35 UTC 2026`.

Stock upgrade only. No SBo package and no flatpak was updated.

- 37 stock packages were upgraded or rebuilt. None was added and none was
  removed, so the third-party packages stayed at 52 and the ELF files checked
  at 150. The kernel stayed at 7.3.4 and Python at 3.12.
- One shared library changed its name: `libjxl` 0.12.0 to 0.13.0, marked
  "Shared library .so-version bump." in the ChangeLog. Slackware rebuilt its
  users against it (`digikam`, `ffmpeg`, `geeqie`, `gimp`, `imagemagick`,
  `kimageformats`, `kimageformats5`, `krita`, `libvips`). Only
  `libjxl*.so.0.13` is left in `/usr/lib64`; no third-party ELF file needed the
  old name.
- Other upgrades: `appstream`, `autoconf-archive`, `autofs`, `avahi` (a git
  snapshot to 0.9_rc5), `cmake`, `dkms`, `flex`, `freerdp`, `frei0r-plugins`,
  `git`, `httpd`, `ibus-table`, `intel-media-driver`, `libblockdev`, `libtatsu`,
  `mesa`, `mobile-broadband-provider-info`, `nodejs`, `openexr` (security fix),
  `p11-kit`, `qtkeychain`, `rust`, `sip`, `sshfs`, `usb_modeswitch`, `vim`,
  `vim-gvim`.
- Findings that appeared: none. Findings that went away: none.
- Informational: unchanged (the `muffin` plugin).
- `slack-update broken` after the upgrade: exit 0, 52 third-party packages and
  150 ELF files, the same result as the prototype, in about 12 seconds.

Breakage noticed by the user: none. The author confirmed on 2026-11-14 that
nothing broke or stopped working after this upgrade.

What this entry shows: a library name change in the stock system broke no
third-party package, because none of them links to `libjxl`. It is again not
evidence that the check finds real breakage.

Upgrades recorded so far: 2 of the 5 the roadmap asks for.

### 2026-11-14 - upgrade 3

Snapshots: `2026-11-14T10-51-59` (before `slackpkg update`, which ran at 10:52)
and `2026-11-14T11-04-53` (after the upgrade). The mirror's newest ChangeLog
entry was `Fri Nov 13 22:45:28 UTC 2026`.

Stock upgrade only. No SBo package and no flatpak was updated.

- 79 stock packages were upgraded or rebuilt. None was added and none was
  removed, so the third-party packages stayed at 52 and the ELF files checked
  at 150. The kernel stayed at 7.3.4 and Python at 3.12.
- 73 of them are KDE Frameworks, 6.31.0 to 6.32.0. The other 6 are `dbus`
  1.16.2 to 1.16.4, `udisks2` 2.11.2 to 2.12.0, `libsigsegv` 2.15 to 2.16,
  `localed` 0.3.beta to 0.3.rc, `stb` and `flex`.
- `flex` went from 2.6.10 back to 2.6.4 (build 6). The ChangeLog says the newer
  flex could not build the Plasma frameworks and that it was reverted.
  `upgrade-all` installed the lower version like any other change (fact 70).
- Findings that appeared: none. Findings that went away: none.
- Informational: unchanged (the `muffin` plugin).
- `slack-update broken` after the upgrade: exit 0, 52 third-party packages and
  150 ELF files, the same result as the prototype, in about 10 seconds.

The machine was restarted at 10:50, before the upgrade; `last` shows no restart
after it.

Breakage noticed by the user: none. The author confirmed on 2026-11-15 that
nothing broke or stopped working after this upgrade.

What this entry shows: no third-party package links to the KDE Frameworks or to
the other changed libraries, so a large KDE update did not touch them. It is
again not evidence that the check finds real breakage.

Upgrades recorded so far: 3 of the 5 the roadmap asks for.

### 2026-11-15 - upgrade 4

Snapshots: `2026-11-15T09-02-45` (before `slackpkg update`, which ran at 09:03),
`2026-11-15T09-05-23` (after the stock upgrade) and `2026-11-15T10-32-57` (after
one SBo upgrade). The mirror's newest ChangeLog entry was
`Sat Nov 14 22:35:19 UTC 2026`.

The author ran this upgrade by hand, not through `slack-update upgrade`, so it
is not one of the real runs of Milestone 3.

Stock upgrade:

- 6 stock packages were upgraded: `xfsprogs` 7.2.1 to 7.3.0, `mariadb` 12.3.3
  to 12.3.4, `PyQt5_sip` 12.20.0 to 12.20.1, `PyQt6_sip` 13.13.0 to 13.13.1,
  `libcbor` 0.14.0 to 0.14.1 and `libffi` 3.8.0 to 3.8.1. None was added and
  none was removed, so the third-party packages stayed at 52 and the ELF files
  checked at 150. The kernel stayed at 7.3.4 and Python at 3.12.
- No shared library changed its name. `libffi.so.8` now points to
  `libffi.so.8.5.1`; `aaa_libraries` still ships the old `libffi.so.8.5.0`,
  which no link points to.
- Findings that appeared: none. Findings that went away: none.
- Informational: unchanged (the `muffin` plugin).

SBo step:

- `claude-desktop` 5.1231.2 to 5.11492.5.
- Findings that appeared: none.
- `slack-update broken` after both steps: exit 0, 52 third-party packages and
  150 ELF files, the same result as the prototype, in about 10 seconds.

The machine was shut down at 09:10, after the stock step, and started again
before the SBo step.

Breakage noticed by the user: none. The author confirmed on 2026-11-15 that
nothing broke or stopped working after this upgrade.

What this entry shows: a small upgrade with two library updates that kept their
names broke nothing and produced no finding. It is again not evidence that the
check finds real breakage.

Upgrades recorded so far: 4 of the 5 the roadmap asks for.

### 2026-11-18 - upgrade 5

Snapshots: `2026-11-18T16-16-27` (before) and `2026-11-18T16-39-24` (after).
The mirror's newest ChangeLog entry was `Wed Nov 18 01:23:10 UTC 2026`; the
upgrade took in the entries of 15, 16 and 18 November.

This upgrade was real run 10 of Milestone 3: `slack-update upgrade`, which
also runs `slack-update broken` before and after the root phase
(fact 88 of [verified-facts.md](verified-facts.md)).

Stock upgrade only. No SBo package and no flatpak was updated.

- 43 stock packages were upgraded or rebuilt. None was added and none was
  removed, so the third-party packages stayed at 52 and the ELF files checked
  at 150. Python stayed at 3.12.
- `kernel-generic` 7.3.4 to 7.3.5, with its headers, source and firmware;
  `grub` 2.16 rebuilt; `llvm` and `libclc` 23.1.6.
- Three shared libraries changed their names, each marked "Shared library
  .so-version bump." in the ChangeLog: `libcbor` 0.14.1 to 0.15.0
  (`libcbor.so.0.15`), `opencv` 5.0.0 to 5.1.0 (`libopencv_*.so.501`) and
  `simdutf` 9.3.3 to 9.4.0 (`libsimdutf.so.38`). Slackware rebuilt their users
  against them (`qemu`, `qemu-guest-agent`, `libfido2`, `digikam`, `kstars`,
  `spectacle`, `frei0r-plugins`, `gst-plugins-bad-free`, `mlt`, `vte`). Only
  the new names are left in `/usr/lib64`.
- Findings that appeared: none. Findings that went away: none.
- Informational: unchanged (the `muffin` plugin).
- `slack-update broken`, run by the upgrade before and after: the same single
  known `bundled-lib` line both times, no breakage.

The machine was not restarted before the snapshot after; it still ran kernel
7.3.4. It was restarted at 16:46 and booted kernel 7.3.5 from the `grub.cfg`
that the kernel package had written.

Breakage noticed by the user: none. The author confirmed on 2026-11-18 that
nothing broke or stopped working after this upgrade and the restart.

What this entry shows: three library name changes in the stock system broke no
third-party package, because none of them links to `libcbor`, OpenCV or
`simdutf`. It is again not evidence that the check finds real breakage; the
removed-library test of part 1c is still to be made.

Upgrades recorded so far: 5 of the 5 the roadmap asks for.

### 2026-11-18 - a removed library

The third task of part 1c: with a snapshot taken, remove a library that a
third-party program needs, and see whether the command reports that program and
that library. The programs of commit `d9706e9` were installed at first.

Choice: the stock package `atkmm-2.28.5-x86_64-2`, which ships
`libatkmm-1.6.so.1`. Of the 52 third-party packages only
`gnome-system-monitor-42.0-x86_64-1_SBo` needs it. Among the stock files only
`gparted`, `gcdmaster` and the gtkmm libraries name it; nothing of the Cinnamon
session, LightDM or pCloud does.

Snapshots: `2026-11-18T17-01-44` (before), `2026-11-18T17-11-01` (with the
library removed) and `2026-11-18T17-23-01` (after it was installed again). The
VirtualBox snapshot was taken by the author before the removal.

- The author ran `sudo removepkg atkmm` (17:09). `gnome-system-monitor` then
  failed to start: "error while loading shared libraries: libatkmm-1.6.so.1:
  cannot open shared object file: No such file or directory".
- `slack-update broken` exited 1, "1 broken third-party package":
  `gnome-system-monitor-42.0-x86_64-1_SBo (tag _SBo) - new since the check of
  2026-11-18 17:01`, `/usr/bin/gnome-system-monitor needs libatkmm-1.6.so.1:
  not found`, and "it was shipped by atkmm-2.28.5-x86_64-2". The prototype
  reported the same finding as appeared.
- The stock programs `gparted` and `gcdmaster` were broken too and were not
  reported, as designed: the check covers third-party packages only.
- The command named the wrong date: "removed on 2026-11-11". `removepkg` moves
  the record with `mv`, which keeps the time the package was installed; the
  removal shows only in the change time of the record (fact 27d of
  [verified-facts.md](verified-facts.md)). The test had made the same
  assumption with `touch`. The test was changed to fail with the old code, and
  the command now takes the change time (commit `fe6139f`). After
  `sudo make install` it reported "removed on 2026-11-18" with the library
  still missing.
- The author ran `sudo slackpkg install atkmm`. `ldd` found every library of
  `gnome-system-monitor`, `slack-update broken` exited 0 ("No breakage
  detected by these checks."), and the prototype listed the finding as gone.

What this entry shows: the check reports a real breakage, the program that
breaks and the library it lacks, and names the package that shipped that
library. It found one error in the command, the date of a removal.

### 2026-11-27 - a library needed under an old soname (Milestone 7)

The exit run of Milestone 7: with a snapshot taken, break an `_SBo` package in
a way that a rebuild of it repairs, follow the command that `slack-update
broken` prints, and see the package gone. Recorded as fact 158 of
[verified-facts.md](verified-facts.md).

Choice: `tepl-6.8.0-x86_64-1_SBo`, at its repository version, whose library
`/usr/lib64/libtepl-6.so.4` needs ICU. No other installed package uses it. A
removed library would not do, since a rebuild needs the library; so the library
was made to need ICU under sonames the system no longer has, as if `tepl` had
been built before an ICU upgrade: `patchelf --replace-needed` turned
`libicuuc.so.79` and `libicui18n.so.79` into `libicuuc.so.77` and
`libicui18n.so.77` (the system has ICU 78 and 79). The original file was kept
in `/root`.

- `slack-update broken` reported `tepl-6.8.0-x86_64-1_SBo (tag _SBo) - new
  since the check of 2026-11-27 16:23` with the two missing libraries, and the
  advice: "To rebuild the broken SBo packages, run as root:", `sbopkg -i tepl`,
  "Then run slack-update broken again to see what remains."
- The author ran `sbopkg -i tepl` as root. sbopkg asked only to proceed, built
  `tepl` against ICU 79.1 and reinstalled the same version. (It was run a
  second time by mistake, with the same result.)
- `slack-update broken` then printed "No breakage detected by these checks.",
  and the library names `libicuuc.so.79` and `libicui18n.so.79` again.
- Nothing else changed: the known `bundled-lib` line of `muffin` was shown
  before and after, with the same counts (60 third-party packages, 179 ELF
  files).

What this entry shows: for a broken `_SBo` package the check gives the command
that repairs it, and the command works as printed.

### 2026-11-28 - a library needed under an unknown soname (Milestone 8)

The second exit run of Milestone 8: with a snapshot taken, break a `_csb`
package in a way that a rebuild of it repairs, run `slack-update upgrade` from a
text console, and see the packages gone. Recorded as fact 171 of
[verified-facts.md](verified-facts.md).

Choice: `xdotool-4.20260303.1-x86_64-1_csb`, small and quick to build. Its
library `/usr/lib64/libxdo.so.4` was made to need `libXinerama.so.99` in place
of `libXinerama.so.1` with `patchelf --replace-needed`. The original file was
kept in `/root`. It had been chosen as a library that only `xdotool` uses, which
was wrong: `cinnamon` and `cinnamon-screensaver` are linked to it.

- `slack-update broken` reported the three packages, eight files in all, each
  needing `libXinerama.so.99`, and the line that says to run `slack-update
  upgrade` from a text console.
- The running Cinnamon fell into its fallback mode at the logout, and the
  session was ended from outside.
- `slack-update upgrade --sudo` from tty2 listed only `xdotool`,
  `cinnamon-screensaver` and `cinnamon` in the step `csb`, as broken, in that
  order. The three were rebuilt at the same version and installed.
- `slack-update broken` printed "No breakage detected by these checks." with
  the counts of before (61 third-party packages, 179 ELF files), and Cinnamon
  started again.

What this entry shows: one broken library is reported in every package that
needs it, and the step `csb` repairs them with the library first, because
`BUILD_ORDER` puts it first.

### 2026-12-07 - Python 3.12 to 3.14 (the first real breakage)

A real `slack-update upgrade` on the ELILO clone, started inside the desktop, upgraded
236 packages of -current, among them Python from 3.12 to 3.14. Recorded as fact 232
of [verified-facts.md](verified-facts.md).

- The breakage check after the upgrade reported, as new since before it, two `_SBo`
  packages: `libpeas-1.38.1` (`/usr/lib64/libpeas-1.0/loaders/libpython3loader.so`
  needs `libpython3.12.so.1.0`) and `xapp-3.4.3`, whose `/usr/lib64/python3.12` has
  files for Python 3.12; and eleven `_csb` packages with files for Python 3.12:
  `cinnamon`, `pexpect`, `polib`, `ptyprocess`, `python-pam`, `python3-libsass`,
  `python3-pyinotify`, `python3-webencodings`, `python3-xapp`, `setproctitle` and
  `tinycss2`.
- The summary gave `sbopkg -i "libpeas xapp"` for the SBo packages, and "Next" said to
  run `slack-update upgrade` again from a text console for the csb ones.
- The author ran `sbopkg -i "libpeas xapp"` from a text console, as printed, and then
  `slack-update upgrade` again there. Its step `csb` rebuilt the eleven and updated
  `mint-themes`, and left `xapp` and `libgnomekbd` as `_SBo` packages. That run said
  "No new breakage found by the breakage check.", which compares with the check at its
  own start only.
- The same upgrade, from the same snapshot, gave the same findings in test 2 (fact 235),
  and the author repaired them in the same way. Then `slack-update broken` printed "No
  breakage detected by these checks." (61 third-party packages, 177 ELF files), with
  only the known `bundled-lib` line of `muffin`.

What this entry shows: on a real Python upgrade the check names every package left with
files for the old Python, and its advice, followed as printed, repairs them all: the
`sbopkg` command for the SBo ones and the step `csb` for the csb ones.

### 2026-12-07 - Python 3.12 to 3.14 again, from a text console (0.2.0)

The real runs of the release commit of 0.2.0, on the test machine (GRUB, 180 packages)
and on the ELILO clone from the snapshot with kernel 7.3.6 (236 packages), both started
from a text console. Recorded as facts 240, 241, 243 and 244 of
[verified-facts.md](verified-facts.md).

- From a text console the step `csb` ran in the same run, and rebuilt the eleven `_csb`
  packages with files for Python 3.12 (the clone also updated `mint-themes`). The
  breakage check at the end of the run comes after that step, and did not name them.
- It named the two `_SBo` packages of the entry before, `libpeas-1.38.1` and
  `xapp-3.4.3`, on both machines, and the summary gave `sbopkg -i "libpeas xapp"`.
- After that command, `slack-update broken` printed "No breakage detected by these
  checks." on both, with only the known `bundled-lib` line of `muffin`.

What this entry shows: started from a text console, one run repairs the csb packages
that its own upgrade breaks, and leaves only the SBo ones, with the command for them.

### 2026-12-12 - Python 3.12 to 3.14 forecast before the upgrade (Milestone 12)

The same upgrade once more, on the ELILO clone from the snapshot with kernel 7.3.6,
with the build `f3a3c3a` of the breakage forecast (D6), both runs from a text console
(tty). Recorded as facts 249 to 251 of [verified-facts.md](verified-facts.md).

- Before "Continue with the upgrade?" the forecast said that `python3` goes from 3.12
  to 3.14 and named the 13 packages of the first entry for this upgrade: `libpeas` and
  `xapp` with `sbopkg -i "libpeas xapp"` to run by hand, and the eleven `_csb` ones as
  rebuilt by the step `csb` of the run. The author answered `n`, and nothing was
  upgraded.
- In the next run the same forecast, answered `y`. The step `csb` rebuilt the eleven.
  The step `sbo` updated `xapp` from 3.4.3 to 3.4.4, a new version on SlackBuilds.org,
  after the upgrade, so it was built for Python 3.14. The breakage check after the run
  named only `libpeas`, and gave `sbopkg -i libpeas`.
- After that command `slack-update broken` found no breakage (the author's report).

What this entry shows: the forecast named, before the upgrade, every package that the
earlier runs found broken after it. An SBo package that the step `sbo` updates in the
same run is repaired by it, although the forecast lists it to rebuild by hand: the
SBo updates are known only at that step, after the upgrade.
