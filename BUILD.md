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

The result is `build/slack-update`.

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
shellcheck on them when shellcheck is installed.

## Install

As root:

```sh
make install
```

The default prefix is `/usr`, so the command is installed as
`/usr/bin/slack-update`. The autostart entry that starts `slack-update watch`
at login is installed as `/etc/xdg/autostart/slack-update-watch.desktop`.

These variables change where files go:

| Variable | Default | Meaning |
| --- | --- | --- |
| `PREFIX` | `/usr` | Base directory of the installation |
| `BINDIR` | `$(PREFIX)/bin` | Directory for the command |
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

This removes the command and the autostart entry. The state files of each user
in `~/.local/state/slack-update/` are left in place.

## Clean

```sh
make clean
```

## Source layout

| Path | Content |
| --- | --- |
| `src/slack-update.in` | The command. `make` fills in the version and writes `build/slack-update`. |
| `data/` | Installed data files: `slack-update-watch.desktop`, the autostart entry. |
| `tests/run-tests.sh` | Runs every test file. |
| `tests/lib.sh` | Helper functions shared by the test files. |
| `tests/test-*.sh` | Test files, one per area. |
| `tests/check-root.sh` | The cycle test with the real slackpkg in a separate root, run as root by `make check-root`. |
| `prototype/` | Throwaway scripts used to collect evidence. They are not installed and have no tests; `make lint` checks their syntax. |
| `docs/` | Project documents. |

## Adding a test

Create `tests/test-<area>.sh`. Source `tests/lib.sh`, use `assert_equal` and
`assert_contains`, and end the file with `finish`. `make check` picks the file
up by its name.

## Tests that need root

`make check` never needs root. A test that needs root runs in a separate root
directory whenever it can: slackpkg honours `ROOT` and a `file://` mirror
(facts 24 and 25b). `make check-root` (`tests/check-root.sh`) builds such a
mirror and runs the cycle there with the real slackpkg. Run `make` as your
user first, then `sudo make check-root`: it builds nothing in the repository,
and refuses when `build/` is missing or out of date. It works in a directory
it makes with `mktemp -d` and removes at the end. Outside that directory it
touches only:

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
