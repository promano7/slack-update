# Milestone 1b - the breakage command

This document is the design of part 1b of the [roadmap](../../ROADMAP.md): the
`slack-update broken` command. It records decision D25 (the contract of the
command) and the part of D9 that fixes where the baseline is stored. Where it
and the roadmap differ, the roadmap is right.

## Intent

After a system upgrade, the user runs one command and sees every installed
third-party package that the upgrade, or anything before it, has left broken.
The user reads the list to decide what to rebuild. The command changes nothing
on the system and never runs as root.

The command replaces the prototype `prototype/check-broken.sh` as the tool the
project is built on. The checks are the same; what changes is the contract
(name, output, exit codes, baseline), the handling of failures, and the tests.

## Goals

- One command, `slack-update broken`, that lists **every** broken third-party
  package each time it runs, whether the breakage is new or was there before.
  (Author's decision.)
- Group the report by package, and show for each package where it came from
  (its tag), so the user can tell which tool rebuilds it.
- For each missing library, name the stock package that used to ship it, when
  the system's own records show it.
- Mark each finding as new or already known, compared with a baseline that the
  command keeps by itself. The mark is information only.
- Fail closed: a check that could not finish exits 2 and never reports a clean
  result.
- A tab-separated output for programs: the cycle of Milestone 3 and the rebuild
  advice of Milestone 7 read it.

## Non-goals

- Offering or running a rebuild. Milestone 7 gives the rebuild command and
  Milestone 8 handles csb; the format here is built so they can add that on
  top without changing the contract. (Author's decision: follow the roadmap.)
- New kinds of check. The checks are the prototype's (D5).
- Telling former stock packages from other untagged third-party packages. That
  evidence is D26, in Milestone 3. Here every package whose name is not in the
  stock list is checked (since D28, whose name and tag are not).
- Changing the breakage journal procedure. It keeps using the prototype until
  part 1c decides otherwise.
- Anything that needs root.

## Anti-goals

The design has failed, even if it works, if any of these happens:

- The command says "no breakage" when it could not look at everything it
  claims to check.
- The exit code depends on the baseline, so a known breakage exits 0.
- The baseline file, when missing, corrupt or from an older format, stops the
  check or changes its result.
- The command writes anything outside the user's state directory.

## Command line

```
slack-update broken [--tsv]
```

- No option: the report for people, described below, on standard output.
- `--tsv`: the report for programs, described below, on standard output.
- Any other argument, or `broken` given twice: usage error, exit 64.
- `slack-update --help` lists the command.

Errors and warnings go to standard error, prefixed `slack-update: `.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | The check finished and found no broken package. |
| 1 | The check finished and found at least one broken package, new or known. |
| 2 | The check was not completed. Nothing is reported as clean. |
| 64 | Wrong command line. |

Only `missing-lib` and `python-dir` findings count as broken. `bundled-lib`
findings are informational and never change the exit code.

## What is checked

The checks are those of the prototype:

- **Third-party packages.** Every record in the package database whose package
  name is not in the stock package list. The package name is the record name
  without its last three dash-separated fields (version, arch, build and tag).
  *(changed by D28, 2026-11-29: the name and the tag must be on one stock line of
  the list, see `milestone-9a-stock-rule.md`)*
- **`missing-lib`.** For each regular file (not a symlink) of a third-party
  package that starts with the ELF magic number, `ldd` is run. Each line
  `LIBRARY => not found` is a finding, unless the same package ships a file
  whose base name is `LIBRARY` or starts with `LIBRARY.`.
- **`bundled-lib`.** The exception above: a library that does not resolve but
  is shipped by the same package (the `muffin` plugin case in the breakage
  journal). Informational.
- **`python-dir`.** A package file under `usr/lib/pythonX.Y/` or
  `usr/lib64/pythonX.Y/` where `X.Y` is not the version of the system `python3`.
  One finding per directory.
- Files under the prototype's skip list (`install/`, `usr/doc/`, `usr/man/`,
  `usr/share/icons/` and the rest of `SKIP_PREFIXES`) are not opened. The
  Python check still sees them.
- A file listed in a package but missing from the disk is skipped, as in the
  prototype.

`ldd` runs with `LC_ALL=C`, because its output is parsed.

## Fail closed

The command exits 2 when any of these happens. It prints the reason and the
sentence "The breakage check was not completed." on standard error, prints no
report on standard output, and does not touch the baseline.

- It runs with effective user id 0. The reason given is that the breakage check
  never runs as root.
- The package database directory is missing or cannot be listed, or a package
  record cannot be read.
- The stock package list is missing, cannot be read, or holds no stock line.
  The message tells the user to run `slackpkg update` as root.
- `ldd` or `python3` is not found, or the Python version cannot be read.
- A file that the check would open exists but cannot be read, or its existence
  cannot be known because a directory above it cannot be searched. The message
  names every such file, so the user knows what blocks the check. This is the
  roadmap's rule taken literally: such a file could be an ELF program, so the
  check is not complete without it. On the test machine no third-party package
  has such a file today; some stock packages do (`crontab`, `cupsd`), and stock
  packages are not opened. If a third-party package ever makes the command exit
  2 on every run this way, that case goes in the breakage journal and the rule
  is revisited then.
- `ldd` exits with a non-zero status for any reason other than "not a dynamic
  executable".
- A temporary file cannot be created.

The roadmap's exit criteria ask for a test that shows a check that cannot
finish exits 2.

What `ldd` does on the test machine (glibc 2.44, measured on 2026-11-11 over
every ELF file of the 52 third-party packages): it exited non-zero for 3 files,
all static Go programs of `claude-desktop`, each with the message "not a
dynamic executable". So the fail-closed rule does not leave the command stuck at
exit 2 on this machine. `ldd` also exits 1, with a different message, for a
file that does not exist. For a library without the execute bit it prints a
warning ("you do not have execution permission") and still works; that warning
is not a failure. The message is matched with `LC_ALL=C`.

## Who shipped the missing library

For each `missing-lib` finding, the command looks in the removed-packages
directory (`/var/log/pkgtools/removed_packages`, fact 27). Each record there is
named either `<full package name>-upgraded-<date>,<time>` (a package that was
replaced) or just `<full package name>` (a package that was removed and not
replaced), where the full name carries version, arch and build, for example
`QScintilla-2.14.1-x86_64-4`. Its `FILE LIST:` section lists the files that
package shipped (fact 27b).

A record matches when its package has no tag (its build field is only digits)
and it shipped a file whose base name is the missing library or starts with the
library name followed by a dot. The stock list is not consulted: the most likely
cause of a missing library is a package that Slackware dropped and
`clean-system` removed, and such a package is no longer in the stock list (on
the test machine, 30 of the 37 removed-only records are untagged former stock
packages). Requiring no tag keeps csb and SBo records out even when they share a
name with a stock package. The report says "shipped by" and does not claim the
package is stock or former stock; that evidence is D26, in Milestone 3. When
several records match, the one whose file was changed last wins. The report
names that package in full and the date of that record (the `upgraded-` date
when present, otherwise the file's change time). The modification time is not
used: `removepkg` moves the record with `mv`, which keeps the time the package
was installed (fact 27d).

When no record matches, the report says nothing about the origin, and the
`--tsv` column holds `-`. A missing or unreadable removed-packages directory is
not a failure: the information is optional, and the check itself is complete
without it. The command prints a warning and goes on.

## Baseline

The baseline only decides whether a finding is shown as new or as known. It
never changes the exit code and never hides a finding.

### Where it is stored (D9, the part needed by 1b)

The state directory is `$XDG_STATE_HOME/slack-update/`, or
`$HOME/.local/state/slack-update/` when `XDG_STATE_HOME` is unset, empty or not
an absolute path. The command creates it, mode 700, when it writes. It holds two
files:

- `broken-last`: the result of the last check that finished (exit 0 or 1).
- `broken-reference`: the check that findings are compared with.

### Format

Both files are plain text:

```
slack-update broken state 1
date=2026-11-11T20:11:53+01:00
[packages]
<one installed package record name per line, sorted>
[findings]
<kind><TAB><package name><TAB><path><TAB><detail>
```

The first line names the format; `1` is its version. The package list is the
list of every record in the package database, stock and third-party, so that
any install, upgrade or removal changes it. A finding uses the package name
without its version, so a package that was rebuilt and is still broken stays
known.

A file that is missing, unreadable, or does not start with exactly
`slack-update broken state 1` counts as absent. When it exists but is not
valid, the command prints a warning.

### The rule that moves the baseline

After a check that finished, with or without `--tsv`:

1. If `broken-last` is valid and its package list differs from the current
   one, `broken-last` is copied to `broken-reference`.
2. The current result is written to `broken-last`.

If the package list is the same as in `broken-last`, `broken-reference` is left
as it is. So running the command many times after one upgrade keeps comparing
with the check made before that upgrade.

Each file is written to a temporary name in the same directory and then
renamed with `mv -fT`, so a state file that is a directory makes the rename
fail instead of receiving the file. If the state cannot be written, the command prints a warning and keeps
the exit code of the check: the check itself was complete.

### Marks

- `new`: the finding is not in `broken-reference`.
- `known`: the finding is in `broken-reference`.
- `unknown`: there is no valid `broken-reference`. The report says that there
  is no earlier check to compare with.

The comparison key is kind, package name, path and detail.

## The report for people

Standard output, in English. A broken system:

```
slack-update: 2 broken third-party packages

foo-1.2-x86_64-1_SBo (tag _SBo) - new since the check of 2026-11-11 18:12
  /usr/bin/foo needs libicuuc.so.78: not found
    it was shipped by icu4c-78.3-x86_64-1, replaced on 2026-11-11
bar-0.9-x86_64-2_csb (tag _csb) - already broken at the check of 2026-11-11 18:12
  /usr/lib64/python3.11: files for Python 3.11; the system has Python 3.12

Not counted as broken: 1 library shipped inside its own package
  muffin-6.4.1-x86_64-1_csb: /usr/lib64/muffin/plugins/libdefault.so needs libmuffin-clutter-0.so.0

Checked: 52 third-party packages, 150 ELF files.
Not checked: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python
imports, kernel modules.
```

- Packages are sorted by name; findings inside a package by path.
- A package's mark is `new` when at least one of its findings is new.
- The tag is the part of the build field after its leading digits. A package
  without one shows `(no tag)`.
- With no valid reference, the mark reads "no earlier check to compare with".
- A clean system prints `No breakage detected by these checks.` in place of the
  package list, then the same "Checked" and "Not checked" lines.

The exact wording of the lines is the builder's, as long as each item above is
there.

## The report for programs (`--tsv`)

One line per finding, no header, six tab-separated fields:

| Field | Content |
| --- | --- |
| 1 | `missing-lib`, `python-dir` or `bundled-lib` |
| 2 | Full package record name, for example `foo-1.2-x86_64-1_SBo` |
| 3 | Absolute path of the file or directory |
| 4 | The missing library, or `python=X.Y` with the system version |
| 5 | Full name of the untagged package that shipped the library, or `-` |
| 6 | `new`, `known` or `unknown` |

Lines are sorted. The summary lines of the people report are not printed.

## Overrides for tests

The breakage check never runs as root, so these environment variables are safe
to honour. The test suite uses them; users do not need them.

| Variable | Default |
| --- | --- |
| `SLACK_UPDATE_ROOT` | `/` (prefix for the files the package records list) |
| `SLACK_UPDATE_PKG_DB` | `/var/lib/pkgtools/packages` |
| `SLACK_UPDATE_STOCK_LIST` | `/var/lib/slackpkg/pkglist` |
| `SLACK_UPDATE_REMOVED_DB` | `/var/log/pkgtools/removed_packages` |
| `SLACK_UPDATE_LDD` | `ldd` |
| `SLACK_UPDATE_PYTHON` | `python3` |

Paths printed in the report are the paths on the real system, without the
`SLACK_UPDATE_ROOT` prefix.

## Tests

In `tests/`, run by `make check`, on fixture files:

- Package classes: a package in the stock list is skipped, a tagged one and an
  untagged one that are not in the list are checked.
- `python-dir` findings, one per directory.
- `missing-lib` and `bundled-lib`, using a fake `ldd` given through
  `SLACK_UPDATE_LDD` that prints fixed output.
- The library origin from a fixture removed-packages directory, including the
  newest-record rule and the no-match case.
- Exit codes 0, 1 and 64, and exit 2 for each item of the fail-closed list that
  can be produced without root.
- The baseline: first run `unknown`; same package list keeps the reference;
  changed package list moves it; a corrupt state file counts as absent; a
  failed check leaves both files untouched.
- The `--tsv` format.
- When `gcc` is installed, one test with the real `ldd`: build a small shared
  library and a program linked to it in a temporary directory, delete the
  library, and check that the program is reported. Skipped, with a message,
  when `gcc` is missing.

The real-system run is covered by the exit criteria of Milestone 1, not by
`make check`.

## Documentation

- `README.md`: the command, its output, its exit codes, what it does not check,
  and where it keeps its state.
- `ROADMAP.md`: D25 and the baseline part of D9 move to the decision log; the
  1b boxes are ticked as they land.

## Left to the builder

- How the code is split into functions inside `src/slack-update.in`, and
  whether it shares a file with later commands.
- The exact wording of messages, within the items listed above.
- How the fixtures are laid out under `tests/`.
- Whether the removed-packages lookup reads all records once or searches them
  per missing library.
