# Milestone 7 - Rebuild advice for broken packages

This document is the design of Milestone 7 of the
[roadmap](../../ROADMAP.md): when the breakage check reports a broken SBo
package, the tool tells the user the exact command that rebuilds it; after a
kernel change, it tells the user which SBo kernel-module packages to rebuild
once the new kernel runs. It records decision D23, settled with the author on
2026-11-27. Where it and the roadmap differ, the roadmap is right.

## Intent

Today the run's "Next" says only "run slack-update broken to see the broken
packages, and rebuild them", and `broken` names the package, the file and the
missing library. The user still has to work out which packages to rebuild, in
which order, with which command, and whether that command would do something
unwanted (a downgrade, a queue file, a package that is not from SBo). This
milestone gives that answer, for `_SBo` packages only, as a command the user
copies and runs as root. The tool does not run it (decision of 2026-11-11:
"Milestone 7 gives the rebuild command and does not run it").

A kernel upgrade leaves SBo kernel-module packages built for the old kernel.
Milestone 6 already refuses to build them while a restart is pending ("restart
first"); nothing tells the user to rebuild them after the restart. This
milestone does, with the run's summary and with one desktop notification once
the new kernel is running, so that the advice is not lost when the run's
window is closed.

## What is already there

- The run's order (Milestone 3 flow, Milestone 6 step `sbo`): the breakage
  check before, as the user; the root phase (slackpkg steps, kernel check,
  `sbo`, `flatpak-system`); `flatpak-user`; the breakage check after, as the
  user; `check`; the summary. An SBo package upgraded or rebuilt by `sbo` is
  already built against the new libraries when the check after runs
  (`src/slack-update.in`, `upgrade_in_session` and the code before it).
- `broken` (D25) reports `missing-lib`, `python-dir` and `bundled-lib`
  findings; `--tsv` has six fields; the exit code depends on the findings
  only. It never runs as root. It does not check kernel modules (D5: a new
  kind of check needs a real breakage of that kind that was missed first).
- `src/sbo-common.sh` reads sbopkg's configuration as a user
  (`sbo_conf_get`, `sbo_repo_select`, D21), the sbopkg blacklist, the installed
  `_SBo` packages, `.info` and `.SlackBuild` files from a git tree or a
  directory (`sbo_source_set`, `sbo_path`, `sbo_cat`), and compares versions
  (`sbo_compare`, with the kernel suffix of kernel-module versions removed).
- The local copy of the repository, which `sbopkg -i` builds from, is
  root-owned and world-readable (`/var/lib/sbopkg/SBo-git` here; for a branch
  other than `current` or `master`, `REPO_ROOT/REPO_NAME/REPO_BRANCH`).
- `cycle_reboot_pending` (`src/cycle-common.sh`) lists the installed kernels
  from the packages that ship `boot/vmlinuz*` (`CY_KERNEL_KNOWN`) and tells
  whether the running kernel is none of them. The root phase sets
  `RUN_RESTART=1` when the run changed the kernel. `sbo_set_modules` tells
  whether an installed `_SBo` package has files under `lib/modules/`.
- `check` sends notifications with `notify-send` (`update_notify_send`); a
  notification that cannot be sent is tried again at the next check. `watch`
  wakes every 5 minutes and runs a check only when one is due (D8).

## Measured on 2026-11-27

| What | Result |
| --- | --- |
| SlackBuilds in the local SBo-git tree with `lib/modules` | 30. 29 set `KERNEL=${KERNEL:-$(uname -r)}` in one spelling or another; one sets `KERNEL=${KERNEL:-no}`. So a plain `sbopkg -i NAME` builds for the running kernel. |
| `man sbopkg`, `-b` (and `-i`, "similar") | several packages in one quoted argument are built in the order given: `sbopkg -b "foo bar"` builds foo, then bar. |
| Queue files in `/var/lib/sbopkg/queues` | `flatpak.sqf`, `gedit.sqf`, `gnome-system-monitor.sqf`, `nemo-fileroller.sqf`, `xed.sqf`. `sbopkg -i NAME` with `NAME.sqf` present asks `Use (Q)ueuefile, (P)ackage, or (A)bort?` (Milestone 6). |
| Installed `_SBo` packages with files under `lib/modules/` | none. |

These become facts in `docs/verified-facts.md` when the code starts.

## Goals

- `slack-update broken` adds, after its findings, the command that rebuilds
  the broken `_SBo` packages, in dependency order, and says for each package
  why it gets no command when it gets none.
- Running `broken` again after the rebuild reports what remains, with its
  command. (Task "Run the breakage check again when the user asks".)
- The run's summary shows the same advice for the packages of the new
  findings, and its "Next" points to it.
- After a run that leaves a restart pending, the summary lists the `_SBo`
  kernel-module packages to rebuild after the restart, with the command.
- Once the new kernel runs, `watch` sends one notification with those
  packages and the command, and `status` shows them until they are rebuilt.

## Non-goals

- Running a rebuild. No offer to run it either: the roadmap allows one only if
  the breakage journal shows repeated breakage, and it shows none (below).
- Packages with any tag other than `_SBo`. csb is Milestone 8.
- A new kind of finding in `broken`. Kernel modules stay unchecked there (D5).
- Rebuilding packages that are not broken: the dependencies of a broken
  package, or the reverse dependencies of an upgraded one.
- Kernel changes made outside a run (slackpkg run by hand). The record of the
  kernel-module packages is written by the root phase only.
- The tray. It shows no new state.

## Anti-goals

The design has failed, even if it works, if any of these happens:

- The advice gives a command that downgrades a package, builds a package that
  is not installed with `_SBo`, or replaces a package from another source.
- The advice changes the exit code of `broken`, or a failure while computing
  it turns a completed check into "not completed" (exit 2), or the reverse.
- `--tsv` changes, so that the run's comparison of findings before and after
  breaks.
- The advice says nothing about sbopkg's queue question for a package that has
  a queue file, so the user meets an unexplained question.
- The notification is sent before the new kernel runs, more than once for the
  same kernel, or while a run is in progress.
- A machine without sbopkg, or without a broken `_SBo` package and without a
  kernel-module package, sees any new line, question or notification.

## D23 - order of rebuilds, and kernel-module rebuilds

**Order.** SBo upgrades first, then the breakage check, then the advice. This
is the order the run already has, and it stays. A package that `sbo` upgraded
or rebuilt is built against the new libraries and does not show as broken.
Adding the broken packages to the build set of `sbo` was considered and
rejected: the breakage check would have to run in the middle of the root
phase, against D12 (one root phase) and the rule that the breakage check never
runs as root, and the tool would then run the rebuild, against the decision
of 2026-11-11.

**Kernel modules.** Considered with the author:

- *(a) Left out*, the "restart first" of Milestone 6 as it is. Nothing tells
  the user after the restart.
- *(b) Advice in the summary, no new check (chosen)*, plus a notification
  after the restart (asked by the author).
- *(c) A new finding kind in `broken`* for files under `lib/modules/VER` with
  no kernel `VER` installed. Lasts until the rebuild, but goes against D5.

For the notification, two moments were considered: at the end of the run
(cheap, but before the restart, when nothing can be done yet, and never from
a text console), and after the restart from `watch` (chosen: it comes when the
command can be run, and does not depend on the window).

## Approaches for the advice

- *In `broken`, from the local copy of the repository (chosen).* The advice is
  where the findings are; running `broken` again shows what remains. The local
  copy is what `sbopkg -i` builds from, so the command and the versions it
  names match what sbopkg will do.
- *A separate command (`slack-update rebuild-advice`) reading
  `broken --tsv`.* Leaves `broken` as it is, but adds a command to learn and
  document, and the user must know it exists.
- *From the user's cache of Milestone 6 (`~/.cache/slack-update/sbo/`).*
  Fresher, but partial and not what `sbopkg -i` builds. Rejected.

## The advice in `broken`

### When it is computed

Only for the people report, only when at least one finding of kind
`missing-lib` or `python-dir` is in a package with the `_SBo` tag, and only
when `/usr/sbin/sbopkg` (or `SLACK_UPDATE_SBOPKG`) exists. Otherwise the
report is exactly as today. `--tsv` is never changed. The advice reads files
only; it never syncs the repository and never reaches the network (a git tree
is read with `git --git-dir=... show HEAD:...` on the local copy, which has
every blob; a call that would fetch is a failure, not a download).

### Which repository

The repository is the one sbopkg is set to use, read as `check` reads it
(D21, `sbo_repo_select`): `SBo-git current` on -current, `SBo <release>` on a
stable release. The local copy is the directory sbopkg keeps for it under
`REPO_ROOT`. When the repository is not the matching one, or the local copy is
missing or cannot be read, no command is given, and one line says why: the
reason of `sbo_unsupported_text`, or "the local copy of the SBo repository is
missing: run sbopkg -r as root" (the builder's wording).

### Each broken `_SBo` package

| Case | Command | Line in the report |
| --- | --- | --- |
| in the repository, same version and build | yes | none |
| in the repository, newer version or build | yes | "the repository has V-B, newer than the installed V-B: this upgrades it" |
| in the repository, older version or build | no | "the repository has V-B, older than the installed V-B: a rebuild would downgrade it" |
| in the repository, version or build not recognised (`not-compared`) | no | "the version in the repository is not recognised" |
| not in the repository | no | "not in the repository NAME BRANCH" |
| not found, and a directory of the copy that may hold it cannot be read | no | "cannot read the repository" *(fix of 2026-11-28)* |
| in `/etc/sbopkg/blacklist` | no | "blacklisted in /etc/sbopkg/blacklist" |
| has files under `lib/modules/` and a restart is pending (`cycle_reboot_pending` succeeds, or the summary of a run with `restart_needed=1`) | no | "has kernel modules and a restart is pending: rebuild it after the restart" |
| its SlackBuild's `KERNEL` default is not `$(uname -r)` in one of the spellings of the table above, for a package with files under `lib/modules/` | yes | "its SlackBuild does not build the kernel module by default: see its README" |
| `QUEUEDIR/NAME.sqf` exists, for a package with a command | yes | "sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P" |

The row for a pending restart is the rule of Milestone 6 ("restart first"),
which never builds such a package while it would be built for the kernel about
to be replaced; the package is left to the after-restart advice below, so the
two blocks never name the same package. (Designer's call after the builder
check: it follows from Milestone 6.)

Versions are compared with `sbo_compare`, so a kernel-module package is
compared without its kernel suffix. `QUEUEDIR` is the one of
`/etc/sbopkg/sbopkg.conf` (`/root/.sbopkg.conf` cannot be read by a user; the
builder's wording may say so). Packages with any other tag get no advice
block: their findings stay as today.

### Order and command

The packages with a command are put in dependency order: a package that one
of them needs, directly or through other packages' `REQUIRES` in the local
copy, comes first. The walk follows `REQUIRES` through any name in the
repository, broken or not, but only broken packages are listed. A loop is
broken by name order and noted in one line. The command is one line, to run
as root:

```
sbopkg -i "libfoo foo"
```

(no quotes for a single package). A broken package whose dependency gets no
command is still listed with its command: its own rebuild may still repair it.

### Sketch of the report

```
slack-update: 2 broken third-party packages

foo-1.2-x86_64-1_SBo (tag _SBo) - new since the check of 2026-11-28 10:02
  /usr/bin/foo needs libbar.so.3: not found
    it was shipped by bar-3.1-x86_64-1, replaced on 2026-11-28
baz-0.9-x86_64-1_SBo (tag _SBo) - new since the check of 2026-11-28 10:02
  /usr/bin/baz needs libbar.so.3: not found

To rebuild the broken SBo packages, run as root:
  sbopkg -i "foo"
  foo: sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P
No command for:
  baz: not in the repository SBo-git current
Then run slack-update broken again to see what remains.

Checked: ...
Not checked: ...
```

The exact wording and layout are the builder's, as long as each item above is
there.

## In the run's summary

The summary already lists the new findings. When one of them is in an `_SBo`
package, the advice block above follows, computed for the packages of the new
findings only (`broken` itself shows it for every finding). The "Next" item
becomes "rebuild the broken SBo packages with the command above, then run
slack-update broken to see what remains" when at least one package has a
command; otherwise it stays as today. The advice never changes the run's
result or exit code.

## Kernel-module packages after a restart

### The record

At the end of the root phase, after `sbo`, the phase writes two new
`run-state` keys:

- `modules_kernels`: the installed kernel versions (`CY_KERNEL_KNOWN`) newer
  than the running one, or, when none is newer, those other than it,
  space-separated. *(fix of 2026-11-28, from the final review: with every other
  kernel, a package that only lacked modules for an older kernel kept as a
  fallback was listed)*
- `modules_packages`: the installed `_SBo` packages, not in
  `/etc/sbopkg/blacklist` (as `sbo_installed` leaves them out), with files
  under `lib/modules/` that have no files under `lib/modules/K/` for at least
  one `K` of `modules_kernels`, space-separated, sorted.

A package leaves the record when it is no longer installed with `_SBo`, when
it has files under `lib/modules/RUNNING/`, or when it has no files under
`lib/modules/` at all (rebuilt without its module, for example by a
SlackBuild whose `KERNEL` default is `no`). (Designer's call after the builder
check.)

`root_run_begin` clears the `run-state` keys at the start of a run; the two
new keys are kept by it, so that a run that fails, is cancelled or is
interrupted before its end leaves the record of the run before. They are
written again only at the end of the root phase.

They are written when a restart is pending (`RUN_RESTART=1`, or
`cycle_reboot_pending` succeeds) and the package list is not empty; otherwise
both are empty. A later run that finds no restart pending keeps the record of
the run before when the running kernel is in its `modules_kernels`, with the
packages that still have no files under `lib/modules/RUNNING/`, so that a run
made after the restart and before the rebuild does not lose it. Once no
package is left, both keys are empty.

The packages of the record are also the packages skipped with "restart first"
by `sbo`, when that step had any; the record is wider, since it includes
packages without an update.

### The summary

When the record is not empty, the summary adds, after the restart line,
"After the restart, rebuild these SBo kernel-module packages for the new
kernel" with the command of the advice (same cases and order, computed in the
same way), and "Next" gets the item "after the restart, rebuild the SBo
kernel-module packages as shown above".

### The notification

`watch`, on each wake (not only when a check is due), and `check`, read
`run-state`. The notification is due when:

- no run is in progress (`run.lock` free, no `upgrade.lock` of a live session);
- the running kernel `R` is in `modules_kernels`;
- at least one package of `modules_packages` is still installed with `_SBo`
  and has no files under `lib/modules/R/`;
- no notification was sent for `R` yet.

It is sent once per kernel `R`, with `notify-send --app-name=slack-update`: a
summary such as "SBo kernel modules to rebuild" and a body that names `R`, the
packages and the command. The command and the packages without one (with
their reason) come from the case table of the advice, without the row for a
pending restart, which no longer applies. When it cannot be sent, it is tried again at the
next wake; `watch` warns once for each kernel and reason *(fix of 2026-11-28)*. The record of the last `R` notified is kept in the user's state
directory: a key of `status` or a file of its own, the builder's choice, as
long as a `check` and a `watch` running at once never lose each other's
writes. A machine where the rule never applies writes nothing new.

### `status`

While the rule's packages that have a command are not empty for the running
kernel (the same test, without the "notified" condition), `slack-update
status` prints one more line naming them and the command. Packages without a
command (not in the repository, older there) are named once, in the
notification, and not in `status`, which would otherwise show them for as
long as that kernel runs. (Proposed in this design; not asked by the author.)
The state of the update check is not changed.

## The third task of the roadmap

"Add an offer to run the rebuild only if the breakage journal shows repeated
breakage." The journal records five real upgrades with no breakage and the
made one of Milestone 1c; the 12 real runs whose facts record the breakage
check (the last in fact 150) found only the known `bundled-lib` line of the
`muffin` plugin, before and after. So no offer is built;
at the close of the milestone the box is ticked with that record, citing the
journal. (Proposed in the conversation of 2026-11-27.)

## Overrides for tests

No new variable. `SLACK_UPDATE_SBOPKG`, `SLACK_UPDATE_ROOT` (for
`etc/sbopkg` and the local copy under `var/lib/sbopkg`), `SLACK_UPDATE_PKG_DB`,
`SLACK_UPDATE_UNAME` and `SLACK_UPDATE_NOTIFY` cover the fixtures, as today.

## Tests

`make check`:

- the advice: each row of the case table, the queue file line, the order with
  a dependency through a package that is not broken, a loop, an unsupported
  repository, a missing local copy, a git copy and a directory copy, no
  sbopkg, no broken `_SBo` package (report unchanged), a finding only in a
  `_csb` package (no advice block);
- `broken` exit codes and `--tsv` output unchanged with the advice present,
  and when computing the advice fails;
- the summary: the block for new findings only, both "Next" wordings;
- the record: written with `RUN_RESTART=1`, written on a pending restart from
  an earlier run, empty without kernel-module packages, without a blacklisted
  one, carried over by a run after the restart, kept by a run that fails or is
  interrupted before its end, a package dropped when it has modules for the
  running kernel, has no modules any more or was removed, emptied once no
  package is left;
- the notification: not before the restart, once after it, not again for the
  same kernel, again for a later kernel, retried when it could not be sent,
  not during a run, not when the packages were rebuilt or removed;
- `status` with and without the line.

`make check-root`: the separate-root run writes the two keys (empty and
filled) and never calls the real sbopkg.

## Measured before the code

As root, on the test machine, after a snapshot:

1. `sbopkg -i "A B"` with two packages: built in that order, and when
   `A.sqf` exists, whether the queue question is asked once per package.
2. The same with the first build failing: does sbopkg ask (`-e ask` is its
   default) and what happens to the second package. The advice wording may
   need a line about it.

Result (facts 155 and 156): the packages are built in the order given; the
queue question is asked once for each name with a queue file, all before the
pre-check, and the question to proceed once; a failed build stops on
sbopkg's question to continue, abort or retry, and the next package is built
when the user continues. The one quoted line is kept, with no line about a
failed build (decision log of `ROADMAP.md`, 2026-11-27).

## Exit criteria

From the roadmap: one real breakage, or one made as in Milestone 1c, listed
with a command that repaired it when the user ran it. The finding must be in
an `_SBo` package, the command must come from `broken` or the summary, and a
`broken` run after it must report the package gone. How the breakage is made
is the author's choice, with a snapshot taken; it must be one that a rebuild
of the broken package repairs (a library it needs, back under another
soname), not a library removed for good.

The kernel-module part is tested in `make check` only: no `_SBo`
kernel-module package is installed on the test machine. A real run with one
(for example a small package from the 30 of the table) is welcome but not
required.

## Documentation

- `ROADMAP.md`: D23 in the decision log, boxes and status.
- `README.md`: the advice in `broken` and in the run, the kernel-module
  notification, the limits (only `_SBo`, only after a run's kernel change).
- `docs/verified-facts.md`: the measurements and the exit run.

## Left to the builder

- How the advice shares code with the build set of Milestone 6 (the
  `REQUIRES` walk and the version comparison should be one implementation).
- The exact wording of every line, notification and "Next" item.
- Where the record of the notified kernel is kept (above).
- Whether `watch` reads `run-state` itself on each wake or through a small
  function shared with `check`.
- The summary's wording when the record was carried into a run made after
  the restart.
- Dependencies that a newer version in the repository adds and that are not
  installed: the advice names the package; sbopkg's own build shows what is
  missing.
- Whether a git copy is read at `HEAD` with `git --git-dir=...` (a plain
  `git` inside the root-owned tree fails with "dubious ownership"; found by
  the builder check) or as a directory.
