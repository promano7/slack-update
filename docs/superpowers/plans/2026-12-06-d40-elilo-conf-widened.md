# D40: what slack-update understands of `elilo.conf` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A configuration that ELILO 3.16 was seen to boot on the clone with an
`elilo-x86_64.conf` alone (fact 220), a global `append` (fact 223), a global
`initrd` next to the image's own (fact 224) or CRLF line ends (fact 225) is
understood and followed, instead of "not understood".

**Architecture:** All of it is in the reader of `src/elilo-common.sh`:
`elilo_conf_load` takes `elilo-x86_64.conf` when there is no `elilo.conf` and
drops the carriage returns of a file that is CRLF throughout; `elilo_conf_read`
keeps the value of the global `append` for the `root=` of an image without one
and no longer refuses a global `initrd`. A new `EC_NAME`, the base name of
`EC_FILE`, replaces the fixed word `elilo.conf` in the five reasons that name the
file. The rest of the tool (follow, copy, check, advice) reads `EC_*` as today.

**Tech Stack:** Bash, the shell tests in `tests/`.

**Spec (short design, approved by the author on 2026-12-06):**

- Why: close the open decision D40 with a yes, and follow every `elilo.conf`
  that ELILO 3.16 was seen to boot.
- `elilo-x86_64.conf` alone (fact 220) is read as `elilo.conf` is, and
  `EC_FILE` is its path. With both, `elilo.conf` is read (fact 206), as today.
  With neither, the reason stays `there is no elilo.conf`.
- A global `append` (fact 223) is the `append` of each image that has none of
  its own, for its `root=`. An image with `literal` has no `root=`, as today.
  The reason `the default image has no append of its own` goes.
  **[Claude's call]** The global `append` stands for the image's own in the
  rule of fact 205: its `root=` wins over the image's option `root`; without
  one, the option `root` gives it. Not measured with a global `append`.
- A global `initrd` next to the image's own (fact 224): the image's own wins.
  The reason `the initrd of the default image is not the one above the images`
  goes.
- CRLF (fact 225), option A of the author: when every line that ends with a
  newline ends with CRLF, the carriage returns before the newlines are dropped
  before reading. A file that mixes both stays not understood. **[Final
  review]** Its reason, `a line end of Windows (CRLF)` until then, becomes
  `line ends of Windows (CRLF) on some lines only`, as CRLF alone is read now.
- **[Claude's call]** The last line, without a newline, may end with a
  carriage return or not; that one is dropped too. A file with no newline at
  all is not CRLF.
- Texts, option A of the author ("the real name"): the five reasons that say
  `elilo.conf` say the base name of the file that was read; the advice that
  recognises one of them takes either name.
- Tests with fakes in `make check`. Out of scope: a real run on the clone (the
  author's), the parked items, D41.

## Global Constraints

- All text, code and commit messages in English.
- Work on a branch `d40` from `main`; it is merged by fast-forward after the
  author's review, as D41 was.
- Commits as `promano7 <promano7@users.noreply.github.com>`, with no
  attribution trailer; rebuild the bundle after each commit (scratchpad,
  `git bundle create <file> HEAD main d40`, `cp` to
  `~/pCloudDrive/TEMP/slack-update/slack-update.bundle`, `cmp`, test clone).
- Never run `tests/check-root.sh`; `make check` is the gate.
- What the file holds stays data: compared as fixed text, never sourced.

## Review Focus

- A CRLF file with a carriage return inside a line as well
  (`label=x\ry\r\n`): after the drop, the inner one is still a control
  character, line named (Task 1 test).
- A file that is CRLF except one line, as after an edit with an editor that
  writes LF: refused at the first CRLF line, as today (Task 1 test).
- A global `append` without `root=` and an image with the option `root`: the
  image's `root` gives `root=`, as an `append` of its own without one does
  (fact 205) (Task 2 test).
- `ELILO-X86_64.CONF` in other letters alone: read, and the reasons say the
  name as it is on the partition (Task 3 test).
- A run that began with `elilo.conf` and finds it renamed to
  `elilo-x86_64.conf` with the same content: the same entry, so the same
  verdict as with the file untouched (Task 3 test).

---

### Task 1: CRLF throughout is read

**Files:**
- Modify: `src/elilo-common.sh` (`elilo_conf_load`, about line 546; the
  comment of `elilo_conf_line` if it mentions CRLF)
- Test: `tests/test-elilo-conf.sh` (the block "What is not understood", about
  line 387), `tests/test-elilo-check.sh` (about line 375)

**Interfaces:**
- Produces: `elilo_conf_load` gives `EL_TEXT` without the `\003` (carriage
  return) before each newline, and at the end, when the file is CRLF
  throughout. Nothing else changes.

- [ ] **Step 1: Create the branch** — `git switch -c d40`.

- [ ] **Step 2: Write the failing tests** in `tests/test-elilo-conf.sh`.
  Replace the refusal "a line that ends as in Windows" with:

```bash
# understood and refused add a last "\n" to their content.
understood "CRLF throughout (fact 225)" "0: x,${V},," $'image=vmlinuz\r\nlabel=x\r'
understood "CRLF throughout, with comments and a blank line" "0: x,${V},," \
	$'# c\r\n\r\nimage=vmlinuz # c\r\nlabel=x\r'
refused "CRLF but one line" 1 "line ends of Windows (CRLF) on some lines only" $'image=vmlinuz\r\nlabel=x\nroot=/dev/sda2\r'
refused "LF but one line" 2 "line ends of Windows (CRLF) on some lines only" $'image=vmlinuz\nlabel=x\r\nroot=/dev/sda2'
refused "CRLF and a CR inside" 2 "${CONTROL}" $'image=vmlinuz\r\nlabel=x\ry\r'
# Without the last newline.
printf 'image=vmlinuz\r\nlabel=x\r' >"${CONF}"
reading
assert_equal "CRLF throughout, the last line with CR and no newline" "0: x,${V},," "${GOT}"
printf 'image=vmlinuz\r\nlabel=x' >"${CONF}"
reading
assert_equal "CRLF throughout, the last line without CR or newline" "0: x,${V},," "${GOT}"
printf 'image=vmlinuz\r' >"${CONF}"
refused_now "one line with CR and no newline is not CRLF" 1 "line ends of Windows (CRLF) on some lines only"
```

  Keep "a blank line that ends as in Windows" (line 388): it mixes, and stays
  refused.

- [ ] **Step 3: Run it to see the CRLF-throughout cases fail** —
  `bash tests/test-elilo-conf.sh 2>&1 | grep -E 'FAIL|not ok' | head`.

- [ ] **Step 4: Implement in `elilo_conf_load`**, after the NUL and ff check
  and before `EL_TEXT=${text}`: when `text` has at least one newline and every
  newline has `$'\003'` just before it, drop those `$'\003'`, and one `$'\003'`
  at the very end. Pattern matching on the text as a whole, no loop over lines.

- [ ] **Step 5: Run `bash tests/test-elilo-conf.sh`** — expected: no failure.

- [ ] **Step 6: Commit** — `Read an elilo.conf with CRLF line ends throughout (D40, fact 225)`; bundle.

### Task 2: The global `append` and the global `initrd`

**Files:**
- Modify: `src/elilo-common.sh` (`elilo_conf_read`, about lines 425 to 525)
- Test: `tests/test-elilo-conf.sh` (the refusals with `CONF_APPEND` and
  `CONF_INITRD`, about line 530; the `root_of` block, about line 299)

**Interfaces:**
- Produces: `EC_ROOT[i]` from the image's `append`, else the global one, else
  its option `root`; empty with `literal`. `EC_INITRD[i]` the image's own,
  else the global one (as today). The reasons in `CONF_APPEND` and
  `CONF_INITRD` no longer exist.

- [ ] **Step 1: Write the failing tests.** Remove `CONF_APPEND`,
  `CONF_INITRD` and their four refusals; put in their place:

```bash
understood "a global append, none in the image (fact 223)" "0: one,${V},,/dev/sda2" \
	"append=\"root=/dev/sda2 ro\"
${MINIMAL}"
understood "a global append, the default is the second" \
	"1: one,${V},,/dev/sdb1 two,${V},,/dev/sda2" "default=two
append=\"root=/dev/sda2\"
${MINIMAL}
append=\"root=/dev/sdb1\"
image=vmlinuz
label=two"
understood "a global append without root=, the option root of the image" \
	"0: one,${V},,/dev/sda1" "append=quiet
${MINIMAL}
root=/dev/sda1"
understood "a global append before the option root of the image" \
	"0: one,${V},,/dev/sda2" "append=\"root=/dev/sda2\"
${MINIMAL}
root=/dev/sda1"
understood "a global append and literal" "0: one,${V},," "append=\"root=/dev/sda2\"
${MINIMAL}
literal=quiet"
understood "a global initrd of another name in the image (fact 224)" \
	"0: one,${V},/EFI/Slackware/other.gz," "initrd=initrd.gz
${MINIMAL}
initrd=other.gz"
```

  (`other.gz` does not exist in the fixture, so `EC_INITRD` is the path as
  written, as in "the global initrd written in another way".)

- [ ] **Step 2: Run it to see them fail** — `bash tests/test-elilo-conf.sh`.

- [ ] **Step 3: Implement in `elilo_conf_read`:** keep the value of the global
  `append` (today only its line), use it for `elilo_conf_append_root` when
  `appends[i]` is empty, and remove the two refusals with their comment.

- [ ] **Step 4: Run `bash tests/test-elilo-conf.sh`** — expected: no failure.

- [ ] **Step 5: Commit** — `Read the global append and initrd of elilo.conf as ELILO does (D40, facts 223 and 224)`; bundle.

### Task 3: `elilo-x86_64.conf` alone, and the real name in the reasons

**Files:**
- Modify: `src/elilo-common.sh` (`elilo_conf_load`, `elilo_conf_bad`; the
  reasons at about lines 1068, 1071, 1307; the advice at about lines 1587 and
  1588), `src/slack-update-root.in` (about line 790)
- Test: `tests/test-elilo-conf.sh` (about line 656),
  `tests/test-cycle-preflight.sh` (about line 551),
  `tests/test-elilo-check.sh` (about line 375), and the expected texts in
  `tests/test-elilo-copy.sh` and `tests/test-elilo-follow.sh` if they change

**Interfaces:**
- Produces: `EC_NAME`, the base name of `EC_FILE` (also when `EC_FILE` is the
  path a missing `elilo.conf` would have); empty only when `EC_FILE` is. Set by
  `elilo_conf_load`, kept by `elilo_conf_bad`.
- The reasons become, with `NAME` = `${EC_NAME}`:
  `its entry in NAME gives no root=`,
  `the root= of its entry in NAME is not the root of this system`,
  `another entry of NAME has one of its files with another one`,
  `slack-update does not copy the files: an entry of NAME names FILE`.
- The advice recognises `*": another entry of "*" has one of its files with another one"*`
  and its note says `The other entry of NAME that names one of these files gets
  the new one too: look at it first.`, NAME cut from the point.

- [ ] **Step 1: Write the failing tests.**
  - `tests/test-elilo-conf.sh`: replace "an elilo-x86_64.conf alone" (the
    refusal) with an `understood` of `ELILO-x86_64.conf` alone holding
    `${MINIMAL}`: `GOT` is `0: one,${V},,`, `EC_FILE` is
    `${EL_DIR}/ELILO-x86_64.conf`, `EC_NAME` is `ELILO-x86_64.conf`. Add:
    `EC_NAME` is `elilo.conf` for the stock file and for "no file".
  - `tests/test-cycle-preflight.sh`: "elilo-x86_64.conf alone" becomes a file
    that is followed (`elilo_pf "elilo-x86_64.conf alone" ""` after `mv` of
    the stock `CONF`); then, with that file still alone, the case "no root"
    expects `$(elilo_manual 'its entry in elilo-x86_64.conf gives no root=')`.
    Keep the cases with `elilo.conf` as they are.
  - `tests/test-elilo-check.sh`: "elilo-x86_64.conf alone" becomes "renamed
    to elilo-x86_64.conf, the same entry" and expects the same verdict and text
    as the check of the untouched file in that fixture (`${OK_NEW}`, as "the
    names in another case"); if it is not that, find out why before changing
    the expectation. Add, with the helper `changed` (line 344) and the file of
    Task 1's "CRLF but one line":
    `changed "CRLF but one line" "line 1 is not understood (line ends of Windows (CRLF) on some lines only)"`.
  - In `tests/test-elilo-copy.sh`, one case of "another entry of elilo.conf"
    and one of "an entry of elilo.conf names" with the file as
    `elilo-x86_64.conf` alone, expecting the new name in the text and the note.

- [ ] **Step 2: Run `make check 2>&1 | tail -20`** — expected: the new cases
  fail, nothing else.

- [ ] **Step 3: Implement.** In `elilo_conf_load`, when `elilo.conf` is not
  found and `elilo-x86_64.conf` is, go on with it as the file; the reason
  `there is no elilo.conf next to it` goes. Set `EC_NAME`. Replace the fixed
  word in the four reasons and the advice pattern and note. Update the
  comments that say slack-update does not read it.

- [ ] **Step 4: Run `make check 2>&1 | tail -5`** — expected: every test
  passes (the count is above 7934, 0 failed).

- [ ] **Step 5: Commit** — `Read an elilo-x86_64.conf alone, and name the file read in the reasons (D40, fact 220)`; bundle.

### Task 4: Documents

**Files:**
- Modify: `docs/manual.md` (the list "What the tool does not accept", about
  line 1278; the reasons quoted at about line 1174; any other `elilo.conf` that
  means "the file that is read"), `docs/design/milestone-11-elilo.md` (section
  "Reading `elilo.conf`", about lines 116 to 145, and the **[author]**
  paragraph, about line 448), `ROADMAP.md` (line 79, line 755, the row D40 in
  "Open decisions", the decision log), `CHANGELOG.md` (Unreleased),
  `README.md` (lines 81 and 237)

- [ ] **Step 1: Manual.** Remove from the list the `elilo-x86_64.conf` alone,
  the global `append` and the global `initrd`, and make the CRLF line say
  "line ends of Windows on some lines only (a file with them on every line is
  read, fact 225)". Say once where the file is described that it is
  `elilo.conf`, or `elilo-x86_64.conf` when there is no `elilo.conf` (fact 220;
  with both, ELILO reads `elilo.conf`, fact 206), and that the reasons name
  the one that was read.

- [ ] **Step 2: Design of Milestone 11.** In "Reading `elilo.conf`" state the
  four rules of the spec in place of the "not understood, as a choice of the
  author for now" sentences; add an **[author] 2026-12-06** entry: D40 settled.

- [ ] **Step 3: ROADMAP.** Move D40 to the decision log (2026-12-06, yes: the
  four rules, CRLF only throughout, the real name in the reasons, a real run
  on the clone is the author's); remove its row in "Open decisions"; correct
  lines 79 and 755 so they no longer call it open.

- [ ] **Step 4: CHANGELOG and README.** One Unreleased entry: with ELILO,
  slack-update also reads an `elilo-x86_64.conf` alone, a global `append` or
  `initrd`, and Windows line ends throughout, as ELILO 3.16 did on the clone.
  README: name `elilo-x86_64.conf` where `elilo.conf` stands for the file that
  is read, and nowhere else.

- [ ] **Step 5: Run `make check 2>&1 | tail -5`** — expected: 0 failed
  (`test-man.sh` checks the manual).

- [ ] **Step 6: Commit** — `Document D40: what slack-update reads of elilo.conf`; bundle.
