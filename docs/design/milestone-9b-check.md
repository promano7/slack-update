# Milestone 9b: the update check with slackpkg+

* **Author:** promano7
* **Date:** 2026-11-29

This is the design of stage 9b of Milestone 9. It records decisions D29 to D32.
The brief is
[milestone-9-slackpkgplus-brief.md](milestone-9-slackpkgplus-brief.md); stage 9a
is in [milestone-9a-stock-rule.md](milestone-9a-stock-rule.md). It is written
from the measurement of slackpkg+ 1.8.4 with slackpkg 16.0.1 (facts 176 to 182),
and from the reread of its source (fact 175). What was read and not measured is
marked **[read]**.

## Intent

A user who has slackpkg+ can use slack-update next to it. `check` and `watch`
never start a `slackpkg update`, never announce Slackware news that is not there,
and say which repositories may have news. The author does not use slackpkg+; what
such a user is owed is that the tool does not mislead.

## Goals

- `check` and `watch` do not make slackpkg download or import anything, or write
  outside the user's own directories, whatever state slackpkg+ is in.
- The Slackware answer is right, or the check fails. An answer that was not
  measured is a failure.
- `status` names the repositories that changed or were not reached.
- A plain system gets the same call and the same answers as before, except when
  its package list is missing or empty.

## Non-goals

- Any command as root on a system with slackpkg+, and any change to `upgrade`.
- Conflicts with the repositories, per-package repository updates, reading or
  changing `slackpkgplus.conf`.
- Telling a repository that changed from one that did not answer. slackpkg+ gives
  the same bytes for both (fact 179).
- A longer time limit. A repository that never answers holds slackpkg's lock for
  the 120 seconds of the limit (fact 179); a longer limit would hold it longer.
- Any change to `broken`. The scan did not stop in the measurement (fact 182); a
  system without the 32-bit loader is still not measured.
- slackpkg+ versions other than 1.8.4, and other plug-ins.

## Anti-goals

- News of a repository shown as news of Slackware.
- "No new updates" from output that is only partly understood.
- A check that changes the user's GPG keyring.

## Decisions

| # | Decision |
| --- | --- |
| D29 | News of a repository is a line of `status`. It does not change the state, the exit code, the icon or the notifications. |
| D30 | Only the `slackware` row decides the state. A repository with the status AVAILABLE UPDATES is shown as "changed or not reached since the last `slackpkg update`". A mirror that fails is `check-failed` with the existing reason `mirror-unreachable`. |
| D31 | The marker line of the stored `CHECKSUMS.md5.asc` decides the call. Without it, slackpkg+ is left out of the call with `SLACKPKGPLUS=off`. With it, the call is made without that variable. When the marker is not understood, or there is no package list, slackpkg is not called. |
| D32 | The corrections of `broken` and `check` ship with the first public version, as corrections of Milestones 1 and 2. The support matrix gets no row for slackpkg+, because a row is what allows commands as root. The README says what was measured, with which version and when. |

## Approaches

- **The marker decides the call, and the table of that call's own output gives
  the names.** Chosen by the author. It needs no file of slackpkg+ but the stored
  checksum file, and both halves were measured.
- **Names from `~/.slackpkg/updated-repos.txt`.** Simpler to read, but the file
  outlives the check, so it can be old.
- **"Slackware: not checked" where slackpkg+ is installed.** The smallest, but it
  gives up an answer that the measurement showed to be right.

## Before the call

`update_classify` (`src/slack-update.in`) finds four things after the existing
test that slackpkg can be run, and before it calls it. All paths are those of
`cycle_config`, so the tests can replace them.

1. **Active:** `CY_FUNCTIONS_D/slackpkgplus.sh` is executable, which is the test
   slackpkg makes before it reads it (`slackpkg:310-314`). The gate of `upgrade`
   keeps its own test, that the file exists: it is the safe side there.
2. **The directory of the lists.** `WORKDIR`, read with `cycle_conf_get`, must be
   `/var/lib/slackpkg`. When it is another one, is not set or cannot be read:
   - active: slackpkg is not called; reason `update-needed`, detail
     `other-directory`. The marker of another directory would decide the call;
   - not active: points 3 and 4 are skipped and the check goes on as before this
     stage. A plain system with its own `WORKDIR` keeps its answer, and the case
     of the old list is not recognised there.
3. **The package list.** `CY_STOCK_LIST` must be a regular file that is not empty.
   Otherwise slackpkg is not called, active or not; reason `update-needed`, detail
   `no-list`. A missing list makes slackpkg run its `updatefilelists` for any
   command, `check-updates` included, before its test for root, and then answer 100
   (`core-functions.sh:258-271`) **[read]**; this does not need slackpkg+. An empty
   one is what the installation of slackpkg+ leaves on a system that was never
   updated (its `doinst.sh`) **[read]**; stock slackpkg would then answer 100 from
   a checksum file that is not there.
4. **The marker** in `CY_SLACKPKG_LIB/CHECKSUMS.md5.asc`:
   - `present`: a line is exactly `slackpkgplus repositories`;
   - `none`: the file is not empty, and no line of it contains `slackpkgplus` in
     any case;
   - `unknown`: anything else: a file that is missing, empty or cannot be read, or
     the word in another form.

   slackpkg+ 1.8.4 looks for the same words anywhere in a line **[read]**, so
   `present` and `none` agree with it. `unknown` and active: slackpkg is not
   called; reason `update-needed`, detail `unknown-marker`. `unknown` and not
   active: when the word is in the file, the same; when the file is missing, empty
   or cannot be read, the check goes on as before this stage.

### The call

| Active | Marker | Environment of the call |
| --- | --- | --- |
| no | not `unknown`, or not looked at | as before |
| yes | `none` | `SLACKPKGPLUS=off` |
| yes | `present` | `SLACKPKGPLUS` removed, whatever the user exported |

Nothing else of the call changes: the same options, limit, locale, standard input
and merged output. `SLACKPKGPLUS=off` with the marker missing was measured: exit 0,
the right answer, 1.2 s, and nothing changed (fact 177).

A `slackpkg update` that ends between the reading of the marker and the call can
make the marker wrong. The window is milliseconds, slackpkg's lock cannot be taken
from outside, and the next check is right. It is accepted.

## Reading the answer

The existing order stays: a timeout first, then the two answers, then the known
errors, then `unrecognised`. On a system that is not active and has no marker the
two answers are read as before. "The sentence" is the whole line that is matched
today.

| Active | Marker | Exit, output | Result | `plus` |
| --- | --- | --- | --- | --- |
| no | `none`, or the check goes on as before | as before | as before | `absent` |
| yes | `none` | 0 and the sentence | `no-new-updates` | `unknown` |
| yes | `none` | 100, the sentence, no table | `updates-available` | `unknown` |
| yes | `none` | 100, the sentence and a table header | `unrecognised` | `absent` |
| yes | `present` | 0 and the sentence | `no-new-updates` | `none` |
| yes | `present` | 100, the sentence, a good table, `slackware` AVAILABLE UPDATES | `updates-available` | `changed` or `none` |
| yes | `present` | 100, the sentence, a good table, `slackware` Up to date | `no-new-updates` | `changed` |
| yes | `present` | 100, the sentence, a table header and not a good table | `unrecognised` | `absent` |
| yes | `present` | 100, the sentence, no table header | `update-needed`, detail `old-list` | `absent` |
| no | `present` | 100, the sentence, no table header | `update-needed`, detail `old-list` | `absent` |
| no | `present` | 100 and a table header, or 0 and the sentence | `unrecognised` | `absent` |
| any | any | 2, and a line that contains `Official Slackware Repository FAILS the CHECKSUMS.md5.asc download` | `mirror-unreachable` | `absent` |
| any | any | anything else | the existing reasons | `absent` |

`old-list` is two situations that look the same: slackpkg+ was removed, or turned
off, and no `slackpkg update` has run since. The stored file holds the repository
lines, so slackpkg always finds a difference (facts 181 and 182). The answer says
nothing about Slackware, so it is a failed check and not "updates available". After
a removal, `slack-update upgrade` runs and its `slackpkg update` clears it.

No table means that nothing but blank lines follows the sentence, the first one when
there are two. Other text after it, with no header or with a header that is not the
known one, is `unrecognised` (decided while building: the text of `old-list` would
say that slackpkg+ is removed when only its output changed).

The mirror was measured with 404, a refused connection, a captive portal page and
no answer (fact 180); the four outputs are the same. Any other FATAL stays
`unrecognised`.

### The table

The table begins at the **header**, a line whose words are exactly
`[ Repository ] [ Status ]` when runs of blanks count as one and the blanks at
both ends are dropped. It is good when all of this holds:

- there is one header, after the sentence, with only blank lines between them;
- every line from the header to the first blank line, or to the end, is a row: a
  name, one or more blanks, and `AVAILABLE UPDATES` or `Up to date`, with blanks at
  either end;
- every line after that is blank;
- a name is `[A-Za-z0-9][A-Za-z0-9._+-]*`, at most 64 characters, and occurs once;
- there is one row named `slackware`;
- at least one row says `AVAILABLE UPDATES`.

Lines before the sentence are not looked at (`CACHEUPDATE=on` writes two there,
fact 180). The repositories are the names of the other rows with AVAILABLE UPDATES,
in the order of the table.

## What is stored

Two optional keys follow the others in the status file, whose format stays 1:

- `plus`: `absent`, `none`, `changed` or `unknown`; `absent` when missing.
- `plus_repos`: the names separated by commas; not empty exactly when `plus` is
  `changed`, empty when missing.

A value outside these makes the file damaged, as for the other keys. Older programs
ignore the keys.

`update-needed` is the only new reason. `status` and `src/tray/state.c` learn it in
the same commit. A tray or a `status` older than this stage reads a file with it as
unknown, until it is updated.

`detail` holds the code (`no-list`, `old-list`, `unknown-marker`,
`other-directory`). An unknown code is not damage: the text is then "slackpkg
cannot answer".

In `check.log`, when a good table named repositories, the text of the last but one
field has `slackpkg+: one,two; ` in front of what it holds today, and is cut to 200
characters. This is done where the line is written, so that what `update_combine`
puts in that field stays after it. For a call that was not made the field is `-`,
as is the exit code.

`update_combine`, `update_notify_rule` and the retry rule of `watch` do not change:
`update-needed` behaves as any other reason of slackpkg's side.

## Texts

The reason (`check`, `status`, the notification of a failing check):

```
slackpkg cannot answer until the next slackpkg update: there is no package list yet
slackpkg cannot answer until the next slackpkg update: the stored lists are those of slackpkg+, which is removed or turned off
slackpkg cannot answer until the next slackpkg update: the stored checksum file is not understood
slackpkg cannot answer: WORKDIR in slackpkg.conf is not /var/lib/slackpkg, and slackpkg+ is installed
```

The last one is for `other-directory`, which an update does not clear; the README
says so.

`status`, one line after the lines about Slackware and before Flatpak, in each of
its three states:

```
slackpkg+: changed or not reached since the last `slackpkg update`: one, two
slackpkg+: no change seen in the repositories since the last `slackpkg update`
slackpkg+: the repositories are not known; the last `slackpkg update` did not use slackpkg+
```

for `changed`, `none` and `unknown`; nothing for `absent`. The words "no change
seen" claim no more than was measured: a repository that was down in the last
`update` and still is shows as up to date (fact 179). The third line is true both
just after the installation and where slackpkg+ is turned off for good; the two
cannot be told apart without reading its configuration.

In the refusal of `upgrade`, the second line becomes:

```
slack-update: check, status, watch, broken and the tray still run here without root; check, status and broken were measured with slackpkg+ 1.8.4
```

README, section "slackpkg+": the three paragraphs that say "not tested" are
rewritten from the facts: what each command does there, the three lines of
`status`, the reason `update-needed` and what clears it, that a changed and an
unreachable repository look the same, that a repository that never answers makes
the check fail after 120 seconds and holds slackpkg's lock during them, that the
check writes `~/.slackpkg`, that `check` counts SBo, Flatpak and csb updates that
`upgrade` does not install there, the version and the date of the measurement, and
what is not measured. The list of reasons and the paragraph on the status file get
the new reason and keys, and `WORKDIR`.

## Tests

In `make check`:

- `tests/slackpkgplus-1.8.4/` holds the captured outputs, unchanged, as fixtures:
  no news (`s5-none`), repository, Slackware and both (`s5-repo`, `s5-slackware`,
  `s5-both`), one repository with 404 or refused, stored `invalid` still down and
  up again (`s9-`), the mirror failures (`s6-mirror-`, `s6-all-refused`),
  `CACHEUPDATE` (`s7-`), marker missing and present with `off` (`s8-`), removed
  (`s12-removed`), and the stored checksum files with and without the marker. A
  README there names the version, the date and fact 176. A capture is replayed on
  one stream, as it was merged when it was taken.
- Each capture gives the state, the exit code, the reason, `plus` and the text of
  the table above.
- Changed copies of a good table give `unrecognised`: an unknown status, no
  `slackware` row, two of them, a repeated name, a bad or a too long name, no
  AVAILABLE, a text line after the table or between the sentence and the header,
  two headers, exit 0, 1 or 2 with the table.
- The fake slackpkg logs `SLACKPKGPLUS`. The call has `off` or no variable as the
  table says, also when the test exports it; with `no-list`, `unknown-marker` and
  `other-directory` there is no call. An empty list is no list. A plug-in file that
  is not executable is not active. Not active with another `WORKDIR`, or with no
  checksum file, is called as before.
- The status file: the two keys, missing, wrong and inconsistent; `update-needed`
  in `status` and in the tray tests.
- A repository change sends no notification, does not change the exit code, and
  does not stop the notification of a later Slackware change.
- The fixtures have no `slackpkg.conf` with `WORKDIR` (or get a list that is not
  empty where they do), so the existing assertions stay as they are.

`cycle-common.sh`, `csb-common.sh`, `sbo-common.sh` and the root phase do not
change. `sudo make check-root` is needed only if that turns out otherwise.

## Order of the work

1. The fixtures, the fake and the package list in the test roots.
2. The directory, the package list, the marker and the environment of the call.
3. The reader of the table and the results.
4. The reason, the two keys, `status` and the tray.
5. The refusal, the README, ROADMAP and the facts.

## Exit criteria

- Every captured output has its expected result in `make check`, and every changed
  copy gives `unrecognised`.
- The tests of a plain system pass unchanged.
- Author: one short confirmation on the test machine with slackpkg+ 1.8.4
  installed, after a snapshot: just installed and not updated (the check answers,
  and the user's keyring and `/var/lib/slackpkg` are unchanged); updated, with a
  repository that changed (`status` names it and does not mention new ChangeLog
  entries); removed without an update (`old-list`). The numbers go to
  `verified-facts.md`.
- The broken repository package named by `broken`, and the refusal of `upgrade`
  that changed no file, are done (fact 182).

## Left to the builder

The names of the functions and variables, how the table is parsed, the layout of
the test files, and the exact wording of the README within the points above.
