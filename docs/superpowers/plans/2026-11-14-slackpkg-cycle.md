# slackpkg Cycle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `slack-update upgrade` and `slack-update attach`, which run the stock cycle `update`, `install-new`, `upgrade-all`, `clean-system` in a tmux session, with one root phase, pre-flight checks, a `clean-system` guard, a kernel and GRUB check, the breakage check before and after, and a summary.

**Architecture:** Two installed Bash scripts built from `src/`: the existing front end `build/slack-update` (runs as the user) and a new root phase `build/slack-update-root` (installed in `$(LIBEXECDIR)/slack-update/`). Code both need (configuration and test seam, gate, pre-flight, run lock and `run-state`, package database helpers) lives in `src/cycle-common.sh` and is pasted into both scripts by `make` at the line `# @CYCLE_COMMON@`, so each installed script is self-contained and the root phase never sources a file at run time. Tests run both scripts as a normal user against a fake root tree and fake programs given through `SLACK_UPDATE_*` variables in test mode.

**Tech Stack:** Bash, coreutils, util-linux (`flock`, `script`), tmux, `su`/`sudo`, slackpkg, the project's test runner (`tests/run-tests.sh`, `tests/lib.sh`), `make check`, and a new `make check-root`.

**Spec:** `docs/design/milestone-3-slackpkg-cycle.md`. Read it before any task. Where this plan and the spec differ, the spec is right; where the spec and `ROADMAP.md` differ, the roadmap is right.

## Global Constraints

- All code, comments, messages, docs and commit messages are in English.
- Licence header GPLv3+ ("Copyright (C) 2026 promano7"), copied from an existing file, on every new file.
- Commits are authored by the repository's configured identity (`promano7`). No `Co-Authored-By` trailer, no "Generated with" line.
- Only stock Slackware tools at run time. `shellcheck` is used only when installed. New shell files are added to `SHELL_SOURCES` in the `Makefile`.
- Error and warning lines on standard error start with `slack-update: `.
- Exit codes of `upgrade`: 0 completed, 1 completed with warnings, 2 failed or cancelled at a step, 3 refused before anything ran, 64 wrong command line. `attach`: 0 attached, 3 no run in progress, 64 usage. Other commands keep their codes.
- The root phase never reads, runs or writes a file a normal user can write, never writes in a user's home, never sources a file, and parses every file it reads line by line.
- No configuration file. Options: `--sudo`, `--no-clean-system`.
- slackpkg always runs with `LC_ALL=C`; its output is matched as fixed strings with `LC_ALL=C grep -F`.
- `run-state` and every state file: `key=value` lines with `format=1`, written to `NAME.tmp.$$` and renamed with `mv -fT`, never sourced.
- Paths: `/var/lib/slack-update/run.lock` and `run-state` (root, 0644); `/var/log/slack-update/run-<YYYY-MM-DDTHH-MM-SS>/` (root, 0755), last 50 kept.
- Thresholds: block under 5 GB free (5242880 KiB), warn under 10 GB (10485760 KiB), in slackpkg's `TEMP` (default `/var/cache/packages`) and in `/`.
- The support table has one row: release `current`, bootloader `grub-efi`, variant `plain`.
- Both scripts run the whole program from `main "$@"` on their last line.

## Review Focus

1. A mirror line with trailing spaces, a `#` comment after it, or no final `/`: read the way slackpkg reads it (the release is the text after the last `-` without its final character), so `slackware64-current` without `/` gives `curren` and is refused as unknown. Test in Task 3.
2. Package names with hyphens and tags that look alike (`gst-plugins-base-1.26.0-x86_64-1`, `foo-1.0-x86_64-1_SBo2`, `kernel-generic-7.3.4-x86_64-1`): name, version, arch and build are split from the right. Tests in Tasks 3 and 7.
3. End of input (Ctrl+D, stdin closed) at any question of the tool: taken as "no". Tests in Tasks 5 and 9.
4. More than 50 run directories, and files in `/var/log/slack-update/` that are not `run-*` directories: only `run-*` directories are pruned, oldest name first, and others are left. Test in Task 9.
5. `TERM` unset or holding characters outside `[A-Za-z0-9._+-]` when the root phase clears its environment: it uses `vt100`. Test in Task 2.

---

### Task 1: Build the two scripts and install the root phase

**Files:**
- Create: `src/cycle-common.sh` (header and a placeholder function `cycle_common_loaded`), `src/slack-update-root.in`
- Modify: `Makefile`, `src/slack-update.in` (the `# @CYCLE_COMMON@` line after the constants)
- Create: `tests/test-cycle-build.sh`

**Interfaces:**
- Produces:
  - Makefile variable `LIBEXECDIR = $(PREFIX)/libexec`. `make` writes `build/slack-update` and `build/slack-update-root`: each is its `.in` file with `@VERSION@` and `@LIBEXECDIR@` replaced and the line `# @CYCLE_COMMON@` replaced by the content of `src/cycle-common.sh`.
  - `make install` also installs `$(DESTDIR)$(LIBEXECDIR)/slack-update/slack-update-root`, mode 755; `make uninstall` removes it and the directory if empty.
  - `slack-update-root --version` prints `slack-update-root VERSION`; with no argument or an unknown one it exits 64.
  - In the front end, the constant `CYCLE_ROOT_PHASE="@LIBEXECDIR@/slack-update/slack-update-root"`.

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-build.sh`: `build/slack-update-root --version` prints `slack-update-root $EXPECTED_VERSION` and exits 0; no argument exits 64; neither built file contains the text `@CYCLE_COMMON@`, `@VERSION@` or `@LIBEXECDIR@`; both contain `cycle_common_loaded`; `make install DESTDIR=$tmp` creates `$tmp/usr/libexec/slack-update/slack-update-root` with mode 755; `make uninstall DESTDIR=$tmp` removes it. The test gets the path of the root phase from a new `SLACK_UPDATE_ROOT_PHASE_BUILT` variable set by `make check`.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the Makefile rules (an `awk` or `sed` step that inserts the file at the marker line), the skeleton root phase with `main` on its last line, and the new variable in the `check` rule.
- [ ] **Step 4: Run** `make check`. Expected: PASS, lint clean.
- [ ] **Step 5: Commit** — `git commit -m "Build and install the root phase next to the command"`.

---

### Task 2: Configuration, test seam and environment of the root phase

**Files:**
- Modify: `src/cycle-common.sh`, `src/slack-update-root.in`
- Create: `tests/cycle-fixture.sh`, `tests/fake-su.sh`, `tests/fake-sudo.sh`, `tests/fake-tmux.sh`, `tests/fake-update-grub.sh`, `tests/fake-df.sh`, `tests/fake-uname.sh`, `tests/test-cycle-seam.sh`

**Interfaces:**
- Produces:
  - `cycle_config` — sets `CY_TEST` (0 or 1), `CY_ROOT` (path prefix, empty for `/`), `CY_SLACKPKG` (`/usr/sbin/slackpkg`), `CY_SU` (`/bin/su`), `CY_SUDO` (`/usr/bin/sudo`), `CY_TMUX` (`/usr/bin/tmux`), `CY_UPDATE_GRUB` (`/usr/sbin/update-grub`), `CY_DF` (`/bin/df`), `CY_UNAME` (`/bin/uname`), `CY_SCRIPT` (`/usr/bin/script`), `CY_ROOT_PHASE` (front end only), `CY_LOCK_DIR` (`/var/lock`), and the derived paths `CY_ETC=$CY_ROOT/etc`, `CY_PKG_DB=$CY_ROOT/var/lib/pkgtools/packages`, `CY_SLACKPKG_LIB=$CY_ROOT/var/lib/slackpkg`, `CY_STATE_DIR=$CY_ROOT/var/lib/slack-update`, `CY_LOG_DIR=$CY_ROOT/var/log/slack-update`, `CY_BOOT=$CY_ROOT/boot`, `CY_MODULES=$CY_ROOT/lib/modules`, `CY_FUNCTIONS_D=$CY_ROOT/usr/libexec/slackpkg/functions.d`.
  - Defaults come from build-time constants `CY_BUILT_TEST_ROOT=""`, `CY_BUILT_UPDATE_GRUB=""` (filled only by `make check-root`, Task 12). Test mode is `SLACK_UPDATE_TEST_MODE=1` in the environment; only then are the overrides `SLACK_UPDATE_ROOT`, `SLACK_UPDATE_SLACKPKG`, `SLACK_UPDATE_SU`, `SLACK_UPDATE_SUDO`, `SLACK_UPDATE_TMUX`, `SLACK_UPDATE_UPDATE_GRUB`, `SLACK_UPDATE_DF`, `SLACK_UPDATE_UNAME`, `SLACK_UPDATE_ROOT_PHASE`, `SLACK_UPDATE_LOCK_DIR`, `SLACK_UPDATE_EUID` (replaces the effective user id in the checks) read.
  - `cycle_env_refusal` — prints a reason and returns 1 when the effective user is 0 and any variable named `SLACK_UPDATE_*` is set, or when the effective user is not 0, test mode is off and the caller is the root phase. Returns 0 otherwise.
  - Root phase start: `root_main` calls `cycle_env_refusal` (exit 3 on refusal), then, outside test mode, re-executes itself once with `env -i PATH=/usr/sbin:/sbin:/usr/bin:/bin LC_ALL=C HOME=/root TERM=<checked value> "$0" <same arguments>`, marked by a first argument `--clean-env` that is rejected when given by anyone else (it is accepted only when the environment has exactly those four variables).
  - Fakes: `fake-su.sh root -c CMD` logs its arguments to `$FAKE_SU_LOG` and runs `bash -c CMD`; `fake-sudo.sh -- CMD ARGS...` logs and runs `CMD ARGS...`; `fake-tmux.sh` logs every call to `$FAKE_TMUX_LOG`, runs the command of `new-session` in the foreground with stdin and stdout passed through, and answers `has-session` with exit `$(cat $FAKE_TMUX_HAS_SESSION 2>/dev/null || echo 1)`; `fake-update-grub.sh` logs and runs `$FAKE_UPDATE_GRUB_RUN` when set; `fake-df.sh -Pk DIR` prints a header and one line with the free KiB from `$FAKE_DF_FREE`; `fake-uname.sh -r` prints `$FAKE_UNAME_R`.
  - `tests/cycle-fixture.sh`: `cycle_fixture_new` creates `FIXTURE` with a fake root `R=$FIXTURE/root` that passes every check: `etc/os-release` (`VERSION_ID=16.0`, `VERSION_CODENAME=current`), `etc/slackpkg/mirrors` (one line `https://mirrors.slackware.com/slackware/slackware64-current/`), `slackpkg.conf` (`BATCH=off`, `DEFAULT_ANSWER=n`, `CHECKGPG=on`, `TEMP=/var/cache/packages`, `# v16.0`), `blacklist` (the three tag lines of fact 51), `boot/grub/grub.cfg`, `boot/efi/EFI/GRUB/grubx64.efi`, `usr/libexec/slackpkg/functions.d/{dialog,post}-functions.sh`, a package database with `slackpkg-16.0.1-noarch-1` (listing those two files), `kernel-generic-7.3.4-x86_64-1` (listing `boot/vmlinuz-7.3.4` and `lib/modules/7.3.4/`), `lib/modules/7.3.4/`, `boot/initrd-7.3.4.img`, `var/lib/slackpkg/{pkglist,ChangeLog.txt}`; exports `SLACK_UPDATE_TEST_MODE=1`, every override above pointing at `R` and the fakes, `FAKE_DF_FREE=36700160`, `FAKE_UNAME_R=7.3.4`, the state variables of `update_fixture_new`, and sources `update-fixture.sh` for the fake slackpkg. Helpers: `pkg_add RECORD [FILE...]`, `pkg_remove RECORD`, `changelog_removed ENTRY`, `run_cycle CMD ARGS...` (front end, sets `OUT ERR STATUS`), `run_root ARGS...` (root phase directly).

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-seam.sh`: with test mode off, `SLACK_UPDATE_SLACKPKG=/x` is ignored by `cycle_config` (checked through a hidden root-phase command `slack-update-root --print-config` that prints `CY_SLACKPKG`, available only in test mode or as root; as a normal user without test mode it exits 3 with "needs root"); in test mode it is used; `slack-update-root run` as a normal user without test mode exits 3; `--clean-env` from the command line exits 64; Review Focus 5: a helper `cycle_term_value` returns `vt100` for unset, empty, `xterm;rm` and `a b`, and returns `xterm-256color` and `rxvt-unicode` unchanged. The refusal as root with `SLACK_UPDATE_*` set is checked by `make check-root` (Task 12), because it needs root.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** `cycle_config`, `cycle_env_refusal`, `cycle_term_value`, the re-execution and the fakes; add the fakes and the fixture to `SHELL_SOURCES`.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Add the test seam of the cycle and the clean environment of the root phase"`. Tick "Build the test seam" in `ROADMAP.md`.

---

### Task 3: The gate: release, bootloader, slackpkg variant

**Files:**
- Modify: `src/cycle-common.sh`
- Create: `tests/test-cycle-gate.sh`

**Interfaces:**
- Consumes: `cycle_config`, `tests/cycle-fixture.sh`.
- Produces:
  - `cycle_pkg_split RECORD` — sets `PK_NAME PK_VERSION PK_ARCH PK_BUILD PK_TAG` by splitting the last three `-` fields from the right; `PK_TAG` is the part of the build field after its leading digits (empty for stock).
  - `cycle_installed_release` — prints `current` for `VERSION_CODENAME=current`, the value of `VERSION_ID` for `VERSION_CODENAME=stable`, nothing otherwise. Reads `$CY_ETC/os-release` line by line; values may be quoted with `"`.
  - `cycle_mirror_lines` — prints the non-comment, non-blank lines of `$CY_ETC/slackpkg/mirrors`, with leading and trailing blanks removed.
  - `cycle_mirror_release URL` — slackpkg's rule (fact 61): the text after the last `-`, without its final character.
  - `cycle_bootloader` — prints `grub-efi` (all of: `$CY_BOOT/grub/grub.cfg` exists, a `grubx64.efi` exists in a directory of `$CY_BOOT/efi/EFI/`, no `$CY_ETC/lilo.conf`, no `elilo.conf` under `$CY_BOOT/efi/EFI/`), `several` when GRUB and lilo or elilo are both found, otherwise `unknown`.
  - `cycle_variant` — prints `plain` when the `*.sh` files of `$CY_FUNCTIONS_D` are exactly those the installed `slackpkg-*` record lists, `slackpkg+` when `slackpkgplus.sh` is there, otherwise `unknown:<first unexpected file name>`.
  - `cycle_gate` — compares the four values with the support table; prints one line per mismatch, naming the value found; returns 0 when the row matches.

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-gate.sh`: the fixture passes (`cycle_gate` through `slack-update-root --gate`, a test-mode command that runs it and prints its lines); `VERSION_CODENAME=stable` with `VERSION_ID=16.0` gives release `16.0` and a refusal naming it; a missing codename gives an empty release and a refusal; a `slackware64-16.0/` mirror gives `16.0` and a refusal; Review Focus 1: `  https://…/slackware64-current/  ` gives `current`, a line ending in `slackware64-current` without `/` gives `curren` and a refusal; an `etc/lilo.conf` next to GRUB gives `several`; no `grub.cfg` gives `unknown`; a `slackpkgplus.sh` gives `slackpkg+`; a `local.sh` gives `unknown:local.sh`; Review Focus 2: `cycle_pkg_split gst-plugins-base-1.26.0-x86_64-1` gives name `gst-plugins-base`, version `1.26.0`, build `1`, tag empty, and `foo-1.0-x86_64-1_SBo2` gives build `1_SBo2`, tag `_SBo2`.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the functions.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Add the gate of the root rule"`. Tick "Build the gate for the root rule".

---

### Task 4: The run lock and `run-state`

**Files:**
- Modify: `src/cycle-common.sh`
- Create: `tests/test-cycle-lock.sh`

**Interfaces:**
- Produces:
  - `cycle_lock_held` — succeeds when `$CY_STATE_DIR/run.lock` exists and a shared lock on it cannot be taken without waiting (`flock -n -s` on a read-only descriptor). A missing file means no run.
  - `cycle_lock_take` (root phase) — creates `$CY_STATE_DIR` (0755) and `run.lock` (0644) when missing, opens it on descriptor 7 and takes an exclusive lock without waiting; returns 1 when another process holds it.
  - `cycle_state_read` — reads `$CY_STATE_DIR/run-state` into `RS_*` globals: `RS_STATE` (`in-progress`, `completed`, `completed-with-warnings`, `failed`, `cancelled`, or `none` for no file, or `damaged`), `RS_STEP`, `RS_STARTED`, `RS_ENDED`, `RS_JOURNAL`, `RS_REASON`, `RS_LAST_RELEASE_INSTALLED`, `RS_LAST_RELEASE_MIRROR`, and `RS_RESULT_<STEP>` / `RS_REASON_<STEP>` for the steps `update`, `install_new`, `upgrade_all`, `clean_system`, `kernel`, plus `RS_RESTART_NEEDED` and `RS_DOTNEW`.
  - `cycle_state_write KEY=VALUE...` — merges the arguments into the values read last and writes the whole file (temporary name, rename, mode 0644).
  - `cycle_run_interrupted` — succeeds when `RS_STATE=in-progress` and `cycle_lock_held` fails.

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-lock.sh` (through test-mode root-phase commands `--lock-test` and `--state-test`): with a background `flock -x` holding the lock, `cycle_lock_held` succeeds and `cycle_lock_take` fails; without it, the reverse; a written state reads back with every key; a file with a key twice, a `\r`, or `format=2` reads as `damaged`; `in-progress` with no lock held makes `cycle_run_interrupted` succeed, and with the lock held it fails; no temporary file is left after a write.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the functions.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Add the run lock and the run state"`. Tick "Write the lock and the states".

---

### Task 5: Pre-flight checks

**Files:**
- Modify: `src/cycle-common.sh`
- Create: `tests/test-cycle-preflight.sh`

**Interfaces:**
- Consumes: Tasks 3 and 4.
- Produces:
  - `cycle_conf_get KEY` — the value of `KEY=` in `$CY_ETC/slackpkg/slackpkg.conf`, last assignment wins, quotes removed, never sourced.
  - `cycle_preflight MODE` — `MODE` is `user` or `root`. Prints one line per finding, `LEVEL<TAB>CODE<TAB>MESSAGE`, in the order of the spec's table, with `LEVEL` `block`, `warn` or `info`. Codes: `root-user` (user mode only), `gate`, `run-lock`, `slackpkg-lock`, `mirror-count`, `release-mismatch`, `release-changed`, `conf-outdated`, `batch`, `space-block`, `space-warn`, `blacklist-gap`, `reboot-pending`, `run-interrupted`, `checkgpg-off`, `graphical`, `battery`, `dotnew`. Returns 0 when no line is `block`.
  - Rules not fixed by the spec: `conf-outdated` repeats slackpkg's own test (`system_checkup` in `core-functions.sh`: `SLACKCFVERSION`, or the `# vX` comment, compared with the leading characters of the installed slackpkg version, from its package record name). `blacklist-gap`: a tagged package is covered when a non-comment blacklist line, used as an extended regex, matches its full record name. `reboot-pending`: `$CY_UNAME -r` differs from the version in the `lib/modules/<ver>/` entry of the installed package that ships `boot/vmlinuz*`. `release-changed`: both releases agree and differ from `RS_LAST_RELEASE_*` (no warning when those are empty). `battery`: a `$CY_ROOT/sys/class/power_supply/*` with `type` `Mains` and `online` `0`. `dotnew`: files named `*.new` under `$CY_ETC`. `graphical`: `DISPLAY` or `WAYLAND_DISPLAY` set (user mode only).
  - `cycle_ask QUESTION` — prints `QUESTION [y/N] `, reads one line from stdin; succeeds only for `y` or `Y`. End of input is "no".

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-preflight.sh`, one fixture change per code: each `block` code appears as `block` and makes the return non-zero; each `warn` code appears as `warn` and leaves the return 0; `BATCH=on` and `DEFAULT_ANSWER=y` each give `batch`; `FAKE_DF_FREE=5242879` gives `space-block`, `5242880` gives `space-warn`, `10485760` gives nothing; a package `foo-1.0-x86_64-1_xyz` gives `blacklist-gap` naming it; `FAKE_UNAME_R=6.18.45` gives `reboot-pending`; `root-user` appears in `user` mode for a fake effective user 0 (test hook `SLACK_UPDATE_EUID`, test mode only) and never in `root` mode; Review Focus 3: `cycle_ask` with stdin `/dev/null` fails, with `y` succeeds, with `yes` fails.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the functions.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Add the pre-flight checks of the cycle"`. Tick "Implement the pre-flight checks" and "Refuse the cycle when the installed release and the mirror target disagree".

---

### Task 6: Running a slackpkg step and judging it

**Files:**
- Modify: `src/slack-update-root.in`
- Create: `tests/test-cycle-steps.sh`

**Interfaces:**
- Consumes: Task 2 config, `tests/fake-slackpkg.sh` (its `SUB.N.run` scripts change the fake package database to simulate installs).
- Produces:
  - `root_pkg_list` — prints the sorted record names of `$CY_PKG_DB`.
  - `root_slackpkg STEP LOG [OPTIONS...]` — runs `LC_ALL=C [ROOT=$CY_ROOT] $CY_SLACKPKG OPTIONS... STEP` through `$CY_SCRIPT -q -e -c … LOG`, so slackpkg keeps a terminal and the output is recorded; sets `SP_EXIT`. `ROOT` is passed only when `CY_ROOT` is not empty.
  - `root_judge STEP EXIT LOG BEFORE AFTER` — prints `done`, `nothing`, `declined`, `cancelled`, `self-upgrade` or `failed` by the D18 table, after removing `\r` from the log: a line containing `Another instance of slackpkg is running` is `failed` first; then exit 20 `nothing`; exit 0 with a changed list `done`, unchanged `declined`; exit 1 with a `DIALOG ERROR` line, no `One or more errors occurred while slackpkg was running` line and an unchanged list `cancelled`; exit 50 for `upgrade-all` `self-upgrade`; anything else `failed`.
  - `root_update LOG` — runs `update`, then `check-updates`; prints `done` only when the second output has the exact line `Slackpkg: No updated packages since last check.`, otherwise `failed`.

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-steps.sh`, each a row of the table, run through a test-mode command `slack-update-root --step STEP`: `install-new` exit 0 with a package added → `done`; exit 0 unchanged → `declined`; exit 20 → `nothing`; exit 1 with `DIALOG ERROR` and unchanged → `cancelled`; exit 1 with `DIALOG ERROR` and the WARNING block → `failed`; exit 1 with `DIALOG ERROR` and a changed list → `failed`; exit 0 with `Another instance of slackpkg is running` → `failed`; exit 7 → `failed`; `upgrade-all` exit 50 → `self-upgrade`; `clean-system` exit 50 → `failed`; `update` followed by a `check-updates` that prints the line → `done`, that prints the "available" line → `failed`, whose `update` printed `Error downloading from` and exited 0 → `failed`; slackpkg received `LC_ALL=C` (from `calls.log`).
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the functions.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Judge each slackpkg step by more than its exit code"`. Tick "Handle each slackpkg exit code".

---

### Task 7: The `clean-system` guard and lost blacklist lines

**Files:**
- Modify: `src/slack-update-root.in`
- Create: `tests/test-cycle-guard.sh`

**Interfaces:**
- Consumes: `cycle_pkg_split`, `root_slackpkg`.
- Produces:
  - `root_clean_candidates LOG` — runs `clean-system` with `-dialog=off -batch=on -default_answer=n` and prints the trimmed lines between the line starting `Looking for packages to remove` and the line starting `Total package(s):`. Returns 2 when slackpkg printed `No packages match the pattern for clean-system` (nothing to do), 1 when neither marker is found (unrecognised: the guard fails closed), 0 otherwise.
  - `root_former_stock RECORD` — succeeds only when the D26 rules hold: no tag, `PK_NAME` not the second field of any line of `$CY_SLACKPKG_LIB/pkglist` (lines are `<series> <name> <version> <arch> <build> <record> <dir> <ext>`, for example `extra aspell-af 0.50_0 x86_64 5 aspell-af-0.50_0-x86_64-5 ./extra/aspell-word-lists txz`), and a ChangeLog line matching `^[a-z]+/RECORD\.t[gx]z:[[:space:]]+Removed\.$` with `RECORD` taken literally.
  - `root_guard LOG` — prints `run`, `nothing`, or `skip<TAB>RECORD<TAB>SUGGESTION` lines. A candidate that is not an installed record name, or an unrecognised list, gives `skip` with the suggestion `-`. The suggestion for a tagged record is `[0-9]+<TAG>`, for an untagged one its name.
  - `root_blacklist_lost COPY` — prints every non-comment, non-blank line of `COPY` that is not a line of `$CY_ETC/slackpkg/blacklist`.

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-guard.sh`: a candidate `foo-1.0-x86_64-1_test` → `skip` with `[0-9]+_test`; `grantlee-5.3.1-x86_64-2` with the record `l/grantlee-5.3.1-x86_64-2.txz:  Removed.` → `run`; the same with the record for build 1 → `skip` with `grantlee`; with the name in `pkglist` → `skip`; a comment line `  Removed: libgrantlee.so.5` alone → `skip`; Review Focus 2: `gst-plugins-base-1.0-x86_64-1` with its exact record → `run`; two candidates, one former stock and one tagged → one `skip` line and no `run`; `No packages match` → `nothing`; output without the markers → `skip` with `-`; `root_blacklist_lost` with a copy holding `[0-9]+_csb` that the current file lacks prints that line, and prints nothing when only comments differ.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the functions.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Guard clean-system and report lost blacklist lines"`. Tick "Guard clean-system at the point of use" and "Compare the slackpkg configuration files".

---

### Task 8: Kernel change and GRUB check

**Files:**
- Modify: `src/slack-update-root.in`
- Create: `tests/test-cycle-kernel.sh`

**Interfaces:**
- Produces:
  - `root_kernel_records` — prints the records of `$CY_PKG_DB` whose `FILE LIST:` has a line starting `boot/vmlinuz`, each followed by a tab and the `<ver>` of its `lib/modules/<ver>/` line. The root phase saves this output as `kernel-before` in the run directory at the start of the run (Task 9).
  - `root_kernel_check BEFORE_FILE` — compares `BEFORE_FILE` with the current `root_kernel_records`. Prints `none` when they are the same. Otherwise checks, for the version in the new record's `lib/modules/<ver>/` entry: `$CY_BOOT/grub/grub.cfg` newer than the new record's file in `$CY_PKG_DB`; a line of `grub.cfg` whose first word is `linux` contains `<ver>`; `$CY_MODULES/<ver>` is a directory; `$CY_BOOT/initrd-<ver>.img` exists. Prints `ok`, or asks `cycle_ask "Run update-grub now?"`, runs `$CY_UPDATE_GRUB`, checks again and prints `fixed`, `failed` (with the failing points on following lines) or `declined`.

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-kernel.sh`: no change → `none`; a new `kernel-generic-7.4.0-x86_64-1` with a current `grub.cfg`, modules and initrd → `ok`, and `update-grub` was not run; a stale `grub.cfg` (older `touch -d`) → the question is asked; answer `y` and a fake `update-grub` that refreshes `grub.cfg` → `fixed`; answer `y` and a fake that does nothing → `failed` naming `grub.cfg`; no answer → `declined`; missing `lib/modules/7.4.0` → `failed` naming it; a change only in `kernel-headers` (no `boot/vmlinuz*`) → `none`.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the functions.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Detect a kernel change and check GRUB after it"`. Tick "Detect a kernel change", "After a kernel change with GRUB" and "Run update-grub, with confirmation".

---

### Task 9: The root phase run

**Files:**
- Modify: `src/slack-update-root.in`
- Create: `tests/test-cycle-root.sh`

**Interfaces:**
- Consumes: Tasks 2 to 8.
- Produces:
  - `slack-update-root run [--no-clean-system] [--accepted=CODE[,CODE...]]` — the flow of the spec, steps 2 to 7: refusals (exit 3) for the environment, the gate, a held lock and every `block`; then every `warn` whose code is not in `--accepted` asked with `cycle_ask` (a "no" ends with exit 3 before `run-state` is written). `--accepted` holds the warnings the user already confirmed in the front end; an unknown code in it is a usage error (64); `run-state` `in-progress`; the run directory with `packages-before`, `kernel-before`, copies of `blacklist`, `mirrors` and `slackpkg.conf`, and `journal`; `update` (via `root_update`); the new ChangeLog lines (lines of the new `ChangeLog.txt` before the first line of the copy taken before `update`), shown with `less` when stdout is a terminal and printed otherwise, then `cycle_ask "Continue with the upgrade?"` ("no" is `cancelled` at `update`); `install-new`; `upgrade-all` with one rerun on `self-upgrade` after the pre-flight in `root` mode; lost blacklist lines; `clean-system` by `root_guard` unless `--no-clean-system` (result `skipped` with the reason); the kernel check always; then `run-state` with the result, `ended`, every `result_*` and `reason_*`, `restart_needed`, `dotnew`, and `last_release_*` only for `completed` or `completed-with-warnings` (read again at the end); pruning of `run-*` directories beyond 50.
  - A failed or cancelled step stops the slackpkg steps; a declined step does not.
  - The journal has one line per step: `<ISO time><TAB><step><TAB><command><TAB><exit><TAB><seconds><TAB><result><TAB><packages changed>`.
  - SIGINT: the handler sets a flag; the running slackpkg gets the signal from the terminal; after it returns, the step is `cancelled`. SIGTERM and SIGHUP do the same.
  - Exit code: 0 completed, 1 completed with warnings, 2 failed or cancelled, 3 refused.

- [ ] **Step 1: Write the failing tests** in `tests/test-cycle-root.sh` with the fake slackpkg programmed per step: a full run with one new package, one upgrade and one former stock candidate → exit 0, `run-state` `completed`, every result in it, the journal has five lines, `last_release_installed=current`; `install-new` declined → the later steps still run; `upgrade-all` failed → `clean-system` not called (absent from `calls.log`), the kernel check still ran, exit 2, state `failed`, step `upgrade-all`; exit 50 then 0 → `upgrade-all` called twice, `done`; exit 50 twice → `failed`; a tagged candidate → `clean-system` not run, result `skipped`, exit 1; `--no-clean-system` → not called, `skipped`; the ChangeLog question answered no → `cancelled` at `update`, nothing after it called, `last_release_*` unchanged; Review Focus 3: stdin closed at the first warning → exit 3 and no `run-state` written; a second run while the lock is held → exit 3 before anything; Review Focus 4: with 50 `run-*` directories and a file `notes` in the log directory, a run leaves 50 `run-*` directories (the oldest name gone) and `notes`; a SIGINT sent during a fake `upgrade-all` that sleeps → `cancelled` at `upgrade-all`.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** `root_main` and the run.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Run the slackpkg cycle in the root phase"`. Tick "Implement the privilege model", "Record the installed package list", "Show the new ChangeLog entries", "Evaluate the kernel change … even when an earlier step failed" and "Write a run journal".

---

### Task 10: The front end: `upgrade` and `attach`

**Files:**
- Modify: `src/slack-update.in` (usage, dispatch, new `upgrade_` functions)
- Create: `tests/test-upgrade.sh`

**Interfaces:**
- Consumes: the root phase (Task 9), `broken --tsv`, `check`.
- Produces:
  - `upgrade_main ARGS` — options `--sudo`, `--no-clean-system`, any other argument → 64. Refuses with exit 3: effective user 0, `SLACK_UPDATE_*` variables set outside test mode, a held run lock, any `block` of `cycle_preflight user` (each printed). Prints the `info` lines and asks each `warn` with `cycle_ask` (a "no" is exit 3); the confirmed codes are passed to the root phase as `--accepted`. Then runs `$CY_TMUX -L slack-update -f /dev/null new-session -s slack-update <absolute path of itself> upgrade --in-session [options]` with `TMUX` removed from its environment. After it returns: if `has-session -t slack-update` succeeds, prints that the run goes on and how to attach, exit 0; otherwise exits with the number in `$STATE/upgrade-exit` (2 when missing).
  - `upgrade --in-session [options]` (hidden) — phase 1: `broken --tsv` into `$STATE/upgrade-broken-before` (exit 2 → `cycle_ask` whether to continue without the comparison); phase 2: `su root -c "<root phase> run [--no-clean-system] [--accepted=…]"` or `sudo -- <root phase> run …` with the same arguments, with SIGINT ignored by the front end while it waits; phase 3: `broken --tsv` again, the new findings (lines whose first four fields, for kinds other than `bundled-lib`, are not in the first result), `check`, the summary from `run-state`, the exit code (the root phase's code, raised to at least 1 by a new finding), written to `$STATE/upgrade-exit`; then "Press Enter to close." and one read.
  - `attach_main ARGS` — `$CY_TMUX -L slack-update attach -t slack-update` with `TMUX` removed; when `has-session` fails, "No run is in progress." and exit 3.

- [ ] **Step 1: Write the failing tests** in `tests/test-upgrade.sh`, with fake `tmux`, `su` and `sudo` and the real root phase built: a full run → exit 0, `su` was called with `root -c` and the root phase path, the summary names every step; `--sudo` → `sudo` called and `su` not; `--no-clean-system` reaches the root phase; a `reboot-pending` warning answered `y` in the front end is passed as `--accepted=reboot-pending` and not asked again (one question in the output); run as a fake effective user 0 → exit 3, `su` not called; a `block` (two mirrors) → exit 3, `su` not called, the reason printed; held run lock → exit 3, `su` not called; a breakage finding present before and after → not reported as new and exit 0; a new `missing-lib` finding after → reported, exit 1; `broken` exit 2 before with answer no → exit 3, `su` not called; after the run, `status` shows the result of the check made at the end (the fake `check-updates` call count went up by one); `has-session` answering 0 → exit 0 with the attach hint; `attach` with no session → exit 3; `upgrade extra` → 64.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the functions and the usage text.
- [ ] **Step 4: Run** `make check`. Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "Add the upgrade and attach commands"`. Tick "Keep the run alive when the terminal or the session closes", "Run the breakage check from Milestone 1 before and after", "End each run with a summary" and "Make the script safe against being replaced while it runs" (both scripts end in `main "$@"`; add a test that replaces `build/slack-update-root` while a fake step sleeps and checks that the run ends normally).

---

### Task 11: `check` and `watch` respect the run

**Files:**
- Modify: `src/slack-update.in` (`update_check_once`, `update_due`, `check_main`)
- Modify: `tests/test-check.sh`, `tests/test-watch.sh`

**Interfaces:**
- Consumes: `cycle_lock_held`, `cycle_state_read`.
- Produces:
  - `update_check_once` returns 3 without running slackpkg or touching `status` and `check.log` when `cycle_lock_held` succeeds. `check` then prints "A run of slack-update upgrade is in progress; no check was made." and exits 2. `watch` skips that wake.
  - `update_due NOW` also succeeds when `RS_ENDED` is a number greater than `ST_CHECKED`. `WATCH_MIN_GAP` still applies.

- [ ] **Step 1: Write the failing tests**: with the lock held by a background `flock -x` on the fixture's `run.lock`, `check` exits 2, `calls.log` has no `check-updates`, `status` is unchanged; a `watch` run over two wakes with the lock held makes no call and no `check.log` line; with `run-state` `ended` newer than `checked` and the normal wait not over, the next wake runs a check.
- [ ] **Step 2: Run** `make check`. Expected: FAIL.
- [ ] **Step 3: Implement** the changes. The update tests need `SLACK_UPDATE_TEST_MODE=1` and `SLACK_UPDATE_ROOT` from `update_fixture_new` so the lock path is inside the fixture; add them there.
- [ ] **Step 4: Run** `make check`. Expected: PASS, and every Milestone 2 test still passes.
- [ ] **Step 5: Commit** — `git commit -m "Skip the update check while a run holds the lock"`. Tick "Make check and watch skip their check".

---

### Task 12: `make check-root` with the real slackpkg

**Files:**
- Create: `tests/check-root.sh` (from `prototype/make-slackpkg-fixture.sh`, which is then deleted)
- Modify: `Makefile` (target `check-root`, `SHELL_SOURCES`)

**Interfaces:**
- Consumes: the whole root phase.
- Produces:
  - `make check-root`, run as root: refuses with a message when the effective user is not 0. Creates a root-owned directory with `mktemp -d`, builds there a test copy of the root phase with `CY_BUILT_TEST_ROOT` set to a separate root inside that directory and `CY_BUILT_UPDATE_GRUB` set to a fake inside it, builds the fixture mirror and the separate root (`file://` mirror, `DIALOG=off`, `CHECKGPG=off`), and runs the copy with answers on stdin. Prints `ok` / `not ok` lines like `make check` and removes the directory.
  - Fixture content: a new package marked "Added." in the ChangeLog, an upgrade, a `blacklist.new` that lacks one line, a fake kernel package with a stale `grub.cfg`, a `slackpkg` package of a higher version (exit 50), a package with an untested tag, and an untagged package matching a `Removed.` line.
  - Checks: the run ends `completed-with-warnings`; `upgrade-all` was run twice; the lost blacklist line is in the summary; the kernel check asked about `update-grub` and the fake ran; the tagged package made the guard skip `clean-system`; a second run after removing the tagged package lets `clean-system` remove only the former stock package; the real `/var/lib/pkgtools/packages` and `/var/lib/slackpkg` are unchanged (compare listings before and after); the installed-style root phase (the normal build) run as root with `SLACK_UPDATE_SLACKPKG` set exits 3.

- [ ] **Step 1: Write** `tests/check-root.sh` with the checks above.
- [ ] **Step 2: Run** `make check` (lint covers the new file). Expected: PASS.
- [ ] **Step 3: Ask the author to run** `sudo make check-root` in a terminal. Expected: every line `ok`. Record the result in `docs/verified-facts.md` (facts 18b, 25b and 25c are the starting point) with the date.
- [ ] **Step 4: Commit** — `git commit -m "Add make check-root, the cycle test in a separate root"`. Tick "Turn that fixture into the cycle tests".

---

### Task 13: Documentation

**Files:**
- Modify: `README.md`, `BUILD.md`, `ROADMAP.md`

- [ ] **Step 1: Write** in `README.md`: `upgrade` and `attach`, the options, every command the tool runs as root (`slackpkg update`, `check-updates`, `install-new`, `upgrade-all`, `clean-system` with and without `-dialog=off -batch=on -default_answer=n`, `update-grub`), every confirmation it asks for, how to skip one step (confirm the dialog with nothing selected) and that Cancel stops the run, the exit codes, the files of the spec's table, and what each line of the summary means.
- [ ] **Step 2: Write** in `BUILD.md`: `LIBEXECDIR`, the root phase in the install table and the source layout, `make check-root` and why it needs root.
- [ ] **Step 3: Run** `make check`. Expected: PASS.
- [ ] **Step 4: Commit** — `git commit -m "Document the upgrade cycle"`. Tick "Document in README.md every command the tool runs as root".

The exit criteria of the spec are checked on the test machine after this task, with the author, following `BUILD.md` ("Tests that need root") for the ones that need a snapshot. They are not part of this plan.
