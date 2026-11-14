# Building slack-update

## Requirements

A full Slackware install has everything needed: `bash`, `make`, `sed` and
`coreutils`. No package from outside Slackware is required.

[shellcheck](https://www.shellcheck.net/) is optional. It is not part of
Slackware; when it is installed, `make lint` uses it.

The project has no compiled code yet. When the first C source is added, this
file will list the compiler and library requirements.

## Build

```sh
make
```

The result is `build/slack-update`, the command, and
`build/slack-update-root`, the root phase that `slack-update upgrade` starts
with `su` or `sudo`. Both are made from their `.in` file in `src/`: `make` fills
in the version and the libexec directory, and inserts `src/cycle-common.sh`, the
code that the two programs share, at its marker line.

## Test

```sh
make check
```

This builds the program, runs the lint step, and then runs every
`tests/test-*.sh` file. It prints one `ok` or `not ok` line per check and exits
with a non-zero status if any check fails.

To run only the lint step:

```sh
make lint
```

The lint step checks the syntax of every shell file with `bash -n`, and runs
shellcheck on them when shellcheck is installed. With shellcheck 0.11.0 the
tree gives no finding. The checks turned off for the whole project are in
`.shellcheckrc`, each with its reason; any other check turned off is turned off
on its own line, with a comment that says why. Fix a new finding in the code
rather than turning it off.

## Install

As root:

```sh
make install
```

The default prefix is `/usr`, so the command is installed as
`/usr/bin/slack-update`. The root phase is installed as
`/usr/libexec/slack-update/slack-update-root`, and the command starts it by
that absolute path. It is never run from `build/`, because it must be a file
that only root can change: before asking for the password, `upgrade` refuses
to run it unless the file and every directory from it up to `/` are owned by
root and cannot be written by group or others, so an installation with a
`PREFIX` in your home does not run `upgrade`. The autostart entry that starts `slack-update watch`
at login is installed as `/etc/xdg/autostart/slack-update-watch.desktop`.

These variables change where files go:

| Variable | Default | Meaning |
| --- | --- | --- |
| `PREFIX` | `/usr` | Base directory of the installation |
| `BINDIR` | `$(PREFIX)/bin` | Directory for the command |
| `LIBEXECDIR` | `$(PREFIX)/libexec` | Base directory of the root phase, installed in `$(LIBEXECDIR)/slack-update`. The command records this path when it is built, so it needs the same value at build time and at install time. |
| `SYSCONFDIR` | `/etc` | Base directory of the autostart entry, installed in `$(SYSCONFDIR)/xdg/autostart` |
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

This removes the command, the root phase and the autostart entry. The run
journals in `/var/log/slack-update/` and the files in `/var/lib/slack-update/`
are left in place. The state files of each user
in `~/.local/state/slack-update/` are left in place.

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
| `data/` | Installed data files: `slack-update-watch.desktop`, the autostart entry. |
| `tests/run-tests.sh` | Runs every test file. |
| `tests/lib.sh` | Helper functions shared by the test files. |
| `tests/test-*.sh` | Test files, one per area. |
| `tests/cycle-fixture.sh`, `tests/fake-*.sh` | A fake machine for the cycle tests, and fakes of the programs the cycle runs (`slackpkg`, `su`, `sudo`, `tmux`, `script`, `update-grub`, `df`, `uname`). |
| `tests/check-root.sh` | The cycle test with the real slackpkg in a separate root, run as root by `make check-root`. |
| `prototype/` | Throwaway scripts used to collect evidence. They are not installed and have no tests; `make lint` checks their syntax. |
| `docs/` | Project documents. |

## Adding a test

Create `tests/test-<area>.sh`. Source `tests/lib.sh`, use `assert_equal` and
`assert_contains`, and end the file with `finish`. `make check` picks the file
up by its name.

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
unknown release, a mirror of another release, a lilo configuration and a
`slackpkg+` file. The test copy of the root phase is built with the separate
root and the fake `update-grub` fixed in it (the real one always writes
`/boot/grub/grub.cfg`), and is never installed. The cycle is driven in a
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
