# Milestone 11: ELILO

* **Author:** promano7
* **Date:** 2026-11-30
* **Status:** approved by the author on 2026-11-30. Corrected the same day with the
  measurement on the clone (facts 199 to 208), before any code.

This is the design of Milestone 11. It settles D36 to D39. What the author decided is
marked **[author]**; the rest was proposed here and approved with the document.
What was read and not run is in facts 192 to 198. What was measured on a machine that
boots with ELILO, before the code, is in facts 199 to 208.

## Why

**[author]** slack-update should suit as many Slackware users as it can, so that it can
become a reference in the community. The more purist ones prefer ELILO to GRUB, and today
`slack-update upgrade` refuses on their machines.

Two things follow. Their `elilo.conf` is often written by hand, so it has to be read and
not assumed to be the one of `eliloconfig`. And a tool that rewrote their boot
configuration would be removed the same day.

## Goals

- `upgrade` runs on -current with ELILO on EFI, and a machine whose next boot would start
  a kernel that is no longer installed is told so before the restart.
- **[author]** The tool checks, and offers to copy the new kernel and initrd where
  `elilo.conf` already expects them. Who answers no gets the check alone.
- It replaces only a file that it has seen being a copy of an installed kernel or initrd
  of this system. Anything else on the EFI partition belongs to the user, and gets
  commands to read, never an offer.
- Nothing changes on a machine with GRUB and no ELILO configuration.

## Non-goals

- **[author]** LILO.
- Slackware 16.0: tested on its own, in Milestone 10.
- Writing `elilo.conf`, an EFI variable, a boot entry or `elilo.efi`; running
  `eliloconfig`; removing a file that the tool did not make.
- Keeping the previous kernel bootable. With GRUB it is not kept either. The manual says
  how `make-kernel-backup` does it (fact 195).
- An EFI partition that is not mounted on `/boot/efi`, one on an MBR disk, network boot,
  `elilo-ia32.efi`, an `elilo.efi` with another name or in `EFI/BOOT`, and an ELILO
  started by another boot manager. They are `unknown`, as today.
- GRUB in use with an ELILO configuration left on the disk. It stays `several`, as today:
  another system's GRUB could not be told from this one's, and `grub.cfg` exists also
  where nobody boots it (fact 194).
- The first copy. A user who arrives with an old kernel on the EFI partition gets the
  commands; from then on the tool follows it.
- `EliloAlt` (the kernel that ELILO boots once): it does not change the boot after it.

## What would make it a failure

- A kernel left half copied on the EFI partition.
- "Nothing to do" or "ok" where the next boot has no modules.
- A hand-made initrd, a kernel of one's own or a file of another system replaced.
- A healthy machine whose every run ends in "do not restart".

## Approaches

| | What it does | Trade-off |
| --- | --- | --- |
| A | Check only, and print the commands | Writes nothing, but every new kernel ends in "do not restart" |
| B | Check, and offer the copy | Writes to the EFI partition as root, which needs careful tests |
| C | Check, and offer `eliloconfig` | The stock tool, but it writes `elilo.conf` anew, hides its copy errors and asks about boot entries (fact 192) |

**[author]** B, on 2026-11-30.

## Which boot loader is used (D36)

`cycle_bootloader` prints one more value, `elilo-efi`. With no ELILO configuration on the
EFI partition it answers exactly as today, and reads no EFI variable. `/etc/lilo.conf`
makes it `several` next to GRUB or ELILO, as today next to GRUB.

An **ELILO directory** is a directory of `/boot/efi/EFI/` with an `elilo.conf` or an
`elilo-x86_64.conf`, or `/boot/efi/EFI/` itself. Names on the EFI partition are compared
without regard to case.

With an ELILO directory, the EFI variables decide, because files do not tell which loader
is used (fact 31). `BootCurrent` names the entry that was booted. It is **ours** when its
device path is a GPT partition followed by one file path, the partition is the one
mounted on `/boot/efi`, the file exists there, its name is `elilo*.efi` but not
`elilo-ia32.efi`, its directory is an ELILO directory below `EFI/` other than `BOOT`, and
the entry has no optional data (ELILO takes it as its command line, which can name
another configuration).

| Found | Answer |
| --- | --- |
| `BootCurrent` is ours, and nothing of the next two rows holds. A GRUB may be left on the disk | `elilo-efi` |
| `BootNext` is there and names another entry, or `BootCurrent` is not in `BootOrder`: passing | `unknown` |
| An active entry before it in `BootOrder` has a file called `elilo*.efi` or `grub*.efi`, on any partition and with any data, and is not the same file | `several` |
| `BootCurrent` is an entry with a file called `grub*.efi` | `several` |
| No EFI variables at all, and GRUB's files are there | `several`, as today |
| Anything else, such as a one-time boot of another system or a variable that cannot be parsed | `unknown` |

An ELILO that fails leaves the next entry of `BootOrder` to boot (fact 203). When that is
GRUB, `BootCurrent` is GRUB and the answer is `several`.

Entries before it without such a file are passed over: they are CD, USB and network
entries that usually have nothing to boot, and other systems. `several` is a mismatch
that lasts (`update_pending_ignored`) and `unknown` one that can pass, so the packages
found by a check are not hidden after a rescue boot.

The variables are read with `od`, not with `efibootmgr`, whose output changes between
versions. They can be read without root (fact 196). The partition is matched through
`/dev/disk/by-partuuid/` and the source of `/boot/efi` in `/proc/self/mountinfo`, whose
type must be `vfat`. All these paths take the prefix `CY_ROOT`, so the tests provide
them. A `/boot/efi` that a user cannot read gives `unknown` in the front end, as it does
for GRUB today.

The refusal names the values found and says `only grub-efi and elilo-efi are supported`.
The ELILO directory that is used is that of the booted entry.

## Reading `elilo.conf`

The file is `elilo.conf` of that directory, also when there is an `elilo-x86_64.conf` next
to it (fact 206, against fact 193). With an `elilo-x86_64.conf` alone, that is the file, as
ELILO boots with it (fact 220; D40); the texts name the file that was read. The file is
parsed and never sourced, in the root phase and in the pre-flight. The accepted grammar is
smaller than ELILO's, and a file outside of it is not understood:

- blank lines, comments from `#` to the end of the line, `key` alone, `key=value` with
  optional blanks around `=` (fact 204), and a value in double quotes;
- line ends of Windows (CRLF) on every line, as ELILO boots with them (fact 225; D40); a
  file with them on some lines only was not measured, and is not understood;
- no backslash in any value, quoted or not (ELILO drops it without quotes and
  refuses it in quotes, facts 221 and 222), and no `%` or `&`, which ELILO
  replaces (`elilovars.txt` of its package);
- the global options `default`, `timeout`, `delay`, `prompt`, `verbose`, `root`,
  `read-only`, `append`, `initrd`, `chooser`, `message`, `f1` to `f12`, `debug`,
  `noedd30` and `checkalt`, before the first `image`;
- `image`, and after it `label`, `root`, `read-only`, `append`, `literal`, `initrd`,
  `description` and `text-mode`;
- at least one image, each with a label (`elilo.efi` has the error `image has no label`),
  no repeated option in one section, no two labels that are the same without regard to
  case, and a `default` that is the label of an image, compared with regard to case;
- no tab in quotes, no byte 0xff anywhere, and no value longer than ELILO takes (fact 209);
- file names of printable ASCII with no `:`, `..`, `;` or control character. `/` separates
  directories. A name that starts with it is from the root of the EFI partition, any other
  from the ELILO directory.

The **default image** is the one whose label is `default`, else the first. Its initrd is
its own, also next to a global one of another name (fact 224), else the global one (fact
201), else none. Its `append` replaces the global one (fact 205); without one of its own,
the global one is its `append` (fact 223). Its `root=` is the last one of the command line
that ELILO makes: that of its `append` (its own or the global one), else its option `root`
(fact 205); an image with `literal` has none (fact 209). That a global `append` with a
`root=` wins over the option `root` of the image, as one of its own does, was not measured
(D40).

## What ELILO follows

The **version of an image** is that of the installed kernel record whose kernel file (the
one `boot/vmlinuz*` of its file list) has the same content as the image (`cmp`). The image
is **complete** when, besides, that version has its modules directory, and its initrd is
the same as `/boot/initrd-VERSION.img` or it names no initrd.

At the start of a run, before anything is changed, the root phase decides which package
the default image follows:

- The image has a `root=` (see "Reading `elilo.conf`"; it is `/dev/...`, `UUID=`,
  `PARTUUID=` or `LABEL=`) that is the root file system of the running system. Without
  it, or with that of another system, it follows none. A root on a subvolume is not told
  from another system on the same device, so it follows none.
- The package in `run-state` is still installed and each file has its SHA-256 there: it
  still follows that package, complete or not. A `make-kernel-backup` of the old kernel,
  after a run that did not copy, does not take it over.
- It is complete: it follows the package of that record. When several records have that
  kernel (`make-kernel-backup` makes such a one), the stock one; when that does not leave
  one, none. **[author]** When that package is not yet the one in `run-state`, it also has
  to be the image that ELILO booted (below); else none.
- It is not complete, and each of its files has the SHA-256 in `run-state` or the content
  of that package's installed kernel or initrd: it still follows that package. This is a
  run after one that did not copy, or that failed between the two renames.
- Else it follows none.

What it follows goes to `run-state`: the name of the package, and the SHA-256 and the
names of the files as they are at that moment. So a copy that failed between the two
renames is still followed when a newer kernel comes. The package and the SHA-256 count
only while the names are those of the default image, without regard to case: a file that
holds the same and was never booted is not taken. With other names it is as if `run-state`
had nothing, unless they are the new names that the advice gave for a version in a name
(D41, `elilo_renamed`, below).

`run-state` keeps the values from run to run until they are replaced; they are empty when
it follows none, also when `elilo.conf` is not understood, unless the check is owed for
`failed` or `declined` (below).

**The image that ELILO booted** is in `/proc/cmdline`, whose `BOOT_IMAGE` is `dev`, digits,
`:` and the name from the root of the EFI partition (facts 200 and 204). It is the default
image when the names are the same, without regard to case and with `\` and `/` alike. This
shows on each machine that `elilo.conf` was read as ELILO reads it, before the tool takes
charge of a file. It is not asked again of a package that `run-state` already has for the
same files, so who boots another entry later is not bothered.

## The check after a kernel change (D37)

It runs where the GRUB check runs, when a kernel record changed or the check is owed.
`grub.cfg` is not looked at.

**When the image follows a package**, the target is the installed record of that package.
Its modules directory and, for an image with an initrd, `/boot/initrd-VERSION.img` are
checked as today. An image without an initrd is taken as it is: the kernel it replaces is
the earlier one of the same package, which booted so.

| The default image | Result |
| --- | --- |
| complete, of the target's version | `ok`: `ELILO boots the installed kernel 7.3.7, with its modules and initrd` |
| anything else | the copy is offered when it can be made: `fixed`, `declined` or `failed`. Otherwise `failed`, with "Do not restart the machine" and the commands |

A target that is no longer installed, or `elilo.conf` changed meanwhile so that it is not
understood, is `failed`.

**When it follows none**, nothing is offered:

| The default image | Result |
| --- | --- |
| complete, of any installed version, and the image that ELILO booted | `ok`, and the reason names the version and says that ELILO does not follow a package. No restart is asked for because of the new kernel |
| anything else, or `elilo.conf` not understood | `unchecked`, a new result: the run ends `completed-with-warnings` and not failed, the check is not owed, and the summary says that slack-update does not know the kernel that ELILO boots, what to look at before the restart, and the commands in case it should follow the kernel of Slackware |

**[author]** A warning and not a failure, on 2026-11-30. It is the one exception to the
rule that a result the tool does not recognise is a failure.
`unchecked` is the result of a machine whose owner makes the boot files by hand: an initrd
with the microcode in front, a kernel without a package, names that they change in
`elilo.conf`, a second system. The tool never took charge of it, so it must not end each
run in "do not restart"; it must not say `ok` either.

**Owed**, as today, after a run that did not finish, failed or was declined there. When it
is owed for `failed` or `declined`, and `run-state` names a package, an `elilo.conf` that is
not understood at the start of the run leaves the values of `run-state` and is `failed`.
Else the warning would be lost: the run would end `unchecked` and the next one, with the
file put right, would look at nothing.

It is also owed when, at the start of a run, the kernel of an image that follows a package
is neither that of the one installed record of the package nor complete for another
installed record. The user upgraded the kernel outside of a run, and no run would see a
change of it: with "nothing to do" the next boot would have no modules, the failure above.
Only a kernel that differs counts. An initrd that was made again boots, and so does the
kernel of `make-kernel-backup` with its modules and initrd. When there is no such record or
there are several, or a file is not there or cannot be read, it is not owed for this.
`upgrade` runs the root phase also when nothing is pending, so the front end does not decide
it. **[author]** The pre-flight says it too (`elilo-old`, on 2026-12-01), as the question
about the pending reboot comes before the run: who answers no and restarts would boot the
old kernel. Its findings without a question are printed before the first question.

**Pre-flight**, after the gate, only with `elilo-efi`, as information without a question:

| Finding | Code |
| --- | --- |
| `elilo.conf` is not understood, with the line | `elilo-conf` |
| The default image follows none: after a kernel change the copy is yours | `elilo-manual` |
| It follows none and is not complete for any installed kernel: what it boots is not the kernel of an installed package with its modules and initrd | `elilo-unknown` |
| It follows a package, and its kernel is neither the installed one nor complete for another record (the paragraph above): do not restart yet | `elilo-old` |
| It follows a package, and the copy could not be made (its conditions, below) | `elilo-manual` |

A front end that cannot read `run-state` or the files says nothing; the root phase does.

**[author]** On 2026-12-01, from the real runs: a run said "do not restart", and the next one
only asked "a reboot is pending. Continue anyway?". While the kernel check is owed for a run
that did not finish, `failed` or `declined`, the pre-flight says so in one `info`,
`kernel-owed`, with GRUB too, before the first question: do not restart before this run has
checked the kernel and the boot loader again, and answer yes to a pending reboot. The rule is
that of the check, in one function (`cycle_kernel_owed`). The recorded reason is given when it
has at most 160 characters and no control character, always as what that run said, as it can
be put right since; that of a run that stopped before its check is not given while `in-progress`.
Not with `elilo-old`, which says more; with
`elilo-conf` it is said. `unchecked` owes nothing. The front end says nothing while another run
holds the lock.

## The copy (D38 and D39)

It is offered when all of these hold:

- the image follows a package, and the target's kernel, modules and (when the image has
  one) initrd are in place;
- the two files on the EFI partition are those named in `run-state` and still have the
  SHA-256 there, so a file that the user replaced meanwhile is not touched;
- they are regular files on the partition of `/boot/efi`, which is mounted `rw`;
- neither name contains a version (digits, a dot, digits): a name with a version means
  that the user also edits `elilo.conf`;
- every other image that names one of the two files names the same pair.

```
The default entry of /boot/efi/EFI/Slackware/elilo.conf does not boot the installed kernel 7.3.7.
  /boot/vmlinuz-7.3.7     -> /boot/efi/EFI/Slackware/vmlinuz
  /boot/initrd-7.3.7.img  -> /boot/efi/EFI/Slackware/initrd.gz
Copy these files to the EFI partition now? [y/N]
```

Only the files that differ are listed and copied. One copied and one not, after a failure
between the renames, is recognised because each file may have either the SHA-256 in
`run-state` or the content of the target. The next run writes the SHA-256 of both as they
are.

After a yes:

1. Remove a `NAME.slack-update` left by an earlier run, the only files the tool ever
   removes there. Check the free space: the sizes of the new files plus 1 MiB, as the old
   ones stay until the end. Not enough is `failed`, with both numbers.
2. Copy each file to `NAME.slack-update` in its directory, `sync` it, and compare it with
   its source (`cmp`). On any failure remove the copies; the old files are untouched:
   `failed`.
3. Rename the copies over the old files, the initrd first, with the signals of the run
   ignored meanwhile, and `sync` the file system.
4. Run the check again: `fixed` or `failed`.

**[author]** On 2026-12-01, from the real runs: a Ctrl+C in the check after the renames
ended as "the kernel check did not finish" with both files already replaced. From the yes to
the verdict no signal (INT, TERM, HUP) ends the check. Before the renames it makes it
`failed` with "nothing was copied: stopped by a signal" or "no file was replaced: stopped by
a signal", and the points of a check that no signal can interrupt. From the renames on
signals are ignored, by the commands of the check too, and the verdict is that of the files.
The run notes the signal itself and stops for it afterwards. No signal loses a result
of `run-state` either: it is written by a subshell that ignores them, for every result. A Ctrl+C at the question stays
as it was. What can be held back is the renames, `sync -f` and a check, which reads the
kernel records and compares two files: seconds. Two lines on standard error say what is
done: "Copying FILES to the EFI partition ..." and "Checking what ELILO boots now ...".

The kernel records of a whole database took 9 seconds to read, as every file was read by the
shell. `grep` chooses the files first, also with GRUB; when it cannot or is ended, every
file is read as before.

What is left open: a power failure between the two renames can leave a new initrd with an
old kernel. The window is milliseconds and `cmp` reads the page cache, not the disk; both
are accepted and said in the manual.

## Messages and state

- `run-state` gets `bootloader` (`grub-efi` or `elilo-efi`), `elilo_package`, `elilo_sums`
  and `elilo_files` (the names of the kernel and the initrd from the root of the EFI
  partition, with `:` between them and `-` for no initrd), written by the root phase. A file
  without `bootloader` is of a GRUB run. A value of another form counts as empty.
  Readers of format 1 ignore unknown keys, and the tray is checked for the new result.
- `declined` starts with `the copy to the EFI partition was declined; `, and the owed check
  of the next run says it in the same words.
- The summary and the last lines of the root phase give, with ELILO, the `cp` commands
  with the real paths instead of `update-grub`; with a version in the names they give the
  files to copy and say that `elilo.conf` must name them. With `elilo.conf` not understood
  they give its name and what must be true.
- **[author]** On 2026-12-01, from the real runs, where no text of the session could be
  selected and a command that was typed by hand was wrong:
  - After the `cp` commands, `sync` and one `cmp SOURCE DEST` for each, and that `cmp` prints
    nothing when the files are the same. With a version in the names DEST is the new name.
  - The root phase writes the advice, of GRUB too, to `kernel-by-hand.txt` in the directory of
    the run (0644, not executable): commands are lines of their own and all else is a comment,
    so it can be pasted; before a command that asks questions (slackpkg) a comment says to
    run it alone, and what a `cp` replaces is said right before it. The functions that print the advice decide which is which. With GRUB
    `geninitrd` comes before `update-grub` there. The root phase and the summary name it. A
    file that cannot be written is said and changes no result.
  - The front end saves the summary as `upgrade-summary.txt` (0600) in the state directory.
    `upgrade-exit` gets, after the exit code, `summary=1`, and `kernel=RESULT` and `byhand=FILE`
    after `failed`, `declined` and `unchecked`; `sudo=1` when the run used `--sudo`, and `edit=1`
    when what to do was about an edit of `elilo.conf` (both added on 2026-12-03). The terminal that started the run prints from
    them, after the session, "Do not restart the machine yet" or "Before you restart the
    machine" with that file, and the path of the summary. So nothing of an earlier run is shown.
- **[author] 2026-12-03**, from tests E2 and D2 on the clone. E2: the default entry had
  versions in its names; the commands were pasted, but "Then edit elilo.conf", the last line,
  was missed, and ELILO started the old kernel without its modules. So with versions in the
  names the first line of what to do says that copying is not enough and that `elilo.conf`
  must name the new files, before the commands, and the line after them stays. D2: after a
  check that did not finish the file had only the rule; the simple way is to run
  `slack-update upgrade` again, which checks again and offers the copy, and that comes first.
  After `failed` and `declined` (GRUB too) the summary, the file and the line after the
  session end with "run slack-update upgrade again before you restart: it checks the kernel
  again", with `--sudo` when the front end knows that the run used it; in the file, for a
  shell of root, it is a comment and says "as yourself". Not after `unchecked`, as that run
  checks again only after a kernel change. Texts only.
  Review of the same day: with versions in the names the next run cannot confirm an edit
  before the restart (right, half or a typo, and an edit without the copy: all `unchecked`;
  only `failed` is sure), so that case does not say "it checks the kernel again" but what
  it can tell: after `unchecked` run the `cmp` commands again and look at the `image=` and
  `initrd=` lines. The edit line says what to replace, in which
  line. What is said to the user (run it again) stands outside of what is done as root. A
  change that would compare the files of an edited entry before a restart is for the
  author to decide later (Ruling 29).
- **[author] 2026-12-04**, from test E2b on the clone: after a right copy and edit, the run
  before the restart said only `unchecked` ("this system was not booted from the default
  entry") with the general rule and no command, although the check had found the files of
  the entry to be those of the installed kernel, with its modules and initrd. So that point
  now says what was found, with the files and the version (`elilo_not_booted`; the short
  point stays when a word has a blank, and the advice still knows it from older
  `run-state`), and the advice says it in plain words, what the restart leaves, and the `cmp`
  commands that show it (commands for root in `kernel-by-hand.txt`); "Next" says to restart
  from the entry. The texts of the versions case tell the two `unchecked` apart: because
  this system was not booted from the default entry, both are right; for another reason,
  or `failed`, one is missing. The verdict stays `unchecked` (Ruling 29). Texts only.
  Review of the same day: the heading of that case is "What slack-update found about the
  kernel that ELILO boots:" (the advice sets ADVICE_HEADING; the file says "The kernel check
  says:" over the points); the advice says what a run after the restart does not say any
  more, not what it says, as that depends on an owed check and a kernel change; root= can be
  a line of its own; when the kernel of Slackware differs too, "So restart" is left out and
  Next gives both ways. `upgrade-exit` gets `found=1` (only after `unchecked`) when only the
  restart is left, and the line after the session then says to restart from the default
  entry.
- **[author] 2026-12-06**, D41, option A: with versions in the names the run before the
  restart checks the edited entry. When the names of the default image are not those of
  `run-state`, it still follows the package of `run-state` (`elilo_renamed`) when that
  package has one installed record, at least one old name has a version, the entry has an
  initrd exactly when the old one had, and each file is, without regard to case, its old
  name or the new one that the advice gives: in the directory of the old file, the base
  name of the installed kernel, or `initrd-VERSION.img`. Then it follows the package
  whatever is in the files, `run-state` gets the new names, and the check says `ok`, or
  `failed` when an edit is half done or a file is not the right one; `elilo_booted` is not
  asked, as the package is in `run-state` only after the entry was seen booted, so
  `elilo.conf` was already read as ELILO reads it on this machine. Other names stay
  `unchecked` with what was found (Task 9c). **[Claude's call]** A new file that is not
  there (edited, not copied) stays `unchecked`: it has no SHA-256 for `run-state`, and the
  next run would lose the package. An entry without an initrd that gets one is not in the
  rule. When the entry already names the new files and one is not a copy of its source,
  the point about the version does not say that `elilo.conf` must name the new ones
  (`root_elilo_named`), and the advice gives a plain `cp` without an edit. The texts after
  the commands of the edit case and after the session say: ok, only the restart is left;
  failed or unchecked, the copy or the edit is missing.

## Tests

`make check`, with a fake EFI partition, variables, mount table and `by-partuuid`:

- `cycle_bootloader`: every row and every condition of "ours", case of names, a variable
  that is cut short, inactive entries; and the present tests of GRUB unchanged.
- The parser: the file that `eliloconfig` writes, hand-made ones with several images, the
  example of the package, and each thing outside the grammar.
- What it follows: each rule, a root of another system, each way to write `root=`, a
  kernel backup, two records, a file replaced by the user, and a second run after a no.
- The check: every row of both tables, no initrd, owed, a package no longer installed.
- The copy: each condition; free space; a `cp`, a `cmp` and a second rename that fail; the
  old files the same byte for byte after each failure; no file left; a no; a leftover of
  an earlier run.
- The texts of the summary and of `run-state`.

`sudo make check-root` gets one scenario in the separate root: a kernel change with a no,
and then the owed check of the next run with a yes.

## The order of the work

1. **The clone** (the author): a full VirtualBox clone with the machine off and a new
   network address, at the present kernel. A snapshot of it.
2. **The measurement** (done on 2026-11-30, facts 199 to 208), before any code: run
   `eliloconfig` on the clone, restart, and record the variables, `/proc/cmdline`, the
   files and their modes; then each uncertain point of the parser. If ELILO 3.16 does not
   boot the current kernel there, the milestone stops here.
3. GRUB is removed from the EFI partition and from the boot entries of the clone, not its
   package, after ELILO was seen to boot (done, fact 207).
4. The design is corrected with what was measured. Then the code, on a branch
   `milestone-11` that is not pushed to `main`, with the gate and the support matrix in
   its last commit.
5. `sudo make check-root` and the real runs on the clone, with the branch.
6. The branch is merged without changes.

**[author]** The points that were not measured (fact 208, and those that this design calls
so) were measured in step 5 (Task 9), facts 220 to 228. Four still make a file not
understood, as a later choice of the author, in a change of its own: an
`elilo-x86_64.conf` alone (ELILO reads it, fact 220), an `append` above the images
when the default entry has none (ELILO uses it, fact 223), an `initrd` above the
images next to one of the image (ELILO uses that of the image, fact 224) and line ends
of Windows (ELILO boots with them, fact 225). The others agree with the grammar:
`default` is compared with regard to case and a label that no image has is an error
(facts 226 and 227), the backslash does not work (facts 221 and 222), and ELILO takes a
file name with its case as written (fact 228).

**[author] 2026-12-06** D40: the four are now understood, as ELILO does them: an
`elilo-x86_64.conf` alone is the file, the global `append` is that of an image without
one, the initrd of the image wins over the global one, and CRLF is read when it is on every
line (a file that mixes line ends stays not understood). The texts that name the file name
the one that was read. A real run on the clone with one of these files is the author's.

Real runs: with no kernel change; with a kernel change and a yes, and a restart into it;
the same kernel change from a snapshot with a no, then a second run with a yes; the same
with a hand-made `elilo.conf` with two images and versions in the names, and with an
initrd made by hand (`unchecked`); one before GRUB is removed, with ELILO booted.
The kernel change is the next kernel of -current after step 1, so the clone is not
upgraded before.

## Exit criteria

The tests above pass; `sudo make check-root` passes; the real runs end as the tables say,
with the new kernel running after the restart (`uname -r`) and its modules loaded; the
GRUB runs of the test machine are unchanged; README, manual, man page, changelog, the
support matrix and the gate have the row.

## Documents

README: the boot loader of the supported configurations, and that the EFI partition is
written only after a yes. Manual: a section "ELILO" for a reader who has only ever run
`eliloconfig` (what the check compares, what is copied, what to do by hand, how to free
space, `make-kernel-backup`), and the refusals. Man page: the gate and the question.

## Left to the builder

The names of functions and of the new `CY_` variables, how the pre-flight and the check
share the reading, the exact sentences other than those above, and the file of the tests.
