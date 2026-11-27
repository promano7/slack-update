# Rebuild Advice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `slack-update broken` and the run's summary give the `sbopkg -i` command that rebuilds the broken `_SBo` packages; after a run that leaves a restart pending, the summary, one notification once the new kernel runs, and `status` name the `_SBo` kernel-module packages to rebuild.

**Architecture:** The advice (which repository copy, per-package case, dependency order, the text) is one implementation in `src/sbo-common.sh`, used by `broken`, by the summary and by the notification. The root phase records the kernel-module packages in two new `run-state` keys at the end of the run; the user side (`check`, `watch`, `status`, the summary) reads them. Nothing new runs as root except that record.

**Tech Stack:** Bash, git 2.56 (`git --git-dir=... show HEAD:...`), coreutils, `notify-send`, sbopkg 0.38.3, the project's test runner (`tests/run-tests.sh`, `tests/lib.sh`).

**Spec:** `docs/design/milestone-7-rebuild-advice.md`. Read it before any task. Where this plan and the spec differ, the spec is right; where the spec and `ROADMAP.md` differ, the roadmap is right.

## Global Constraints

- All code, comments, messages, docs and commit messages are in English.
- Licence header GPLv3+ ("Copyright (C) 2026 promano7"), copied from an existing file, on every new file.
- Commits are authored by the configured identity (`promano7`). No `Co-Authored-By` trailer, no "Generated with" line.
- `make check` passes after every task. It takes more than 6 minutes: run it in the background and wait for it. A single test file runs with `make all && SLACK_UPDATE=$PWD/build/slack-update SLACK_UPDATE_ROOT_PHASE_BUILT=$PWD/build/slack-update-root bash tests/FILE.sh`. shellcheck is not installed here; `make lint` is skipped when it is missing.
- Never run `sbopkg`, `slackpkg`, `sudo`, `su` or `make check-root` on the real system from a task. Tasks 1 and 8 hand those to the author.
- No test reaches the network or the real sbopkg tree: the local copy is a fixture under `SLACK_UPDATE_ROOT/var/lib/sbopkg/`.
- The advice reads files only. A git copy is read with `git --git-dir=DIR/.git` (a plain `git` inside the root-owned tree fails with "dubious ownership") and with `GIT_NO_LAZY_FETCH=1` in the environment, so a missing blob is a failure, never a download.
- `broken --tsv` output and `broken`'s exit codes (0, 1, 2, 64) never change because of the advice; an error while computing the advice is shown as a "no command" reason and never makes the check exit 2.
- Only packages whose build field ends exactly in `_SBo` get advice or enter the kernel-module record. Package and kernel names are matched as fixed strings, never as patterns (`libsigc++`, `7.3.6-smp`).
- Never a command that downgrades or builds a package from another source.
- Status format stays 1 and run-state format stays 1. New run-state keys: `modules_kernels`, `modules_packages`. New file in the user's state directory: `modules-notified` (one line, the kernel version last notified).
- A machine without sbopkg, or without a broken `_SBo` package and without a kernel-module package, gets no new line, question, file or notification.

## Review Focus

1. A package with several findings (two files, or a `missing-lib` and a `python-dir`) appears once in the command and once in the notes (test in Task 2).
2. A broken kernel-module package installed as `NAME-V_KERNEL-...`: compared with the repository without the `_KERNEL` suffix, so it is "same version", not "newer" (test in Task 2).
3. A package name with `+` (`libsigc++`) and a kernel version with `-` (`7.3.6-smp`): found, ordered and matched as fixed strings (tests in Tasks 2 and 5).
4. `run-state` missing, unreadable or of an old run without the new keys: `check`, `watch` and `status` say nothing new and print no error (test in Task 7).
5. `modules-notified` that cannot be written (a directory in its place): the notification is not sent, so a broken state directory cannot repeat it on every wake (test in Task 7).

---

### Task 1: Author measurements and facts

**Files:**
- Modify: `docs/verified-facts.md`

**Interfaces:**
- Produces: the facts that fix the command form used in Task 2 (one quoted `sbopkg -i "A B"` or one line per package).

- [x] **Step 1: Record the measurements of 2026-11-27 as facts 151 to 154**, one per row of the spec's "Measured on 2026-11-27" table, in the format of facts 138 to 142, kind `run`.
- [x] **Step 2: Hand the author the two measurements of the spec's "Measured before the code"**, as root on the test machine after a VirtualBox snapshot, with two small installed `_SBo` packages at their repository version (for example `pugixml` and `fastfetch`), and `pugixml.sqf` copied into `/var/lib/sbopkg/queues` for the first: (1) `sbopkg -i "pugixml fastfetch"`: order of the builds, how many times the queue question is asked; (2) the same with `export CC=/bin/false` in `/root/.sbopkg.conf` (as in fact 146): does sbopkg ask after the first failure, and is the second package built. The author removes the line and the queue file afterwards. (Done on 2026-11-27 with a queue file for each package, and `export CXX=/bin/false` instead of `CC`: `pugixml` is C++ only.)
- [x] **Step 3: Record the author's results as facts 155 and 156.** If the queue question is asked once per package, or a failure stops or asks before the next package, write it down: Task 2 then prints one `sbopkg -i NAME` line per package (in order) instead of one quoted line, and its tests change accordingly. (2026-11-27: the queue question is asked once per name with a queue file and a failure asks before the next package, but the author kept the quoted line: see the decision log of `ROADMAP.md`. Nothing in Task 2 changes.)
- [x] **Step 4: Commit** `Record the measurements for Milestone 7`. (The facts were committed one by one.)

### Task 2: The advice in `src/sbo-common.sh`

**Files:**
- Modify: `src/sbo-common.sh`
- Test: `tests/test-sbo-advice.sh` (new; sources `src/cycle-common.sh`, `src/sbo-common.sh` and `tests/sbo-fixture.sh` as `tests/test-sbo-set.sh` does)

**Interfaces:**
- Consumes: `sbo_conf_get`, `sbo_repo_select`, `sbo_unsupported_text`, `sbo_blacklist_read`, `sbo_source_set`, `sbo_path`, `sbo_cat`, `sbo_info_get`, `sbo_slackbuild_build`, `sbo_compare`, `sbo_record`, `cycle_pkg_split`, `cycle_installed_release`, `CY_PKG_DB`, `CY_SBO_ETC`, `CY_ROOT`.
- Produces:
  - `sbo_advice_source` - returns 0 when advice can be given, with the local copy selected (`sbo_source_set git|dir`), `SB_ADV_REPO` set to "NAME BRANCH" (`SBo-git current`) and `SB_ADV_QUEUEDIR` set from `QUEUEDIR` of `${CY_SBO_ETC}/sbopkg.conf` (default `/var/lib/sbopkg/queues`, prefixed with `CY_ROOT`); returns 1 with `SB_ADV_ERROR` set to the reason otherwise: the text of `sbo_unsupported_text` for an unsupported repository, "the local copy of the SBo repository is missing: run sbopkg -r as root" when `REPO_ROOT/REPO_NAME[/REPO_BRANCH]` (as `root_sbo_conf` builds it, from the system file only) is not a readable git copy (git) or directory (rsync).
  - `sbo_advice RESTART NAME...` - NAMEs are installed `_SBo` package names (duplicates allowed); RESTART is 1 when a restart is pending. Sets `SB_ADV_ORDER` (array: the names with a command, in dependency order, each once), `SB_ADV_NOTE` (assoc: NAME -> note line, for names with a command and a note), `SB_ADV_NONE` (assoc: NAME -> reason, for names without a command), `SB_ADV_LOOP` (empty, or the names of a loop broken by name order). Must be called after `sbo_advice_source` returned 0.
  - `sbo_advice_text HEADER` - prints the block for people from the `SB_ADV_*` values: HEADER, then the command, the note lines, "No command for:" and its lines, the loop line. Prints nothing when `SB_ADV_ORDER` and `SB_ADV_NONE` are both empty.
  - `sbo_advice_command` - prints the command alone (`sbopkg -i NAME` or `sbopkg -i "A B"`, or the form Task 1 fixed), for the notification and `status`.

- [ ] **Step 1: Write the failing tests in `tests/test-sbo-advice.sh`**, with a local copy under `${CY_ROOT}/var/lib/sbopkg/SBo-git` (made with `sbo_repo_pkg` and `sbo_git_repo`) and one test with an rsync configuration and a directory copy. One assertion per case:
  - same version: `SB_ADV_ORDER=(foo)`, no note, `sbo_advice_command` prints `sbopkg -i foo`;
  - newer: note `the repository has 1.1-1, newer than the installed 1.0-1: this upgrades it`;
  - older: `SB_ADV_NONE[foo]` = `the repository has 1.0-1, older than the installed 1.1-1: a rebuild would downgrade it`;
  - not-compared (`VERSION="1.0 beta"` in `.info`): `the version in the repository is not recognised`;
  - not in the repository: `not in the repository SBo-git current`;
  - blacklisted: `blacklisted in /etc/sbopkg/blacklist`;
  - kernel modules (record lists `lib/modules/7.3.6/extra/foo.ko`), RESTART=1: `has kernel modules and a restart is pending: rebuild it after the restart`; RESTART=0: a command;
  - kernel modules with `KERNEL=${KERNEL:-no}` in the SlackBuild: a command and the note `its SlackBuild does not build the kernel module by default: see its README`; with each spelling of the spec's table (`$(uname -r)`, `"$(uname -r)"`, `$( uname -r )`, quoted around the whole): no note;
  - `${SB_ADV_QUEUEDIR}/foo.sqf` present: note `sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P`;
  - order: `b` broken, `a` broken, `a` REQUIRES `c` (not broken), `c` REQUIRES `b`: `SB_ADV_ORDER=(b a)` and `sbo_advice_command` prints `sbopkg -i "b a"`;
  - loop: `a` REQUIRES `b`, `b` REQUIRES `a`, both broken: order by name, `SB_ADV_LOOP="a b"`;
  - `sbo_advice 0 foo foo`: `foo` once (Review Focus 1);
  - kernel-module package installed as `foo-1.0_7.3.6-x86_64-1_SBo` with the repository at 1.0-1: no "newer" note (Review Focus 2);
  - `libsigc++` broken and in the repository: in the command (Review Focus 3);
  - `sbo_advice_source` with `REPO_NAME=SBo` on -current: returns 1, `SB_ADV_ERROR` = the `other-repository` text; with no local copy: the "missing" text;
  - a git copy whose blobs are missing (made with `git clone -q --filter=blob:none --no-checkout file://FIXTURE_REPO COPY`, then the fixture repository removed): the package goes to `SB_ADV_NONE` with `cannot read the repository`, and nothing is fetched (`GIT_NO_LAZY_FETCH=1`);
  - `sbo_advice_text "To rebuild the broken SBo packages, run as root:"` for the order case prints exactly the block of the spec's sketch (header, two-space indented command, note lines `  NAME: NOTE`, `No command for:`, `  NAME: REASON`).
- [ ] **Step 2: Run `bash tests/test-sbo-advice.sh`.** Expected: FAIL, `sbo_advice_source: command not found`.
- [ ] **Step 3: Implement the four functions in `src/sbo-common.sh`.** Rows are checked in the order of the spec's table; the first row without a command wins. The order walk loads each name with `sbo_set_load` (declare `local -A SBS_SB=()` and `declare -gA SB_INFO=()` before) and follows `REQUIRES` through every name in the copy, depth first, emitting only broken names after their dependencies; `%README%` and names not in the copy are skipped. The KERNEL default is matched with one regex on the SlackBuild text covering the spellings of the spec's table. The note texts are the exact strings of Step 1. `sbo_cat` runs git through `sbo_net`, so `sbo_advice_source` sets `SB_DEADLINE` as `sbo_query` does, and exports `GIT_NO_LAZY_FETCH=1`.
- [ ] **Step 4: Run `bash tests/test-sbo-advice.sh`.** Expected: every line `ok`.
- [ ] **Step 5: Run `make check` in the background.** Expected: all pass.
- [ ] **Step 6: Commit** `Add the rebuild advice for broken SBo packages`.

### Task 3: The advice in `broken`

**Files:**
- Modify: `src/slack-update.in` (`broken_report_text`, `broken_main`)
- Test: `tests/test-broken-advice.sh` (new; `tests/broken-fixture.sh` plus a local copy and `etc/sbopkg` written under `SLACK_UPDATE_ROOT`, `SLACK_UPDATE_TEST_MODE=1`, `SLACK_UPDATE_SBOPKG` pointing at `tests/fake-sbopkg.sh`)

**Interfaces:**
- Consumes: Task 2's `sbo_advice_source`, `sbo_advice`, `sbo_advice_text`; `cycle_config`; `cycle_reboot_pending`.
- Produces: `broken_advice FINDINGS` - prints the advice block for the `_SBo` packages of the `missing-lib` and `python-dir` lines of a findings file in `--tsv` form (fields 1 and 2), or nothing. Task 4 calls it with the new findings of a run.

- [ ] **Step 1: Write the failing tests in `tests/test-broken-advice.sh`:**
  - one broken `_SBo` package in the copy: the report has, after the package list and before "Not counted as broken" (or "Checked"), `To rebuild the broken SBo packages, run as root:` / `  sbopkg -i foo` / `Then run slack-update broken again to see what remains.`; exit 1;
  - the same with `--tsv`: output identical to the same fixture without sbopkg (no advice line);
  - a finding only in a `_csb` package, or only a `bundled-lib`: report identical to the one without sbopkg;
  - no sbopkg (`SLACK_UPDATE_SBOPKG=/nonexistent`): the report has no line starting with `To rebuild`, `No command for` or `No rebuild command`, and equals, line for line, the report of the same fixture with a clean copy removed;
  - an unsupported repository: one line `No rebuild command: ` followed by the `other-repository` text; exit 1;
  - the local copy unreadable (`chmod 000`): exit 1, not 2, and the "missing" reason;
  - a pending restart (fake uname `FAKE_UNAME_R=7.3.5`, an installed kernel package listing only `lib/modules/7.3.6/`) and a broken kernel-module package: listed under "No command for:" with the restart reason.
- [ ] **Step 2: Run the file.** Expected: FAIL on the first case (no advice line).
- [ ] **Step 3: Implement `broken_advice`** and call it from `broken_report_text`. It runs `cycle_config` and then sets `CY_PKG_DB=${BROKEN_PKG_DB}`, so that `broken`'s own override keeps working; RESTART is 1 when `cycle_reboot_pending` succeeds. When `sbo_present` fails or no finding is in an `_SBo` package, it prints nothing and does not read the copy. When `sbo_advice_source` returns 1, it prints `No rebuild command: REASON`.
- [ ] **Step 4: Run the file, then `tests/test-broken-report.sh` and `tests/test-broken-cli.sh`.** Expected: all `ok`.
- [ ] **Step 5: Run `make check` in the background.** Expected: all pass.
- [ ] **Step 6: Commit** `Show the rebuild command in slack-update broken`.

### Task 4: The advice in the run's summary

**Files:**
- Modify: `src/slack-update.in` (`upgrade_summary_breakage`, `upgrade_summary_next`)
- Test: `tests/test-upgrade-sbo.sh` (add cases; it already drives a run with a fake sbopkg)

**Interfaces:**
- Consumes: Task 3's `broken_advice`; `UPGRADE_NEW` (the new findings, four fields, from `upgrade_new_findings`).

- [ ] **Step 1: Write the failing tests:** a run whose breakage check after finds a new finding in an `_SBo` package in the copy: the summary shows the advice block after the new findings, and "Next" has `rebuild the broken SBo packages with the command above, then run slack-update broken to see what remains` instead of `run slack-update broken to see the broken packages, and rebuild them`; a finding that existed before the run: no block, old "Next" wording kept for no new finding; a new finding only in a `_csb` package: old wording; exit code unchanged (1) in all three.
- [ ] **Step 2: Run the file.** Expected: FAIL on the first case.
- [ ] **Step 3: Implement.** `upgrade_summary_breakage` writes `UPGRADE_NEW` to a file of the run directory in the `--tsv` field order and calls `broken_advice` on it; it sets `UPGRADE_ADVICE=1` when a command was printed. `upgrade_summary_next` picks the "Next" wording from `UPGRADE_ADVICE`. RESTART comes from `RS_RESTART_NEEDED=1` or `cycle_reboot_pending`.
- [ ] **Step 4: Run the file and `tests/test-upgrade.sh`.** Expected: all `ok`.
- [ ] **Step 5: Run `make check` in the background.** Expected: all pass.
- [ ] **Step 6: Commit** `Show the rebuild command in the summary of a run`.

### Task 5: The kernel-module record in the root phase

**Files:**
- Modify: `src/cycle-common.sh` (`CY_RS_KEYS`, a new `cycle_kernel_versions`), `src/sbo-common.sh` (two functions), `src/slack-update-root.in` (`root_run_begin`, `root_run_finish`, a new `root_modules_record`), `tests/check-root.sh`
- Test: `tests/test-cycle-modules.sh` (new; `tests/cycle-fixture.sh`, `run_root`, fake uname)

**Interfaces:**
- Produces:
  - `cycle_kernel_versions` - prints every installed kernel version, one per line, sorted, from the packages that ship `boot/vmlinuz*` (their `lib/modules/VERSION/` lines), with no early return (unlike `cycle_reboot_pending`).
  - `sbo_module_packages` - prints the installed `_SBo` package names, not blacklisted (as `sbo_installed`), whose record has files under `lib/modules/`, sorted.
  - `sbo_modules_lacking KERNEL NAME...` - prints each NAME that is installed with `_SBo`, has files under `lib/modules/`, and has none under `lib/modules/KERNEL/`; KERNEL is a fixed string.
  - `root_modules_record` - sets `RUN_MODULES_KERNELS` and `RUN_MODULES_PACKAGES` (space-separated) by the spec's rule ("The record"): restart pending (`RUN_RESTART=1` or `cycle_reboot_pending`) -> the kernels other than the running one, and the module packages lacking modules for at least one of them; else, running kernel in the previous `RS_MODULES_KERNELS` -> those kernels kept, the previous packages filtered by `sbo_modules_lacking RUNNING`; else, or when no package is left, both empty.
  - run-state keys `modules_kernels`, `modules_packages`, written by `root_run_finish`; Tasks 6 and 7 read them as `RS_MODULES_KERNELS` and `RS_MODULES_PACKAGES`.

- [ ] **Step 1: Write the failing tests in `tests/test-cycle-modules.sh`:** a run that upgrades the kernel from 7.3.5 to 7.3.6 with `foo` (`_SBo`, `lib/modules/7.3.5/extra/foo.ko`) installed: `modules_kernels=7.3.6`, `modules_packages=foo`; a run with a pending restart left by an earlier run (running 7.3.5, installed 7.3.6 only): the same; no module package: both keys absent from `run-state`; `foo` blacklisted: absent; after the restart (running 7.3.6) a run with `foo` unchanged: the record kept; `foo` rebuilt (`lib/modules/7.3.6/`): emptied; `foo` rebuilt with no module files: emptied; `foo` removed: emptied; a run that fails at `update` (fake slackpkg failure) after a run that wrote the record: the record kept; kernel `7.3.6-smp` with `foo` under `lib/modules/7.3.6/`: `foo` still listed for `7.3.6-smp` (Review Focus 3).
- [ ] **Step 2: Run the file.** Expected: FAIL, keys absent.
- [ ] **Step 3: Implement.** Add both keys to `CY_RS_KEYS`; in `root_run_begin` add `modules_*` to the keys it does not clear; call `root_modules_record` in `root_run_finish` and add the two keys to its `args`. `tests/check-root.sh`: assert that the separate-root run's `run-state` has neither key (no module package there).
- [ ] **Step 4: Run the file, `tests/test-cycle-root.sh` and `tests/test-cycle-kernel.sh`.** Expected: all `ok`.
- [ ] **Step 5: Run `make check` in the background.** Expected: all pass.
- [ ] **Step 6: Commit** `Record the SBo kernel-module packages to rebuild after a restart`.

### Task 6: The kernel-module advice in the summary

**Files:**
- Modify: `src/slack-update.in` (`upgrade_summary`, `upgrade_summary_next`)
- Test: `tests/test-upgrade-sbo.sh` (add cases)

**Interfaces:**
- Consumes: `RS_MODULES_KERNELS`, `RS_MODULES_PACKAGES` (Task 5), `sbo_advice_source`, `sbo_advice` with RESTART=0, `sbo_advice_text` (Task 2).

- [ ] **Step 1: Write the failing tests:** a run that leaves a restart pending with `foo` in the record: after `A restart is needed to use the new kernel.`, the block with the header `After the restart, rebuild these SBo kernel-module packages for the new kernel, as root:` and `  sbopkg -i foo`, and the "Next" item `after the restart, rebuild the SBo kernel-module packages as shown above`, placed before `restart the machine to use the new kernel`; a run after the restart with the record carried: a block with the header `These SBo kernel-module packages have no module for the running kernel 7.3.6 yet; rebuild them, as root:` and no restart line; an empty record: no block; exit code unchanged.
- [ ] **Step 2: Run the file.** Expected: FAIL on the first case.
- [ ] **Step 3: Implement** with the same advice functions, RESTART=0, on the names of `RS_MODULES_PACKAGES`.
- [ ] **Step 4: Run the file.** Expected: all `ok`.
- [ ] **Step 5: Run `make check` in the background.** Expected: all pass.
- [ ] **Step 6: Commit** `Show the SBo kernel-module packages to rebuild in the summary`.

### Task 7: The notification after the restart, and `status`

**Files:**
- Modify: `src/slack-update.in` (`update_check_once`, `watch_main`, `status_main`, new functions below)
- Test: `tests/test-check-modules.sh` (new; `tests/update-fixture.sh`, `run_state_seed`, `run_lock_hold`, `tests/fake-notify.sh`, fake uname, an installed module package written as `tests/sbo-fixture.sh`'s `sbo_pkg_add` does), and cases in `tests/test-watch.sh` and `tests/test-status.sh`

**Interfaces:**
- Consumes: `cycle_state_read` (`RS_MODULES_*`), `sbo_modules_lacking` (Task 5), the advice functions (Task 2), `update_run_lock_take`, `UPD_NOTIFY`, `update_state_dir`.
- Produces:
  - `update_modules_pending` - succeeds when the running kernel `R` is in `RS_MODULES_KERNELS` and `sbo_modules_lacking R` on `RS_MODULES_PACKAGES` prints at least one name; sets `UPD_MODULES_KERNEL=R` and `UPD_MODULES` (array of those names). Silent and false when `run-state` is missing, unreadable or has no such keys.
  - `update_user_run_live DIR` - succeeds when `DIR/upgrade.lock` exists and `flock -n -s` on it fails (a run in its tmux session holds it).
  - `update_modules_notify DIR` - called with the check lock (descriptor 9) and the run lock (descriptor 6) held: when `update_modules_pending` succeeds, no user run is live, and `DIR/modules-notified` does not hold `R`: writes `R` to `DIR/modules-notified.tmp.$$` (on failure: nothing sent), sends `notify-send --app-name=slack-update "SBo kernel modules to rebuild" BODY`, then renames the file into place; a failed send removes the temporary file, so the next wake tries again. BODY: `The kernel R is running. These SBo packages have modules for another kernel: NAMES. As root: COMMAND` plus one sentence per package without a command, `NAME: REASON`.
  - `update_modules_once` - for the wakes of `watch` on which no check ran: takes `check.lock` with `flock -n` (skips the wake when busy) and the run lock (`update_run_lock_take`; skips when a run holds it), then calls `update_modules_notify`.

- [ ] **Step 1: Write the failing tests in `tests/test-check-modules.sh`:** record `modules_kernels=7.3.6 modules_packages=foo`, `foo` with `lib/modules/7.3.5/` only: running 7.3.5 (before the restart): no notification; running 7.3.6: one notification whose line in `FAKE_NOTIFY_LOG` is `--app-name=slack-update|SBo kernel modules to rebuild|The kernel 7.3.6 is running. These SBo packages have modules for another kernel: foo. As root: sbopkg -i foo`; a second `check`: no second line; `FAKE_NOTIFY_STATUS=1` then 0: sent on the second check; run lock held: none; `upgrade.lock` held by a live process: none; `foo` rebuilt for 7.3.6: none; a later record for 7.3.7, running 7.3.7: a new one; no `run-state`, or one without the keys: no notification and empty standard error (Review Focus 4); `modules-notified` a directory: no notification on two checks (Review Focus 5); no module package anywhere: no `modules-notified` file created.
- [ ] **Step 2: Add the failing cases to `tests/test-watch.sh`** (a wake with no check due sends the notification; a wake while another `check` holds `check.lock` sends none) **and `tests/test-status.sh`** (with the record and running 7.3.6, `status` prints, after the state lines, `SBo kernel modules to rebuild for the running kernel 7.3.6: foo (as root: sbopkg -i foo)`; a package without a command is not in that line; no line without a record; exit codes unchanged).
- [ ] **Step 3: Run the three files.** Expected: FAIL on the new cases.
- [ ] **Step 4: Implement.** `update_check_once` calls `update_modules_notify` after the status is saved and before it closes descriptors 6 and 9. `watch_main` calls `update_modules_once 8>&-` on each wake on which it did not call `update_check_once`. `status_main` prints the line in every state branch, after the SBo lines, when `update_modules_pending` succeeds and the advice gives a command for at least one of `UPD_MODULES`.
- [ ] **Step 5: Run the three files and `tests/test-check-notify.sh`.** Expected: all `ok`.
- [ ] **Step 6: Run `make check` in the background.** Expected: all pass.
- [ ] **Step 7: Commit** `Notify the SBo kernel-module packages to rebuild once the new kernel runs`.

### Task 8: Documentation, root check and the exit run

**Files:**
- Modify: `README.md`, `ROADMAP.md`, `docs/verified-facts.md`, `docs/breakage-journal.md`

- [ ] **Step 1: README.md:** in the section of `broken`, the advice block, its cases and its limits (only `_SBo`, read from sbopkg's local copy, never run by the tool); in the section of the run, the block in the summary and the kernel-module advice; in the section of `watch` and `status`, the notification after the restart and the `status` line, and that a kernel change made outside a run is not covered. Glossary: "rebuild".
- [ ] **Step 2: ROADMAP.md:** tick "After the cycle, list each broken package..." and "Run the breakage check again when the user asks..." with the date and the commits; tick "Add an offer..." with the record of the spec's "The third task of the roadmap" (no offer built: the journal shows no repeated breakage). Update the status line.
- [ ] **Step 3: Commit** `Document the rebuild advice`.
- [ ] **Step 4: Hand the author `sudo make check-root`** on the test machine after a snapshot (procedure in `BUILD.md`); record the result as the next fact.
- [ ] **Step 5: Hand the author the exit run** of the spec's "Exit criteria": with a snapshot, a breakage in an `_SBo` package that a rebuild of it repairs (the author's choice of how), `slack-update broken` showing the command, the author running it, and `slack-update broken` reporting the package gone. Record it as a fact and as an entry of `docs/breakage-journal.md`; then the milestone's exit text and its row of the support matrix in `ROADMAP.md`.
- [ ] **Step 6: Commit** `Record the exit run and close Milestone 7`.
