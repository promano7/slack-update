# Changelog

Newest version first. [BUILD.md](BUILD.md#making-a-release) says how versions are
numbered.

## 0.3.1 - 2026-12-16

Corrections for ELILO with a version in the names of its files: the edit of
`elilo.conf` may come before the copy by hand, and the texts say when a file is not on
the EFI partition yet. Tested with GRUB and with ELILO on VirtualBox machines of the
author.

- With ELILO and a version in the names of its files, the order of the copy by hand
  and the edit of `elilo.conf` no longer matters (D43). When you edited `elilo.conf`
  first and ran `slack-update upgrade` before the copy, the run after the copy said
  `unchecked` until a restart; now it says `ok` when the copy and the edit are right.
  The run made before the copy says `failed`, as the new files are not there yet,
  where it said `unchecked`. The man page no longer says that such a run says
  `unchecked` when the copy and the edit are right.
- With ELILO, a file of the default entry that is not on the EFI partition yet is said
  to be so: "FILE is not there yet: it must be a copy of SOURCE", where it said "is not
  a copy of", and the reason not to copy no longer calls it "not a file of the EFI
  partition". The texts to fix it by hand no longer warn of a link or a directory in
  its place. With a version in its name the reason is the version, so the texts copy
  the new kernel under its new name and ask for the edit of `elilo.conf`, where they
  copied it under the old name.

## 0.3.0 - 2026-12-12

`upgrade` forecasts, before you confirm it, which third-party packages a change of the
Python version would break, so that you can postpone the upgrade until you have time
to rebuild them. Tested with GRUB and with ELILO on VirtualBox machines of the author.

- `upgrade` forecasts the breakage of a change of the Python version (D6). After the
  new ChangeLog entries and before "Continue with the upgrade?", the run compares the
  Python version that is installed with the one of `python3` in the new package list.
  When it changes, it names the third-party packages that use the old one, grouped by
  how each is repaired after the upgrade: `_SBo` packages with the command to rebuild
  them, `_csb` packages, which the step `csb` of the same run rebuilds when every
  terminal attached to it is a text console (tty), and the others, to rebuild from
  their source. Answer `n` to postpone the upgrade; nothing is installed. Only a
  change of the Python version is forecast. When `python3` is blacklisted for
  slackpkg, or the check before the upgrade did not give the data, the block says
  so. The manual has a section about it. Tested in `make check` with fakes, and in real runs on a test
  machine with GRUB and on a VirtualBox clone with ELILO, where it forecast the 13
  packages that the upgrade from Python 3.12 to 3.14 breaks.
- With ELILO, a Ctrl+C at the start of a run no longer can make the kernel step say
  that what ELILO boots is not the installed kernel, when the comparison of the files
  was cut short.
- The advice for SBo kernel-module packages in the summary of a run no longer ends its
  header in ", as root:" when no command follows it (no package has a command, or the
  local copy of the repository cannot be used).

## 0.2.0 - 2026-12-07

`upgrade` also runs on Slackware -current with ELILO on EFI and plain slackpkg. With
GRUB it runs as before. Both were tested on VirtualBox machines of the author.

- `upgrade` also runs on Slackware -current with ELILO on EFI. After a kernel change it
  checks what the default entry of `elilo.conf` boots, and offers to copy the new kernel
  and initrd to the EFI partition when it has seen the files there being copies of an
  installed kernel. It does the same at a run after a kernel was upgraded outside of one.
  Nothing is written there without a yes, and `elilo.conf` and the boot
  entries are never changed. Where it does not know what ELILO boots, the run ends with a
  warning, and the summary says what to look at before the restart. The manual has a
  section about it. With GRUB a run is as before. It was tested on two VirtualBox machines of the author: ELILO 3.16 with real
  runs on a full clone of the test machine (kernel upgrades with the copy, a Ctrl+C
  during the copy, versions in the names, an initrd of one's own, GRUB left on the
  disk), and GRUB on the test machine itself, where ELILO never ran and the runs with
  GRUB were the same as before. Nothing was measured on real hardware, with another
  ELILO version, or with LILO.
- A run before which the kernel check is owed (it failed or was declined, or the run did
  not finish) says first not to restart the machine before it has checked the kernel and
  the boot loader again.
- After a kernel check that failed, was declined or (with ELILO) could not tell what is
  booted, the commands to run by hand are also in `kernel-by-hand.txt` in the directory of
  the run, as a file that can be pasted. With ELILO they also check the copy. When
  `elilo.conf` has to be edited too, that comes first, before the commands. After a check
  that failed or was declined they end with running `slack-update upgrade` again before the
  restart, which checks the kernel again. With ELILO, when the default entry boots files
  that are those of an installed kernel but this system was not booted from it (as after a
  copy under names of your own and an edit of `elilo.conf`, before the restart), the warning says what was found
  and gives the `cmp` commands that show it, and "Next" says to restart from that entry.
- With ELILO and versions in the names of `elilo.conf`, a run after the copy and the edit
  that slack-update gave, before the restart, now checks the new files: it ends `ok` when
  they are right, and `failed` when the edit is half done or a file is not the right one.
  Before, it ended `unchecked` until a restart from that entry.
- With ELILO, slack-update now reads what ELILO 3.16 was seen to boot on a test machine:
  an `elilo-x86_64.conf` with no `elilo.conf` next to it, an `append` or an `initrd` above
  the images (an entry without its own has the global one; its own wins), and the line
  ends of Windows on every line. Before, such a file was not understood, and after a
  kernel change the copy was yours. A file with the line ends of Windows on some lines only
  is still not understood. The texts name the file that was read.
- When the breakage check after the upgrade does not finish (as after a `Ctrl+C`), the
  summary says so, and "Next" says to run `slack-update broken`. Before, it said that the
  check found problems, and told you to rebuild broken packages that it had not shown.
- The summary is saved in `~/.local/state/slack-update/upgrade-summary.txt`, and the
  terminal that started the run gives its path after the session has closed.
- The kernel check reads the package database faster: 0.1 seconds instead of 7.5 with
  1977 packages.
- With slackpkg+, a check that cannot read the stored checksum file because of a disk
  error now says so and does not call slackpkg. Before, it took the file as one without
  the lines of slackpkg+.
- The copyright lines name the author, Pablo Romano Gómez.

## 0.1.0 - 2026-11-29

The first public version. `upgrade` runs only on Slackware -current with GRUB on
EFI and plain slackpkg, and was tested on one machine.

- `slack-update upgrade` runs `slackpkg update`, `install-new`, `upgrade-all` and
  `clean-system` in order, with checks before them, a check of the kernel and of
  the boot loader after them, and a summary. It goes on in a tmux session when the
  terminal is closed, and `slack-update attach` goes back to it.
- The same run updates SlackBuilds.org packages through sbopkg and Flatpak when
  they are installed, and rebuilds Cinnamon SlackBuilds packages when it is started
  from a text console (tty).
- `slack-update check`, `status` and `watch` tell whether there are updates, and
  notify once when there are. The repositories of slackpkg+ are not
  counted.
- `slack-update broken` reports third-party packages that miss a library or have
  files for another Python, and gives the command that rebuilds the SlackBuilds.org
  ones.
- `slack-update-tray`, built and installed on its own, shows the state in the tray
  of Cinnamon, KDE Plasma and Xfce, and starts an update.
- Man pages, and a manual in `docs/manual.md`.
