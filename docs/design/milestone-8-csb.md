# Milestone 8 - Cinnamon SlackBuilds (csb)

This document is the design of Milestone 8 of the
[roadmap](../../ROADMAP.md): installed Cinnamon SlackBuilds (csb) packages join
the update check, and the run rebuilds them, one package at a time, when csb
has a newer version or when the breakage check reports them. It records
decision D24, settled with the author on 2026-11-28. Where it and the roadmap
differ, the roadmap is right.

Points marked *(designer's call)* were not discussed with the author; they
follow from the earlier milestones or from the measurements below, and the
author may change them when reading.

## Intent

The author runs Cinnamon from csb on Slackware -current. Today a csb update
means downloading a zip of `master`, unpacking it in the home directory and
running `build-cinnamon.sh` as root from there; nothing says when csb has
changed, and nothing says that a csb package was broken by a stock upgrade
except `slack-update broken`, which gives no command for it (Milestone 7 gives
advice for `_SBo` only).

With this milestone the user sees csb updates in the same state, icon and
notification as the other sources, and the same `slack-update upgrade` run,
started from a text console, rebuilds the csb packages that need it: the ones
csb has changed and the ones found broken. A rebuild replaces the running
desktop, so it never runs from a terminal inside a graphical session; there
the run does everything else and says that csb is left for a run from a text
console.

## What was found (2026-11-28)

On the test machine, as a normal user, unless said otherwise.

| What | Result |
| --- | --- |
| csb repository | `https://github.com/CinnamonSlackBuilds/csb`. `git ls-remote` lists the branches `master`, `15.0`, `14.2` and `14.1`. There is no `16.0` branch. The README says: `master` for -current, otherwise the branch of the Slackware version. |
| How the author builds csb today | A zip of `master` unpacked in `~/Descargas/csb-master` (owned by the user, files dated 2026-11-19, not a git checkout), built with `build-cinnamon.sh` as root. |
| `build-cinnamon.sh` | Builds the 39 names of its list (the same as `BUILD_ORDER`) in that order, with `TMP=${TMP:-/tmp/csb}` and `OUTPUT=${OUTPUT:-/tmp}`, and installs each with `upgradepkg --install-new --reinstall`. It skips a package only when `/var/log/packages/NAME-VERSION-*-BUILD*csb` exists, and stops at the first failure (`|| exit 1`). |
| `/tmp/csb` | root-owned, 115 directories, 3.7 GB, build trees kept since August 2026. |
| The SlackBuilds | Each `NAME/NAME.SlackBuild` sets `VERSION=${VERSION:-V}`, `BUILD=${BUILD:-N}`, `TAG=${TAG:-_csb}`, `TMP=${TMP:-/tmp/csb}`, `OUTPUT=${OUTPUT:-/tmp}`, all 39 in that same form. Each one downloads its own source with `wget -c` into its directory while it runs. None checks an MD5 or SHA sum. There is no `.info` file and no `REQUIRES`: the only dependency information is the order of `BUILD_ORDER`. |
| Installed `_csb` packages | 37. The 39 names of `BUILD_ORDER` minus `xapp` and `libgnomekbd`, which are installed with `_SBo` at the same version as csb (3.4.2 and 3.28.1). Fact 53 no longer holds. |
| Why `xapp` and `libgnomekbd` are `_SBo` | They were installed from SBo on 2026-11-26 at 17:41 with `xed` and `libpeas`. The author recalls running `sudo sqg -p xed`, whose queue holds every name of `REQUIRES`, installed or not (the sqg row of Milestone 6). |
| What `build-cinnamon.sh` would do now | It would build `xapp` and `libgnomekbd` again as `_csb`, because its skip test asks for the `csb` tag: it would change their source. |

These become facts in `docs/verified-facts.md` when the code starts.

## Goals

- `check`, `status`, `watch` and the tray count installed `_csb` packages
  whose csb SlackBuild has a newer version or build, as a normal user, with no
  root sync.
- `slack-update upgrade`, started from a text console, syncs a root-owned
  checkout of csb, shows every package it will build and why (a csb update, or
  broken), asks once, and builds and installs them one at a time in the order
  of `BUILD_ORDER`. A package that csb has added since the last build is
  installed with them.
- A package installed with any other tag is never built by this step; when
  its name is in `BUILD_ORDER` it is named in the question and the summary.
- A package installed with one tag that another source ships at a newer
  version is reported as a conflict, and nothing is changed.
- A run started from a graphical session does everything else, skips the csb
  step, and says so in the summary and in "Next".
- `slack-update broken` gives, for broken `_csb` packages, the advice to run
  `slack-update upgrade` from a text console *(since Milestone 9a, where `upgrade`
  refuses, it says that they are not rebuilt there)*.

## Non-goals

- `build-cinnamon.sh`. The tool calls the SlackBuilds itself.
- Rebuilding the whole set. Only the packages that changed or are broken are
  built (D24).
- Rebuilding the packages that depend on a changed one. csb's own script does
  not either; the breakage check after the run finds what broke.
- Removing `_csb` packages that csb has dropped (fact 49: csb leaves them).
  `status` lists them.
- Moving a package back to csb, or to SBo. `xapp` and `libgnomekbd` stay
  `_SBo` and are upgraded by the step `sbo`; going back is the user's action.
- The csb binary packages at slackware.uk (built for 15.0), and the `extra/`
  directory of the repository.
- Testing on 15.0 or 16.0 in this milestone. The stable path is built and
  tested in `make check`.

## Anti-goals

The design has failed, even if it works, if any of these happens:

- A package is downgraded, or a package that is not installed with `_csb`
  (stock, `_SBo`, any other tag) is replaced by a csb build.
- A csb build runs from a terminal inside a graphical session.
- A csb build runs as root from a directory another user could have created
  or written to (the user's home, `/tmp/csb`).
- Something is built from a checkout whose head is not the head the run read
  from csb, or that the user did not see in the question.
- The state is `no-new-updates` while the csb query failed or a csb update is
  known.
- A failed csb build turns a completed slackpkg upgrade into a failed run, or
  hides the kernel and bootloader result.
- The user check runs anything as root, or writes outside the user's home.
- `make check` or `make check-root` reaches the network, runs a real csb
  SlackBuild, or installs a package.
- A machine with no `_csb` package sees any new line, question or failure.

## D24 - the four parts

### Whole set or one package at a time

**Chosen by the author: one package at a time.** Considered:

- *One package at a time (chosen).* The tool builds, in `BUILD_ORDER` order,
  only the installed `_csb` packages that csb changed or that are broken.
  Short runs, and the source of every package is kept.
- *The whole set.* Every `_csb` package rebuilt on every csb change: every
  package built against the same libraries, but hours of building for one
  changed package. Through `build-cinnamon.sh` it would also turn `xapp` and
  `libgnomekbd` back into `_csb` (above).

### Where the step runs

**Chosen by the author: a step of `slack-update upgrade`,** not a command of
its own. The run, its terminal, its journal and its summary are reused. A
run started from the tray always opens a terminal inside the desktop, so it
never builds csb; it leaves the csb updates pending and says how to run them.

### Checkout location

`/var/lib/slack-update/csb`, a git clone made and owned by root, world
readable, next to the state the tool already keeps in `/var/lib/slack-update`.
The build directories (`TMP`, `OUTPUT`) are under
`/var/lib/slack-update/csb-work/`, root-owned, mode 700. Nothing is built in
`/tmp` or in a home directory. *(designer's call, proposed to the author on
2026-11-28)*

git is a stock Slackware package (`d/git`), so this adds no dependency.

### Branch rule

| Installed release (`cycle_installed_release`) | csb branch |
| --- | --- |
| `current` | `master` |
| `15.0`, `16.0`, ... | the branch of that name |

When the branch does not exist upstream (`git ls-remote` lists no such
branch; today the case of 16.0), csb is `unsupported`: `status` and the
summary say "csb has no branch for Slackware 16.0", the state does not change
and no notification is sent. An unknown release is `unsupported` too.
*(designer's call)*

### Baseline on the first run

None is needed. The comparison is between each installed `_csb` package and
its SlackBuild in the checkout, never between commits (roadmap task "compare
package versions and build numbers, not commits"). So the first run, which
clones the checkout, already knows what to build. The commit of each step that
built something is recorded only to show the user what changed since then.

## The update check (as the user)

Like D21 for SBo, with one transport, git.

- **Which packages:** installed packages whose build field ends exactly in
  `_csb` (`cycle_pkg_split`).
- **Fetching:** the cache is `$XDG_CACHE_HOME/slack-update/csb/BRANCH/`
  (default `~/.cache/slack-update/csb/`), mode 700. `git ls-remote URL
  refs/heads/BRANCH` gives the remote head; when it differs from the cached
  one, the copy is brought to it with a depth-1 fetch. `BUILD_ORDER` and each
  `NAME/NAME.SlackBuild` are read from it. Same limits as the SBo query:
  `LC_ALL=C`, `timeout -k 10 120` per command, a deadline for the query, a
  damaged cache removed and fetched again. The result is kept with the head
  and the list of installed `_csb` packages and reused while neither changes.
  `watch`'s lock wait grows by the csb deadline and one kill delay (130
  seconds), from 1030 to 1160 seconds.
- **Comparison**, for each installed `_csb` package, with the defaults of
  `VERSION=${VERSION:-V}` and `BUILD=${BUILD:-N}` and the comparison of
  `sbo_compare` (version by `sort -V`, then build):
  - **update**: newer in csb;
  - **current**: equal;
  - **installed newer**: older in csb. Never an update; `status` lists it;
  - **not in csb**: not in `BUILD_ORDER` (a package csb dropped); `status`
    lists it;
  - **not compared**: a field not in the recognised form; `status` lists it.

  A name that is new in csb (defined under the step below; the check reads
  the world-readable `/var/lib/slack-update/csb-built` for the recorded
  commit) also counts as an update, when its SlackBuild gives a version and
  build in the recognised form; else it is listed as not compared, as the
  step does not build it. A name of `BUILD_ORDER` that is not of letters,
  digits and `. _ + -` is ignored by the check as by the step. *(fix after
  the final review, 2026-11-28: both sides use the same checks of
  `src/csb-common.sh`)*
- **Conflict** (roadmap task): a name of `BUILD_ORDER` installed with another
  tag, or with no tag, at a version different from csb's; and an installed
  `_csb` package that another source carries at a different version: stock
  Slackware (the mirror's package list, `/var/lib/slackpkg/pkglist`, which
  the tool already reads to tell stock packages apart; the `[0-9]+_csb`
  blacklist line hides that version from slackpkg) or the SBo repository of
  D21. A change of the package list also invalidates the cached result.
  *(D28, 2026-11-29: only stock lines of the list are read, and the key of the
  cached result begins with a format word)*
  *(designer's call after the builder check: the roadmap says "another
  source")* `status` lists each with both versions and both sources. It is not
  an update, changes no state and sends nothing. A name of `BUILD_ORDER`
  installed with another tag at the same version (`xapp` today) is listed as
  "installed from SBo" without the word conflict. *(designer's call)*
  `status` shows a conflict only when the other source has the newer version,
  or when the two cannot be compared (a build that is not a number); a package
  shown as a conflict is not also listed as installed from another source. The
  cached result keeps every conflict. *(settled by the author after real run
  27, 2026-11-28: on the test machine 13 of the 14 conflicts were against SBo,
  most of them with SBo behind csb, and `xapp` was named twice)*
- **Answer:** `absent` (no `_csb` package), `unsupported`, `none`,
  `available`, `failed`. It combines with the other sources by the rule of
  Milestones 5 and 6; a failed csb query while another source has updates
  goes into `partial` (`csb-failed`, `csb-timeout`).
- **Status file:** format stays 1. New keys `csb`, `csb_packages`,
  `csb_branch`, `csb_unsupported`, read as `absent`, `0` and empty from an
  older file. The tray's reader knows the new reasons. The notification
  summary names csb ("Slackware and csb updates available").

The check is not given broken packages: they are reported by `broken` and by
the run, as today.

## The step `csb` (as root, in the run)

It is the last step of the root phase, after `flatpak-system`: everything
else in the run is done before the step that can take long and replaces the
desktop. *(designer's call)* Same clean environment, `script`, descriptor 7
closed, logs in the run directory.

### Which packages are built

- **csb updates:** the installed `_csb` packages with an update, computed
  again from the synced checkout.
- **Broken packages:** the `_csb` packages with a `missing-lib` or
  `python-dir` finding in the breakage check before the run
  (`upgrade-broken-before` in the run directory). They are rebuilt at the
  same version. The root phase reads that file only for names; each name must
  be an installed `_csb` package, or it is ignored with a line in the journal.
- **New in csb:** a name that is in `BUILD_ORDER` of the synced checkout, was
  not in `BUILD_ORDER` of the commit recorded in
  `/var/lib/slack-update/csb-built`, and is not installed from any source. It
  is built and installed in its place in `BUILD_ORDER`, so that a csb update
  that brings a new dependency can complete. (Settled by the author,
  2026-11-28.) "Not in the recorded commit" keeps the step from installing a
  package the user left out or removed on purpose. *(designer's call)* With no
  recorded commit (the first run), a name of `BUILD_ORDER` is new when it is
  not installed from any source and no package of that name was ever
  removed or upgraded away (no file `NAME-*` in
  `/var/log/pkgtools/removed_packages` whose package name is exactly NAME):
  a package the user removed on purpose stays out. On the test machine this
  is `cinnamon-sounds`, added to csb on 2026-11-25. (Settled by the author,
  2026-11-28.)
- A package that is both an update and broken is listed once, as an update.

A `_csb` package broken by this run's own upgrade is found only by the
breakage check after the root phase (D23 order: the breakage check never runs
as root, and there is one root phase). The summary then says to run
`slack-update upgrade` again from a text console; that run's check before
finds it and the step `csb` rebuilds it. Running the breakage check as the
user inside the root phase was considered and rejected: it goes against D12
and D23. *(designer's call)*

Not built, and named in the question and the summary:

- a name of `BUILD_ORDER` installed with another tag (`xapp`, `libgnomekbd`
  from SBo today): "installed from SBo, not touched";
- a name of `BUILD_ORDER` that is not installed and is not new in csb: "not
  installed";
- an installed `_csb` package older in csb (installed newer), not in csb, or
  not compared.

The packages are built in the order of `BUILD_ORDER`.

### Steps

1. **Skip** when the run stopped (`RUN_STOP`), when the kernel result is
   `failed` or `declined`, when there is no installed `_csb` package, on a
   separate root (`CY_ROOT`) without a fake csb, and **when the run was
   started from a graphical session**: the front end passes that fact to the
   root phase (it already knows it for the pre-flight line `graphical`,
   `DISPLAY` or `WAYLAND_DISPLAY` set). The reason of the skip only says
   why ("the run was started from a graphical session; csb packages are built
   only from a text console"): the root phase does not know whether anything
   is pending. The front end adds to "Next" "csb updates are pending: run
   slack-update upgrade from a text console" when the update check after the
   run found csb updates or the run passed broken `_csb` packages to the root
   phase; the same holds for the skips of step 6. *(fix after the final
   review, 2026-11-28)*
   When the skip is known to have had no effect, the summary of the front end
   says `nothing` instead of `skipped`: `ST_CSB` is `none` in an update check
   not older than the end of the run, both breakage checks finished with no
   broken `_csb` package, and the step left no `csb-results`. `run-state` and
   the root phase's own summary keep `skipped`. *(2026-11-29: a run from the
   desktop said `skipped` each time, also with nothing to build)*
   The run lives in tmux and `slack-update attach` can join it from a
   terminal inside the desktop, so the session is checked a second time at
   step 6 (below). (Settled on the designer's advice, accepted by the author
   on 2026-11-28.)
2. **Branch** from the release table. No branch: `skipped`, `unsupported`.
3. **Sync** the checkout as root: clone it when missing, otherwise fetch the
   branch, `git reset --hard` to it and `git clean -dfx`, so that no file
   left by an earlier build (a partly downloaded source) remains. The step is
   `failed` and builds nothing unless the local head then equals the remote
   head read with `git ls-remote` in the same step.
4. **Build set**, as above. Empty: `nothing`, no question.
5. **Free space** in `/var/lib/slack-update`: below the limit, `skipped` with
   the free and needed space. The limit is set after the measurement below.
   It is checked once the build set is known not to be empty, so that a run
   with nothing to build is `nothing` whatever the free space. *(fix after
   the final review, 2026-11-28; the checkout itself is small)*
6. **Show and ask.** The branch and the short synced head ("csb master at
   0123abc"), so that a first run shows which commit it builds. A table:
   name, installed version-build, new version-build, why (csb update, or
   broken: the missing library). Then the
   lines of the packages not built, and the commits since the last recorded
   build (`git log --oneline OLD..NEW`, when the old commit is known and in
   the checkout). Input flushed, one question with no default that asks again
   until y or n. No is `declined`. Just before the question, the tmux clients
   attached to the run's session are listed (`tmux list-clients`); when any
   of them is not on a virtual console (`/dev/ttyN`), the step is `skipped`
   with the same text-console line as step 1, and nothing is asked. When
   tmux cannot list the clients, the step is skipped the same way, with its
   own reason: tmux's exit code and its log `csb-tmux.log` in the run
   directory. A
   pseudo-terminal counts as not a console, whether it is a terminal of the
   desktop or an ssh login: the tool cannot tell them apart. *(designer's
   call)* An empty list, nobody attached, skips the step too, with its own
   reason: whoever attached later could answer from a terminal of the
   desktop. *(controller's ruling after the review of the code, 2026-11-28)*
   Once the user has answered yes, the step goes on even if a
   graphical terminal attaches later.
7. **Build and install**, in order, each package:
   `TMP=… OUTPUT=… sh NAME.SlackBuild` in `/var/lib/slack-update/csb/NAME`,
   then `upgradepkg --install-new --reinstall` of the one package
   `OUTPUT/NAME-VERSION-*-BUILD_csb.t?z` it produced. The SlackBuild keeps
   the terminal under `script`. The network is used inside the SlackBuild
   (`wget`), as root; csb gives no checksums, so the source is trusted as
   downloaded over HTTPS. This is said in `README.md`.
8. **Judge** each package from the package database, as Milestone 6: `done`
   when `/var/log/packages` holds `NAME-VERSION-ARCH-BUILD_csb` written by
   this invocation; otherwise `failed`.
9. **Stop at the first failure.** There is no `REQUIRES`, so the tool cannot
   tell which later packages need the failed one; the rest are `skipped`
   with its name, as `build-cinnamon.sh` does. *(designer's call)*

After a step with at least one `done`, the head is recorded in
`/var/lib/slack-update/csb-built` (commit and time), followed by the names of
`BUILD_ORDER` at that head less the names that were new in csb and not
`done` in this step, so that a new package left out by a failure stays new
for the next run. *(controller's ruling after the review of the code,
2026-11-28)* The work directory of a
step where every package was `done` is removed; after a failure it is kept
until the next step `csb`, and the summary names it.

### Results

As for the step `sbo`: `done`, `nothing`, `declined`, `incomplete`,
`failed`, `skipped`, `cancelled`, with the same effect on the run. The
summary lists the step after `flatpak-system`, each package and its result,
and "Next" lines: a failed package with its log, a run from a text console
when the step was skipped for a graphical session and csb packages are
pending, a log-out and log-in when
a running Cinnamon was replaced.

### A desktop running on another console

A run from a text console while the user's Cinnamon session is still open on
another console replaces files under that session. The build is not killed
when the desktop fails, because the run is in its own tmux session. The
question of step 6 says that an open Cinnamon session should be closed first,
when one is found (`loginctl` or a `cinnamon` process of the user). It does
not refuse. *(designer's call)*

## `slack-update broken`

For a finding in a `_csb` package, the advice block of Milestone 7 adds one
line: "rebuild it with slack-update upgrade, from a text console". No
command is given, since the run is what builds it. `--tsv` and the exit code
do not change. *(Milestone 9a: another line where `upgrade` refuses)*

## Overrides for tests

`SLACK_UPDATE_CSB_URL` replaces the csb URL, under the rule of the other
`SLACK_UPDATE_` variables. The fixture repository is a local git repository
reached by `file://`, with fake SlackBuilds that write a package file and
record their arguments, so no test reaches the network or compiles anything.
The fixtures of the update check point csb and SBo at local repositories that
are not there and the cache at the fixture, so that a check after a run finds
no network either; and `tests/lib.sh` puts a guard first on `PATH` that
refuses a `git` or `rsync` call naming a remote and fails the test file for
it. *(fix after the final review, 2026-11-28: a test had reached GitHub and
written to the developer's cache)*

## Tests

`make check`:

- the branch table: `current`, a stable release with and without its branch,
  an unknown release;
- the comparison: newer version, newer build, equal, installed newer, not in
  csb, not compared; the conflict lines; `xapp` installed from SBo at the
  same version;
- the fetch path, cache reuse, damaged cache, timeout, malformed answer;
- the combined state, `partial` with the csb reasons, an old status file, the
  tray reader;
- the build set: updates, broken from `upgrade-broken-before`, both, a name
  in that file that is not a `_csb` package, the packages not built;
- every skip condition, the graphical-session skip and its "Next" line, the
  sync check, the stop at the first failure, every result;
- `broken` with a `_csb` finding;
- no `_csb` package: same output and exit codes as before.

`make check-root`: the separate-root run never runs a real SlackBuild and
never writes to the real `/var/lib/slack-update/csb`.

## Measured before the code

1. A depth-1 clone of csb `master`: size and time, as a user.
2. Space used by building the largest packages (`cinnamon`, `muffin`, `cjs`)
   in a work directory, to set the free-space limit.
3. That every SlackBuild honours `TMP` and `OUTPUT` from the environment and
   writes its package as `OUTPUT/NAME-VERSION-ARCH-BUILD_csb.txz`.
4. That a SlackBuild asks no question on the terminal.

## Exit criteria

From the roadmap: one upstream csb update and one breakage-driven rebuild
completed through the tool on the test machine, from a text console.

csb moves when Cinnamon or one of its parts is released. If none comes, the
author may make an update on purpose by installing an older build of a small
`_csb` package with a `BUILD` override, outside a run. The breakage may be
made as in Milestone 7 (a library's needed soname changed with `patchelf`).

## Documentation

- `ROADMAP.md`: D24 in the decision log, the task list revised, boxes and
  status.
- `README.md`: the check, the step, the text-console rule, the download
  without checksums, the limits.
- `docs/verified-facts.md`: the findings above, the measurements, each real
  run.
- The support matrix: Milestone 8 where it was tested.

## Left to the builder

- How the code is split, and what it shares with `src/sbo-common.sh`.
- The exact wording of messages, the table, status lines and "Next" entries.
- How the front end tells the root phase that the run was started from a
  graphical session.
- The deadline of the csb query and `watch`'s lock wait.
- The layout of the fixture repository and the fake SlackBuilds.
