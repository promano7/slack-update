# D41: the kernel check of an edited ELILO entry before a restart Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** With versions in the names of `elilo.conf`, a run after the copy and
the edit that slack-update gave, and before a restart, ends the kernel check
`ok` when they are right and `failed` when one is half done, instead of
`unchecked`.

**Architecture:** `elilo_follow` (`src/elilo-common.sh`) today takes the
package of `run-state` only while the names of the default entry are those of
`run-state`; with other names a complete image needs `elilo_booted`, which a run
before the restart never has. A new function `elilo_renamed` recognises the
names that the advice gave (same directory as the old file, the base name of the
installed kernel of the package or `initrd-VERSION.img`); then the image follows
the package of `run-state` whatever its content, `run-state` gets the new names,
and the check that exists today (`root_elilo_judge`) says `ok` or `failed`.

**Tech Stack:** Bash, the shell tests in `tests/`.

**Spec (short design, approved by the author on 2026-12-06, option A):**

- The default entry follows the package P of `run-state` with other names than
  those of `run-state`, without `elilo_booted`, when: `run-state` names P and
  `elilo_target P` gives one record (version V); at least one of the old names
  (`RS_ELILO_FILES`) has a version (the regex of `elilo_copy_possible`); each
  file of the entry is, without regard to case, its old name or the new name
  that the advice gives: the directory of the old one with the base name of the
  kernel of P (`ET_KERNEL`) or `initrd-V.img`; the `root=` is that of this system
  (checked before, as today).
- Then it follows P whatever is in the files: complete → `ok`; a half edit or a
  file copied wrong → `failed`, with the `cp` that is missing.
- Any other names → `unchecked` as today, with what was found (Task 9c).
- **[Claude's call]** A new file that is not there (edited, not copied) stays
  `unchecked`: without it there is no SHA-256 for `run-state`. Same for
  unreadable files.
- **[Claude's call]** An entry without an initrd that gets one is not in the
  rule.
- **[Claude's call]** When, after the edit, a file still has to be copied, the
  advice of `failed` gives the `cp` to the name the entry already has, and does
  not say again to edit `elilo.conf`.
- Texts: the `ADVICE_AFTER` of the edit case; the manual, `CHANGELOG.md`,
  `ROADMAP.md` (D41 to the decision log), and an **[author] 2026-12-06** entry in
  `docs/design/milestone-11-elilo.md`.

## Global Constraints

- All text, code and commit messages in English.
- Commits as `promano7 <promano7@users.noreply.github.com>`, with no
  attribution trailer; rebuild the bundle after each commit.
- Never run `tests/check-root.sh`; `make check` is the gate.

## Review Focus

- Names in another case than the advice gave (`/EFI/SLACKWARE/VMLINUZ-7.3.6`):
  they are the same names for ELILO, so the rule takes them (Task 1 test).
- An entry with versions in its names whose run-state package is not installed
  any more, or installed twice: no rule, `unchecked` as today (Task 1 test).
- A file of the edited entry in another directory than the old one (the kernel
  copied to the root of the partition): not the advice's name, `unchecked`
  (Task 1 test).
- Old names without a version and new ones with it (`vmlinuz` →
  `vmlinuz-7.3.6`): the advice never gave that, so `unchecked` (Task 1 test).
- The pre-flight (`cycle_pf_elilo`) after the edit: it follows P now, so it says
  `elilo-manual` with "has a version in its name", not the "not started from the
  default entry" text. No new test: the path is that of a followed image.

---

### Task 1: The default entry follows the package after the advised edit

**Files:**
- Modify: `src/elilo-common.sh` (`elilo_follow`, about line 1061;
  `elilo_copy_possible`, about line 1211)
- Test: `tests/test-elilo-follow.sh` (after the block "Run-state is about the
  files of the default image", about line 785)

**Interfaces:**
- Produces: `elilo_has_version FILE` - succeed when FILE (a full path on the
  EFI partition) has a version (digits, a dot, digits) in its name from the
  ELILO directory, else from the root of the partition. `elilo_copy_possible`
  uses it in place of its own test.
- Produces: `elilo_renamed PACKAGE` - after `elilo_files` and with `EL_DIR`
  known: succeed when the files of the default image are the old ones of
  `RS_ELILO_FILES` or the new names of the advice for the one installed record
  of PACKAGE, at least one old name has a version, and the entry has an initrd
  exactly when the old one had. It calls `elilo_target PACKAGE`.

- [ ] **Step 1: Write the failing tests**

A helper `renamed_entry KERNEL INITRD` in the test writes `elilo.conf` with one
image `KERNEL`, `initrd=INITRD`, `root=/dev/sda2`, and run-state is
`fresh_follow kernel-generic "${SUMS_V}" /EFI/Slackware/vmlinuz-7.3.4:/EFI/Slackware/initrd-7.3.4.img`
over ESP files of those names (old content `kernel 7.3.4` / `initrd 7.3.4`),
then `new_kernel` (7.3.6), and `other_booted` with the old name. Assertions:

```bash
follow "renamed, the copy and the edit" kernel-generic \
	"$(sum 'kernel 7.3.6'):$(sum 'initrd 7.3.6')" \
	/EFI/Slackware/vmlinuz-7.3.6:/EFI/Slackware/initrd-7.3.6.img
follow "renamed, only the image= line" kernel-generic \
	"$(sum 'kernel 7.3.6'):${SUM_I}" /EFI/Slackware/vmlinuz-7.3.6:/EFI/Slackware/initrd-7.3.4.img
follow "renamed, a new name with other content" kernel-generic ...   # 'mine' in vmlinuz-7.3.6
follow "renamed, in another case" kernel-generic ...                  # VMLINUZ-7.3.6 in conf
follow "renamed, the new kernel is not there" ""                      # EF_WHY: cannot be read
follow "renamed, another directory" ""                                # /vmlinuz-7.3.6
follow "renamed, a name of one's own" ""                              # vmlinuz-7.3.6-mine
follow "renamed, old names without a version" ""                      # run-state vmlinuz:initrd.gz
follow "renamed, the package is not installed" ""
follow "renamed, two records of the package" ""
follow "renamed, an initrd that run-state did not have" ""
```

The cases with `""` keep today's reasons (`assert_contains` on `EF_WHY` for the
first two).

- [ ] **Step 2: Run them to see them fail**

Run: `bash tests/test-elilo-follow.sh 2>&1 | grep -c '^not ok'`
Expected: the first four `renamed` cases fail (they follow none today).

- [ ] **Step 3: Implement `elilo_has_version` and `elilo_renamed`, and use them
  in `elilo_follow`**

In `elilo_follow`, when the folded names differ from `RS_ELILO_FILES` and
`elilo_renamed "${RS_ELILO_PACKAGE}"` succeeds, the package is
`RS_ELILO_PACKAGE`, before the branches on sums and `EI_STATE`; unreadable
sums still give "its files cannot be read".

- [ ] **Step 4: Run the tests to see them pass**

Run: `bash tests/test-elilo-follow.sh 2>&1 | tail -3` and
`bash tests/test-elilo-copy.sh 2>&1 | tail -3`
Expected: no `not ok`.

- [ ] **Step 5: Commit**

```bash
git add src/elilo-common.sh tests/test-elilo-follow.sh
git commit -m "Follow the package of run-state after the edit of elilo.conf that the advice gave (D41)"
```

### Task 2: The check and its texts before the restart

**Files:**
- Modify: `src/slack-update-root.in` (`root_elilo_possible`, about line 708)
- Modify: `src/elilo-common.sh` (`elilo_advice_text`, about line 1471)
- Test: `tests/test-elilo-check.sh`, `tests/test-elilo-copy.sh` (the advice)

**Interfaces:**
- Consumes: `elilo_renamed` and the following of Task 1.

- [ ] **Step 1: Write the failing tests**

Through the root phase's check, as the existing versions-case tests do:

- copy and edit right, other image booted → verdict `ok` with reason
  `ELILO boots the installed kernel 7.3.6, with its modules and initrd`;
  `run-state` has `elilo_files=/EFI/Slackware/vmlinuz-7.3.6:/EFI/Slackware/initrd-7.3.6.img`.
- only the `image=` line edited → `failed`, points with
  `.../initrd-7.3.4.img is not a copy of .../initrd-7.3.6.img`, and the point
  `slack-update does not copy the files: initrd-7.3.4.img has a version in its name, so ... must name the new ones`.
- the image renamed and copied, the initrd renamed and copied wrong → `failed`;
  the point about the version is `slack-update does not copy the files:
  initrd-7.3.6.img has a version in its name` (no "must name": it names them).
- the advice of that last case: `cp /boot/initrd-7.3.6.img /boot/efi/EFI/Slackware/initrd-7.3.6.img`
  and its `cmp`, and no line with `Edit` or `Then edit`.
- the advice of the edit case (`ADVICE_AFTER`): contains `If it says ok, the copy and the edit are right, and only the restart is left`
  and does not contain `unchecked because this system was not booted`.

- [ ] **Step 2: Run them to see them fail**

Run: `bash tests/test-elilo-check.sh 2>&1 | grep '^not ok'`, same for
`test-elilo-copy.sh`. Expected: the new cases fail.

- [ ] **Step 3: Implement**

- `root_elilo_possible`: add `, so CONF must name the new ones` only when a
  file to be copied (`RE_DESTS`/`RE_SOURCES` of `root_elilo_plan`, or the
  "is not a copy" pairs) has a name other than the base name of its source.
- `elilo_advice_text`: with `version=1`, when every `dests[i]` already has the
  base name of `sources[i]`, the copy is plain (`cp SOURCE DEST`) and no edit
  line is given.
- The new `ADVICE_AFTER` of the edit case: "When you are done, and before you
  restart the machine, run AGAIN. If it says ok, the copy and the edit are
  right, and only the restart is left. If it says failed, do what it says. If
  it says unchecked, a file is missing or the entry names other files: run the
  cmp commands above again, which must print nothing, and check that the LINES
  of the default entry of CONF VERB TEXT."

- [ ] **Step 4: Run `make check`**

Run: `make check 2>&1 | tail -5`
Expected: `0` failures (7909 + the new ones).

- [ ] **Step 5: Commit**

```bash
git add src/slack-update-root.in src/elilo-common.sh tests/test-elilo-check.sh tests/test-elilo-copy.sh
git commit -m "Say ok or failed before the restart after the advised edit of elilo.conf (D41)"
```

### Task 3: Documents

**Files:**
- Modify: `docs/design/milestone-11-elilo.md` (after the **[author] 2026-12-04** entry)
- Modify: `ROADMAP.md` (D41 leaves "Open decisions"; a line in the decision log)
- Modify: `docs/manual.md` (about lines 1073-1085 and 1143-1150)
- Modify: `CHANGELOG.md` (Unreleased)

- [ ] **Step 1: Write the texts**

The manual says: with versions in the names, a run before the restart after
the copy and the edit that the texts gave ends `ok` when both are right and
`failed` when one is half done; other names, or a new file that is not there,
end `unchecked` as before.

- [ ] **Step 2: Check that no text still says the old rule**

Run: `grep -n "cannot end .ok." docs/manual.md`
Expected: nothing.

- [ ] **Step 3: Commit**

```bash
git add docs/design/milestone-11-elilo.md ROADMAP.md docs/manual.md CHANGELOG.md
git commit -m "Document D41: the kernel check of an edited ELILO entry before a restart"
```
