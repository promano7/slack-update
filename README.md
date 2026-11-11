# slack-update

slack-update is an update helper for Slackware, modelled on
[Arch Update](https://github.com/Antiz96/arch-update). Its goal is to tell the
user when updates exist, run the update steps in order with safety checks, and
report third-party packages that an update has broken.

## Status

The project is at its first milestone. The installed command can report
third-party packages that an upgrade has broken (`slack-update broken`, below).
**It does not check for or install any update yet.**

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

This installs `/usr/bin/slack-update`. To install somewhere else, or to remove
it, see [BUILD.md](BUILD.md).

## Run

```sh
slack-update broken
slack-update --help
slack-update --version
```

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
- [docs/verified-facts.md](docs/verified-facts.md): behaviour of Slackware's
  tools as checked on a real machine.
- [concepts_brief.md](concepts_brief.md): the design review behind the plan.

## Licence

slack-update is free software, released under the GNU General Public License,
version 3 or later. See [COPYING](COPYING).
