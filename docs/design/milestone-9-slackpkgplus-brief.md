# Milestone 9: coexistence with slackpkg+

* **Author:** promano7
* **Date:** 2026-11-29

## Overview

The concept: on a system with slackpkg+ installed, slack-update gives correct
results, shows which slackpkg+ repositories have news, and runs nothing as root.
`slack-update upgrade` keeps refusing there, its SBo, Flatpak and csb steps
included, and explains that slackpkg+ is the reason and what still works. The
author does not use slackpkg+. The aim is that a user who has it can use both tools without one
disturbing the other. Publication follows this milestone.

The concept given to the reviewers also held a list of packages in conflict
between sources. On 2026-11-29, after the review, the author removed it. The
analysis below still discusses it, as the record of why; goals, decisions and
staging no longer hold it. The csb conflicts of Milestone 8 stay.

Seven reviewers read the concept, the code and the facts. The result:

- The refusal is right and cheap. It already exists; the explanation is missing.
- Two things are false today and can be shown from local code alone: `broken`
  treats every name in `pkglist` as stock and can report no breakage without
  opening a repository package, and a csb conflict can be labelled "stock" with
  the version of another source. Both rest on `pkglist` holding repository
  lines, which is read in the source of slackpkg+ and not measured.
- The update check cannot be designed from reading. Four questions decide it and
  only a measurement answers them: whether `check-updates` can turn into a full
  `update`, whether an unreachable mirror or repository is told apart from "no
  news", what the output looks like byte by byte, and how long it takes.
- The two visible features, repository news and conflicts, are the least
  certain parts. slackpkg+ reports that a repository changed, not that an
  installed package has an update, and no code finds conflicts outside csb.

The corrections that local code shows are right whatever the measurement says.
Repository news is kept as a part that can be dropped without delaying
publication. B2 concerns the program as it is today: before any public version,
`watch` must not be able to start a full update on a system with slackpkg+.

## Analysis

### How to read this section

**[L]** means checked in local code. `su` is `src/slack-update.in`, `cy` is
`src/cycle-common.sh`, `csb` is `src/csb-common.sh`, `root` is
`src/slack-update-root.in`; `slackpkg` is `/usr/sbin/slackpkg` and `core` is
`/usr/libexec/slackpkg/core-functions.sh`, both of slackpkg 16.0.1. **[U]**
means it depends on slackpkg+ behaviour read in its source and not yet measured.
Nothing was run. When reviewers gave different severities, the highest is used
and the difference is noted if it matters.

| Reviewer | Short name below | Status |
| --- | --- | --- |
| `egm-design` | design | completed |
| `egm-codebase-details` | code | completed |
| `egm-zoom-out` | scope | completed |
| `egm-comprehension` | reader | completed |
| `egm-implementation-readiness` | readiness | completed |
| `egm-structural` | structure | completed |
| `egm-inventive-catalyst` | inventive | completed |

None was retried.

### Corrections to the facts given to the reviewers

- The blacklist warning **is** computed on slackpkg+: `upgrade` runs the whole
  `cycle_preflight user` (cy:847-907). It is not shown because a block ends the
  command first (su:2471-2474). Notes and the other blocks are printed next to
  the refusal. [L] (code)
- `root_guard` does not read `pkglist` by name; it only tests that the file is
  not empty (root:299). `root_former_stock` does read it by name (root:281).
  [L] (code)
- `update_classify` is su:1362-1423; `cycle_variant` is cy:303-340. [L] (code)
- "Stock Slackware packages have no tag" (ROADMAP.md:78) is not true today: the
  stock list holds `emacs 31.1 x86_64 2_regular` and `slackpkg+ 1.8.4 noarch
  1alien`, both in `extra` (`pkglist` lines 95 and 100). `alien` is therefore
  not a mark of a third-party repository. [L] (structure, reader, readiness,
  inventive)

### Blockers

**B1. `broken` can report no breakage for packages it never opened.** (all seven)
[L] Every line of `pkglist` adds its field 2 to the stock names (su:140-142),
and a package with a stock name is skipped (su:228). [U] Repository lines are in
that file. Dropping lines by their first field is needed and is not enough: a
repository package that has the same name as a stock one (a multilib `glibc`, a
replaced `ffmpeg`) is still skipped.

**B2. A check run as a user may become `slackpkg update`.** (design, code,
structure, readiness, reader; scope as major) [U] slackpkg+ rewrites the command
when the stored `CHECKSUMS.md5.asc` has no "slackpkgplus repositories" line. [L]
slackpkg's test for root is in `system_checkup` (core:341-352), called at
slackpkg:297, before the plug-ins are read (slackpkg:310-314), so a command
rewritten by a plug-in is not tested again. [L] The `update` branch downloads
and imports the GPG key when the user's keyring lacks it (slackpkg:352-353,
core:613-618), which is the normal case for a user (fact 8c), so it can write to
the user's `~/.gnupg`. `watch` would do this without being asked.

**B3. "No new updates" may be false.** (design, structure, readiness, scope,
reader, inventive) [U] A repository that does not answer is recorded as
"invalid" and not counted, and the table is printed only after the "updates"
answer. If the Slackware mirror takes the same path, a network failure would
print the stock "No updated packages" sentence with exit 0. [L] Stock slackpkg
stops instead (core:1103-1108), and `update_classify` relies on that. This would
break the rule that a result not positively recognised is a failure. Making the
match more tolerant before this is measured would turn an honest failure into a
wrong clean answer.

**B4. A change in a repository would be announced as Slackware news.** (code and
reader as blocker, the other five as major or in a question) [L] Exit 100 with
the sentence sets `CK_SLACKPKG_AVAILABLE=1` (su:1605-1607); `status` then says
"There are new ChangeLog entries" (su:1261) and the notification names Slackware
(su:1681-1682).

**B5. "Correct results" and "conflict" are not defined.** (reader, readiness;
structure as major) Without a table of situations and texts, "correct results"
cannot be an exit criterion. [L] Today a conflict is found only from csb:
`csb_query` returns `absent` when no `_csb` package is installed (csb:558-562),
and only `_csb` packages and the names of `BUILD_ORDER` are compared
(csb:363-411).

**B6. The plan puts corrections of published milestones last.** (scope as
blocker; structure, readiness, code as major; reader as nit) [L] Milestones are
published in order (ROADMAP.md:59) and the first version contains Milestones 1
to 3 (ROADMAP.md:616-617). The `broken` and `check` corrections belong to
Milestones 1 and 2. As "Milestone 9" they would be published last.

### Major

**M1. Scanning more packages can make `broken` stop.** (scope, design, readiness,
inventive) [L] One unreadable file (su:200) or any `ldd` failure other than "not
a dynamic executable" (su:276-279) ends the whole check with exit 2. [U] Large
binary packages and 32-bit libraries may hit this. A `broken` that always exits
2 is honest and of no use.

**M2. `upgrade_pending` can stay set for ever.** (design, code, structure) [L] It
is written at root:1072 and cleared only at root:1135, by the root phase.
`update_pending_apply` turns "no new updates" into "updates available" while it
is set (su:1440-1447). If slackpkg+ is installed after a cancelled run,
`upgrade` refuses and the answer never clears. This was not in the facts.

**M3. The tool sends users into its own refusal.** (reader, design, code,
structure, inventive) [L] `broken` says "run slack-update upgrade from a text
console" for broken csb packages, with no test of the variant (su:585). The
tray's "Update" opens a terminal that shows the refusal. `status` goes on
counting SBo, Flatpak and csb updates that the tool will not install there.

**M4. News from a busy repository can silence Slackware news.** (design, code)
[L] No notification is sent while `notified` is already `updates-available`
(su:1677). If repository news sets that state, a later Slackware update sends
nothing.

**M5. Present is not the same as active.** (design, code, structure, reader,
readiness) [L] slackpkg reads a plug-in only when it is executable
(slackpkg:311); `cycle_variant` tests only that it exists (cy:305). That is the
safe side for the gate. It is the wrong test for choosing how to read the check.
[U] With `SLACKPKGPLUS=off` the "slackpkgplus repositories" line is missing too,
so "just installed" (dangerous) and "off" (harmless) look the same on disk. [L]
The check passes the user's environment (su:1381), so an exported variable can
change the answer.

**M6. The filter must look at the data, not at the variant.** (code, structure,
readiness, scope, inventive) [L] `pkglist` is rewritten only by `update`, so
repository lines remain after slackpkg+ is turned off or removed, while
`cycle_variant` already says `plain`. An unknown first field must count as not
stock. All 2072 local lines begin with `slackware64`, `extra`, `pasture`,
`patches` or `testing`, so an allow-list changes nothing on this machine.

**M7. The csb conflict can name the wrong source.** (code, design, inventive,
structure, reader, scope) [L] `csb_stock_version` takes the first line with the
name (csb:197) and returns the whole build field. A build that is not a number,
such as `1alien`, is always shown as a conflict (csb:425). [L] The cache key has
no version of the code (csb:509-527), so a correction would not be seen until
another part of the key changes (code, structure, inventive).

**M8. Conflicts between sources have no base to build on, and may be noise.**
(design, scope, code, reader, structure) A slackpkg+ user often replaces stock
packages on purpose (multilib, restricted builds) through `PKGS_PRIORITY`, in a
shell file that the tool must not source. While the tool installs nothing there,
the warning protects nothing it does.

**M9. The check holds slackpkg's lock longer.** (design; inventive and code for
the time) [L] While it runs, any other slackpkg exits 0 and does nothing
(core:232-243, facts 4 and 10). On plain it takes under a second (fact 59). Here
it can last as long as the 120 s limit, and wget has no timeout set
(`slackpkg.conf` line 84). These users must run slackpkg by hand, so they meet
the lock.

**M10. A new `reason` touches two parsers.** (reader, code, structure, readiness,
design) [L] An unknown reason makes `status` damaged (su:888-902) and the tray
show "unknown" (`src/tray/state.c:207-217`). New keys are ignored by both.

**M11. One measuring session does not earn a "tested" row.** (scope, design,
structure, readiness) [L] ROADMAP.md:111-112 wants the exit criteria met for
each configuration, and ROADMAP.md:638-640 ties "matches no row" to the refusal.
A slackpkg+ row would match and still refuse. slackpkg+ 1.8.3 and 1.8.4 fixed
faults found by new slackpkg versions, so drift is likely.

**M12. The failed check leaves little to look at.** (code) [L] `check.log` keeps
only the first non-blank line, 200 characters (su:1393-1395). With the prefix on
that line it would not say which repository failed.

**M13. The output bytes are not known, and the fake cannot replay them.**
(readiness; code for the option) [L] The spinner calls `tput` (core:48-80), so
the bytes depend on `TERM`. `mirror-unreachable` needs an output that is blank
(su:1415-1417); a prefix makes it `unrecognised`. `tests/fake-slackpkg.sh`
prints all of stdout and then all of stderr, so captured output has to be
replayed merged.

### Minor

- `updated-repos.txt` is in the user's home and outlives the check; it may be
  old. (design, readiness, code; inventive would use it, see below)
- Names taken from output must match a strict pattern before they are printed or
  stored. (design, readiness, inventive)
- On slackpkg+ the refusal is printed beside blocks that fixing would not help,
  such as "run slackpkg new-config". (reader; structure wants all mismatches
  kept)
- `broken` prints `sbopkg -i` as root on any configuration (su:564), close to
  the rule of 2026-11-11. This already applies to every untested configuration.
  (code, inventive)
- A binary `_SBo` or `_csb` package of a repository is taken as built from
  source. [U] (code)
- `cycle-common.sh` and `csb-common.sh` are part of the root program, so a change
  there costs one `sudo make check-root`; two tests assert the text "variant is
  slackpkg+". (structure)
- Texts to change: README.md:15, 396, 1151 and 1186; ROADMAP.md:54-55, 78-81, 98,
  616 and 656; the D19 entry (ROADMAP.md:711) and
  `milestone-3-slackpkg-cycle.md:285-289`; `verified-facts.md:376`. (structure,
  reader, inventive)
- [L] Not specific to slackpkg+: with no `pkglist`, stock slackpkg itself calls
  `updatefilelists` for any command but `update`, `new-config` and `help`,
  before its test for root (core:258-271). (found while checking B2)

### Contradictions in the concept, and the suggested transforms

| Contradiction | Suggested transform | Rejected transform |
| --- | --- | --- |
| The check must run the plug-in, because the stored `.asc` is merged [U]; it must not run it when the marker line is missing, because it becomes `update` [U] | Let the marker choose. Present: normal call. Missing: call with `SLACKPKGPLUS=off`, and say "repositories: not known until the next `slackpkg update`". If the override does not hold when measured: no call, one named reason | `SLACKPKGPLUS=off` always: the merged `.asc` would differ from the mirror's and give "updates" for ever. Sourcing the configuration |
| Strict match of a line versus the "Searching..." prefix | Pass the stock option `-spinning=off` (slackpkg:205, read before the plug-ins at 310) only on slackpkg+, and keep the whole-line match. [U] whether slackpkg+ keeps the value | Matching part of a line. The environment variable: `slackpkg.conf` is sourced later (slackpkg:73) and sets it again |
| Name the repositories versus an output that is not a stable interface | Read the table of this call's captured output, accept it only when every row is recognised, otherwise say "which repositories: not known", never "none" | Own download of the repositories; reading the configuration |
| Check every package versus know which ones are stock | Two rules: lines count as stock by an allow-list of first fields; a package is stock when its name **and** tag occur on a stock line | Any tag means third-party (false for `emacs`); the first field alone (names repeat) |
| Show conflicts versus not knowing `PKGS_PRIORITY` | Do not model priority. Compute the list in `status`, live, from `pkglist` and the package database; word it as "also in REPO at VERSION"; no state, no count, no notification | Extending `csb_conflict_shown` to repositories as it is: it shows every build that is not a number |
| Explain what still works versus never print a command for a refused step | No real contradiction: name the tool's own unprivileged commands and print none for the refused steps | - |
| Show news versus keep the state honest | Only the Slackware row decides the state and the notification; repository names are lines in `status` | One state for both, with shared words |

On the stock rule, reviewers proposed three forms: exact full name found in a
repository line and not in a stock one (design, code, readiness); tag found on a
repository line (inventive); name and tag on a stock line (structure, reader).
The third is suggested: it also works for a package older than the current list,
it needs no repository line to exist, and when it is wrong it checks more and not
less. It can only newly list, on a plain system, locally rebuilt packages with a
stock name; compare `broken` before and after on the test machine.

### Secondary trade-offs

- Marker test: depends on a text that slackpkg+ may change. With the plug-in
  off but the marker still present, the answer is "updates available" until the
  next `slackpkg update`, which is visible and heals by itself.
- `-spinning=off`: two forms of the call, one for plain and one for slackpkg+.
- Table reader: the first change in slackpkg+'s text gives `unrecognised`, and
  after 24 hours a "check failing" notification for exactly these users.
- Stock rule: changes D25 and the terms in ROADMAP.md and README.md, and all new
  findings appear once as new in the baseline.
- More packages scanned: longer check, and the risk of M1.
- Ignoring `upgrade_pending` on slackpkg+: a really unfinished upgrade is not
  shown there; `status` says so.
- Conflict list: misses a package whose origin cannot be told, and shows
  deliberate choices.
- The check creates `~/.slackpkg` [U]; the README says so.

### Contradictions between reviewers

| Question | Positions | Suggested |
| --- | --- | --- |
| Conflicts | cut (design, scope, code); cut unless cheap (reader, structure); later, if the measured list is clean (readiness); keep, reduced (inventive) | Keep as the last part, dropped if step 3 of the measurement is not clean. The author removed it (2026-11-29) |
| Does repository news change the state or notify | no (design, reader, code by default); yes with its own words (readiness, inventive, structure); one neutral sentence without names (scope) | No state, no notification |
| Marker missing | do not call slackpkg (design, code, structure, readiness, reader); call with the plug-in off (inventive) | Measure; no call if it fails |
| A repository does not answer | failed if it can be told apart (structure, readiness); partial, with Slackware deciding (design); reported failure, or words that claim less (scope, inventive, reader) | Slackware decides; the repository is listed "not reached" when it can be told |
| Where names come from | table of the output (design, code, readiness); `updated-repos.txt` only when rewritten during the call (inventive); no names (scope) | The table |
| Filter the root readers of `pkglist` | yes (readiness); leave them (structure, scope, inventive) | Leave them: today a repository name only makes `root_former_stock` refuse more, so a filter could let more removals through |
| Place and name | corrections, no number (scope); a milestone shipped with the first version (structure, readiness) | See decision 1 |

### Ideal Final Result

slackpkg+ supplies the news, and slackpkg's own two files (`pkglist` and
`CHECKSUMS.md5.asc`) supply the sources and whether the check is safe to run.
slack-update adds one marker test, one option, one stock rule, one `status`
block and one refusal text. It does not read `slackpkgplus.conf`, download from a
repository, keep a new cache or model priorities. A plain system keeps the
measured call and, with no foreign line in `pkglist`, the same `broken` output
except for what the stock rule changes on purpose.

### The three strongest objections

1. **The channel cannot answer the question asked.** (design, structure,
   inventive) slackpkg+ says that a repository file changed, not that an
   installed package has an update, and it may call an unreachable source up to
   date. "Correct results" rest on undocumented details of a script that changes
   often, read in source and measured once.
2. **It is built for users who do not exist yet, with the one command that makes
   the tool an update helper refused.** (scope, readiness) What they are owed is
   that the tool does not mislead them. News and conflicts duplicate what
   slackpkg+ already does and delay the publication that would show whether
   anyone wants them.
3. **A conflict list would guess.** (code, reader, design) No code finds it
   outside csb, priorities are in a file that must not be sourced, and a wrong
   warning is worse than none.

## Reread of slackpkg+ 1.8.4 (2026-11-29)

Read in the package of the mirror, not run (fact 175). What the analysis took
from 1.8.0 changes in these points; the measurement still has to confirm each.

| Point | 1.8.4 |
| --- | --- |
| B2, `check-updates` becomes `update` | Still there, and it is the state just after the installation. Its output has no line that the check accepts, so the answer is a failed check and never "no new updates"; the harm is the downloads, the writing in `~/.gnupg` and `~/.slackpkg`, and the time, on each check. |
| B3, "No new updates" may be false | No for the mirror: when it does not answer, "PGP" is not found, and the exit is 2 with a FATAL text (a captive portal page is the same, unless it holds the word PGP). "Exit 0 and the sentence" means that the Slackware part of the stored and new `.asc` is equal. |
| A repository that does not answer | The reverse of what was thought: it is not left out, it is listed as AVAILABLE UPDATES with exit 100, because its stored checksum differs from "invalid". Not told apart from news in the output. A host that never answers takes up to four names, two tries of 20 seconds each with the sample configuration (160 s), more than the limit of 120 s. |
| B4 | Wider: an unreachable repository alone makes the check say that there are Slackware updates. |
| M13, the prefix and `-spinning=off` | Not needed: `SPINNING` is set to off at the start of the plug-in, so there is no prefix and no `tput`. |
| Marker missing and `SLACKPKGPLUS=off` | The environment overrides the configuration and the whole plug-in is left out, so it is the stock check against a stored `.asc` that was never merged: right answer. With the marker present it says updates for ever. |
| First fields of `pkglist` | `SLACKPKGPLUS_NAME`, and `SBO_KEY` lines that `update` appends when `SBO[]` is set. The plug-in's own list of Slackware directories is the allow-list of D28. |
| Exit codes | 100 for updates (its README says 50); 1 when `error.log` has something, for example a multilib repository of another release, whatever the answer; 2 for a FATAL. |
| As root only | Each command removes the cached packages with no `.asc` (unless `PURGECACHE` is set). Never reached by the tool, which refuses. |

Effect on the decisions: decision 9 (D30) can no longer be "listed as not
reached". Recommended: a repository row says "changed or not reached since the
last `slackpkg update`", and the Slackware row alone decides. Decision 10 (D31):
`SLACKPKGPLUS=off` when the marker is missing is right by reading. Step 4 of the
measurement only has to show that the bytes are the same with and without
`TERM`; step 6 stays, with the repository cases first.

## Measurement of slackpkg+ 1.8.4 (2026-11-29)

Done in the order of the steps below (facts 176 to 182). The reread holds in
every point. New or decided by it:

- **D31:** the marker missing and `SLACKPKGPLUS=off` is right, and it is the only
  safe call; the other is harmful, as it changes the user's GPG keyring. With
  the marker present, `off` is always false, so the marker decides the call.
- **D30:** an unreachable repository cannot be told from a changed one (404 and
  refused give the same bytes as news); once `invalid` is stored and it stays
  down, it shows as up to date. Recommended: "changed or not reached since the
  last `slackpkg update`", the Slackware row alone decides the state.
- **B3 and failing closed:** "exit 0 and the sentence" may be trusted for
  Slackware. Exit 2 is always a failure of the mirror or a FATAL.
- **D29:** the table is readable: `slackware` and each repository, two words of
  status. It may be read for the repositories' lines.
- **M1:** not seen here, with one large and one 32-bit package on a machine with
  the 32-bit loader.
- **M9:** a repository that never answers holds slackpkg's lock for 120 s.
- **M12:** the line kept in `check.log` for a FATAL is the row of equal signs.
- **M6:** after a removal, `check` is false until one `update`. The case "removed
  with an old list" of the state table must say so: the stored `.asc` holds the
  marker and `cycle_variant` already says `plain`.
- `update` exits 1 when a repository is skipped; nothing in the tool runs it.

## Goals vs. Non-Goals

### In-Scope Goals

1. A stock rule that uses name and tag, with an allow-list of first fields, used
   by `broken` and by the csb conflict; a format word in the csb cache key.
2. `upgrade_pending` ignored when the variant is not `plain`, and said.
3. The refusal names slackpkg+ ("installed", not "in use"), says that the SBo,
   Flatpak and csb steps are refused too, and lists `check`, `status`, `watch`,
   `broken` and the tray as working. No root command is printed.
4. The csb advice of `broken` does not point to `upgrade` on slackpkg+.
5. The check does not start an `update`, and accepts only output that was
   measured. Everything else is `check-failed`.
6. Repository news as lines in `status`: "changed since the last `slackpkg
   update`", with the names, the not reached ones, or "not known". Never worded
   as updates for the user.
7. A README section on slackpkg+: what works, what is refused and why, what is
   not checked, that uninstalling and not turning off lifts the refusal, the
   definitions, and the version and date of the measurement.
8. Fixtures from captured output, in `make check`; a new slackpkg+ case in
   `make check-root` if the shared files change.

### Out-of-Scope Non-Goals

- Conflicts between slackpkg+ repositories and other sources.
- Running any slackpkg+ command as root, or installing, removing or rebuilding a
  repository package.
- Running only the Flatpak, SBo or csb steps on slackpkg+.
- Reading, sourcing or changing `slackpkgplus.conf`; judging priorities, trust
  or signatures.
- Per-package repository updates.
- Rebuild advice for repository packages.
- Any change to the root readers of `pkglist`, to exit codes, or to
  `broken --tsv`.
- Slackware 16.0, older slackpkg+ versions, and other plug-ins.
- A new tray state.

## Alternatives Weighed

- **A list of conflicts with the slackpkg+ repositories.** Rejected by the author
  on 2026-11-29: the idea came from an integration that installs packages. Here
  nothing is installed, so the warning protects nothing the tool does, and it
  could be wrong: no code finds conflicts outside csb, and users replace stock
  packages on purpose through priorities the tool must not read.
- **Full integration of the root cycle.** Rejected by the author: slackpkg+ lets
  an unsigned repository through, aborts the whole update on one bad signature,
  makes `clean-system` list the packages of an unreachable repository, cannot be
  tested in a separate root, and a broken binary package cannot be rebuilt by the
  tool. [U] for the slackpkg+ behaviour (source).
- **Corrections only.** Goals 1 to 5, neutral words ("Slackware or a slackpkg+
  repository has changed"), no names and no conflicts. Preferred by scope and
  close to the minimum of design, code and structure. The fallback if the
  measured table is not usable.
- **"Not checked" on slackpkg+.** slackpkg is not called; the state says
  "Slackware: not checked (slackpkg+)", as SBo does when unsupported, and the
  SBo, Flatpak and csb checks go on. Smallest and safest; loses Slackware news.
  The fallback if B3 cannot be solved. "No new updates" must not be claimed.
- **Texts and filter only, check left as `check-failed`** with the reason "output
  of slackpkg+ not recognised". `watch` hides SBo, Flatpak
  and csb news and notifies a failing check after 24 hours.
- **A Slackware-only answer from stock data**: compare the mirror's `.asc`
  without slackpkg (design, readiness). No lock and no plug-in; but the stored
  copy is merged, and it changes D7. Not now.
- **`SLACKPKGPLUS=off slackpkg check-updates` always.** Expected to report
  updates for ever. One command settles it; kept only for the missing marker.
- **Publish first, with slackpkg+ listed as untested** and only the `broken` fix,
  and build the rest when a user asks (scope, design).
- **Offline per-package updates computed from `pkglist`.** Rejected: it repeats
  slackpkg+'s priority rules.
- **A private `HOME` for a fresh `~/.slackpkg`.** Rejected: it drops the user's
  wget configuration.

## Key Decisions & Staging for Next Steps

### Decisions

| # | Decision | Status |
| --- | --- | --- |
| 1 | The milestone is coexistence, and Publication follows it | Settled by the author |
| 2 | Nothing runs as root on slackpkg+; `upgrade` refuses, SBo, Flatpak and csb steps included, and says why and what works | Settled by the author |
| 3 | No full integration of the root cycle for now | Settled by the author |
| 4 | `status` shows which repositories have news | Settled by the author in principle; the form is in 8 to 10 |
| 5 | slackpkg+ is measured once on the test machine after a VirtualBox snapshot, with the author typing the root password | Settled by the author (2026-11-29): yes, after the reread without root and after confirming the snapshot and the bundle |
| 6 | Number and place of the corrections | Open. Recommended: they ship with the first public version as corrections of Milestones 1 and 2, or Milestone 9 is made an exception to the order; change ROADMAP.md:59, 616 and the status paragraph |
| 7 | Stock rule | Open. Recommended: name and tag on a stock line, everywhere; a new decision amends D25 and D19 and ROADMAP.md:76-81 |
| 8 | Does repository news change the state, the icon or notify | Open. Recommended: no; a `status` line only, in a new optional key; only the Slackware row decides |
| 9 | A repository that does not answer | Open. Recommended: listed as not reached when it can be told; Slackware not positively recognised is `check-failed`; if it cannot be told, the words claim only what answered |
| 10 | Marker missing | Open. Recommended: call with `SLACKPKGPLUS=off` if step 2 of the measurement proves it safe; otherwise do not call and give one reason |
| 11 | Conflicts with the slackpkg+ repositories | Settled by the author (2026-11-29): not part of the milestone |
| 12 | Version and drift | Open. Recommended: only the measured version is claimed, with its date; anything else is `unrecognised`; no tested row, or one that says "unprivileged checks only" |
| 13 | New reason | Open. Recommended: at most one (`plus-update-needed`), changed together in `su` and `src/tray/state.c`; otherwise new keys only |
| 14 | `sbopkg -i` advice on slackpkg+ | Open. Recommended: keep it and record the decision |
| 15 | A battery like that of SBo | Open. Recommended: fixtures for every captured output and mutations of them; no five-run criterion, as no step runs as root |

### Measurement (one session, in this order)

Each step settles a decision and its output is kept as a fixture. Before it,
without root: unpack slackpkg+ 1.8.4 and read again what was read only in 1.8.0.

1. Bundle the repository out, take the snapshot, save `check`, `status` and
   `broken` output and copies of `/var/lib/slackpkg` and `/etc/slackpkg`. Use a
   local HTTP repository for controllable news, missing signature and outage.
2. Install slackpkg+ and do not update. As a throwaway user: `check-updates`
   with raw merged bytes, exit code, time, locks, files changed; then the same
   with `SLACKPKGPLUS=off`. (decision 10, B2)
3. Set two repositories and `SBO[]`, run `slackpkg update`; keep `pkglist`: first
   fields, all fields, order of lines, name and tag of stock lines. (7)
4. No news, as a user: `TERM` set and unset, `-spinning=off` and without. (M13)
5. News: repository only, Slackware only, both. (8, B4)
6. One repository unreachable; the Slackware mirror unreachable; both; a captive
   portal page; a host that never answers, against the 120 s limit, and the lock
   afterwards. (9, B3, M9)
7. `CACHEUPDATE=on` as a user.
8. `SLACKPKGPLUS=off` in the configuration, before and after an `update`. (10)
9. `slackpkg update` with the local repository down: which lines leave `pkglist`.
10. Install one large binary package, one with a stock name and, if the reading
    shows need, a 32-bit one; run `broken`; break a library. (7, M1)
11. Run `upgrade`: text, no password prompt, no tmux, no file changed. (2)
12. Remove slackpkg+ without an update: `pkglist`, variant, `check`; then one
    `slackpkg update`: are the lines gone. (M6)
13. Copy the captures out, restore the snapshot, confirm the saved output.

### Failing closed

On slackpkg+ the reader accepts only: exit 0 and exactly the "no updates"
sentence, or exit 100, the sentence and a table whose rows are all recognised,
with one `slackware` row and at least one AVAILABLE. An unknown word, a missing
or repeated row, exit 1 or 2, or a timeout gives `unrecognised` or `timeout`,
with no partial result. Whether "exit 0 and the sentence" may be trusted at all
waits for step 6.

### Staging

- **9a, before the measurement:** stock rule, csb label and cache key,
  `upgrade_pending`, refusal text, csb advice, README. Right whatever is
  measured. First candidate to ship.
- **9b, after steps 2 to 10:** marker test, check reader, reasons, texts, the key
  for repository names, and the scan limits of M1.

Each stage can stop before the next. If 9b cannot be trusted, use "not checked"
and ship. Write the design of the milestone after the measurement, with the
state table: plug-in absent, removed with an old list, off, on and never
updated, fresh, Slackware news, repository news, both, repository not reached,
mirror not reached, output not recognised.

### Exit criteria (proposed)

- Each captured output is a fixture with its expected state, exit code and text,
  and changed copies of it give `unrecognised`.
- Plain-variant tests pass unchanged, except for the stock rule's own tests.
- On the test machine: a broken repository package was named by `broken`; a
  repository change was reported with no mention of the ChangeLog; a check as a
  user changed no file except in its own directories and those measured.
- `upgrade` refused, with the text, in the front end and in the root phase.
- The refusal and the README state the version and the date.
