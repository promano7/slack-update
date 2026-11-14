# Update Check Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `slack-update check`, `slack-update status` and `slack-update watch`, which find out without root whether stock Slackware updates exist, store the result in a versioned status file, and send one desktop notification per change of state.

**Architecture:** All code goes in the existing Bash script `src/slack-update.in`, as functions prefixed `update_` plus one `*_main` per command, next to the `broken_` functions. The status file is the only interface between the commands: `status` reads it, `check` reads and rewrites it, `watch` reads it to decide when to call the same check code. Tests run the built script against fake programs (slackpkg, clock, sleep, session bus probe, notify-send) given through environment variables.

**Tech Stack:** Bash (stock Slackware), coreutils (`timeout`, `date`), util-linux (`flock`), `dbus-send`, `notify-send` (libnotify), the project's own test runner (`tests/run-tests.sh`, `tests/lib.sh`), `make check`.

**Spec:** `docs/design/milestone-2-update-check.md`. Read it before any task; where this plan and the spec differ, the spec is right.

## Global Constraints

- All code, comments, messages, docs and commit messages are in English.
- Licence header GPLv3+ ("Copyright (C) 2026 promano7"), copied from an existing file, on every new file.
- Commits are authored by the repository's configured identity (`promano7`). No `Co-Authored-By` trailer, no "Generated with" line.
- Only stock Slackware tools at run time. `shellcheck` is used only when installed.
- Every shell file passes `bash -n` and, when installed, `shellcheck --shell=bash` (`make lint`). New shell files in `tests/` are added to `SHELL_SOURCES` in the `Makefile`.
- Error and warning lines on standard error start with `slack-update: `.
- Exit codes: `check` 0 no new updates, 1 updates available, 2 check failed or result not stored, 64 usage; `status` the same plus 3 `unknown`; `watch` 0 normal end or already running, 2 refused (root, no state directory, no session bus), 64 usage.
- `check` and `watch` refuse to run as root (exit 2). `status` does not.
- slackpkg runs as `LC_ALL=C slackpkg check-updates` under `timeout` (default 120 s), stdout and stderr captured together.
- Nothing is written outside `$XDG_STATE_HOME/slack-update/` (default `~/.local/state/slack-update/`), created with mode 700. `XDG_STATE_HOME` is used only when it is an absolute path, as `broken_state_dir` does.
- The status file is parsed line by line and never sourced. It is written to `status.tmp.$$` and renamed.
- Wait table, start delay, wake interval and notification threshold are fixed: 6 h; 15 min, 30 min, 1 h, 2 h, 4 h, then 6 h; 120 s; 300 s; 24 h.
- Overridable commands (`SLACK_UPDATE_SLACKPKG`, `SLACK_UPDATE_NOTIFY`, `SLACK_UPDATE_BUS_PROBE`, `SLACK_UPDATE_CLOCK`, `SLACK_UPDATE_SLEEP`) each hold one command path, run without extra words; the clock and the probe get no arguments, sleep gets the seconds, notify-send gets its normal arguments.

## Review Focus

1. A status file left by an interrupted write next to a valid one (`status.tmp.12345`): ignored by `status`, removed by nobody, never read. Test in Task 2.
2. A status file with Windows line ends or trailing spaces after a hand edit: read as `unknown` (damaged), and the next `check` replaces it. Test in Task 2.
3. A `check` while another `check` of the same user is running: the second waits and then runs; it never reports `slackpkg-running` because of the first. Test in Task 3.
4. slackpkg printing the "no updates" line plus a warning line before it (for example a locale warning): still `no-new-updates`, because the line is matched as a whole line anywhere in the output. Test in Task 3.
5. `HOME` unset and `XDG_STATE_HOME` relative: `check` and `watch` exit 2 with a message naming both variables; `status` prints `unknown` and exits 3. Tests in Tasks 2 and 3.

---

### Task 1: Fake programs and the test fixture

**Files:**
- Create: `tests/fake-slackpkg.sh`, `tests/fake-clock.sh`, `tests/fake-sleep.sh`, `tests/fake-bus.sh`, `tests/fake-notify.sh`
- Create: `tests/update-fixture.sh` (helpers sourced by the update test files)
- Create: `tests/test-update-fakes.sh`
- Modify: `Makefile` (`SHELL_SOURCES` gains the six new helper files)

**Interfaces:**
- Produces:
  - `tests/fake-slackpkg.sh SUB [ARGS...]`, with `FAKE_SLACKPKG_DIR` set. Increments a per-subcommand counter in `SUB.count`; N is the new value. Runs `SUB.N.run` or else `SUB.run` with bash when present. Sleeps `SUB.sleep` seconds (real `sleep`) when present. Prints `SUB.N.stdout` or else `SUB.stdout` to stdout, the same for `.stderr` to stderr, and exits with `SUB.N.status` or else `SUB.status` or else 0. Appends to `calls.log` one line: `SUB<TAB>LC_ALL=<value><TAB>clock=<content of $FAKE_CLOCK_FILE, or ->`.
  - `tests/fake-clock.sh`: prints the content of `$FAKE_CLOCK_FILE`.
  - `tests/fake-sleep.sh SECONDS`: adds SECONDS to `$FAKE_CLOCK_FILE`, appends `SECONDS` to `$FAKE_SLEEP_LOG`; when `$FAKE_SLEEP_SIGNAL_AT` names a clock value that the new time reaches or passes, sends SIGTERM to `$PPID`.
  - `tests/fake-bus.sh`: decrements the number in `$FAKE_BUS_ANSWERS`; exits 0 while it was above 0, 1 otherwise.
  - `tests/fake-notify.sh ARGS...`: exits `$FAKE_NOTIFY_STATUS` (default 0); on 0 appends its arguments, joined with `|`, as one line to `$FAKE_NOTIFY_LOG`.
  - `tests/update-fixture.sh`:
    - `update_fixture_new` — temp dir `FIXTURE` with `state/`, `slackpkg/`, `lock/`; exports `XDG_STATE_HOME=$FIXTURE/state`, `FAKE_SLACKPKG_DIR`, `FAKE_CLOCK_FILE` (starts at `1794484800`, 2026-11-12 12:00 UTC), `FAKE_SLEEP_LOG`, `FAKE_BUS_ANSWERS` (starts at 1000), `FAKE_NOTIFY_LOG`, and `SLACK_UPDATE_SLACKPKG`, `SLACK_UPDATE_CLOCK`, `SLACK_UPDATE_SLEEP`, `SLACK_UPDATE_BUS_PROBE`, `SLACK_UPDATE_NOTIFY` (absolute paths of the fakes), `SLACK_UPDATE_LOCK_DIR=$FIXTURE/lock`; sets `TZ=UTC`; EXIT trap restores permissions and removes `FIXTURE`.
    - `slackpkg_answer [N] STATUS STDOUT [STDERR]` — programs `check-updates` (call N, or every call).
    - `slackpkg_no_updates [N]`, `slackpkg_updates [N]`, `slackpkg_unreachable [N]` — the outputs of facts 1, 2 and 3 (`Slackpkg: Updated packages are available since last check.` on stderr with status 100; a single empty line with status 0).
    - `status_seed KEY=VALUE...` — writes `$XDG_STATE_HOME/slack-update/status` with `format=1` and the defaults `state=no-new-updates reason= detail= checked=<clock-60> succeeded=<clock-60> failures=0 failing_since= notified=none`, each overridden by the arguments.
    - `status_get KEY` — prints the value of KEY in the status file.
    - `clock_set EPOCH`, `clock_now`.
    - `run_update CMD ARGS...` — runs `"$SLACK_UPDATE" CMD ARGS...`, sets `OUT`, `ERR`, `STATUS`.

- [ ] **Step 1: Write the failing tests** in `tests/test-update-fakes.sh`: `slackpkg_answer 0 "a"`, then `slackpkg_answer 2 100 "" "b"`: call 1 prints `a` and exits 0, call 2 prints `b` on stderr and exits 100, call 3 prints `a`; `calls.log` has three lines starting `check-updates`, and with `LC_ALL=C` in the environment the field reads `LC_ALL=C`. Fake sleep `300` moves the clock by 300 and logs it. Fake bus with `FAKE_BUS_ANSWERS=2` answers 0, 0, 1. Fake notify records `a|b c` for arguments `a` and `b c`, and records nothing with `FAKE_NOTIFY_STATUS=1`.

- [ ] **Step 2: Run** `make check`. Expected: FAIL (the fakes do not exist).

- [ ] **Step 3: Write** the five fakes and `tests/update-fixture.sh`, add them to `SHELL_SOURCES`.

- [ ] **Step 4: Run** `make check`. Expected: PASS, lint clean.

- [ ] **Step 5: Commit** — `git commit -m "Add a fake slackpkg and the other fakes for the update check tests"`. Tick "Write a fake slackpkg" in `ROADMAP.md` in the same commit.

---

### Task 2: The status file and the `status` command

**Files:**
- Modify: `src/slack-update.in` (constants, usage, `main` dispatch, new functions)
- Create: `tests/test-status.sh`

**Interfaces:**
- Produces:
  - Constants `EXIT_UPDATES=1`, `EXIT_UNKNOWN=3`; `UPDATE_STATUS_FORMAT=1`.
  - `update_state_dir` — prints the state directory, or returns 1 when `XDG_STATE_HOME` is not absolute and `HOME` is unset or empty. Same rule as `broken_state_dir`, which is not changed.
  - `update_status_read FILE` — sets globals `ST_STATE ST_REASON ST_DETAIL ST_CHECKED ST_SUCCEEDED ST_FAILURES ST_FAILING_SINCE ST_NOTIFIED`. Returns 0 when valid. Otherwise sets `ST_STATE=unknown`, `ST_UNKNOWN_WHY` to `no-file`, `damaged` or `newer-format`, resets the other fields (`failures=0`, `notified=none`, times empty), warns on stderr except for `no-file`, and returns 1. Valid means: every line is `key=value` with a key of `[a-z_]+`; no key twice; `format=1` (a larger number is `newer-format`, anything else `damaged`); `state` is one of the three check states; `reason` is empty for the two success states and one of the reason names of the spec for `check-failed`; `checked`, `succeeded`, `failures` match `^[0-9]+$`; `failing_since` is empty when `failures` is 0 and a number otherwise; `notified` is `none`, `updates-available` or `check-failed`. Unknown keys are ignored.
  - `update_reason_text REASON DETAIL` — the reason in words, for `status` and `check`: `slackpkg-running` "slackpkg is running", `stale-lock` "a slackpkg lock file names a process that is not running", `config-outdated` "slackpkg.conf is outdated", `no-mirror` "no mirror is selected", `several-mirrors` "more than one mirror is selected", `mirror-unreachable` "the mirror could not be reached", `timeout` "slackpkg did not finish in time", `no-slackpkg` "slackpkg cannot be run", `unrecognised` "unrecognised output from slackpkg: DETAIL".
  - `update_date EPOCH` — prints `YYYY-MM-DD HH:MM` in local time (`date -d @EPOCH`).
  - `status_main ARGS...` — prints the report of the spec and exits 0, 1, 2 or 3.

- [ ] **Step 1: Write the failing tests** in `tests/test-status.sh`:

```bash
update_fixture_new
run_update status
assert_equal "no file is unknown" 3 "$STATUS"
assert_contains "no file says no check" "no check result" "$OUT"
status_seed state=no-new-updates checked=1794484800 succeeded=1794484800
run_update status
assert_equal "no new updates exits 0" 0 "$STATUS"
assert_contains "wording" "no new ChangeLog entries since the last \`slackpkg update\`" "$OUT"
assert_contains "time" "Last check: 2026-11-12 12:00, succeeded" "$OUT"
status_seed state=updates-available
run_update status;  assert_equal "updates exits 1" 1 "$STATUS"
status_seed state=check-failed reason=mirror-unreachable failures=2 \
	failing_since=1794481200 succeeded=0
run_update status
assert_equal "failed exits 2" 2 "$STATUS"
assert_contains "reason" "the mirror could not be reached" "$OUT"
assert_contains "since" "2026-11-12 11:00" "$OUT"
assert_contains "never succeeded" "never" "$OUT"
```

Further cases, one assertion each: `format=2` → 3, says "newer format"; `state=bogus` → 3, says "damaged", warning on stderr; a key twice → 3; `failures=2` with empty `failing_since` → 3; an unknown key `colour=red` → still valid; Review Focus 1: a stray `status.tmp.12345` with other content next to a valid file → output from the valid file; Review Focus 2: a file with `\r` line ends → 3 (damaged); Review Focus 5: `HOME` unset and `XDG_STATE_HOME=relative` → 3; `status extra` → 64; `--help` lists `check`, `status` and `watch`.

- [ ] **Step 2: Run** `make check`. Expected: FAIL (`status` is an unknown argument).

- [ ] **Step 3: Implement** the functions above, the dispatch `status) shift; status_main "$@" ;;`, and the usage lines for the three commands with their exit codes (`check` and `watch` dispatch to a stub that exits 64 until Tasks 3 and 6).

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Add the status file reader and the status command"`. Tick "Define the states", "Word the no new updates state" and "Implement a status command" in `ROADMAP.md`.

---

### Task 3: The `check` command: classification, lock and status file

**Files:**
- Modify: `src/slack-update.in`
- Create: `tests/test-check.sh`

**Interfaces:**
- Consumes: Task 2 functions and globals.
- Produces:
  - `update_config` — sets `UPD_SLACKPKG UPD_NOTIFY UPD_BUS_PROBE UPD_CLOCK UPD_SLEEP UPD_LOCK_DIR UPD_TIMEOUT` from the spec's override table (empty `UPD_CLOCK` and `UPD_BUS_PROBE` mean the built-in `date +%s` and `dbus-send` call).
  - `update_now` — prints the current epoch.
  - `update_refuse_root COMMAND` — exits 2 with "COMMAND never runs as root; run it as a normal user" when the effective user id is 0.
  - `update_classify` — runs slackpkg once and sets `CK_STATE CK_REASON CK_DETAIL CK_EXIT CK_LINE`. `CK_EXIT` is slackpkg's exit code or `-` for `timeout` and `no-slackpkg`; `CK_LINE` is the first non-blank output line, cleaned (tabs and control characters removed, cut to 200 characters), or empty. Order of the rules: `no-slackpkg` when `command -v` fails; `timeout` when `timeout` exits 124; then the spec's table top to bottom, whole-line `grep -qxF` for the two success lines, `grep -qF` for the four messages, and "exit 0 and no non-blank line" for `mirror-unreachable`; else `unrecognised` with `CK_DETAIL=CK_LINE`. For the lock message, `stale-lock` when at least one `$UPD_LOCK_DIR/slackpkg.*` exists and none of their suffixes names an existing `/proc/<pid>`.
  - `update_apply NOW` — merges `CK_*` into `ST_*`: `checked=NOW`; on success `succeeded=NOW failures=0 failing_since=`; on failure `failures+1` and `failing_since` kept, or set to NOW when it was empty. `ST_NOTIFIED` is not touched here (Task 5).
  - `update_status_write FILE` — writes the nine keys in the spec's order to `FILE.tmp.$$`, checks every write, renames; on any failure removes the temporary file and returns 1.
  - `update_check_once` — creates the state directory (mode 700), takes `check.lock` with `flock` (waiting), reads the status, classifies, applies, writes; returns 0, 1 or 2. Writing failure: message "cannot save the check result in DIR", return 2. The lock is held on file descriptor 9 for the duration and released before returning.
  - `check_main ARGS...` — usage, root refusal, state directory check, `update_check_once`, prints one line (`No new updates.`, `Updates available.`, `Check failed: <reason text>.`), exits with its result.

- [ ] **Step 1: Write the failing tests** in `tests/test-check.sh`, one fixture per case:

```bash
slackpkg_no_updates; run_update check
assert_equal "no updates exits 0" 0 "$STATUS"
assert_equal "state stored" "no-new-updates" "$(status_get state)"
assert_equal "checked is now" "$(clock_now)" "$(status_get checked)"
assert_contains "slackpkg ran in the C locale" "LC_ALL=C" "$(cat "$FAKE_SLACKPKG_DIR/calls.log")"
slackpkg_updates; run_update check
assert_equal "updates exits 1" 1 "$STATUS"
slackpkg_unreachable; run_update check
assert_equal "unreachable exits 2" 2 "$STATUS"
assert_equal "reason" "mirror-unreachable" "$(status_get reason)"
```

One case per remaining row, asserting exit code and `reason`: `Another instance of slackpkg is running` with a lock file named after the test's own pid → `slackpkg-running`; same message with a lock file whose pid is a finished child (`sleep 0 & wait $!`) → `stale-lock`; `Your slackpkg.conf is outdated` → `config-outdated`; `You do not have any mirror selected` → `no-mirror`; `Slackpkg only works with ONE mirror selected` → `several-mirrors`; `SLACK_UPDATE_TIMEOUT=1` and `check-updates.sleep` of 3 → `timeout`; `SLACK_UPDATE_SLACKPKG=/nonexistent` → `no-slackpkg`; exit 100 without the line → `unrecognised`; exit 0 with `Something new\tand odd` → `unrecognised`, `detail` has no tab; Review Focus 4: exit 0 with a warning line before the "no updates" line → `no-new-updates`.

Counters: two failures then a success give `failures` 1, 2, 0 and `failing_since` set at the first failure, kept at the second, empty after the success; `succeeded` keeps its old value during failures.

Robustness: a damaged status file is replaced by a valid one; a read-only state directory → exit 2, message names the directory, old file unchanged; `check extra` → 64; Review Focus 5: `HOME` unset, `XDG_STATE_HOME=relative` → exit 2, message names `HOME` and `XDG_STATE_HOME`; Review Focus 3: a background `check` whose fake slackpkg sleeps 2 s and a second `check` started during it both exit 0 and `calls.log` has two lines, neither run seeing the other's lock.

- [ ] **Step 2: Run** `make check`. Expected: FAIL (`check` exits 64).

- [ ] **Step 3: Implement** the functions above and the dispatch `check) shift; check_main "$@" ;;`.

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Add the check command"`. Tick "Implement a check command that writes a versioned status file" and "Handle slackpkg's lock" in `ROADMAP.md`.

---

### Task 4: The check log

**Files:**
- Modify: `src/slack-update.in`
- Modify: `tests/test-check.sh`

**Interfaces:**
- Consumes: `CK_*` from Task 3.
- Produces: `update_log_append NOW` — appends `YYYY-MM-DDTHH:MM:SS<TAB>state<TAB>reason or -<TAB>CK_EXIT<TAB>CK_LINE or -` to `check.log`; when the file then has more than 1100 lines, keeps the last 1000 through `check.log.tmp.$$` and a rename. Any failure prints a warning and returns 0. Called by `update_check_once` after the status file is written, also when that write failed.

- [ ] **Step 1: Write the failing tests**: after one check with updates, `check.log` has one line whose fields 2 to 5 are `updates-available`, `-`, `100`, `Slackpkg: Updated packages are available since last check.`, and field 1 is `2026-11-12T12:00:00`; a timeout logs `-` in field 4; a log seeded with 1100 lines has 1000 after one more check and its last line is the new one; a log seeded with 1099 lines has 1100; a log that is a directory gives a warning on stderr and the exit code of the check.

- [ ] **Step 2: Run** `make check`. Expected: FAIL.

- [ ] **Step 3: Implement** `update_log_append` and call it.

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Keep a log of update checks"`

---

### Task 5: Notifications

**Files:**
- Modify: `src/slack-update.in`
- Create: `tests/test-check-notify.sh`

**Interfaces:**
- Consumes: `ST_*` after `update_apply`, `UPD_NOTIFY`.
- Produces: `update_notify_rule NOW` — applies the spec's table, called by `update_check_once` between `update_apply` and `update_status_write`. Sends `"$UPD_NOTIFY" --app-name=slack-update SUMMARY BODY` with the spec's texts: "Slackware updates available" / "There are new ChangeLog entries since the last slackpkg update."; "Slackware update check failing" / "Failing since <update_date failing_since>: <reason text>.". On failure of the command, prints a warning and leaves `ST_NOTIFIED`.

- [ ] **Step 1: Write the failing tests** in `tests/test-check-notify.sh` (count lines of `$FAKE_NOTIFY_LOG`):
  - Updates twice in a row → one notification; `notified=updates-available`.
  - Updates, then a fresh run of `check` (a new login changes nothing) → still one.
  - Updates, a failure, updates → one notification.
  - Updates, no new updates, updates → two; `notified=none` after the middle check.
  - Seeded `state=check-failed failures=4 failing_since=<now-82800>` (23 h) and a failing check → none; with `<now-86400>` (24 h) → one, summary "Slackware update check failing", `notified=check-failed`; another failure → still one.
  - `FAKE_NOTIFY_STATUS=1` with updates → exit 1, warning on stderr, `notified=none`; the next check with `FAKE_NOTIFY_STATUS=0` notifies.

- [ ] **Step 2: Run** `make check`. Expected: FAIL.

- [ ] **Step 3: Implement** `update_notify_rule` and call it.

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Notify once per change of update state"`. Tick "Send one desktop notification per change of state" in `ROADMAP.md`.

---

### Task 6: The `watch` loop and the autostart entry

**Files:**
- Modify: `src/slack-update.in`
- Create: `data/slack-update-watch.desktop`
- Modify: `Makefile` (`SYSCONFDIR = /etc`; `install` puts the entry in `$(DESTDIR)$(SYSCONFDIR)/xdg/autostart/` with mode 644; `uninstall` removes it)
- Create: `tests/test-watch.sh`

**Interfaces:**
- Consumes: `update_check_once`, `update_now`, `update_status_read`, `UPD_SLEEP`, `UPD_BUS_PROBE`.
- Produces:
  - `update_wait FAILURES` — seconds: 0 → 21600, 1 → 900, 2 → 1800, 3 → 3600, 4 → 7200, 5 → 14400, 6 or more → 21600.
  - `update_due NOW` — true when the status is not valid, when `checked` is later than NOW, or when NOW ≥ `checked` + `update_wait failures`.
  - `update_bus_alive` — runs the probe; true when it exits 0.
  - `watch_main ARGS...` — usage; root refusal; state directory; `flock -n` on `watch.lock` (held: note "another watch is already running", exit 0); no bus at start: exit 2; traps TERM and HUP to exit 0; sleep 120; then forever: bus gone → exit 0; due → `update_check_once` (its result and output are not shown, only warnings); sleep 300.
- `data/slack-update-watch.desktop`: `[Desktop Entry]`, `Type=Application`, `Name=slack-update watch`, `Comment=Check for Slackware updates and notify`, `Exec=slack-update watch`, `NoDisplay=true`, `X-GNOME-Autostart-enabled=true`.

- [ ] **Step 1: Write the failing tests** in `tests/test-watch.sh`; each case reads the `clock=` field of `calls.log` to get the times of the checks, with T0 the fixture's start time:
  - No status, all checks succeed, `FAKE_BUS_ANSWERS=76` → `watch` exits 0; checks at T0+120 and T0+21720; the first sleep in `$FAKE_SLEEP_LOG` is 120 and the others 300.
  - Checks fail, fail, then succeed (`slackpkg_unreachable 1`, `slackpkg_unreachable 2`, success after) → checks at T0+120, T0+1020, T0+2820.
  - Seeded `checked` 1000 s in the future → a check at T0+120.
  - Seeded `checked=T0-21000`, success → first check at T0+720 (the first wake at or after T0+600).
  - `FAKE_BUS_ANSWERS=0` → exit 2, message about the session bus, no check.
  - `watch.lock` held by the test (`exec 9>"$XDG_STATE_HOME/slack-update/watch.lock"; flock 9`) → exit 0, note on stderr, no check.
  - `FAKE_SLEEP_SIGNAL_AT=T0+420` → exit 0 after at most one check.
  - `watch extra` → 64.
  - `make install DESTDIR=$FIXTURE/dest` puts `etc/xdg/autostart/slack-update-watch.desktop` there with `Exec=slack-update watch`.

- [ ] **Step 2: Run** `make check`. Expected: FAIL.

- [ ] **Step 3: Implement** the functions, the desktop entry and the `Makefile` changes.

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Add the watch loop and its autostart entry"`. Tick "Run the check on a timer" and "Test the check logic with the fake slackpkg" in `ROADMAP.md`.

---

### Task 7: Documentation

**Files:**
- Modify: `README.md`, `ROADMAP.md`

- [ ] **Step 1: Document** in `README.md`: the three commands; the states and what "no new updates" does not mean; the exit codes of each; the wait table and the notification rule in two sentences; the autostart entry and how to turn it off (the desktop's startup applications); the state directory and its files; that `check` and `watch` never run as root.

- [ ] **Step 2: Update** the Status line of `ROADMAP.md`: Milestone 2 is built and waits for its exit criteria on the test machine.

- [ ] **Step 3: Run** `make check`. Expected: PASS.

- [ ] **Step 4: Commit** — `git commit -m "Document the update check commands"`

---

### Task 8: Exit criteria on the test machine

Done with the author, as the normal user, on the test machine. Nothing here needs root: slackpkg reads its configuration from the directory in `CONF` (fact 8d), so a copy of `/etc/slackpkg` can be changed freely. Each result goes into a new section of `docs/verified-facts.md`, dated, with how it was produced.

- [x] **Step 1:** No updates: right after the author's `slackpkg update`, run `build/slack-update check` (nothing is installed system-wide); expect exit 0 and `no-new-updates`.
- [x] **Step 2:** Unreachable mirror: `cp -a /etc/slackpkg "$copy"`, make `$copy/mirrors` select only `http://unreachable.invalid/slackware64-current/` (the URL must end in `-current/`, fact 61), run `CONF=$copy build/slack-update check`; expect `mirror-unreachable`.
- [x] **Step 3:** Outdated configuration: in a fresh copy, change `SLACKCFVERSION` in `slackpkg.conf` to `1.0` (slackpkg compares it with its own version, `core-functions.sh` line 210); expect `config-outdated`.
- [x] **Step 4:** Lock held: `touch /var/lock/slackpkg.$$` from a shell that stays open; expect `slackpkg-running`; close the shell, leaving the file, and expect `stale-lock`; remove the file.
- [x] **Step 5:** Real updates with exactly one notification: copy `data/slack-update-watch.desktop` to `~/.config/autostart/` with `Exec=` set to the absolute path of `build/slack-update watch`, log in again, and wait until ChangeLog entries appear on the mirror; expect one notification and `check.log` showing later checks with no second one.
- [x] **Step 6:** The autostart entry starts `watch` at login (`pgrep -af 'slack-update watch'`), and `watch` is gone after logout.
- [x] **Step 7:** Record the results, tick the exit criteria in `ROADMAP.md`, update the Status line, commit — `git commit -m "Record the exit criteria of Milestone 2"`.
