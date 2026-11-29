# Milestone 9b Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `check` and `watch` never become a `slackpkg update`, give the right Slackware answer or fail on a system with slackpkg+, and `status` names the repositories that changed or were not reached.

**Architecture:** `update_classify` first looks at four files of the system (`update_plus_probe`), which decide whether slackpkg is called and with which environment. A strict reader of the table of slackpkg+ (`update_plus_table`) turns the output into the state and the names. Two optional keys of the status file carry them to `status`.

**Tech Stack:** Bash, awk and grep of stock Slackware, C (one string in the tray), the test runner of `make check`.

**Spec:** [docs/design/milestone-9b-check.md](../../design/milestone-9b-check.md)

## Global Constraints

- The result table and the texts are those of the spec, word for word.
- New reason, the only one: `update-needed`; detail codes `no-list`, `old-list`, `unknown-marker`, `other-directory`.
- New keys of the status file: `plus` (`absent`, `none`, `changed`, `unknown`) and `plus_repos`; the format stays 1.
- A system with no slackpkg+ plug-in and no word `slackpkgplus` in the checksum file: the same call and the same answers, except with a missing or empty package list under the standard `WORKDIR`. No existing assertion of the tests changes, but the text of the refusal.
- `cycle-common.sh`, `csb-common.sh`, `sbo-common.sh` and `slack-update-root.in` do not change. If one has to, stop and say so: the author then runs `sudo make check-root`.
- No command as root, and slackpkg+ is not installed or run while building this.
- Text, comments and commits in English; author promano7, no attribution lines.
- `make check` runs in the background by the tool's option, never with `&`. One test file: `make && SLACK_UPDATE=$PWD/build/slack-update bash tests/FILE`.

## Review Focus

- `WORKDIR="/var/lib/slackpkg/"` with quotes, a trailing slash or a comment: the standard directory, so the call is made (Task 2).
- A checksum file that cannot be read, slackpkg+ active: no call (Task 2).
- News of a repository only, with `upgrade_pending` left by an earlier run: stays `no-new-updates`, as 9a decided (Task 3).
- A repository that never answers (timeout) after a check that had named repositories: the names go away, they are not kept from the last answer (Task 4).
- A repository changed and SBo failed in the same check: `status` has both lines and `check.log` both texts (Task 4).

## Files

| File | Change |
| --- | --- |
| `tests/slackpkgplus-1.8.4/` | new: the captures and a README |
| `tests/fake-slackpkg.sh` | logs `SLACKPKGPLUS` |
| `tests/test-check-plus.sh` | new: every test of this stage but those of the tray and the refusal |
| `src/slack-update.in` | the probe, the call, the reader, the keys, `status`, the refusal |
| `src/tray/state.c`, `tests/tray/test_state.c` | the reason |
| `tests/test-update-fakes.sh`, `tests/test-upgrade.sh` | the fake; the refusal |
| `README.md`, `ROADMAP.md`, `docs/verified-facts.md`, `docs/design/milestone-2-update-check.md` | documents |

`Makefile` needs nothing: `tests/test-*.sh` is a wildcard.

### Task 1: Fixtures and the fake

**Files:** create `tests/slackpkgplus-1.8.4/`; modify `tests/fake-slackpkg.sh`; test `tests/test-update-fakes.sh`.

**Produces:** `tests/slackpkgplus-1.8.4/NAME.out` and `NAME.status` (the number after `exit=` in `NAME.meta`); `marker.asc`, `plain.asc` and `invalid.asc`; a last field `SLACKPKGPLUS=VALUE` in `calls.log` when the variable is set, also when it is empty, and no field when it is not.

- [ ] **Step 1:** extract `~/pCloudDrive/TEMP/slack-update/slackpkgplus-1.8.4-captures.tar.gz` in a new scratchpad directory and copy `out/NAME.out` unchanged for: `s5-none s5-repo s5-slackware s5-both s6-one404 s6-one-refused s6-mirror-404 s6-mirror-refused s6-mirror-captive s6-mirror-hang s6-all-refused s7-cache s7-cache-user s8-marker-missing-off s8-marker-present-off s9-invalid-still-down s9-invalid-now-up s12-removed`. Copy `s3-var-lib-slackpkg/CHECKSUMS.md5.asc` as `marker.asc`, `base-var-lib-slackpkg/CHECKSUMS.md5.asc` as `plain.asc`, `s9-both-down.wd/CHECKSUMS.md5.asc` as `invalid.asc`. Write `README`: slackpkg+ 1.8.4, slackpkg 16.0.1, 2026-11-29, fact 176, standard output and error on one stream, `LC_ALL=C`.
- [ ] **Step 2:** check that no file holds a path of the machine: `grep -rnE '/home/|promano|/tmp/claude' tests/slackpkgplus-1.8.4` prints nothing; `cmp` each `.out` with the capture.
- [ ] **Step 3:** failing tests in `test-update-fakes.sh`: with `SLACKPKGPLUS=off` the last line of `calls.log` ends in a tab and `SLACKPKGPLUS=off`; with the variable unset the line has no `SLACKPKGPLUS`.
- [ ] **Step 4:** run, see the first fail; implement in the fake, after `opts=`, and say it in its header comment; run `test-update-fakes.sh`, pass.
- [ ] **Step 5:** commit "Add the captures of slackpkg+ 1.8.4 as fixtures".

### Task 2: Whether and how slackpkg is called

**Files:** `src/slack-update.in` (`update_classify`, `update_status_read`, `update_reason_text`), `src/tray/state.c`, `tests/tray/test_state.c`, new `tests/test-check-plus.sh`.

**Produces:**
- `update_plus_probe` - no argument; sets `UP_ACTIVE` (`0`, `1`), `UP_MARKER` (`present`, `none`, `unknown`, or `skipped` where the spec says that the check goes on as before) and `UP_BLOCK` (empty, or `no-list`, `unknown-marker`, `other-directory`). `WORKDIR` comes from `cycle_conf_get`, compared after its trailing slashes are dropped.
- `update_reason_text update-needed CODE`.
- In the test file: `plus_env` (a new update fixture whose root has `WORKDIR=/var/lib/slackpkg` in `etc/slackpkg/slackpkg.conf`, a `pkglist` of one line, an executable `slackpkgplus.sh` and `marker.asc` as the checksum file), `plus_marker FILE` (another checksum file), `plus_off` (the plug-in file removed), `plus_replay NAME` (the fake answers with the capture, on standard output), `plus_call` (prints the `SLACKPKGPLUS=` field of the last call, `unset` when the call has none, `no call` when there was no call).

The order in `update_classify`: the test of `no-slackpkg`; the probe; when `UP_BLOCK` is not empty, `CK_REASON=update-needed`, `CK_DETAIL=${UP_BLOCK}` and return, with `CK_EXIT=-`. The environment is set inside the command substitution of the call, so nothing outside sees it: `export SLACKPKGPLUS=off` for active and `none`, `unset SLACKPKGPLUS` for active and `present`, nothing otherwise.

- [ ] **Step 1:** failing tests (each also run with `SLACKPKGPLUS=on` exported by the test where a call is made):

| Set-up | Expected |
| --- | --- |
| `plus_env`, `s5-none` | `plus_call` `unset`; `no-new-updates` |
| `plus_env`, `plain.asc`, `s8-marker-missing-off` | `SLACKPKGPLUS=off`; `no-new-updates` |
| `plus_env`, `invalid.asc`, `s9-invalid-still-down` | `unset` |
| `plus_env`, plug-in `chmod -x`, `plain.asc` | the variable of the test, untouched |
| `plus_off`, `plain.asc`, plain answer | the variable of the test, untouched; `no-new-updates` |
| checksum file missing / empty / mode 000, active | `no call`, detail `unknown-marker` |
| the same three, `plus_off` | called; `no-new-updates` |
| checksum file with `SLACKPKGPLUS_one[MD5] x` and no marker, active and `plus_off` | `no call`, `unknown-marker` |
| checksum file with ` slackpkgplus repositories` (a blank in front) | `no call`, `unknown-marker` |
| `pkglist` missing / empty / a directory, active and `plus_off` | `no call`, `no-list` |
| `WORKDIR=/srv/x`, `WORKDIR` not set, `WORKDIR=$X`, active | `no call`, `other-directory` |
| the same three, `plus_off`, no `pkglist` | called; `no-new-updates` |
| `WORKDIR="/var/lib/slackpkg/" # lists`, active | called |

  For every `no call` row: exit 2, state `check-failed`, reason `update-needed`, field 4 of `check.log` is `-` and field 5 is `-`, and `check` prints `Check failed: ` and the text of the spec for that code and `.`. `status` after it: exit 2, no "damaged", the same text. Also: `status_seed state=check-failed reason=update-needed detail=x-other failures=1 failing_since=1794484800` prints "The check did not get an answer: slackpkg cannot answer."; skip the mode 000 row when the test runs as root.

- [ ] **Step 2:** failing test in `test_state.c`: `check-failed` with `update-needed` is valid (the form of the `csb-timeout` case).
- [ ] **Step 3:** run `test-check-plus.sh` and `make check-tray`, see them fail.
- [ ] **Step 4:** implement the probe, the call, the reason in `update_status_read` and `update_reason_text`, and the string in `state.c`.
- [ ] **Step 5:** run `test-check-plus.sh`, `test-check.sh`, `test-status.sh`, `test-watch.sh`, `make check-tray`; pass.
- [ ] **Step 6:** commit "Never let the update check become a slackpkg update".

### Task 3: Reading the answer

**Files:** `src/slack-update.in` (`update_classify`), `tests/test-check-plus.sh`.

**Consumes:** `UP_ACTIVE`, `UP_MARKER`; the helpers of Task 2.

**Produces:**
- `update_plus_table OUT` - returns 0 for a good table, 1 when OUT has no header line, 2 for a header and no good table; sets `UP_SLACKWARE` (`1` when the `slackware` row says AVAILABLE UPDATES, else `0`) and `UP_REPOS` (the names of the other rows with AVAILABLE UPDATES, joined with commas). The last sentence line before the header is "the sentence" of the spec's rules.
- `CK_PLUS` and `CK_PLUS_REPOS`, set by `update_classify` for every way out (`absent` and empty first). Here the state, the reason and the detail are asserted; these two in Task 4.

The two answers become a `case` on `UP_ACTIVE:UP_MARKER`, in the rows of the spec; `none`/`skipped` and not active keep the two conditions of today. The mirror rule (exit 2 and the part of a line) goes with the known errors, before the rule for blank output.

- [ ] **Step 1:** failing tests, one `assert` group per capture (`plus_env` unless said):

| Capture | Exit of `check`, state, reason, detail |
| --- | --- |
| `s5-none`, `s7-cache`, `s7-cache-user`, `s9-invalid-still-down` | 0, `no-new-updates` |
| `s5-repo`, `s6-one404`, `s6-one-refused`, `s9-invalid-now-up` | 0, `no-new-updates` |
| `s5-slackware`, `s5-both` | 1, `updates-available` |
| `s6-mirror-404`, `-refused`, `-captive`, `-hang`, `s6-all-refused` | 2, `mirror-unreachable` |
| `s8-marker-present-off`; `s12-removed` with `plus_off` | 2, `update-needed`, `old-list` |
| plain "updates" answer (100, the sentence) with `plain.asc`, active | 1, `updates-available` |
| `s5-repo` with `plain.asc`, active; `s5-repo` with `plus_off`; `s5-none` with `plus_off` and `marker.asc` | 2, `unrecognised` |
| `Another instance of slackpkg is running`, active | 2, `slackpkg-running` |
| a FATAL with another text, exit 2 | 2, `unrecognised` |

- [ ] **Step 2:** failing tests, changed copies of `s5-both`, each made with one `sed` or `printf`; all give 2, `unrecognised`: status `Maybe`; no `slackware` row; two `slackware` rows; `one` twice; name `o,ne`; name of 65 characters; all rows `Up to date`; a text line after the table; a text line between the sentence and the header; two headers; a row with no status; the capture with exit 0, 1 and 2; no sentence. Good, with the same result as `s5-both`: a name of 64 characters, `a.b_c+d-1` as a name, no blank line at the end, and the two lines of `s7-cache` before the sentence.
- [ ] **Step 3:** failing test, Review Focus: `s5-repo` with `run_state_seed state=cancelled upgrade_pending=1` on a supported root gives 0, `no-new-updates`.
- [ ] **Step 4:** run, see them fail; implement; run `test-check-plus.sh`, `test-check*.sh`, `test-watch.sh`; pass.
- [ ] **Step 5:** commit "Read the answer of slackpkg+ by its Slackware row".

### Task 4: The repositories in `status`

**Files:** `src/slack-update.in` (`update_status_unknown`, `update_status_read`, `update_status_stage`, `update_apply`, `update_log_append`, `status_main`), `tests/test-check-plus.sh`.

**Consumes:** `CK_PLUS`, `CK_PLUS_REPOS`.

**Produces:** `ST_PLUS`, `ST_PLUS_REPOS`; `update_plus_status_line`, called after `update_pending_status_lines` in the three states; the keys `plus` and `plus_repos` at the end of the status file.

- [ ] **Step 1:** failing tests:
  - `plus` and `plus_repos` after each capture: `none` and empty for `s5-none`, `s9-invalid-still-down`, `s5-slackware`; `changed` and `one` for `s5-repo`, `s5-both`, `s6-one404`; `changed` and `one,two` for `s9-invalid-now-up`; `unknown` for `plain.asc` active with both answers; `absent` for every failure of Tasks 2 and 3 and for a plain system.
  - the three lines of `status`, word for word, in `no-new-updates`, `updates-available` and `check-failed` (seeded with `reason=sbo-failed`), between the Slackware lines and `SBo:`; names joined with `, `; no line for `absent` and for a file without the keys.
  - damaged (exit 3): `plus=other`; `plus=changed plus_repos=`; `plus=none plus_repos=one`; `plus=changed plus_repos=a,,b`; `plus_repos=a b` with `changed`. Valid: `plus=changed plus_repos=one,two`.
  - `check.log`, field 5: `slackpkg+: one; Slackpkg: Updated packages are available since last check.` after `s5-repo`; field count 6; at most 200 characters with 30 repositories of 20 characters.
  - notifications: `s5-repo` twice sends none and leaves `notified` at `none`; `s5-slackware` after it sends one, "Slackware updates available".
  - Review Focus: `s5-repo`, then a timeout (`SLACK_UPDATE_TIMEOUT=1` and `check-updates.sleep` 3): reason `timeout`, `plus=absent`, no line. And `s5-repo` with an SBo query that fails (the set-up of `test-check-sbo.sh`): `status` has the slackpkg+ line, field 5 is `slackpkg+: one; The SBo query did not get an answer.`
- [ ] **Step 2:** run, see them fail; implement; in `update_log_append` the prefix is put in front of `CK_LINE` in a local variable, so nothing else sees it.
- [ ] **Step 3:** run `test-check-plus.sh`, `test-check*.sh`, `test-status.sh`, `test-watch.sh`; pass.
- [ ] **Step 4:** commit "Show the slackpkg+ repositories in status".

### Task 5: The refusal and the documents

**Files:** `src/slack-update.in` (`upgrade_preflight`), `tests/test-upgrade.sh`, `README.md`, `ROADMAP.md`, `docs/verified-facts.md`, `docs/design/milestone-2-update-check.md`.

- [ ] **Step 1:** failing test: the whole refusal of `test-upgrade.sh` with the second line of the spec. Run, see it fail, implement, pass.
- [ ] **Step 2:** README: the section "slackpkg+" rewritten as the spec's "Texts" lists; the list of reasons gets `update-needed` with its four cases and what clears each; `check.log` gets the prefix; the status lines get the slackpkg+ line.
- [ ] **Step 3:** `verified-facts.md`, fact 183, kind `source`: `doinst.sh` of slackpkg+ 1.8.4 creates an empty `pkglist`; the plug-in looks for the marker anywhere in a line; slackpkg 16.0.1 runs `updatefilelists` without a list before its test for root (`core-functions.sh:258-271`). "Not yet verified": the confirmation of 9b. A note in `milestone-2-update-check.md` that points to the design of 9b for the reason and the keys.
- [ ] **Step 4:** `make check` in the background; 0 failed. Compare `check` and `status` of the installed build and of `build/` on the test machine, both as the user, with no slackpkg+ installed: the same output.
- [ ] **Step 5:** review of the branch; ROADMAP boxes (9b, the fixtures) and Status, with the commit and the result; commit; bundle (scratchpad, `cp`, `cmp`, test clone).
- [ ] **Step 6:** tell the author what is left: the confirmation on the test machine after a snapshot, as the exit criteria say. 9b is not closed before it.
