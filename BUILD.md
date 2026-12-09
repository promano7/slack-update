# Building slack-update

## Requirements

A full Slackware install has everything needed: `bash`, `make`, `sed` and
`coreutils`. No package from outside Slackware is required.

[shellcheck](https://www.shellcheck.net/) is optional. It is not part of
Slackware; when it is installed, `make lint` uses it.

The tray icon (`slack-update-tray`) is a C program. It needs a C compiler
(`gcc`), `pkg-config`, and the development files of two libraries that are part
of Slackware: `gio-2.0` (GLib) and `dbusmenu-glib-0.4`. It needs no GTK and no
other package from outside Slackware. Everything else in this file needs none of
them.

## Build

```sh
make
```

The result is `build/slack-update`, the command, and
`build/slack-update-root`, the root phase that `slack-update upgrade` starts
with `su` or `sudo`. Both are made from their `.in` file in `src/`: `make` fills
in the version and the libexec directory, and inserts `src/cycle-common.sh`, the
code that the two programs share, at its marker line. `make` also writes
`build/slack-update.1`, the man page, from `man/slack-update.1.in`, with the version
and the directories filled in.

## Build the tray

```sh
make tray
```

The result is `build/slack-update-tray`, the tray,
`build/slack-update-terminal`, the wrapper that the tray starts in a terminal, and
`build/slack-update-tray.1`, its man page.
The tray is compiled with `CC`, `CFLAGS` and `LDFLAGS` from the environment,
`-std=c99 -Wall -Wextra`, and the flags that `pkg-config` gives for `gio-2.0`
and `dbusmenu-glib-0.4`. `make`, `make install` and `make uninstall` leave the
tray out, so that they need none of its libraries; it has targets of its own:

| Target | Does |
| --- | --- |
| `make tray` | Builds the tray and the wrapper. |
| `make install-tray` | As root: installs the tray, the wrapper, its autostart entry, its man page and the icons. Depends on `tray`, not on `install`. |
| `make uninstall-tray` | As root: removes them. |
| `make check-tray` | Builds the tray and runs its C tests and bus tests. |

`install-tray` puts `slack-update-tray` in `$(BINDIR)`, the wrapper in
`$(LIBEXECDIR)/slack-update/slack-update-terminal`, the autostart entry
`slack-update-tray.desktop` in `$(SYSCONFDIR)/xdg/autostart`, its man page in
`$(MANDIR)/man1`, and the five icons in
`$(DATADIR)/icons/hicolor/scalable/status`. It uses the same variables as
`make install`, and `DESTDIR` works the same way. The tray starts the command
and the wrapper by absolute paths recorded when it is built, so `BINDIR` and
`LIBEXECDIR` need the same value at build time and at install time.
`uninstall-tray` removes the libexec directory only when it is empty, because
`make install` may have put the root phase there.

## Test

```sh
make check
```

This builds the program, runs the lint step, and then runs every
`tests/test-*.sh` file. When `pkg-config` finds `gio-2.0` and
`dbusmenu-glib-0.4`, it also runs `make check-tray`; otherwise it prints one
line saying that the tray tests were skipped, and the result of the rest is not
affected. The tray tests need no graphical session: they run the tray on a
private session bus (`dbus-run-session`) against a fake tray host.

The test run prints one `ok` or `not ok` line per check and exits with a
non-zero status if any check fails.

To run only the lint step:

```sh
make lint
```

The lint step checks the syntax of every shell file with `bash -n`, and runs
shellcheck on them when shellcheck is installed. With shellcheck 0.11.0 the
tree gives no finding. The checks turned off for the whole project are in
`.shellcheckrc`, each with its reason; any other check turned off is turned off
on its own line, or above its function when it is about the whole function,
with a comment that says why. Fix a new finding in the code rather than turning
it off.

## Install

As root:

```sh
make install
```

The default prefix is `/usr`, so the command is installed as
`/usr/bin/slack-update`. The root phase is installed as
`/usr/libexec/slack-update/slack-update-root`, and the command starts it by
that absolute path. It is never run from `build/`, because it must be a file
that only root can change: before asking for the password, `upgrade` refuses to
run it unless the file and every directory from it up to `/` are owned by root
and cannot be written by group or others, so an installation with a `PREFIX` in
your home does not run `upgrade`. The autostart entry that starts `slack-update
watch` at login is installed as
`/etc/xdg/autostart/slack-update-watch.desktop`. The man page is installed as
`/usr/man/man1/slack-update.1`, not compressed.

These variables change where files go:

| Variable | Default | Meaning |
| --- | --- | --- |
| `PREFIX` | `/usr` | Base directory of the installation |
| `BINDIR` | `$(PREFIX)/bin` | Directory for the command |
| `LIBEXECDIR` | `$(PREFIX)/libexec` | Base directory of the root phase, installed in `$(LIBEXECDIR)/slack-update`. The command records this path when it is built, so it needs the same value at build time and at install time. |
| `SYSCONFDIR` | `/etc` | Base directory of the autostart entry, installed in `$(SYSCONFDIR)/xdg/autostart`. The man pages record it when they are built, so it needs the same value at build time and at install time. |
| `DATADIR` | `$(PREFIX)/share` | Base directory of the icons of the tray, installed in `$(DATADIR)/icons/hicolor/scalable/status`. The same value at build time and at install time, as the man page of the tray records it. |
| `MANDIR` | `$(PREFIX)/man` | Base directory of the man pages, installed in `$(MANDIR)/man1`. On Slackware `/usr/share/man` is a link to `/usr/man`. |
| `DESTDIR` | empty | Staging directory placed in front of every path, for packaging |

To install into a staging directory without root, for example to build a
package:

```sh
make install DESTDIR=/tmp/slack-update-stage
```

## Uninstall

As root, with the same variables used to install:

```sh
make uninstall
```

This removes the command, the root phase, the autostart entry and the man page.
The run journals in `/var/log/slack-update/` and the files in `/var/lib/slack-update/`
are left in place. The state files of each user
in `~/.local/state/slack-update/` are left in place.

## Uninstall the tray

As root, with the same variables used to install:

```sh
make uninstall-tray
```

The state files of each user, including `tray.log`, are left in place.

## Clean

```sh
make clean
```

## Source layout

| Path | Content |
| --- | --- |
| `src/slack-update.in` | The command. `make` fills in the version and the libexec directory and writes `build/slack-update`. |
| `src/slack-update-root.in` | The root phase of `upgrade`, run as root. `make` writes `build/slack-update-root`. |
| `src/cycle-common.sh` | Code shared by the two programs: the gate, the pre-flight checks, the run lock and the run state. It is not run on its own; `make` inserts it into both. |
| `src/elilo-common.sh` | Code shared by the two programs about ELILO on EFI: the EFI variables, `elilo.conf`, what its default entry boots and follows, and the advice. `make` inserts it into both. |
| `src/slack-update-terminal.in` | The wrapper that the terminal runs for the tray. `make tray` writes `build/slack-update-terminal`. |
| `src/tray/` | The C source of the tray. |
| `man/` | The man pages. `make` fills in the version and the directories. |
| `data/` | Installed data files: `slack-update-watch.desktop` and `slack-update-tray.desktop`, the autostart entries, and `icons/`, the tray icons. |
| `tests/tray/` | The C tests of the tray, and the fake tray host. |
| `tests/run-tests.sh` | Runs every test file. |
| `tests/lib.sh` | Helper functions shared by the test files. |
| `tests/net-guard/` | Wrappers of `git` and `rsync` that `tests/lib.sh` puts first on `PATH`: a call that names a remote is refused and fails the test file, so that no test reaches the network. |
| `tests/test-*.sh` | Test files, one per area. |
| `tests/cycle-fixture.sh`, `tests/fake-*.sh` | A fake machine for the cycle tests, and fakes of the programs the cycle runs (`slackpkg`, `su`, `sudo`, `tmux`, `script`, `update-grub`, `df`, `uname`). |
| `tests/elilo-fixture.sh` | A fake machine that boots ELILO: EFI variables, a mount table, devices and an EFI partition, all below the fake root. |
| `tests/check-root.sh` | The cycle test with the real slackpkg in a separate root, run as root by `make check-root`. |
| `prototype/` | Throwaway scripts used to collect evidence. They are not installed and have no tests; `make lint` checks their syntax. |
| `docs/` | Project documents: `manual.md` is the manual of the program. |

## Adding a test

Create `tests/test-<area>.sh`. Source `tests/lib.sh`, use `assert_equal` and
`assert_contains`, and end the file with `finish`, which also fails the file
when a command of it tried to reach the network. `make check` picks the file up
by its name.

## Tests that need root

`make check` never needs root: it runs the cycle as a normal user, with the
fakes above, in test mode. The test mode is read only from the environment of a
normal user, and the root phase refuses it when it runs as root, so a test
cannot point a real root run at a fake program. A test that needs root runs in a
separate root directory whenever it can: slackpkg honours `ROOT` and a
`file://` mirror (facts 24 and 25b). `make check-root` (`tests/check-root.sh`)
builds such a mirror and runs the cycle there with the real slackpkg:
`installpkg`, which slackpkg runs to install the packages, needs root. It also
checks that the normal build refuses to run as root, and that the root phase,
started directly in the separate root, refuses each case of the gate: an
unknown release, a mirror of another release, a lilo configuration, an ELILO
configuration without EFI variables and a `slackpkg+` file. Its last two runs are
with ELILO: a kernel upgrade with a no to the copy to the EFI partition, and the
next run with a yes. The EFI variables, the mount table, the devices and the EFI
partition are files of the separate root, and nothing is run when one of these
paths of the test copy is not below it. The test copy of the root phase is built
with the separate root and the fake `update-grub` fixed in it (the real one always
writes `/boot/grub/grub.cfg`), and is never installed. The cycle is driven in a
private tmux server, so slackpkg's dialogs and the tool's questions get their
answers.

Run `make` as your user first, then `sudo make check-root`: it builds nothing
in the repository, and refuses when `build/` is missing or out of date. It also
refuses when root's keyring has no key of the Slackware Linux Project, because
`slackpkg update` would then download and import it into root's real keyring
(fact 76). Run `slackpkg update gpg` as root once, then try again. It works in
a directory it makes with `mktemp -d` and removes at the end. Outside that
directory it touches only:

- `/var/lib/slack-update/run.lock` (and its directory), created if missing and
  held for the whole test, so that `slack-update watch` skips its checks
  meanwhile: slackpkg's lock in `/var/lock` is shared with the real system
  even then (fact 25d);
- while it runs, slackpkg's `/var/lock/slackpkg.<pid>` and the lock files of
  pkgtools in `/run/lock/pkgtools`;
- possibly `/root/.gnupg/trustdb.gpg`, which `gpg --list-keys` may create;
- on failure only, the log `/tmp/slack-update-check-root-log.*`, which it
  keeps for you to read.

A test that needs the real system as root, such as a `clean-system` guard test
or removing a library, runs on the test machine only after a snapshot of the
virtual machine. The test machine is a VirtualBox guest with the Guest
Additions installed. Commands typed on the host are marked **host**; the others
run inside the guest. `VM` stands for the name of the machine in VirtualBox.

### Once: a place outside the machine for the repository

The repository has no remote. A restore would lose every commit made after the
snapshot, so the commits are first copied to a directory whose content does not
live on the machine's disk. `OUT` stands for that directory. Either of these
can be used:

- A network or cloud drive mounted in the guest, whose files are kept by the
  server. Nothing needs to be set up on the host. Two cautions: the drive
  uploads in the background, so before a command that could leave the machine
  unable to boot, wait until its client shows no pending upload; and a restore
  also brings back the client's local cache as it was, so take the snapshot
  when no upload is pending.
- A VirtualBox shared folder. **host**: in the machine's settings, under
  "Shared Folders", add a host directory named `slack-update-out`, with
  "Auto-mount" on and "Read-only" off (or `VBoxManage sharedfolder add VM
  --name slack-update-out --hostpath /path/on/host --automount`). Then, as
  root, add your user to the `vboxsf` group with `usermod -a -G vboxsf USER`
  and log in again. `OUT` is `/media/sf_slack-update-out`.

Check that `OUT` is writable and that a bundle written there reads back:

```sh
git bundle create OUT/slack-update.bundle --all
git bundle verify OUT/slack-update.bundle
```

### Before the test

1. Commit everything: `git status` shows a clean tree.
2. **host**: take a snapshot. The machine may keep running. From the menu:
   Machine, Take Snapshot. From the command line:

   ```sh
   VBoxManage snapshot VM take before-TOPIC-YYYY-MM-DD
   ```

### During the test

Commands that need root are started in a terminal of the session and the
author types the password; no passwordless sudo is set up for these tests.

After each commit, and before each command that could leave the machine
unable to boot, copy the repository out:

```sh
git bundle create OUT/slack-update.bundle --all
```

### After the test

If the system is fine and the test needs no undoing, keep working and delete
the snapshot later, because each snapshot keeps a differencing disk image:

```sh
VBoxManage snapshot VM delete before-TOPIC-YYYY-MM-DD   # host
```

To undo the test:

1. Copy the repository out as above, if the machine still runs.
2. **host**: power the machine off and restore the snapshot. From the menu:
   select the snapshot and choose Restore. From the command line:

   ```sh
   VBoxManage controlvm VM poweroff
   VBoxManage snapshot VM restore before-TOPIC-YYYY-MM-DD
   VBoxManage startvm VM
   ```

3. In the restored machine, bring back the commits made after the snapshot:

   ```sh
   git fetch OUT/slack-update.bundle main
   git merge --ff-only FETCH_HEAD
   ```

A restore also brings back everything else as it was at the snapshot: the
installed packages, `~/.local/state/slack-update/` and the snapshots of the
breakage journal. Record the results of the test in the repository before the
restore.

## Making a release

A version is numbered `0.MINOR.PATCH`: `PATCH` goes up when a version only corrects,
and `MINOR` when it brings something new. 1.0.0 is for a version tested on Slackware
16.0. A release is a tag `v<version>`; GitHub makes its tarball, whose directory is
`slack-update-<version>`.

1. Set `VERSION` in the `Makefile` and the version in the commands of `README.md`, write
   the version and the date in its section of `CHANGELOG.md`, and commit. This is the release commit.
   `git status --short` prints nothing. When a later step finds a defect, correct it, make a new release commit
   and start again at step 2.
2. Run `make clean` and `make check`, and, after a snapshot (see "Before the test"),
   `make` and `sudo make check-root`.
3. Install the release commit, log out and in again, and do one real run of
   `slack-update upgrade` from a system terminal. Read `man slack-update`.
4. Test the tarball, in a new empty directory:

   ```sh
   git archive --prefix=slack-update-<version>/ <release commit> | tar -x -C <directory>
   cd <directory>/slack-update-<version>
   make
   make check
   ```

5. Record the release commit and the results of steps 2 to 4 in
   `docs/verified-facts.md`, and commit. This is the commit to tag: note its full name
   (`git rev-parse HEAD`). The release contains what was tested, so this prints
   nothing:

   ```sh
   git diff --no-renames --name-only <release commit> <commit to tag> |
       grep -v -e '^docs/' -e '^ROADMAP.md$'
   ```

6. Bring the commits to the machine that pushes. There, `git rev-parse main` must print
   the commit to tag, and the command of step 5 again nothing. A tag also carries a name
   and an address, taken from the configuration of that clone:
   `git var GIT_COMMITTER_IDENT` must print those of the commits. Then tag that commit,
   and read the tag before it is pushed (`object` is the commit, `tagger` the same
   name and address):

   ```sh
   git tag -a v<version> -m 'slack-update <version>' <commit to tag>
   git cat-file tag v<version>
   git push origin main v<version>
   ```

7. Clone the public repository at `v<version>` in a new directory, run `make`, and
   `make install` with a `DESTDIR`. Record it.
