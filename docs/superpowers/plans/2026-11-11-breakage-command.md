# Breakage Command Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the `slack-update broken [--tsv]` command, which reports every broken third-party package, fails closed with exit 2, names the package that used to ship a missing library, and marks findings new or known against a baseline it keeps by itself.

**Architecture:** All code goes in the existing single Bash script `src/slack-update.in`, as functions prefixed `broken_`. A scan writes raw findings to a temporary file; later stages enrich that file (origin, mark) and print it as TSV or as the report for people. Tests run on fixtures built at test time in a temporary directory, through environment overrides for every path and for `ldd` and `python3`.

**Tech Stack:** Bash (stock Slackware), coreutils, `ldd` from glibc, the project's own test runner (`tests/run-tests.sh`, `tests/lib.sh`), `make check`.

**Spec:** `docs/design/milestone-1b-breakage-command.md`. Read it before any task; where this plan and the spec differ, the spec is right.

## Global Constraints

- All code, comments, messages, docs and commit messages are in English.
- Licence header GPLv3+ ("Copyright (C) 2026 promano7"), copied from an existing file, on every new file.
- Commits are authored by the repository's configured identity (`promano7`). No `Co-Authored-By` trailer, no "Generated with" line.
- Only stock Slackware tools at run time. `shellcheck` and `gcc` are used by tests only when installed.
- Every shell file passes `bash -n` and, when installed, `shellcheck --shell=bash` (the `make lint` target). New test helper files are added to `SHELL_SOURCES` in the `Makefile`.
- Error and warning lines on standard error start with `slack-update: `.
- Exit codes: 0 no broken package, 1 at least one, 2 check not completed, 64 wrong command line.
- On exit 2 the command prints the reason, then `slack-update: The breakage check was not completed.`, prints nothing on standard output, and does not touch the state files.
- `ldd` runs with `LC_ALL=C`.
- The command never writes outside the state directory and its own temporary files (removed on exit).

## Review Focus

1. A package file path containing spaces: it must be checked and reported with the space intact. Test in Task 2.
2. A state directory that cannot be written: the command warns and keeps the exit code of the check. Test in Task 4.
3. `XDG_STATE_HOME` set to a relative path: ignored, the default under `$HOME` is used. Test in Task 4.
4. A package record with no `FILE LIST:` line: counted as a package with no files, not a failure. Test in Task 2.
5. The same missing library needed by two files of one package, and the same finding seen twice: one line per file, no duplicate lines. Test in Task 2.

---

### Task 1: Command line, configuration and fail-closed preconditions

**Files:**
- Modify: `src/slack-update.in` (usage text, `main` dispatch, new `broken_*` functions)
- Modify: `Makefile` (`SHELL_SOURCES` gains `tests/broken-fixture.sh` and `tests/fake-ldd.sh`)
- Create: `tests/broken-fixture.sh` (fixture helpers, sourced by test files)
- Create: `tests/fake-ldd.sh` (stand-in for `ldd`)
- Create: `tests/test-broken-cli.sh`

**Interfaces:**
- Produces, in `src/slack-update.in`:
  - Constants `EXIT_CLEAN=0`, `EXIT_BROKEN=1`, `EXIT_FAILED=2` (next to the existing `EXIT_USAGE=64`).
  - `broken_main ARGS...` — parses arguments, runs the check, exits with the final code. Sets global `BROKEN_TSV=0|1`.
  - `broken_fail MESSAGE` — prints `slack-update: MESSAGE` and the "not completed" line on stderr, exits 2.
  - `broken_config` — sets globals from the environment: `BROKEN_ROOT` (from `SLACK_UPDATE_ROOT`, default `/`, stored without a trailing slash, so `/` becomes empty), `BROKEN_PKG_DB`, `BROKEN_STOCK_LIST`, `BROKEN_REMOVED_DB`, `BROKEN_LDD`, `BROKEN_PYTHON`, with the defaults of the spec's "Overrides for tests" table.
  - `broken_preflight` — fails closed (via `broken_fail`) when: effective user id is 0; `BROKEN_PKG_DB` is not a listable directory; `BROKEN_STOCK_LIST` is not readable or yields no name; `BROKEN_LDD` or `BROKEN_PYTHON` is not found (`command -v`); the Python version is not `^[0-9]+\.[0-9]+$`. Sets globals: associative array `BROKEN_STOCK_NAMES` (name → 1, second field of each pkglist line) and `BROKEN_PYTHON_VERSION`.
- Produces, in `tests/broken-fixture.sh` (all later test files use these):
  - `fixture_new` — creates a temp dir `FIXTURE` with `root/`, `packages/`, `removed/`, `state/`, `ldd/`; exports `SLACK_UPDATE_ROOT`, `SLACK_UPDATE_PKG_DB`, `SLACK_UPDATE_STOCK_LIST` (`$FIXTURE/pkglist`, created empty), `SLACK_UPDATE_REMOVED_DB`, `SLACK_UPDATE_LDD` (the absolute path of `tests/fake-ldd.sh`), `SLACK_UPDATE_PYTHON` (`$FIXTURE/python3`, a script that prints `3.12`), `XDG_STATE_HOME=$FIXTURE/state`, `FAKE_LDD_DIR=$FIXTURE/ldd`; installs an EXIT trap that restores permissions (`chmod -R u+rwx`) and removes `FIXTURE`.
  - `fixture_stock NAME...` — appends `slackware64 NAME 1.0 x86_64 1 NAME-1.0-x86_64-1 ./slackware64/a txz` to the pkglist.
  - `fixture_package FULLNAME ENTRY...` — writes `packages/FULLNAME` with a `PACKAGE NAME:` header line and a `FILE LIST:` section listing each ENTRY (relative, like `usr/bin/foo` or `usr/lib64/python3.11/`); creates each entry under `root/` (directories for entries ending in `/`, plain text files otherwise).
  - `fixture_elf PATH` — overwrites `root/PATH` so it starts with `\x7fELF`.
  - `fixture_ldd PATH OUTPUT [STATUS]` — makes `fake-ldd.sh` print OUTPUT and exit STATUS (default 0) for `root/PATH`.
  - `fixture_removed RECORD ENTRY...` — writes `removed/RECORD` with a `FILE LIST:` section.
  - `run_broken ARGS...` — runs `"$SLACK_UPDATE" broken ARGS...`, sets `OUT`, `ERR`, `STATUS`.
- `tests/fake-ldd.sh FILE`: key is FILE with every `/` replaced by `_`; prints `$FAKE_LDD_DIR/KEY.out` if it exists, else a tab and `linux-vdso.so.1 (0x00007ffc00000000)`; exits with the content of `KEY.status` if it exists, else 0.

- [ ] **Step 1: Write the failing tests** in `tests/test-broken-cli.sh` (source `lib.sh` and `broken-fixture.sh`; each case calls `fixture_new` in a subshell or resets state):

```bash
# usage
run_broken --bogus;          assert_equal "unknown option exits 64" 64 "$STATUS"
run_broken --tsv --tsv;      assert_equal "repeated option exits 64" 64 "$STATUS"
run_broken extra;            assert_equal "extra argument exits 64" 64 "$STATUS"
out=$("$SLACK_UPDATE" --help); assert_contains "help lists broken" "broken" "$out"
# fail closed
SLACK_UPDATE_STOCK_LIST=$FIXTURE/none run_broken
assert_equal "missing stock list exits 2" 2 "$STATUS"
assert_contains "names slackpkg update" "slackpkg update" "$ERR"
assert_contains "says not completed" "The breakage check was not completed." "$ERR"
assert_equal "nothing on stdout when failed" "" "$OUT"
# empty pkglist (fixture_new creates it empty) -> 2
SLACK_UPDATE_PKG_DB=$FIXTURE/none run_broken;      assert_equal "missing package db exits 2" 2 "$STATUS"
SLACK_UPDATE_LDD=/nonexistent/ldd run_broken;      assert_equal "missing ldd exits 2" 2 "$STATUS"
SLACK_UPDATE_PYTHON=/nonexistent/python3 run_broken; assert_equal "missing python exits 2" 2 "$STATUS"
# a python3 stub printing "garbage" -> 2
# a clean fixture (one stock name, no third-party package) -> 0
```

- [ ] **Step 2: Run** `make check`. Expected: the new test file fails (`broken` is an unknown argument, exit 64 where 2 or 0 is expected).

- [ ] **Step 3: Implement** `broken_main`, `broken_fail`, `broken_config`, `broken_preflight`, the dispatch in `main` (`broken) shift; broken_main "$@" ;;`) and the usage text line `broken [--tsv]  report third-party packages that an upgrade has broken`. For now `broken_main` exits 0 after the preflight. Write the fixture helpers and `fake-ldd.sh`; add both to `SHELL_SOURCES`.

- [ ] **Step 4: Run** `make check`. Expected: all tests pass, lint clean.

- [ ] **Step 5: Commit** — `git add -A src tests Makefile && git commit -m "Add the broken command line and its fail-closed preconditions"`

---

### Task 2: The scan and the TSV output

**Files:**
- Modify: `src/slack-update.in`
- Create: `tests/test-broken-scan.sh`

**Interfaces:**
- Consumes: Task 1 globals and fixture helpers.
- Produces:
  - `broken_package_name FULL` — prints FULL without its last three `-` fields.
  - `broken_scan FINDINGS_FILE` — appends lines `KIND<TAB>FULLNAME<TAB>PATH<TAB>DETAIL` (PATH without the `BROKEN_ROOT` prefix; DETAIL is the library for `missing-lib`/`bundled-lib`, `python=X.Y` with the system version for `python-dir`), then sorts the file unique. Sets globals `BROKEN_COUNT_PACKAGES` and `BROKEN_COUNT_ELF`. Fails closed for an unreadable file, an unsearchable directory, or an `ldd` failure.
  - `broken_report_tsv ENRICHED_FILE` — prints the six-field lines. Until Tasks 3 and 4, `broken_main` fills field 5 with `-` and field 6 with `unknown`.
  - `broken_main` now exits 1 when any `missing-lib` or `python-dir` line exists, else 0.

- [ ] **Step 1: Write the failing tests** in `tests/test-broken-scan.sh`:

```bash
# classes: stock skipped, tagged and untagged non-stock checked
fixture_stock bash
fixture_package bash-5.3-x86_64-1 usr/bin/bash;      fixture_elf usr/bin/bash
fixture_ldd usr/bin/bash $'\tlibgone.so.1 => not found'
fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo;    fixture_elf usr/bin/foo
fixture_ldd usr/bin/foo $'\tlibicuuc.so.78 => not found'
fixture_package bar-2.0-x86_64-1 usr/lib64/python3.11/ usr/lib64/python3.11/site-packages/bar.py
run_broken --tsv
assert_equal "broken exits 1" 1 "$STATUS"
assert_equal "tsv lines" \
"missing-lib	foo-1.0-x86_64-1_SBo	/usr/bin/foo	libicuuc.so.78	-	unknown
python-dir	bar-2.0-x86_64-1	/usr/lib64/python3.11	python=3.12	-	unknown" "$OUT"
# (assert on sorted order exactly as `sort -u` produces it)
```

Further cases, each its own assertion:
- `bundled-lib`: package ships `usr/lib64/muffin/libmuffin-clutter-0.so.0.0.0` and an ELF plugin whose fake ldd says `libmuffin-clutter-0.so.0 => not found` → one `bundled-lib` line, exit 0.
- `ldd` exits 1 with `\tnot a dynamic executable` → no finding, exit 0.
- `ldd` exits 1 with `ldd: something else` → exit 2, ERR names the file.
- A third-party ELF file with mode 000 → exit 2, ERR names the file.
- A listed file under a directory with mode 000 → exit 2, ERR names the file.
- A listed file missing from disk → skipped, exit 0.
- A symlink entry → not passed to ldd (fake ldd for it would report a missing lib; expect exit 0).
- Files under `usr/doc/` with ELF magic → not opened (same technique).
- Review Focus 1: entry `usr/lib64/foo bar/plug.so`, ELF, missing lib → line with the path `/usr/lib64/foo bar/plug.so`.
- Review Focus 4: record with only a `PACKAGE NAME:` line → exit 0.
- Review Focus 5: two ELF files in one package needing the same missing lib → two lines; a duplicate finding never appears twice.

- [ ] **Step 2: Run** `make check`. Expected: FAIL (the command prints nothing and exits 0).

- [ ] **Step 3: Implement** `broken_package_name`, `broken_scan`, `broken_report_tsv`, and wire them into `broken_main` with a temp file from `mktemp` (failure → `broken_fail`), removed by an EXIT trap. Port the prototype's two-pass loop, `SKIP_PREFIXES` regex (copy it verbatim), `ships_library` and `is_elf`. Changes from the prototype: every file is looked up as `"$BROKEN_ROOT/$entry"`; an existing but unreadable file fails closed; for a missing path, walk up to the nearest existing ancestor directory and fail closed if it lacks search permission (`! -x`); `ldd` is `LC_ALL=C "$BROKEN_LDD" "$file" 2>&1`, and a non-zero status fails closed unless the output contains `not a dynamic executable`.

- [ ] **Step 4: Add the real-`ldd` test** to `tests/test-broken-scan.sh`: when `gcc` is installed, in `$FIXTURE` build `libprobe.so.1` (`gcc -shared -fPIC -Wl,-soname,libprobe.so.1`) and a program linked to it, install the program into `root/usr/bin/probe` with a package record, delete the library, unset `SLACK_UPDATE_LDD` (real `ldd`), run, and assert a `missing-lib` line for `/usr/bin/probe` and `libprobe.so.1`. When `gcc` is missing, print `# skipped: gcc not installed` and pass.

- [ ] **Step 5: Run** `make check`. Expected: PASS, lint clean.

- [ ] **Step 6: Commit** — `git commit -m "Move the prototype's checks into the broken command"`

---

### Task 3: Who shipped the missing library

**Files:**
- Modify: `src/slack-update.in`
- Create: `tests/test-broken-origin.sh`

**Interfaces:**
- Consumes: `broken_scan` findings file.
- Produces: `broken_origin LIBRARY` — prints `FULLNAME<TAB>YYYY-MM-DD<TAB>upgraded|removed` for the matching record per the spec ("Who shipped the missing library"), or nothing. Record full name is the record file name with any `-upgraded-*` suffix removed; the date is the `upgraded-` date when present, else the file's modification date (`date -r FILE +%F`). Tag test: the build field (last `-` field of the full name) is only digits. Newest record = latest modification time. A missing or unreadable `BROKEN_REMOVED_DB` prints one warning per run on stderr and yields nothing.
- `broken_main` fills TSV field 5 from its first field for `missing-lib` lines. Task 5 calls it again for the date and the kind; there is no cache.

- [ ] **Step 1: Write the failing tests** in `tests/test-broken-origin.sh`, with one `missing-lib` finding for `libicuuc.so.78`:
  - record `icu4c-78.3-x86_64-1-upgraded-2026-11-11,18:20:42` listing `usr/lib64/libicuuc.so.78.3` → field 5 `icu4c-78.3-x86_64-1`.
  - record `oldicu-1.0-x86_64-1` (removed, no suffix) listing `usr/lib64/libicuuc.so.78` → matches.
  - record `icu4c-78.3-x86_64-1_csb-upgraded-...` (tagged) only → field 5 `-`.
  - two matching records, the older one touched with `touch -d 2026-01-01` → the newer wins.
  - a record listing `usr/lib64/libicuuc.so.789` → no match (only `LIBRARY` or `LIBRARY.` prefix).
  - `SLACK_UPDATE_REMOVED_DB` pointing nowhere → field 5 `-`, exit 1 (the finding), ERR has a warning, no "not completed".

- [ ] **Step 2: Run** `make check`. Expected: FAIL (field 5 is always `-`).

- [ ] **Step 3: Implement** `broken_origin`; call it only when there is at least one `missing-lib` line. Reading every record once with `grep -l` over the directory per missing library is acceptable (2716 records on the test machine).

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Name the package that used to ship a missing library"`

---

### Task 4: Baseline state and marks

**Files:**
- Modify: `src/slack-update.in`
- Create: `tests/test-broken-baseline.sh`

**Interfaces:**
- Consumes: findings file, `broken_package_name`.
- Produces:
  - `broken_state_dir` — prints `$XDG_STATE_HOME/slack-update` when `XDG_STATE_HOME` starts with `/`, else `$HOME/.local/state/slack-update`.
  - `broken_state_valid FILE` — true when FILE is readable and its first line is exactly `slack-update broken state 1`.
  - `broken_state_section FILE NAME` — prints the lines of section `[packages]` or `[findings]`.
  - `broken_state_write FILE PACKAGES_FILE FINDINGS_FILE` — writes the format of the spec (header, `date=` from `date -Iseconds`, sections) to `FILE.tmp.$$` and renames it. Findings are stored as `KIND<TAB>NAME<TAB>PATH<TAB>DETAIL` with NAME from `broken_package_name`.
  - `broken_state_update PACKAGES_FILE FINDINGS_FILE` — the rule of the spec: if `broken-last` is valid and its packages differ from PACKAGES_FILE, copy it to `broken-reference`; then write `broken-last`. `mkdir -p -m 700` the directory. Any failure prints `slack-update: warning: ...` and returns 0.
  - Global `BROKEN_REFERENCE_DATE` (`YYYY-MM-DD HH:MM` from the reference's `date=`, empty when no valid reference).
  - `broken_main` fills TSV field 6: `new`/`known` against `broken-reference`, `unknown` when it is not valid; the comparison key is kind, package name, path, detail. Marks are computed before the state is updated. The current package list is `ls` of `BROKEN_PKG_DB`, sorted.

- [ ] **Step 1: Write the failing tests** in `tests/test-broken-baseline.sh`, with one broken package `foo-1.0-x86_64-1_SBo`:
  - first run → field 6 `unknown`; `state/slack-update/broken-last` exists, first line `slack-update broken state 1`; no `broken-reference`.
  - second run, same packages → still `unknown`, no `broken-reference`.
  - add a package record, run → `broken-reference` now exists and field 6 is `known`.
  - add a second broken package, run → its line `new`, foo's line `known`.
  - run again unchanged → same marks (the reference did not move).
  - rename the broken record to `foo-1.1-x86_64-1_SBo` (rebuilt, still broken) and run → foo `known`.
  - write `garbage` into `broken-reference` → field 6 `unknown`, ERR has a warning, exit code unchanged.
  - a failed run (empty pkglist → exit 2) leaves both files byte-identical (`cmp`).
  - `--tsv` and the plain report both update `broken-last`.
  - Review Focus 2: `chmod 500 state/slack-update` → exit 1 still, ERR has a warning.
  - Review Focus 3: `XDG_STATE_HOME=relative HOME=$FIXTURE/home` → state written under `$FIXTURE/home/.local/state/slack-update`.

- [ ] **Step 2: Run** `make check`. Expected: FAIL.

- [ ] **Step 3: Implement** the functions above and wire them into `broken_main`.

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Keep a baseline and mark findings as new or known"`

---

### Task 5: The report for people

**Files:**
- Modify: `src/slack-update.in`
- Create: `tests/test-broken-report.sh`

**Interfaces:**
- Consumes: the six-field enriched file, the origin date from Task 3, `BROKEN_REFERENCE_DATE`, `BROKEN_COUNT_PACKAGES`, `BROKEN_COUNT_ELF`.
- Produces: `broken_tag FULL` (the last `-` field with its leading digits removed; empty when none) and `broken_report_text ENRICHED_FILE`, used by `broken_main` when `--tsv` is not given.

Fixed copy (other wording is the implementer's, but each item must be present):

```
slack-update: N broken third-party package(s)        # "1 broken third-party package" / "2 broken third-party packages"
PACKAGE (tag _SBo) - new since the check of YYYY-MM-DD HH:MM
PACKAGE (no tag) - already broken at the check of YYYY-MM-DD HH:MM
PACKAGE (tag _csb) - no earlier check to compare with
  /path needs LIBRARY: not found
    it was shipped by FULLNAME, replaced on YYYY-MM-DD
  /dir: files for Python X.Y; the system has Python A.B
No breakage detected by these checks.
Not counted as broken: N librar(y|ies) shipped inside its own package
Checked: N third-party packages, M ELF files.
Not checked: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python
imports, kernel modules.
```

The "replaced on" line is printed only when an origin exists; when the record was removed rather than upgraded, the wording is `removed on`. A package is `new` when any of its findings is new.

- [ ] **Step 1: Write the failing tests** in `tests/test-broken-report.sh`: a clean fixture prints `No breakage detected by these checks.`, the `Checked:` line with the right counts and the `Not checked:` text, and exits 0; a fixture with one SBo `missing-lib` (with origin), one untagged `python-dir`, and one `bundled-lib` prints the header with `2 broken third-party packages`, packages sorted by name, the `(tag _SBo)` and `(no tag)` labels, the `shipped by` line, the Python line, the `Not counted as broken:` section, and exits 1; first-run output says `no earlier check to compare with`; after a package change the marks read `new since the check of` / `already broken at the check of`.

- [ ] **Step 2: Run** `make check`. Expected: FAIL.

- [ ] **Step 3: Implement** `broken_tag` and `broken_report_text`.

- [ ] **Step 4: Run** `make check`. Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Add the report for people to the broken command"`

---

### Task 6: Real-system run and documentation

**Files:**
- Modify: `README.md` (Status, Run, a new "Breakage check" section)
- Modify: `ROADMAP.md` (tick the 1b boxes that landed; Status line)
- Modify: `docs/breakage-journal.md` (one dated note comparing command and prototype)

- [ ] **Step 1: Run on the test machine**, as the normal user: `make && build/slack-update broken; echo "exit=$?"` and `prototype/check-broken.sh scan 2>&1 >/dev/null | head -3`. Expected, matching the 2026-11-11 journal entry: exit 0, `No breakage detected by these checks.`, the muffin plugin under "Not counted as broken", 52 third-party packages and the same ELF count as the prototype. Any difference is investigated before going on. Run it a second time and check that `~/.local/state/slack-update/broken-last` exists and no `broken-reference` was created.

- [ ] **Step 2: Check the root refusal by reading the code.** It cannot be run here: tests and this session never run as root. Say so in the journal note.

- [ ] **Step 3: Document** in `README.md`: the command and `--tsv`, an example of each report, the exit codes table, the "Not checked" list, where the state lives and the rule that moves the reference, and that it never runs as root. Update the Status section (the command now exists). Add a journal note dated 2026-11-11 with the result of Step 1.

- [ ] **Step 4: Update** `ROADMAP.md`: tick the 1b tasks that are done (move, fail closed, report with origin, baseline, clean wording, overridable paths with fixtures, README) and update the Status line.

- [ ] **Step 5: Run** `make check`. Expected: PASS.

- [ ] **Step 6: Commit** — `git commit -m "Document the broken command and record its first real run"`
