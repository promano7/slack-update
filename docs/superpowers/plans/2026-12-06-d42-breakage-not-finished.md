# D42: a breakage check that did not finish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When the breakage check after the upgrade does not finish, the summary
of `slack-update upgrade` says so, and does not say that the check found
problems or tell to rebuild them (fact 214).

**Architecture:** `upgrade_summary` in `src/slack-update.in` turns
`UPGRADE_BREAKAGE` into a local `breakage` that today is 1 both for findings and
for a check that did not finish. It gets a third value, 2, for a check that did
not finish; the warning and the item of "Next" (`upgrade_summary_next`) are
chosen from it. The result of the run (completed with warnings, exit 1) does
not change.

**Tech Stack:** Bash, the shell tests in `tests/`.

**Spec (short design, approved by the author on 2026-12-06):**

- `breakage` in `upgrade_summary`: 0 nothing to say, 1 the check found
  problems, 2 the check did not finish (`UPGRADE_BREAKAGE=failed`).
- With 2 the warning is `the breakage check did not finish`.
- With 2 the item of "Next" is `run slack-update broken: the breakage check
  after the upgrade did not finish, so which packages the upgrade broke is not
  known yet`, and no item says to rebuild. (First `... so packages broken by
  the upgrade may not be shown above`; reworded after the final review, with
  the author's yes of 2026-12-06.)
- Considered and dropped: keeping "rebuild them" with a condition; with the
  check unfinished nothing is known to need a rebuild.
- Docs: `docs/manual.md` (the "Next" list), `CHANGELOG.md` (Unreleased),
  `ROADMAP.md` (D42 leaves the open decisions for the decision log).

## Global Constraints

- All text, code and commit messages in English.
- Commits as `promano7 <promano7@users.noreply.github.com>`, with no
  attribution trailer; rebuild the bundle after each commit.
- Never run `tests/check-root.sh`; `make check` is the gate.

## Review Focus

- A check that did not finish on a run that also has other warnings (a Flatpak
  failure): the reason lists both, separated by `; `. Covered by the code path
  shared with the other warnings; no new test.
- A cancelled or failed run: `warnings` are not added to the reason (as
  today), but the item of "Next" still follows `breakage`; the Ctrl+C test
  pins the completed case only.
- The SBo rebuild advice (`UPGRADE_ADVICE`) is only set for `compared` and
  `uncompared`, so with 2 the advice branch is never taken.

---

### Task 1: The summary of a check that did not finish

**Files:**
- Modify: `src/slack-update.in` (`upgrade_summary_next`, about line 3529;
  `upgrade_summary`, about line 3635)
- Test: `tests/test-upgrade.sh` (block "Ctrl+C after the root phase", about
  line 964)
- Docs: `docs/manual.md` (the summary, about line 1405), `CHANGELOG.md`,
  `ROADMAP.md`

**Interfaces:**
- `upgrade_summary_next STATE BREAKAGE`: BREAKAGE is now 0, 1 or 2; its
  comment says so.

- [ ] **Step 1: Write the failing assertions** in the Ctrl+C block, after
  "it did not finish":

```bash
assert_contains "Ctrl+C in the breakage check after: the warning says it did not finish" \
	"The run completed with warnings: the breakage check did not finish." "$(summary)"
assert_contains "Ctrl+C in the breakage check after: Next says to run broken" \
	"run slack-update broken: the breakage check after the upgrade did not finish, so which packages the upgrade broke is not known yet" \
	"$(summary)"
assert_equal "Ctrl+C in the breakage check after: no problems are claimed" 0 \
	"$(count 'found problems' "$(summary)")"
assert_equal "Ctrl+C in the breakage check after: no rebuild is asked" 0 \
	"$(count 'rebuild' "$(summary)")"
```

- [ ] **Step 2: Run them and see them fail**

Run: `make all && bash tests/test-upgrade.sh 2>&1 | grep -i 'fail\|Ctrl+C in the breakage'`
Expected: the four new assertions FAIL; the rest pass.

- [ ] **Step 3: Implement** in `upgrade_summary`: `failed` (the `*` case)
  sets `breakage=2`; the warning is chosen by value. In
  `upgrade_summary_next`: `[ "$2" -eq 1 ]` keeps the two rebuild items, `2`
  adds the item of the spec.

- [ ] **Step 4: Run the file again**

Run: `bash tests/test-upgrade.sh 2>&1 | tail -3`
Expected: no failure.

- [ ] **Step 5: Docs.** Manual: in the list of "Next", after a check that did
  not finish, "Next" says to run `slack-update broken`, as the packages broken
  by the upgrade may not be shown. CHANGELOG, Unreleased: the summary no
  longer says that the breakage check found problems, nor tells to rebuild,
  when that check did not finish (as after a Ctrl+C). ROADMAP: remove the D42
  row; add a decision log row dated 2026-12-06.

- [ ] **Step 6: Full gate**

Run: `make check 2>&1 | tail -15`
Expected: no failed test file, lint clean.

- [ ] **Step 7: Commit and bundle**

```bash
git add src/slack-update.in tests/test-upgrade.sh docs/manual.md CHANGELOG.md ROADMAP.md docs/superpowers/plans/2026-12-06-d42-breakage-not-finished.md
git commit -m "Do not say the breakage check found problems when it did not finish (D42)"
```

Then the bundle, as in the memory of the commit identity: scratchpad,
`git bundle create <file> HEAD main`, `cp` to pCloud, `cmp`, test clone.
