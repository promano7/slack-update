# Milestone 9a Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Correct, without measuring slackpkg+, the results that local code shows to be wrong on a system with slackpkg+.

**Architecture:** One constant in `src/cycle-common.sh` names the stock lines of `pkglist`; `broken` and `csb_stock_version` use it. Two predicates in `src/slack-update.in`: `update_upgrade_refused`, over `cycle_gate`, for the csb advice, and `update_pending_ignored`, over the lasting mismatches, for the pending state (changed after the review).

**Tech Stack:** Bash, awk, the test runner of `make check`.

**Spec:** [docs/design/milestone-9a-stock-rule.md](../../design/milestone-9a-stock-rule.md)

## Global Constraints

- Stock first fields, exactly: `slackware slackware64 extra pasture patches testing`.
- The texts are those of the spec, word for word.
- No change to exit codes, to `broken --tsv`, or to the root readers of `pkglist`.
- Text, comments and commits in English; author promano7, no attribution lines.
- `make check` runs in the background by the tool's option, never with `&`.

## Review Focus

- A `pkglist` line with fewer than five fields: not stock, no bash error (Task 1).
- Two stock lines of one name with different tags (`emacs`): both stock (Task 1).
- A repository line before the stock line of the same name (Task 2).
- `upgrade_pending` with a check that failed: stays failed, `status` explains (Task 3).
- A gate mismatch that is not slackpkg+ (lilo): pending ignored, no slackpkg+ text (Tasks 3 and 4).

### Task 1: Stock rule of `broken`

**Files:** `src/cycle-common.sh` (constant), `src/slack-update.in` (`broken_preflight`, `broken_scan`), `tests/test-broken-scan.sh`, `tests/test-broken-cli.sh`; the fixture lists of `tests/test-upgrade*.sh`, `tests/test-flatpak-pty.sh` (first field `slackware64`, as in a real list).

**Produces:** `CY_STOCK_FIRST`, an extended regular expression for the first field; `BROKEN_STOCK["NAME TAG"]`.

- [x] Tests: `glibc 1` stock with an installed `glibc-2.40-x86_64-1alien` is scanned; both `emacs` lines skip both installs; `slackpkg+ 1alien` is skipped; a name only on a `SLACKPKGPLUS_x` line is scanned; a short line is no stock line; only repository lines gives exit 2. Run, see them fail.
- [x] Implement; run `tests/test-broken-*.sh`, `tests/test-upgrade*.sh`; commit.

### Task 2: csb conflict and cache key

**Files:** `src/csb-common.sh` (`csb_stock_version`, `csb_query_run`), `tests/test-csb-repo.sh`, `tests/test-csb-query.sh`.

- [x] Tests: a repository line before the stock one is ignored; a name only on a repository line prints nothing; a cached key without its format word is not used. Run, see them fail.
- [x] Implement (`format 2` as the first line of the key); run; commit.

### Task 3: `upgrade_pending` and the csb advice

**Files:** `src/slack-update.in`, `tests/lib.sh` (`supported_system ROOT`: os-release, mirror and GRUB files that pass the gate), `tests/test-check.sh`, `tests/test-check-notify.sh`, `tests/test-status.sh`, `tests/test-broken-advice.sh`.

**Produces:** `update_upgrade_refused` (succeeds when `cycle_gate` finds a mismatch), `update_pending_ignored`, `update_pending_status_lines`.

- [x] Tests: pending counts on a supported system; with `slackpkgplus.sh` or lilo the state is `no-new-updates`, exit 0; `status` has the two lines in each state; the advice line changes. Run, see them fail.
- [x] Implement; run; commit.

### Task 4: The refusal

**Files:** `src/slack-update.in` (`upgrade_preflight`), `tests/test-upgrade.sh`.

- [x] Tests: the two lines with slackpkg+ after the gate line; none of them with lilo. Run, see them fail.
- [x] Implement; run; commit.

### Task 5: Documents

**Files:** `README.md` (section "slackpkg+", definitions, csb conflict, Limits), `ROADMAP.md` (terms, D28 to the log, boxes, Status), notes in `milestone-1b-breakage-command.md`, `milestone-3-slackpkg-cycle.md`, `milestone-8-csb.md`.

- [x] Write; `make check` in full; compare `broken --tsv` of b072f6f and of the build on the test machine; review of the branch; commit; bundle.
