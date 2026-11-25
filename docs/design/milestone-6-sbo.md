# Milestone 6 - SBo upgrades

This document is the design of Milestone 6 of the
[roadmap](../../ROADMAP.md): SlackBuilds.org (SBo) packages join the update
check, and the run upgrades them through sbopkg after the slackpkg steps. It
records decisions D21 and D22, settled with the author on 2026-11-24. Where it
and the roadmap differ, the roadmap is right.

## Intent

A Slackware user who builds packages from SBo with sbopkg sees one state for
the whole machine and upgrades everything with one run, as already happens for
slackpkg and Flatpak: amber icon and one notification when an SBo package has
a newer version, and the upgrade inside the same run, after the stock packages,
so that every SBo package is built against the libraries the run installed.

When an SBo package is upgraded, the SBo packages it needs are rebuilt with it,
so that the whole chain is built against the current system. This is what the
author does by hand today with `sqg -p NAME` and `sbopkg -i NAME`, answering
"queue" at sbopkg's question.

The tool must work on -current and on the stable release (15.0 today, 16.0
soon). The repository it compares against is the one sbopkg is set to use.

## How SBo is published (from the author, 2026-11-24)

- The official SBo repository is updated once a week, on Saturday morning.
  What will be published is visible before at
  `https://www.slackbuilds.org/ready/`.
- For -current, the source is Ponce's repository
  (`https://github.com/Ponce/slackbuilds.git`, branch `current`). Ponce merges
  the official repository each Saturday or Sunday (usually Sunday), then
  rebases his own branches with changes for -current on top. Only then can
  -current packages be upgraded.
- For the stable release, the source is the official repository, branch named
  after the release (`15.0`; web view
  `https://git.slackbuilds.org/slackbuilds/log/?h=15.0`).

So a check every 6 hours is far more than needed, but it is cheap (below).

## What was measured (2026-11-24, sbopkg 0.38.3)

All without root, on the test machine.

| What | Result |
| --- | --- |
| `/usr/sbin/sbopkg -c` as a user | exit 1, `sbopkg must be run by the root user.  Exiting.` Every option needs root. |
| `/etc/sbopkg/sbopkg.conf` | `REPO_NAME=${REPO_NAME:-SBo-git}`, `REPO_BRANCH=${REPO_BRANCH:-current}`, `QUEUEDIR=${QUEUEDIR:-/var/lib/sbopkg/queues}`, `REPO_ROOT=${REPO_ROOT:-/var/lib/sbopkg}`, `SRCDIR=${SRCDIR:-/var/cache/sbopkg}`. Every value can be overridden from the environment. |
| sbopkg's configuration | sbopkg sources `/etc/sbopkg/sbopkg.conf`, then `$HOME/.sbopkg.conf` when it exists (`/root/.sbopkg.conf` as root, unreadable by a user). sqg does the same. |
| `/etc/sbopkg/repos.d/` | one line per repository: name, branch, description, tag, tool, URL, GPG. `SBo-git current ... _SBo git https://github.com/Ponce/slackbuilds.git@current ""`; `SBo 15.0 ... _SBo rsync slackbuilds.org::slackbuilds/15.0 GPG`; `SBo master ... git git://git.slackbuilds.org/slackbuilds.git@master`. There is no `SBo 16.0` line yet. |
| Local copy | `/var/lib/sbopkg/SBo-git`, a git checkout of Ponce's `current`, root-owned and world-readable, 300 MB. Its HEAD (`3796341`, 2026-11-21) was the remote head. Synced only by `sbopkg -r` as root (`git pull` then `git reset --hard`). For a branch other than `current` or `master`, the copy is `REPO_ROOT/REPO_NAME/REPO_BRANCH`. |
| `git ls-remote` of Ponce's repository, as a user | under a second, prints the head of `current`. |
| `git clone --depth=1 --filter=blob:none --no-checkout` of Ponce's `current` | 2.3 s, 2.6 MB; each file read with `git show` fetches its blob (16 files in 12.8 s, one at a time). |
| git.slackbuilds.org | answers on `git://` only (https: "repository not found"); ignores `--filter` ("filtering not recognized by server"): a depth-1 clone of `15.0` is 33 MB in 11.6 s. |
| `rsync --list-only slackbuilds.org::slackbuilds/15.0/...`, as a user | works. The module root has `ChangeLog.txt`, `SLACKBUILDS.TXT` (6.5 MB; `.gz` 1.4 MB), `CHECKSUMS.md5` and its `.asc`. Single files such as `system/fastfetch/fastfetch.info` can be fetched. |
| Installed `_SBo` packages | 16. 15 have the version and build of the local copy. `claude-desktop` is installed as 6.28899.6 while the repository has 1.25927.0: the installed package is newer. |
| sqg | builds `QUEUEDIR/NAME.sqf` from the `REQUIRES` lines, recursively, with every dependency found in the repository whether installed or not, from any source; a name not in the repository is left out. It overwrites queue files of the same name. |
| `sbopkg -i NAME` with `QUEUEDIR/NAME.sqf` present | asks `Use (Q)ueuefile, (P)ackage, or (A)bort?`, before and regardless of `-B`. With `NAME.sqf` given, it reads the queue without asking. |
| Queues on the test machine | `nemo-fileroller.sqf` lists `libgnomekbd xapp cinnamon-desktop nemo file-roller nemo-fileroller`. The first four are installed with the `_csb` tag, and nemo as 6.8.4 while SBo has 6.8.1. Building the queue would change their source and downgrade nemo. |
| Build options | sbopkg keeps them in `REPO_DIR/CATEGORY/NAME/options.sbopkg`, kept across syncs (`.gitignore` of `*/*/*.sbopkg`), and uses them on every build. |
| Install | sbopkg installs with `upgradepkg --reinstall --install-new`, so a rebuild of the same version replaces the package. |
| `-e` | `ask` (default), `continue` or `stop` on a build error. |

These become facts in `docs/verified-facts.md` when the code starts.

## Goals

- `check`, `status`, `watch` and the tray count installed `_SBo` packages that
  have a newer version or build in the repository sbopkg is set to use, as a
  normal user, with no root sync (D21).
- `slack-update upgrade` syncs the repository as root, shows the user every
  package it will build and why, asks once, and upgrades them with sbopkg, one
  package per invocation, in dependency order (D22).
- The SBo packages an upgraded package needs are rebuilt with it; missing ones
  are installed; packages from any other source are never touched (D22,
  option A of the conversation).
- A failed build is reported with the package name and does not stop the
  others, except the packages that need it.
- A source archive that cannot be downloaded is reported, with its URL and
  where to put it, instead of failing the run.
- Each package's result is in the run journal and the summary.

## Non-goals

- Packages with any tag other than `_SBo` (`_csb`, `_wsr`, custom tags). They
  are never built, rebuilt or replaced.
- Rebuilding packages that depend on an upgraded one (reverse dependencies).
  That belongs to the breakage check and Milestone 7 (D23).
- Repositories other than the two below: `SBo master`, `local`, custom repos.
- slackpkg+, sbotools, sboui, slpkg.
- `https://www.slackbuilds.org/ready/`: it announces the official repository
  before Ponce has merged and changed it, so it cannot say what is buildable on
  -current. It is not read.
- Editing sbopkg's configuration, its blacklist, its queue files or its build
  options. They stay the user's.
- Installing an SBo package that is not installed, except as a missing
  dependency of an upgrade.
- Testing on Slackware 15.0 or 16.0 in this milestone. The stable path is
  built and tested in `make check`; the real test on 16.0 is the one already
  planned before publication.

## Anti-goals

The design has failed, even if it works, if any of these happens:

- A package is downgraded, or a package with a tag other than `_SBo`, or a
  stock package, is replaced by an SBo build.
- The state is `no-new-updates` while the SBo query failed or an SBo update is
  known.
- sbopkg waits at a question nobody sees (its queue question, its error
  question), so the run hangs.
- A failed SBo build turns a completed slackpkg upgrade into a failed run, or
  hides the kernel and bootloader result.
- SBo builds run after a failed or cancelled slackpkg step, or after a failed
  kernel check.
- The user check runs anything as root, or writes outside the user's home.
- `make check` or `make check-root` touches the real sbopkg repository, the
  network, or installs a package.
- A machine without sbopkg, or with no `_SBo` package, sees any new warning,
  question or failure.

## D21 - where the update check gets its data

**Chosen: a small copy in the user's cache, fetched the way sbopkg fetches.**
Considered:

- *User cache, by sbopkg's own tool (chosen).* git repositories through
  `git ls-remote` and a depth-1 partial clone; rsync repositories through
  rsync of single files. Works for both repositories, uses little network, no
  root. The cost is two transports.
- *Read root's copy, with a root timer that syncs it weekly.* Least code, but
  it adds something running as root outside a run, against D12 (root once per
  run), and the user's notification would depend on a timer the tool installs
  as root.
- *git for both, also for the stable release over `git://`.* One transport,
  but 33 MB per user and not the tool sbopkg uses for the stable release here.

Root's copy is not used for the check: it is only as fresh as the last
`sbopkg -r`.

### Which repository

The check and the run read `REPO_NAME` and `REPO_BRANCH` from
`/etc/sbopkg/sbopkg.conf`, without sourcing it: the value is the default inside
`${VAR:-default}`, or a plain `VAR=value`; anything else is unrecognised. The
line of `/etc/sbopkg/repos.d/*.repo` (in file order, first match, comments and
blank lines skipped) with that name and branch gives the tool and the URL. The
pair must match the installed release of D16 (`cycle_installed_release`):

| Installed release | Required repository | Tool and URL |
| --- | --- | --- |
| `current` | `SBo-git current` | git, from its line (Ponce's) |
| `15.0`, `16.0`, ... | `SBo <release>` | rsync, from its line |

Anything else gives `sbo=unsupported` with the reason (no line, other pair,
other tool, tag not `_SBo`). The user check cannot read `/root/.sbopkg.conf`;
the run reads it (below) and skips SBo when it changes the pair.

`unsupported` does not change the state: a user who points sbopkg at `master`
on purpose would otherwise have a red icon forever. `status` says why SBo is
not checked, and the run skips SBo with the same words. (Settled by the author,
2026-11-24.)

So that the user knows, and does not forget after dismissing it once, the
check sends a notification of its own, "SBo updates not checked", each time
the repository that matches the release has new changes that the wrong setting
keeps out. Its body names the repository sbopkg is set to and the release in
use (for example "SBo has new changes for Slackware -current, but sbopkg uses
SBo master. Set REPO_NAME and REPO_BRANCH in /etc/sbopkg/sbopkg.conf."). The
rule (settled by the author, 2026-11-24):

- When the line of the matching repository exists in `/etc/sbopkg/repos.d/`
  (`SBo-git current` on -current, `SBo <release>` on a stable release), the
  check reads that repository's marker, as it would read it for a supported
  setting (`git ls-remote` or the `ChangeLog.txt` of rsync), and nothing else.
  The notification is sent when SBo first becomes `unsupported`, and again
  each time that marker changes: about once a week, after Ponce's merge or the
  Saturday update.
- When no such line exists (for example on 16.0 before sbopkg ships an
  `SBo 16.0` line), there is no marker to read. The notification is sent when
  SBo first becomes `unsupported` and again every 7 days while it stays so.
- A failed marker read sends nothing and changes nothing; the next check tries
  again.
- The status key `sbo_notified` keeps the reason, the marker and the time of
  the last notification sent, and is cleared when SBo is no longer
  `unsupported`.
- It does not count for the state notification rule, which is unchanged. A
  notification that cannot be sent is tried again at the next check, as for
  the state notification.
- Each run that skips SBo for this reason says so in its summary and in
  "Next".

### Which packages

Installed packages whose build field ends exactly in `_SBo` (`cycle_pkg_split`),
minus the names listed in `/etc/sbopkg/blacklist`. Each name is looked up as
`CATEGORY/NAME/NAME.info` in the repository. For each:

- **update**: the repository's `VERSION` (from `.info`) and `BUILD` (the
  default of `BUILD=${BUILD:-N}` in `NAME.SlackBuild`) are newer than the
  installed version and build: the version by `sort -V`, then the build as an
  integer when the versions are equal;
- **current**: equal;
- **installed newer**: older in the repository (claude-desktop today). Never
  an update; `status` lists it;
- **not in repository**: no such directory; `status` lists it;
- **not compared**: a field missing or not in a recognised form. `status` lists
  it. It does not count as an update.

A version that SlackBuilds change on the way into the package name (for
example `-` to `_`) is the builder's to recognise from the SlackBuild; one
that is not recognised is "not compared", never "update".

A kernel-module package (virtualbox-kernel, nvidia-kernel) has the kernel it
was built for in its package version: `VERSION_KERNEL`. An installed version
of the form `V_K` is compared as `V` when the package's file list has files
under `lib/modules/K/` (`K` exactly the suffix); otherwise it is compared as
it is. (Ruled at the final review, 2026-11-25.)

### Fetching

The cache is `$XDG_CACHE_HOME/slack-update/sbo/` (default
`~/.cache/slack-update/sbo/`), mode 700, one directory per repository name and
branch. Every network command runs with `LC_ALL=C` and `timeout -k 10 120`,
standard output and standard error read apart, like the Flatpak query. The
SBo query as a whole has a deadline of 300 seconds: a command is not started
after it, and each command's limit is cut to what is left. A command stopped
by its limit or the deadline gives `sbo-timeout`; any other failure gives
`sbo-failed`. (Confirmed by the author, 2026-11-24.)

- **git**: `git ls-remote URL refs/heads/BRANCH` gives the remote head. When
  it differs from the cached one, the copy is made or brought to it with a
  depth-1, blob-less fetch (the filter is asked for; a server that ignores it,
  like git.slackbuilds.org, sends the whole tree once). Files are read with
  `git show HEAD:PATH`; the builder may batch the blob fetches.
- **rsync**: the size and time of `ChangeLog.txt` (`rsync --list-only`) mark
  the version. When they change, `SLACKBUILDS.TXT.gz` is fetched (names,
  locations, versions, `REQUIRES`), then the `.SlackBuild` of each installed
  package for its `BUILD`.

The result of a comparison is kept with the marker (head commit, or
ChangeLog size and time) and the list of installed `_SBo` packages. When
neither changed, the next check reuses it and only runs the marker command.
A damaged cache is removed and fetched again.

The user check does not verify GPG signatures of the rsync repository. It only
decides whether to notify; what is built comes from sbopkg's own copy after
its own sync in the run.

### Answer and state

The SBo answer is `absent` (no executable `/usr/sbin/sbopkg`, or no installed
`_SBo` package), `unsupported`, `none`, `available`, or `failed` (a network
command failed, timed out, or gave output not recognised; git or rsync
missing).

It combines with slackpkg's and Flatpak's answers by the rule of Milestone 5,
extended: a slackpkg failure always wins; any `available` gives
`updates-available`; otherwise any `failed` gives `check-failed` with its
reason; otherwise `no-new-updates`. A failed SBo or Flatpak query while another
source has updates is recorded in `partial`, which can now name both, comma
separated.

### Status file

Format stays 1. New keys, always written:

- `sbo`: `absent`, `unsupported`, `none`, `available` or `failed`;
- `sbo_packages`: the number of packages with an update;
- `sbo_repo`: the repository name and branch checked (`SBo-git current`), or,
  for `unsupported`, the one sbopkg is set to (`SBo master`); empty when
  there is no SBo answer or the setting could not be read;
- `sbo_unsupported`: the reason SBo is `unsupported` (`release-unknown`,
  `conf-unrecognised`, `no-line`, `other-repository`, `other-tool` or
  `other-tag`), or empty, so that `status` can say why;
- `sbo_notified`: `CODE MARKER EPOCH`, the `unsupported` reason, marker (`-`
  when no repository line matches the release; a ChangeLog marker holds
  blanks) and time of the last notification sent, or empty.

New reasons `sbo-failed` and `sbo-timeout`, known to both shell readers and to
the tray's reader (`src/tray/state.c`). `partial` accepts a comma-separated
list of the known partial reasons. A file without the new keys reads as
`sbo=absent`, `sbo_packages=0`, `sbo_repo=`, `sbo_unsupported=`, `sbo_notified=`.

`status` adds a line such as `SBo: 2 updates pending (SBo-git current)`, and
lists the packages that are installed newer, not in the repository, or not
compared, and why SBo is unsupported when it is.

The notification summary names every source that has updates ("Slackware, SBo
and Flatpak updates available", "SBo updates available", ...). The rule of
when to notify does not change.

`watch`'s lock wait grows by the SBo deadline and one kill delay (310
seconds), from 720 to 1030 seconds.

## D22 - how sbopkg is invoked

**Chosen: the tool orders the packages and calls sbopkg once per package.**
Considered:

- *Tool orders, one invocation per package (chosen).* A failure maps to one
  package; the packages that need it are skipped and the rest go on; the
  user's queue files are never touched.
- *sqg into a private queue directory, filtered, built by one sbopkg call.*
  Uses sbopkg's own tool, but one failure stops the queue, and finding where it
  stopped means reading sbopkg's log.
- *sqg's queue as is.* Rejected by the measurement: it would rebuild `_csb`
  packages from SBo and downgrade nemo.

### The build set

From the packages with an update, the tool reads `REQUIRES` recursively from
the synced repository and classes each dependency:

| Dependency | What happens |
| --- | --- |
| installed with `_SBo`, repository version not older | rebuilt before the package that needs it, even at the same version |
| installed with `_SBo`, repository version older | not rebuilt (it would be a downgrade); listed as held |
| not installed, in the repository | installed new before the package that needs it; listed as new |
| installed from another source (no tag, `_csb`, any other tag) | not touched; listed as skipped, with its source |
| not installed and not in the repository | the package that needs it is not built; listed with the missing name |
| not installed, in the repository, its version or build not recognised | not built, listed as "version not recognised"; the package that needs it is not built |
| `%README%` | listed as "see the README of NAME" |
| in `/etc/sbopkg/blacklist` | not touched; listed as blacklisted |

The recursion goes only through dependencies that are rebuilt or installed
new. A dependency that is held, skipped or blacklisted is already installed
and is not touched, so its own `REQUIRES` are not read: what it needs is its
source's business. For example, when A requires B, B is installed as `_csb`
and SBo's B requires C, C is neither rebuilt nor installed, and a C missing
from the repository does not block A. The question of step 5 and the summary
both say that B was not rebuilt because it is installed from csb (`_csb`), so
the user knows A was built against the csb build. (Confirmed by the author,
2026-11-24.)

The order is a topological sort of `REQUIRES` within the set, each package
once. A dependency loop ends the step as `failed` before anything is built,
naming the packages in the loop.

### The step `sbo`

It runs in the root phase after `root_step_kernel` and before
`flatpak-system`, so that Flatpak's own SBo packages (`flatpak`, `ostree`,
`bubblewrap` here) are upgraded before Flatpak runs. Same clean environment,
`script`, descriptor 7 closed, logs in the run directory.

1. **Skip** when the run stopped (`RUN_STOP`), when the kernel result is
   `failed` or `declined`, when `/usr/sbin/sbopkg` is missing, when there is no
   `_SBo` package, or on a separate root (`CY_ROOT`) without a fake sbopkg.
2. **Configuration.** Read the effective `REPO_NAME`, `REPO_BRANCH`,
   `REPO_ROOT`, `QUEUEDIR` and `SRCDIR` as sbopkg sees them as root: the system
   file, then `/root/.sbopkg.conf`, evaluated in a child shell with the phase's
   clean environment (sbopkg sources both as root anyway). A pair that does not
   match the release table above skips the step with the reason, as
   `unsupported`. So does an effective `QUEUEDIR` that does not come from the
   environment (a plain `QUEUEDIR=` in `/root/.sbopkg.conf`), since the empty
   queue directory of step 7 could then not be set.
3. **Sync**: `sbopkg -r`. It is done only when the local head (git) or the
   local `ChangeLog.txt` (rsync) then equals the remote marker read the same
   way as the user check; otherwise the step is `failed` and nothing is built.
4. **Build set** from the local copy, as above. Empty: `nothing`, no question.
5. **Show and ask.** A table of every package: name, installed version-build,
   new version-build, and why (update, rebuilt as a dependency of X, new
   dependency of X), then the held, skipped, blacklisted, missing and README
   lines. Input is flushed (`cycle_flush_input`), then one question with no
   default that asks again until y or n, like "Continue with the upgrade?". No
   is `declined`.
6. **Download** each package's sources: `sbopkg -B -e stop -d NAME`, one per
   package. A package whose source cannot be fetched or does not match its
   checksum is `source-missing`; the summary gives its URL and `SRCDIR`, where
   the user puts the file by hand. The packages that need it are skipped.
7. **Build and install**, in order: `sbopkg -B -e stop -i NAME`, with
   `QUEUEDIR` set to an empty directory of the run, so the queue question can
   never appear. `-B` is safe because the user confirmed in step 5.

**sbopkg keeps the terminal** in steps 6 and 7, under `script`, as slackpkg
and Flatpak do. Under `-B` and `-e stop` sbopkg 0.38.3 still asks in three
places, each a loop that never ends when its input is at end of file (found
by the builder check): "(P)roceed anyway or (S)kip?" for a package whose
download is `UNSUPPORTED` or `UNTESTED`, "(P)roceed anyway or (A)bort?" when
the built package is not owned by root:root, and "(C)reate or (A)bort?" for a
missing directory when `MKDIR_PROMPT` is on. So sbopkg's input is never closed
or redirected from a file: a question it asks is shown and the user answers
it, and the run waits meanwhile, as it does at slackpkg's `.new` prompt. The
first case is kept out of the build set: a package whose download for this
architecture (`DOWNLOAD_x86_64` when it is set, else `DOWNLOAD`) is
`UNSUPPORTED` or `UNTESTED` is listed as "not for this architecture" and not
built, and the packages that need it are skipped. (Confirmed by the author,
2026-11-24.)
8. **Judge** each package from the package database, not from sbopkg's exit
   code: `done` when `/var/log/packages` holds `NAME-NEWVERSION-ARCH-NEWBUILD_SBo`
   (or `NAME-NEWVERSION_KERNEL-ARCH-NEWBUILD_SBo`, a kernel-module package,
   for any `KERNEL`) and that entry was written by this invocation; otherwise
   `failed`. Each package that needs a failed one, directly or not, is
   `skipped` with that name. The package in flight when a signal arrives
   during `sbopkg -i` is judged the same way first: `done` when its new entry
   is there, else `skipped`.

Build options saved with sbopkg (`options.sbopkg`) apply as they do today: the
tool neither reads nor changes them.

### Kernel modules

When a restart is pending for a new kernel, a package of the set whose
installed file list has files under `lib/modules/` is `skipped` with "restart
first": it would be built for the running kernel. A restart is pending when
the run changed the kernel (D14, `RUN_RESTART`), or when the running kernel
is none of the installed kernels, which an earlier run left without a
restart (the test of the `reboot-pending` pre-flight warning, shared with
it). (Ruled at the final review, 2026-11-25.) The packages that
need it are skipped too. No such package is installed on the test machine;
kernel-module rebuilds after a restart are D23.

### Results

Per package: `done`, `failed`, `source-missing`, `skipped`. For the step:

| Result | When | Effect on the run |
| --- | --- | --- |
| `done` | every package of the set `done` | none |
| `nothing` | empty build set | none |
| `declined` | no at the question | none; the updates stay pending |
| `incomplete` | some packages `done`, others not | `completed-with-warnings` |
| `failed` | no package `done` because of a failure, or the sync or the set failed | `completed-with-warnings` |
| `skipped` | a skip condition | none, except `unsupported` in `status` |
| `cancelled` | a signal during the step | `completed-with-warnings` (exit 1), `last_release_*` recorded, as for Milestone 5's `flatpak-system`; `flatpak-system` and `flatpak-user` are then `skipped`: the user asked to stop |

Like the Flatpak steps, a failed or cancelled `sbo` step does not go through
`root_stop`: every slackpkg step and the kernel check are over.

### Records

- `run-state` gains `result_sbo`, `reason_sbo`, `sbo_counts` (done,
  failed, source-missing, skipped) and `sbo_skip` (`config` when the
  configuration of sbopkg skipped the step, `blocked` when every update is
  blocked, else empty), which the summary reads to tell these skips apart.
- The root journal gets one `sbo` line, and one `sbo:NAME` line per package,
  in its seven fields. Each sbopkg invocation logs to `sbo-NAME.log` in the run
  directory.
- The summary lists the step after `kernel`, then each package and its result,
  then "Next" lines: a failed package (with its log), a source to download by
  hand (URL and `SRCDIR`), updates left pending.
- The update check at the end of the run counts SBo again; `upgrade_pending`
  is not needed for SBo, since the repository marker does not move with the
  run.

## Overrides for tests

`SLACK_UPDATE_SBOPKG` replaces `/usr/sbin/sbopkg`, under the rule of the other
`SLACK_UPDATE_` variables. The directory `/etc/sbopkg` has no override of its
own: it is `etc/sbopkg` under the separate root (`SLACK_UPDATE_ROOT`), as the
other files of `/etc` are. The fixture repositories are local: a git
repository reached by a `file://` URL and a directory for rsync, so no test
reaches the network.

## Tests

`make check`, with a new `tests/fake-sbopkg.sh` that records its arguments and
writes package database entries:

- repository selection: each row of the release table, missing line, other
  pair, other tool, unrecognised `sbopkg.conf` value;
- comparison: newer version, newer build, equal, installed newer, not in
  repository, not compared, blacklisted;
- the git and rsync fetch paths, the cache reuse, a damaged cache, a timeout,
  a malformed answer;
- every row of the combined state table, `partial` with both reasons, an old
  status file, the tray reader with the new reasons;
- the `unsupported` notification: sent when SBo becomes unsupported; again
  when the matching repository's marker changes, and not while it stays;
  every 7 days when there is no matching line; nothing on a failed marker
  read; again after SBo was supported in between; retried when it could not
  be sent; never changing the state notification;
- the build set: each row of the dependency table, a loop, the order;
- every package and step result, each skip condition, the kernel-module rule,
  and that a failure skips exactly its dependents;
- a queue file with the package's name never reaches sbopkg's question;
- no sbopkg: same output and exit codes as before.

`make check-root`: the separate-root run never calls the real sbopkg.

## Measured before the code

Measured as root on 2026-11-25 (facts 138 to 142 of `docs/verified-facts.md`):

1. `sbopkg -r` exits 0 and leaves the local head at the remote head; it also
   deletes files left inside the tree (`git clean`). The step's sync check
   stands as designed.
2. Under `-B -e stop`, sbopkg answers its own error questions, but `-d` exits 0
   when the download failed and does not check the MD5 sum; `-i` checks it.
   So a source is judged present only by the file in `SRCDIR` and its MD5 sum,
   whatever the exit code.
3. `QUEUEDIR` from the environment wins over `sbopkg.conf`; without it the
   queue question appears even under `-B`. A rebuild at the same version
   rewrites the package database entry, so the stamp judgement works.
4. A second sbopkg exits 1 with "Another instance of sbopkg appears to be
   running" (`/var/run/sbopkg.pid`). A call that prints it ends the step as
   `failed` with that reason and no later package is tried; the tool never
   removes the lockfile.
5. The source is stored under the URL's last path part as it is, query
   included (`getpubzip?code=...&filename=pcloud-2.3.0.zip`).

## Exit criteria

From the roadmap: five runs with real SBo upgrades, including one failed build
that was reported with the package name and left the rest of the run intact.

Ponce's repository moves once a week and only 16 SBo packages are installed,
so a real update may be weeks apart. The author may make one on purpose by
installing an older build of a small package (for example `fastfetch` 2.66.0,
whose source is in `/var/cache/sbopkg`) with sbopkg and a `VERSION` override,
outside a run. How the failed build is made is the author's choice.

## Documentation

- `ROADMAP.md`: D21 and D22 in the decision log, boxes and status.
- `README.md`: the check, the states, the run, the dependency rule, the limits.
- `docs/verified-facts.md`: the measurements and each real run.
- The support matrix: Milestone 6 where it was tested.

## Left to the builder

- How the code is split, and how much the check and the step share (the
  comparison and the dependency classes should be one implementation).
- The exact wording of messages, the table, status lines and "Next" entries.
- Batching blob fetches in the git cache.
- Version forms that SlackBuilds rewrite into the package name.
- The layout of the fake sbopkg and of the fixture repositories.
