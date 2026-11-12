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
| `prototype/` | Throwaway scripts used to collect evidence. They are not installed and have no tests; `make lint` checks their syntax. |
| `docs/` | Project documents. |

## Adding a test

Create `tests/test-<area>.sh`. Source `tests/lib.sh`, use `assert_equal` and
`assert_contains`, and end the file with `finish`. `make check` picks the file
up by its name.
