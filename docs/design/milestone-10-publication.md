# Milestone 10: publication

* **Author:** promano7
* **Date:** 2026-11-29
* **Status:** approved by the author on 2026-11-29. The plan is
  [2026-11-29-milestone-10.md](../superpowers/plans/2026-11-29-milestone-10.md).

This is the design of the part of Milestone 10 that does not need Slackware 16.0.
It ends with version 0.1.0 tagged in a public repository.

## Why

The program has closed Milestones 0 to 9, but only its author can use it without
help: the repository is private, no version has been released, and the README is
1558 lines long, with 820 of them on one command. The aim is that an administrator
of a Slackware -current system can decide in a few minutes whether the tool fits,
install it, and find the details when they are needed.

## Goals

- A reader learns from the README what the tool does, what it guarantees, what it
  does not, and on which configurations it was tested.
- `man slack-update` works after `make install`.
- A release is made by following a written procedure, and the released files are
  the tested ones.

## Not in this part

- The SlackBuild, its `slack-desc` and `.info`, and the submission.
- The 16.0 row of the gate (`cycle_gate` accepts only `current`) and the test on
  16.0. `upgrade` refuses on 16.0 until then, and the README says so.
- Any change to what the programs do. The only change to them is the version.
- Rewriting the history or removing documents from it.

## What would make it fail

- A statement in the README that no test, fact or design supports.
- Detail lost while the README is divided.
- A tagged version that differs from the one that was tested.

## Decisions

| # | Decision |
| --- | --- |
| D33 | The first public version contains Milestones 1 to 9. The tray is in the repository with its own make targets, so that `make` does not need its libraries. Replaces the decisions of 2026-11-10 (csb not in the first version) and 2026-11-11 (Milestones 1 to 3). |
| D34 | The README is short. Its present detail moves to `docs/manual.md`. The man pages are short reference pages. |

## Approaches

For the content (D33):

- **Milestones 1 to 9, tray apart.** Chosen: it is the combination used in the
  real runs. It gives root more to do, tested on one machine only.
- **Milestones 1 to 3, with the rest removed.** A combination never run, which
  would need the real runs again and a second line of development.
- **Everything, with SBo, Flatpak and csb off by default.** Adds a configuration
  that does not exist today.

For the documents (D34):

- **Short README, manual, short man pages.** Chosen. References between documents
  have to be corrected.
- **The README as it is, completed.** Over 1700 lines, with the essential part
  hard to find.
- **All reference text in the man page.** The largest rewrite; roff does not read
  well on GitHub, and the wide tables do not fit a terminal.

## Version

`VERSION` in the `Makefile` becomes `0.1.0`, and the tag is `v0.1.0`. A version
with corrections only raises the last number; one with a new function raises the
second. 1.0.0 is for a version tested on Slackware 16.0.

## README

About 200 lines, with these sections:

1. What it is, in one paragraph, and a short example of `upgrade`.
2. What it covers: stock packages, SBo, Flatpak, csb, the breakage check and the
   tray.
3. Tested configurations: Slackware64 -current, GRUB on EFI, plain slackpkg, one
   machine, with the dates of the support matrix. It says first that everything
   was tested on one machine, then what happens elsewhere: `upgrade` refuses,
   and the checks without root run. The full matrix stays in `ROADMAP.md`.
4. What it guarantees, and what it does not. Every line is taken from a rule of
   `ROADMAP.md` or a part of the manual, and is linked to it.
5. Install, run, and turn off the autostart.
6. Update to a newer version, and uninstall, with the files that stay.
7. Troubleshooting: the refusal of the gate, a failed check, a closed terminal,
   no tray icon, and a kernel change that needs attention. Each entry names the
   message and the section of the manual.
8. Glossary: tag, stock, former stock, third-party, configuration, root phase,
   run, restart pending. The definitions agree with the terms in `ROADMAP.md`.
9. Documents and licence.

The counts of real runs and the fact numbers of the present "Status" section move
to the manual.

## Manual

`docs/manual.md` receives the sections "Update check", "Upgrade", "Breakage
check", "slackpkg+" and "Tray icon" of the README, in this order and with their
text unchanged, and a table of contents. The only edits are the links, which become
relative to `docs/`, and the sentences that say the tray waits for a published
version.

Check after the move: each moved section, compared with the previous README by
`diff`, differs only in those edits; each relative link and each anchor in the
README and the manual leads to something that exists; each section named in quotes
("see ...") exists in the same file or is named with its file.

`ROADMAP.md`, `BUILD.md` and designs that are closed keep saying `README.md` where
they record what was done at the time. Text about the present is corrected.

## Man pages

- `man/slack-update.1.in` and `man/slack-update-tray.1.in`, written by hand in
  roff. `make` fills in the version, as in the scripts.
- `slack-update.1`: the commands, options, exit statuses, files, environment that
  a user may set (none, if none is meant for users), and where the manual is.
- `slack-update-tray.1`: the menu, the files, the autostart entry.
- Section 1, as both programs are run by a normal user and `upgrade` refuses root.
- A new variable `MANDIR = $(PREFIX)/man`, as Slackware keeps its pages in
  `/usr/man` and `/usr/share/man` is a link to it. Pages are installed
  uncompressed; a package compresses them.
- `make install` installs the first page, `make install-tray` the second, and
  their uninstall targets remove them.

Tests, in `make check`: every command and every option of `slack-update --help` is
in the first page; both pages name the built version; `groff -man -ww` gives no
warning, skipped with a line when groff is missing; `make install
install-tray DESTDIR=...` puts the pages in place and the uninstall targets remove
them.

## Changelog and release procedure

`CHANGELOG.md` has one section per version, newest first, written for users. The
section of 0.1.0 lists what the version does, not the history before it.

`BUILD.md` gets a section "Making a release":

1. Set `VERSION`, date the section of the changelog, and commit.
2. `make clean`, `make check`, and, after a snapshot, `sudo make check-root`.
3. Install that commit and make one real run of `upgrade` from a system terminal.
   Record the commit and the result in `docs/verified-facts.md`. This is a commit
   of documents only.
4. Make a tarball with `git archive --prefix=slack-update-<version>/`, extract it
   in an empty directory, and run `make` and `make check` there.
5. Check that nothing but `docs/` and `ROADMAP.md` differs between the commit of
   step 2 and the one to be tagged.
6. Author: tag `v<version>` (annotated) on the machine that pushes, push the branch
   and the tag.

GitHub makes the tarball of a tag, with the same directory name, so there is no
`make dist`.

## Making the repository public

A check comes first, over every commit and not only the last: no personal address,
password, key, host name or home path in file contents or commit messages, and
`promano7@users.noreply.github.com` as the only author and committer address. The
result goes to `docs/verified-facts.md`. The design review (`concepts_brief.md`),
the designs and the plans stay. Then the author changes the visibility on GitHub.

## Order

1. Version, man pages and their tests.
2. The move to the manual, then the new README.
3. Changelog and release procedure; corrections in `BUILD.md` and `ROADMAP.md`.
4. The check of the history.
5. The release procedure, with the author, and the public repository.

## Exit criteria

`make check` and `sudo make check-root` pass on the release commit, the real run
is recorded, `make check` passes in the extracted tarball, and `v0.1.0` can be
cloned, built and installed from the public repository.

## Left to the builder

The wording, within the points above; the example in the README; the order of the
glossary.
