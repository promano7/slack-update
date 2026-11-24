# The User Phase in the Tray Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The tray shows "Update in progress" for the whole run in the tmux
session, not only during the root phase.

**Architecture:** `upgrade --in-session` holds an exclusive `flock` on
`upgrade.lock` in the user's state directory until `upgrade-exit` is written.
The tray counts a run as going on when the root phase is (the Milestone 4
rule) or when that lock is held and `upgrade-exit` is missing, and it watches
both names in the state directory.

**Tech Stack:** bash (`src/slack-update.in`), C with GIO (`src/tray/`), the
test harness of `tests/` (`make check`).

**Spec:** `docs/design/milestone-5-flatpak.md`, section "The user phase in the
tray".

## Global Constraints

- Everything written is in English: code, comments, docs, commit messages.
- Commits are authored as `promano7 <promano7@users.noreply.github.com>`, with
  no Claude attribution.
- No new dependency: `/usr/bin/flock` (util-linux) is already used.
- The tray reads files only; it never runs tmux or the tool to learn the state.

## Review Focus

1. A process that inherited the lock and outlives the run (a helper started
   by `flatpak`) must neither keep the icon blue after the run nor stop the
   next run from taking the lock. Covered by `upgrade-exit` ending the state
   (Task 1 test "an existing upgrade-exit is not going") and by locking a new
   inode each run (Task 2 test "a lock left held by an old holder").
2. The lock must be held before the tray reads the new file, or the tray sees
   it free and gets no later event. Covered by locking `upgrade.lock.new`
   before renaming it (Task 2), and by the tray run case (Task 1).
3. A run that cannot take the lock still runs, with a warning. Covered in
   Task 2.
4. A run killed by a signal releases the lock with no file event; the timed
   read of the tray corrects the icon. Existing behaviour of `on_read_timer`;
   no new test.
5. A missing or unreadable state directory leaves the tray as today
   (`t->state_dir == NULL`). Covered by the existing case `no_state_dir`.

---

### Task 1: The tray sees the user phase

**Files:**
- Modify: `src/tray/state.h`, `src/tray/state.c` (after `su_run_read`)
- Modify: `src/tray/main.c` (`read_state`, the monitors set up after
  `read_state(t)` in the start-up function, and their cleanup)
- Test: `tests/tray/test_state.c`, `tests/tray/test-tray-run.sh` (`case_state`)

**Interfaces:**
- Produces: `int su_user_run_going(const char *state_dir, su_lock_probe_fn
  probe);` in `state.h`. Returns 1 when `STATE_DIR/upgrade-exit` does not
  exist (`lstat` fails with `ENOENT`) and `probe("STATE_DIR/upgrade.lock")`
  returns 1; else 0. `probe` is not called when `upgrade-exit` exists.
- Produces: the file names `upgrade.lock` and `upgrade-exit` in the state
  directory, which Task 2 writes.

- [ ] **Step 1: Write the failing unit test `test_user_run` in
  `tests/tray/test_state.c`**, called from `main` after `test_run`, with
  `fake_probe` and the test's `dir` as the state directory:
  - no `upgrade-exit`, `probe_answer = 1`: returns 1, `probe_calls == 1`
    ("the lock held and no upgrade-exit is going");
  - no `upgrade-exit`, `probe_answer = 0`: returns 0 ("the lock free is not
    going");
  - `upgrade-exit` written with `format=1\nexit=0\n`, `probe_answer = 1`:
    returns 0 and `probe_calls` unchanged ("an existing upgrade-exit is not
    going").
  Remove `upgrade-exit` at the end.
- [ ] **Step 2: Run** `make check-tray`. Expected: the build of `test_state`
  fails on the undeclared `su_user_run_going`.
- [ ] **Step 3: Implement `su_user_run_going`** in `state.c`, with the path
  buffer handled as in `su_run_read`; a failed allocation returns 0.
- [ ] **Step 4: Run** `make check-tray`. Expected: `test_state` passes.
- [ ] **Step 5: Add to `case_state` in `test-tray-run.sh`**, after the
  existing run-lock block (icon back to `slack-update-none`):
  - a holder in the background that locks `"${state_dir}/upgrade.lock.new"`
    on fd 9 with `flock -x`, renames it to `"${state_dir}/upgrade.lock"`,
    touches `${CASE_DIR}/locked2` and waits for `${CASE_DIR}/release2`;
  - with no `upgrade-exit`: `check_true "state: the user phase of a run
    within 2 seconds" wait_for 2 icon_is slack-update-running` and
    `menu_has "Show the running update"`;
  - write `"${state_dir}/upgrade-exit"` (`format=1\nexit=0\n`, through a
    `.tmp` and `mv`): `check_true "state: upgrade-exit ends the user phase
    within 2 seconds" wait_for 2 icon_is slack-update-none`, the lock still
    held;
  - release the holder, `wait` for it, and remove `upgrade-exit`.
- [ ] **Step 6: Run** `make check-tray`. Expected: the new checks of
  `case_state` fail (the icon stays `slack-update-none`).
- [ ] **Step 7: In `main.c`**, after `su_run_read` in `read_state`: when
  `t->run != SU_RUN_GOING`, `t->state_dir != NULL` and
  `su_user_run_going(t->state_dir, su_lock_probe)`, set `t->run =
  SU_RUN_GOING`. Watch the state directory also for `upgrade-exit` and for
  `upgrade.lock`: `watch_dir` takes one name, so add two monitors in
  `struct tray` (`user_exit_monitor`, `user_lock_monitor`) created next to
  `state_monitor` and released where it is.
- [ ] **Step 8: Run** `make check`. Expected: every test passes.
- [ ] **Step 9: Commit** `src/tray/state.[ch] src/tray/main.c
  tests/tray/test_state.c tests/tray/test-tray-run.sh` with the message
  "Show the user phase of a run as Update in progress".

### Task 2: upgrade holds the user lock

**Files:**
- Modify: `src/slack-update.in` (`upgrade_in_session`, a new function next
  to `upgrade_exit_write`)
- Test: `tests/test-upgrade-flatpak.sh`
- Docs: `README.md` (the table of files near line 608, the tray table near
  line 784), `docs/design/milestone-5-flatpak.md` only if the code differs

**Interfaces:**
- Consumes: the names `upgrade.lock` and `upgrade-exit` of Task 1.
- Produces: `upgrade_user_lock DIR` - open `DIR/upgrade.lock.new` for
  appending on a new descriptor kept in the global `UPGRADE_LOCK_FD`, take
  `flock -x -n` on it, then `mv -f` it to `DIR/upgrade.lock`. Returns 0 when
  held; on any failure prints `slack-update: warning: the tray cannot show
  this run as in progress: <reason>` to standard error, closes the
  descriptor and returns 1. Remove a stale `upgrade.lock.new` first.

- [ ] **Step 1: Write the failing test** in `tests/test-upgrade-flatpak.sh`,
  in the fixture of a run that updates the user installation: a
  `update.user.run` script for the fake Flatpak records
  `held` or `free` in `${FIXTURE}/user-lock` from
  `/usr/bin/flock -n -s "${USER_STATE}/upgrade.lock" true` (exit 1 means
  held), and the fake `python3` of the breakage check appends the same word
  to `${FIXTURE}/user-lock-before` on its first call. Assertions:
  - `assert_equal "the user lock is held during flatpak-user" held "$(cat "${FIXTURE}/user-lock")"`;
  - `assert_equal "the user lock is held during the breakage check before" held "$(head -1 "${FIXTURE}/user-lock-before")"`;
  - after the run: `upgrade-exit` exists, `upgrade.lock` exists, and no
    `upgrade.lock.new` is left.
  A second case, "a lock left held by an old holder": a background process
  holds `flock -x` on a pre-created `${USER_STATE}/upgrade.lock` for the
  whole run; the run still records `held` during `flatpak-user` (a new
  inode) and its standard error has no `cannot show this run`.
  A third case: `${USER_STATE}/upgrade.lock.new` is a directory; the run
  ends with its usual exit code and standard error contains `warning: the
  tray cannot show this run as in progress`.
- [ ] **Step 2: Run** `make check`. Expected: the new assertions of
  `test-upgrade-flatpak.sh` fail.
- [ ] **Step 3: Implement `upgrade_user_lock`** and call it in
  `upgrade_in_session` right after the state directory is created and
  before `upgrade_session`. Close `UPGRADE_LOCK_FD` right after
  `upgrade_exit_write`, before "Press Enter to close". Commands that the
  run starts in the background are not changed: `upgrade-exit` ends the
  tray state whoever still holds the old descriptor.
- [ ] **Step 4: Run** `make check`. Expected: every test passes.
- [ ] **Step 5: Update `README.md`**: `upgrade.lock` in the table of the
  user's files ("held by your run in its tmux session until the summary is
  printed; read by the tray"), and the "Run in progress" row of the tray:
  the root phase of any user's run, or the whole run of your own.
- [ ] **Step 6: Commit** `src/slack-update.in tests/test-upgrade-flatpak.sh
  README.md` with the message "Hold a user lock for the whole run in the
  tmux session".

### Task 3: Install and record

- [ ] **Step 1:** The author runs `sudo make install install-tray` and logs
  in again, so the new tray starts.
- [ ] **Step 2:** In the next real run, the author watches the icon from the
  click on "Update" to the summary: blue the whole time, green or amber after
  the summary. Record it as a fact in `docs/verified-facts.md`, tick the
  roadmap, commit, and rebuild the bundle.
