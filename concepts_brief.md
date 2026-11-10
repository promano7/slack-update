# slack-update

* **Author:** promano7
* **Date:** 2026-11-10

## Overview

slack-update is a proposed update tool for Slackware, modelled on Arch Linux's "Arch Update". It targets a Slackware -current or 16.0 user who today runs the update cycle by hand: `slackpkg update`, `install-new`, `upgrade-all`, `clean-system`, a bootloader update after a kernel change, `sbopkg` for SlackBuilds.org (SBo) packages, and `flatpak update`.

The concept has three parts:

1. A C tray program (GTK 3, libappindicator, libnotify) that runs a periodic unprivileged check, changes its icon and sends a notification when updates exist.
2. A Bash script, opened in a terminal emulator from the tray menu, that obtains root and runs the cycle step by step. slackpkg keeps its own dialogs.
3. A C helper (libelf) that, after the upgrade, checks installed third-party packages for verifiable breakage: ELF files whose needed libraries no longer resolve, and modules under a versioned Python or Perl directory that no longer matches the interpreter. It warns and offers a rebuild; it never forces one.

Optional modules cover Flatpak, SBo and the Cinnamon SlackBuilds repository (csb). The planned release order is: tray and check, slackpkg cycle, flatpak, SBo upgrades, breakage detection, csb.

The stated value is two things: remove the tedium of the manual cycle, and detect breakage of third-party packages early instead of late. Hard constraints: stock Slackware dependencies only, support for -current and 16.0, three desktops, three bootloaders, slackpkg and slackpkg+, and conservative behaviour ("must not break anyone's system; anything published must have been tested").

The review found that the concept, as written, automates the two steps that can do the most damage (`clean-system` and the bootloader step) without a defined guard, that its first module does not work on the author's own machine, and that the only module aimed at the "breakage noticed late" problem is released fifth and may not detect the way Cinnamon actually breaks.

## Analysis

### Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-design` | completed |
| `egm-codebase-details` | completed |
| `egm-zoom-out` | completed |
| `egm-comprehension` | completed |
| `egm-implementation-readiness` | completed |
| `egm-structural` | completed |
| `egm-inventive-catalyst` | completed |

All seven reviewers returned a report on the first attempt. None was retried.

### Lens coverage

| Brainstorm lens | Covered by |
| --- | --- |
| Contrarian / YAGNI | `egm-zoom-out` |
| Cost and resource use | `egm-codebase-details` |
| UX and ergonomics | `egm-comprehension` |
| Migration and backward compatibility | `egm-structural`, `egm-implementation-readiness` |
| Observability and debuggability | `egm-implementation-readiness`, `egm-codebase-details` |
| Long-term tech debt and maintenance | `egm-design`, `egm-structural` |
| Inventive catalyst | `egm-inventive-catalyst` |

### How to read this section

Reviewers could not run commands or open URLs. Statements about Slackware tools that go beyond the facts verified by the caller are marked "(unverified)". They must be checked on the target machine before any design depends on them. The list is collected under "Claims to verify on the target machine" below.

Where reviewers disagreed on severity, the higher severity is used and the disagreement is noted.

### Blockers

**B1. `clean-system` has no guard, and a pre-flight check alone cannot protect it.** (all seven reviewers)

- On the test machine the blacklist lacks `_csb`, so `clean-system` would offer all 39 `_csb` packages for removal. The `_wsr` package is not covered either, and the concept does not mention it.
- The `.new` prompt that is believed to have removed `_csb` runs inside `upgrade-all`, which is after pre-flight and before `clean-system` in the same run. A pre-flight check can pass and the blacklist can still be overwritten minutes later.
- It is the fourth similar dialog in the run. Candidates in slackpkg's dialog are believed to be preselected (unverified), so one reflex Enter removes the desktop the user is sitting in. On a machine with `BATCH=on` and `DEFAULT_ANSWER=y` it would remove them without asking (unverified).
- Release 2 automates `clean-system`, but knowledge of third-party tags only arrives with releases 4 and 6.
- Resolution proposed: check immediately before `clean-system`, not only at pre-flight. Obtain the removal candidates without acting; if any candidate is not a stock package, skip the step and say which blacklist line is missing. The guard must be tag-agnostic and fail closed. Snapshot `/etc/slackpkg/{blacklist,mirrors,slackpkg.conf}` at the start and diff after `.new` handling. Never edit the blacklist silently.
- Open point: whether `clean-system` is on by default at all, or opt-in.

**B2. The check has no failure state, so the first module is wrong on the author's own machine.** (`egm-codebase-details`, `egm-comprehension`, `egm-implementation-readiness`, `egm-structural`, `egm-zoom-out`, `egm-inventive-catalyst`; `egm-design` rated it Major)

- The concept defines two states: updates or none. `slackpkg check-updates` aborts on this machine because of the unresolved `slackpkg.conf.new`. Its exit code in that case was not recorded. If "not 100" is read as "no updates", the tray shows "up to date" indefinitely.
- The cycle itself recreates this state each time a slackpkg upgrade ships a new config and the user keeps the old one.
- Second false negative: `check-updates` compares the mirror's ChangeLog with the copy stored by the last `slackpkg update`. After `update` succeeds and `upgrade-all` is cancelled, aborted or partly deselected, the check reports nothing while packages are pending.
- Other first-run failures are not addressed (all unverified in detail): no mirror selected, `slackpkg update` never run, GPG key not imported, network not up at login, slackpkg lock held.
- Resolution proposed: a per-source state set that includes at least unknown, up to date, updates, check failed (with reason), run in progress and run incomplete. Anything not positively recognised is "check failed". The cycle writes a "run incomplete at step X" marker. The idle state is worded "no new ChangeLog entries since the last update", not "system is up to date".

**B3. The privilege model is undefined.** (`egm-design`, `egm-structural`, `egm-comprehension`, `egm-implementation-readiness`; others rated it Major)

- "Asks for root" covers several incompatible designs. Stock Slackware has no sudo configured, so a new user who clicks "Update" gets a sudoers error and a terminal that closes.
- If the whole script runs as root, `flatpak update` does not touch the invoking user's installation, and state lands in root's home.
- If each step elevates separately, a sudo timestamp expires during long builds, or `su -c` asks for the root password every time.
- `su -c` may keep a PATH without `/sbin` and `/usr/sbin` (unverified). `pkexec` strips the environment that `dialog` needs (unverified).
- If the root part sources a user-writable config file, any process running as the user gets root at the next update.
- Resolution proposed: an unprivileged front end that stays the user, and one root phase started once, by absolute path, with a fixed set of commands, its own PATH and a clean environment. Root config lives in `/etc/slack-update`, is parsed as key=value and is never sourced. Root never reads, executes or writes anything in user-writable locations. No NOPASSWD or passwordless polkit rule is shipped.

**B4. The bootloader step can leave the machine unbootable.** (`egm-design`, `egm-codebase-details`, `egm-comprehension`, `egm-implementation-readiness`; `egm-zoom-out` and `egm-structural` rated it Major)

- The test machine has GRUB on EFI and elilo files in `/boot`. Detection by file presence gives a wrong answer here. Two implementers would detect different bootloaders.
- A wrong guess means `update-grub` reports success while the firmware boots a stale elilo kernel whose modules were just removed.
- "lilo and elilo only warned about" is a line that scrolls past in a terminal, followed by a "reboot needed" state that invites the wrong action.
- "The kernel changed" has no detection rule. The initrd is not mentioned.
- If `upgrade-all` fails after the kernel package was replaced, the bootloader step is skipped and the terminal closes.
- Resolution proposed: no heuristic. One stored, root-owned setting (`grub|lilo|elilo|none`), asked once, with evidence shown. If unset, only warn. For lilo and elilo, a blocking acknowledgement with the exact command, before the upgrade when a kernel package is pending. Detect the kernel change from the package database before and after, not from `uname -r`. After the step, verify the outcome: the boot configuration references a kernel that exists and has a matching `/lib/modules/<version>`. One EXIT trap always evaluates the kernel change, even on a failed run.

**B5. A closed terminal or a crashed session kills the privileged run mid-upgrade.** (`egm-design`, `egm-comprehension`; `egm-implementation-readiness`, `egm-codebase-details` and `egm-inventive-catalyst` rated it Major)

- The cycle runs inside the graphical session it is upgrading (X, GTK, the terminal emulator, Cinnamon libraries). A closed window, an X crash or a csb rebuild that replaces the desktop sends SIGHUP to `upgradepkg` or to the build.
- This contradicts "must not break anyone's system".
- Resolution proposed: run the root phase in a `screen` or `tmux` session that the terminal only attaches to (stock status unverified), or ignore HUP and keep logging with a resume path. Trap signals, record the interrupted step, and start the next run with a recovery check. The script must work from a plain console with no X and no tray, because a broken desktop is when it is needed.

**B6. "Public tool for any Slackware user" contradicts "anything published must have been tested".** (`egm-zoom-out`, `egm-design`, `egm-structural`, `egm-implementation-readiness`; `egm-inventive-catalyst` rated it Major)

- Three desktops, three bootloaders, two slackpkg variants and two releases give 36 combinations. One VM covers one of them: Cinnamon on X11, GRUB on EFI, plain slackpkg, -current.
- Xfce and KDE Plasma tray behaviour is listed as unverified. lilo, elilo, slackpkg+, Wayland and a real 16.0 install are not on the test machine.
- 16.0 equals -current only today. After release they diverge, and two test machines are needed indefinitely.
- The only test machine is also the development VM, and `upgrade-all` is not reversible.
- Resolution proposed: the author chooses which constraint gives way. Either narrow the published scope to tested cells, with a dated support matrix (tested / untested / unsupported) and the tool dropping to advisory mode outside it, or add VMs and test steps per cell to the roadmap.

**B7. The release order has forward dependencies and is inverted against value and risk.** (`egm-structural`, `egm-zoom-out`; `egm-design` and `egm-inventive-catalyst` rated it Major)

- Release 4 (SBo) includes "offer rebuild of broken SBo packages", but detection is release 5.
- Release 5 includes rebuild offers for csb packages, but csb build integration is release 6.
- The "csb wins" rule is attached to release 6, but release 4 is where sbopkg can deepen the mixed Cinnamon state.
- Release 2 automates `clean-system` before any third-party tag knowledge exists (B1).
- Module 1 addresses neither stated pain and duplicates `sun` for stock packages. Module 5 is the only one aimed at "breakage noticed late" and ships fifth.
- Module 1's menu refers to things that do not exist at release 1: "Update" has no target, and "Show list" has no unprivileged data source.
- Three reviewers independently proposed moving the read-only breakage check first or second, because it is unprivileged, cannot damage anything and can be tested on the current machine now. The proposed orders differ; see "Alternatives Weighed".

**B8. Nothing shows the detector would have caught any past breakage, and Cinnamon's likely failures are not ELF.** (`egm-zoom-out` Blocker; `egm-codebase-details`, `egm-design`, `egm-structural`, `egm-inventive-catalyst` Major)

- The user cannot name one stock package that caused past breakage. The two checks are a guess at the cause.
- Parts of Cinnamon are Python and cjs. A stock package that drops or re-versions a GObject-introspection typelib, or removes a Python module Cinnamon imports, breaks the desktop with every `DT_NEEDED` intact. The check would report clean in the scenario the concept was written for.
- Not covered: symbols removed under an unchanged soname, libraries opened by name with `dlopen`, struct layout changes, out-of-tree kernel modules built for a removed kernel (detectable by path alone).
- The Perl rule may match nothing: Slackware's Perl directories are believed to be unversioned (unverified).
- `aaa_libraries` is believed to keep old sonames for a while (unverified), which would defer breakage and make a post-upgrade check report clean.
- A clean result will be read as "everything works".
- Resolution proposed: before writing C, run a throwaway check (`ldd` over the file lists of non-stock packages, plus a path check for interpreter directories) after the next several real upgrades, report-only, and record what actually breaks. Word the result "no breakage detected by these checks" and list what is not checked. Decide whether typelib and kernel-module checks are in scope.

**B9. Nothing records what a run changed, so the culprit package still cannot be named.** (`egm-implementation-readiness` Blocker; `egm-design`, `egm-structural`, `egm-codebase-details`, `egm-comprehension` Major or Nit)

- The problem statement says the user cannot name which stock package caused breakage. The concept records nothing that would change this.
- A post-only scan also reports breakage that existed before the run and blames it on the run.
- Resolution proposed: from the first cycle release, write a per-run journal: installed package list before and after, config diff, and a soname-to-package map taken before the upgrade. Run the breakage check before and after and report only the difference, naming the stock package and its old and new version for each newly missing soname. The cycle release must collect this data for the later detection release.

**B10. "csb wins" is undefined and can mean a downgrade.** (`egm-structural` Blocker; five others Major)

- csb ships `cinnamon-desktop` 6.6.2 and `nemo` 6.6.4. The installed `_SBo` builds are 6.8.0 and 6.8.1. Enforcing the rule means downgrading a running desktop, after which sbopkg offers the upgrade again and the two modules oscillate.
- `build-cinnamon.sh` builds and installs everything, so running the csb module would probably replace the three `_SBo` packages as a side effect (unverified).
- A global rule overrides a user who deliberately chose the SBo builds.
- The concept does not say whether repairing an existing mixed installation is in scope.
- Resolution proposed: ownership per package, derived from the installed tag. Apply the collision rule only to offers: suppress SBo upgrade offers for names in csb's `BUILD_ORDER`. Never change source or version downward automatically. Report a mismatch as its own condition with both versions. Ship the rule with the SBo module, not the csb module.

**B11. csb builds run as root from a predictable `/tmp` path, on unreviewed upstream HEAD.** (`egm-design` Blocker for module 6; `egm-codebase-details` Major)

- `/tmp/csb` can be pre-created by any local user or a compromised user process; the tool would then run a planted `build-cinnamon.sh` as root.
- "New commit, offer rebuild" executes whatever is on `master` with no review step.
- Resolution proposed: a root-owned checkout under `/var/lib/slack-update`, a recorded built commit, the commit log shown and confirmed before building.

**B12. The unprivileged SBo check has no fresh data source.** (`egm-codebase-details` Blocker; `egm-design`, `egm-structural`, `egm-comprehension`, `egm-implementation-readiness` Major)

- sbopkg needs root for the repository sync and for the update check. A user-level timer sees data as old as the last root sync.
- "Repository HEAD moved" is true almost always on the `current` branch and says nothing about the 16 installed packages.
- Options raised: fetch the `.info` file of each installed package after HEAD moves; a user-owned clone (large); a root-refreshed world-readable status file; or check SBo only inside the privileged cycle and show "unknown" in the tray.

**B13. There is no test seam for irreversible steps.** (`egm-implementation-readiness`; `egm-design` and `egm-codebase-details` as part of B6)

- `upgrade-all` cannot be undone, and the only test machine hosts the development tooling.
- Resolution proposed: resolve every external command through one table and prefix every path with a root variable, honoured only in an explicit test mode and ignored when running as root from the environment. Ship a fake slackpkg with programmable exit codes. Test whether slackpkg honours `ROOT=` and a `file://` mirror (both unverified); if it does, a local mirror of dummy packages in two snapshots exercises the whole cycle without touching the VM. Make a VM clone a mandatory step before each privileged test.

**B14. Crossing a release boundary is not detected.** (`egm-structural`)

- A 16.0 user who repoints the mirror to -current or to a later release and clicks "Update" gets the routine cycle applied to a release upgrade, which has its own documented manual ordering (unverified).
- Resolution proposed: record the installed release and the mirror target as a pair in state. If the pair changes or disagrees, refuse the automated cycle and point to the manual procedure.

**B15. Decisions missing before a first commit.** (`egm-implementation-readiness`, `egm-comprehension`)

These are not defects of the idea, but two implementers would build different things:

- Build system, source layout and install paths; whether autostart is system-wide or opt-in per user.
- Tray backend, and behaviour when no tray host exists.
- Config location and format, given two readers (C and Bash); state and log locations.
- What "pre-flight checks" contains, with block / warn / info per item.
- Exit-code contract. slackpkg is believed to return 20 for "nothing to do" and 50 for "slackpkg upgraded itself, re-run" (unverified). A script that stops on non-zero stops at `install-new` most days; one that ignores non-zero continues after real failures.
- Terminal emulator selection and launch syntax; how the tray learns the run ended.
- The fate of "Show list", which contradicts "does not need to list packages".

### Major objections

**Scope and need (Contrarian / YAGNI)**

- The stated tedium is five to seven commands. slackpkg's dialogs stay interactive, so the wrapper saves typing, not waiting or deciding. Module 2 is justified by its guards, not by chaining.
- On -current the ChangeLog changes almost daily, so a yes/no "updates available" icon is on nearly all the time and carries little information.
- The csb module serves the smallest audience, depends on a layout the tool does not control, and encodes one user's preference. The facts show SBo ahead of csb for three packages; whether SBo carries the whole Cinnamon set is unverified.
- Module 4 automates the step that produced the mixed Cinnamon state. sbopkg resolves no dependencies, some sources need manual download, and builds run for hours and fail.
- Rebuilds launched by the tool run from a terminal inside the session being replaced. A failure at package 20 of 39 leaves a partial desktop.
- The Arch Update model does not transfer directly: Arch has an unprivileged check that lists packages, systemd timers and pacman hooks. Slackware gives a yes/no answer and no list.
- Flatpak is one optional line at the end of the script, not a module.
- A ROADMAP of every step, BUILD.md and six staged publications precede any evidence that the core is useful.

**Breakage detection mechanics**

- A libelf helper yields only `DT_NEEDED`. Deciding whether an entry resolves means reimplementing the loader search: RPATH and RUNPATH precedence, `$ORIGIN`, `ld.so.conf` includes, default directories, hardware-capability subdirectories, ELF class and machine. Every gap is a false positive, and false positives destroy trust in a tool whose only output is a warning.
- `ldd` (the real loader in trace mode) gives the authoritative answer. If the C helper stays, `ldd` is its test oracle; the acceptance criterion is agreement with `ldd` on the 56 installed third-party packages.
- The helper reads only world-readable data and needs no root. Run inside the root phase, it is also a third-party binary that the upgrade can break at the moment it is needed. A helper that fails to start must produce "breakage check not performed", never "no breakage". Exit codes proposed: 0 clean, 1 breakage, 2 checker failed.
- Tag is the wrong selector. `_SBo` and `_csb` miss `_wsr`, custom tags and slackpkg+ repository packages. Define third-party as "installed and not in the stock package list"; use tags only to route rebuilds.
- Step order: running SBo upgrades before the breakage check builds against broken libraries, and an SBo upgrade can itself break other SBo packages. Proposed order: slackpkg, check, rebuild, SBo upgrades, check again, with a bounded loop.
- Each finding must be explainable: package, file, missing soname, directories searched, previous provider. An ignore file is needed for accepted findings.
- Interpreter versions must be derived at run time, not hard-coded.
- Existing tools to study before module 5 (all unverified): sbotools 3.x is reported to check for missing shared objects and interpreter version bumps; `sbbdep`; Arch's `checkrebuild`. None is stock, so none can be a dependency, but each encodes false-positive handling.

**Update cycle failure modes**

- slackpkg self-upgrade: slackpkg is believed to upgrade itself first, exit, and ask to be re-run (unverified). That is also when `slackpkg.conf.new` and `blacklist.new` appear.
- Lock behaviour between the tray check and a root run is unknown (unverified). A timed check during an upgrade could fail, or a killed check could leave a lock that blocks the root run. A tool-level lock is needed, honoured by tray and script, and root-only so a local user cannot block updates by holding it.
- A kernel upgrade inside the run removes the running kernel's modules. SBo kernel-module packages default to building for `uname -r` (unverified). "Reboot required" needs to be a persisted state with pending steps.
- The tool can be upgraded while it runs. As an `_SBo` package, module 4 can replace the running script; Bash reads scripts incrementally. Wrap the script in a `main` function called on the last line; upgrade itself last or exclude itself. The tray keeps running against replaced GTK and glib and should re-execute after a run.
- The cycle hides the ChangeLog. On -current, manual steps are announced only there. Show the new entries after `slackpkg update` and ask to continue.
- `update-grub` failure handling is undefined: keep a copy of `grub.cfg`, and on failure state "do not reboot before fixing".

**Tray and notification**

- libappindicator is unmaintained and may be dropped from a later Slackware. On this Cinnamon session it works only through the legacy X11 tray fallback, which does not exist on Wayland. It cannot deliver a left click, so Arch Update's "click opens terminal" cannot be reproduced; the action is menu only.
- With no tray host there is an invisible process with a running timer and no way to reach the menu. Every menu action must also exist as a command.
- Check logic inside the GTK process cannot be reproduced from a shell or tested without a GUI. Put it in a CLI with documented exit codes and a versioned status file; the tray only schedules and displays.
- The state set is incomplete and has no priority order; several states can hold at once (updates, breakage, reboot needed). libappindicator has no tooltip (unverified), so the first menu line must be a status line.
- Notification fatigue: notify once per distinct state, not per check and not again after a tray restart; no notification while a cycle runs.
- Timers: GLib timeouts do not advance during suspend (unverified). Persist the wall-clock time of the last check. At login the network may be down; that is not an error.
- A system-wide autostart file starts a tray for every user, including users who cannot become root. Enforce a single instance.
- No terminal launcher is standard on Slackware. Each emulator has its own "run this command" syntax, and some return at once (unverified), so the tray cannot wait on the child.

**UX of the terminal run**

- One run can contain ten to twenty prompts with no map. Print "Step n of N", what the step does and what will be asked. Separate dangerous prompts and require a typed word, not Enter.
- "Overwrite" at the `.new` prompt is believed to apply to all `.new` files at once (unverified). After the run, state "your blacklist lost these lines" with the restore command.
- End with a table: each step done, skipped (reason) or failed (code); what changed; leftover `.new` files; next action; log path. Always wait for Enter before closing.
- The rebuild offer lacks a time warning, a "later" answer, a persistent reminder and a message for sources that need manual download.
- Terms a first-time user will not understand need plain wording in the UI and a glossary in README.md: "ABI change", "breakage", "csb", "csb wins", "module", "source", `.new` file, blacklist, `clean-system`, rebuild. "ABI change" is the wrong name for the check; use "missing library or stale interpreter directory".
- There is no command-line contract: no command name, subcommands, exit codes, check-only command or dry run. A dry run can only list steps, because `slackpkg update` already changes local state.

**Observability and debuggability**

- Log destinations are undefined. The tray's stderr under XDG autostart is effectively lost (unverified). The cycle's output dies with the terminal.
- Piping slackpkg through `tee` would likely break its dialog (unverified). Log step boundaries (step, command, exit code, duration); a full transcript is optional.
- The tray has no channel to learn the run outcome. Proposed: a versioned status file written by root with write-then-rename, plus a lock that means "run in progress".
- An sbopkg failure hours in leaves no usable record. One package per invocation maps an exit code to a package.
- A diagnostic dump command is needed for bug reports from public users: versions, session type, tray host presence, bootloader setting, slackpkg+ presence, mirror.

**Cost and resource use**

- No polling budget is stated. What `check-updates` downloads on slackpkg 16.0.1 is unknown: a small checksum file or the multi-megabyte ChangeLog (unverified). Mirrors are volunteer-run. Proposed: stock check every 6 to 12 hours with jitter, other sources daily, conditional requests where the tool fetches itself, backoff on failure.
- For csb use `git ls-remote` (one request), not the GitHub REST API, whose unauthenticated limit a shared address can exhaust (unverified).
- The ELF scan is cheap but needs rules: skip documentation, locale and icon directories by prefix; cache a per-package inventory.
- Tray memory is tens of megabytes resident for a yes/no icon (unverified estimate). State a budget and measure.
- Hours-long rebuilds: gigabytes in `/tmp` (unverified), no resume for csb after a mid-run failure, credential expiry, suspend. A free-space pre-flight for build directories is needed.

**Migration and backward compatibility**

- -current and stable need different defaults, and the concept has no policy table. On stable, `clean-system` is not part of routine patching by convention (unverified), and its only realistic effect is removing third-party packages. Proposed: `clean-system` off on stable.
- No rule distinguishes -current from 16.0. The sbopkg branch and the csb branch depend on it. Proposed source of truth: the configured mirror line, shown in pre-flight, never guessed silently.
- slackpkg+ is claimed but not modelled. It changes `update`, priorities, GPG handling and possibly `check-updates` and `clean-system` (unverified). Proposed: detect it and treat it as untested, notify-only, until tested.
- slack-update's own config and state have no schema or migration rule. Shipping its config as `.new` reuses the mechanism believed to have lost `_csb`. Proposed: unknown keys ignored with a warning, missing keys take defaults, an unresolved `slack-update.conf.new` never blocks operation, state files carry a format number.
- Nothing checks that the sbopkg repository branch matches the system.
- csb detection is underspecified: no recorded built commit, so no baseline on first run; a README-only commit would trigger an offer of a multi-hour rebuild; the branch for 16.0 may not exist yet. Proposed: compare per-package VERSION and BUILD, not commits; record a baseline on first run and offer nothing.

**Long-term maintenance**

- One author maintains six modules, a C tray on an unmaintained library, a root Bash orchestrator, a C helper, two Slackware targets and two third-party repositories whose layout the tool does not control.
- No versioning scheme or declared compatibility surface exists. Proposed: 0.x until all modules are published; stable interfaces are config keys, exit codes and state format; at run time probe the behaviours the tool relies on and fall back to notify-only when a probe fails.
- Published SlackBuilds.org versions cannot be recalled. When -current breaks the tool there is no remote switch, so the tool must fail closed on an unrecognised environment.
- SlackBuilds.org carries one package with one version, not modules. The concept does not say how an unpublished module exists in a released tarball. Proposed: modules ship marked experimental and off by default; promotion is a version bump.
- "A period of real use" has no definition. A time-based soak on stable exercises almost nothing. Proposed: event-based exit criteria per module (a number of complete cycles including a kernel upgrade, a `.new` prompt, a slackpkg self-upgrade, a failed step, an abort, and for detection a replay across a known soname bump).
- A flat "ordered checklist of every step" is not workable: later steps are not knowable now, and soak periods overlap with development. Proposed: one milestone per release with scope, prerequisites, tasks, exit criteria, evidence, status and publication record, plus an "Open decisions" section.
- No lint or test harness is named for a root Bash script. shellcheck is not stock; the author must say whether "stock only" covers developer tooling or only build and runtime dependencies.
- Repository documents need content the concept does not supply: support matrix, safety guarantees and non-guarantees, exact commands run as root, uninstall, troubleshooting, security contact, release procedure, SlackBuild packaging files, `COPYING`, a changelog, a man page.

### Nits

- "16.0 RC1" and package versions in prose will go stale; keep them only in a dated support matrix.
- Check that the name `slack-update` does not collide with an existing SBo or stock package.
- Force `LC_ALL=C` wherever output is parsed.
- A long `dialog` list needs a minimum terminal size; set geometry and a window title.
- Honour `NO_COLOR`; give all status as text; do not override the user's slackpkg `DIALOG` and `BATCH` settings.
- Decide whether UI strings are English-only for good or gettext-ready.
- Decide whether flatpak runtime updates count as "updates available"; `flatpak remote-ls --updates` is believed to exit 0 either way (unverified).
- Package database pitfalls: file list entries are relative paths, symlinks are created by install scripts and not listed (unverified), `.new` names are listed but renamed on install.
- Decide whether the Bash part is one file or one per module; this affects the self-replacement risk and packaging.

### Inventive contradictions and resolution patterns

| # | Contradiction | Pattern | Proposal | Secondary trade-off |
| --- | --- | --- | --- | --- |
| C1 | The upgrade must be applied completely, but applying it is the only way the concept learns what it breaks. | Preliminary action; use of resources already present. | Three tiers. T0, unprivileged: join the sonames third-party ELF files need with the stock package that provides each and with the new ChangeLog entries, to state "this update upgrades package X, which provides a library N third-party packages need". T1, root, before install: download without installing and read `DT_SONAME` from the incoming libraries. T2, after install: as in the concept, but reporting only the difference from a baseline. | T1 lengthens the pre-install phase and needs cache space. It predicts only soname-level and path-level breaks; a clean result must read "no breakage predicted at soname level". On -current the upgrade cannot be avoided anyway, so this buys forewarning, not avoidance. |
| C2 | Only verified breakage should be reported so the tool is trusted, but a reimplemented loader search gives false alarms and misses. | Differential measurement; let the real loader answer. | Record "resolves or not" per third-party ELF in the periodic check and report only regressions. Ask the loader for resolution; use libelf only to enumerate. Add a typelib existence check and an interpreter version stamp. | Stored state must be invalidated correctly. The first run has no baseline and must say "unknown". The text scan for typelib requirements is heuristic. |
| C3 | The rebuild must happen after the new libraries are installed, but installing them breaks the old build for hours. | Separation in space; cushioning in advance. | (a) Keep the repair path stock-only: the cycle runs from a text console and launches a stock terminal. (b) Before the upgrade, copy the libraries predicted to vanish into a private directory, activated and deactivated by one explicit command. (c) Build in an alternate root before committing; recorded as a reasoned non-goal for early releases. | (b) keeps outdated, possibly vulnerable libraries loadable; two versions of a library in one process can crash; it helps only ELF-level breaks. |
| C4 | The check must be unprivileged, but only root `slackpkg update` knows the package list. | Resource already present. | Fetch the mirror's `ChangeLog.txt` directly and compare with the local copy. The new section gives names, counts and advance notice of a kernel change. This also removes the `slackpkg.conf.new` failure (B2). | The ChangeLog is free text and unsigned: it may be displayed but must never drive an action. It is untrusted input to a C program. Mirror handling (file, ftp, slackpkg+ repositories) is reimplemented. |
| C5 | Obsolete stock packages must be removed, but `clean-system` defines obsolete as "not in the repository and not blacklisted", a fail-open set guarded by a file the same cycle can overwrite. | Inversion (allowlist instead of blacklist); checking at the point of use. | Obtain slackpkg's removal list without acting and refuse if any entry is not stock. Stronger: do not call `clean-system`; remove by name only packages listed as "Removed." in the ChangeLog and carrying a stock build field. | The stronger form misses older orphans and renamed or split packages and depends on ChangeLog wording. Any uncertainty must fail closed. |
| C6 | The cycle should be visible on the desktop, but it dies with the session it is replacing. | Extraction. | Run inside a detached `screen` or `tmux` session; the emulator only attaches. | One more layer; dialog rendering inside a multiplexer; users unfamiliar with detaching. |
| C7 | The user should see that updates exist, but that costs a resident GTK process on an unmaintained library across three desktops. | Segmentation into checker, state file and presenter. | A one-shot non-GTK checker writes a state file. Presenters only read it: a notification on state change, a `status` command, and the tray as an optional presenter. | A cron job lacks the session bus address. Notification action buttons need a live process. More artefacts to package. |
| C8 | "Publish only what survived real use" pushes the visible tray first, but the tray has the most desktop variance and the least novelty. | Preliminary action. | Release the read-only helper and `status` command first. | The first release has no GUI and looks less like Arch Update. |
| C9 | Broad configuration support is wanted, but each supported configuration is one the author cannot test. | Capability gating; cheap fixtures. | Gate every automated action on a detected configuration listed in a tested matrix. Outside it the tool prints the command and the reason and does not run it. Give every check a root-prefix parameter for fixture trees. | Users in untested configurations get less automation; the matrix needs maintenance; fixtures are not real systems. |
| C10 | One global precedence rule is wanted, but ownership is per package and the machine is already mixed. | Intermediary (ownership table). | Declared owner is csb when the name is in `BUILD_ORDER`; observed owner is the installed tag. A mismatch is a reported conflict. Never downgrade automatically. | `BUILD_ORDER` must be fetched before the csb module exists. The tool must compute its own SBo candidate list. |
| C11 | A single elevated run is wanted, but flatpak user updates and user state must stay unprivileged, and sudo is not configured by default. | Segmentation in time. | User phase, one root block, user phase. Detect the elevation method. | `su` needs the root password; the root block must not write into the user's home. |
| C12 | One behaviour for both targets is wanted, but soname breakage is routine on -current and rare on stable. | Dynamics. | Derive a profile from the configured mirror line. | Two code paths to test. |

### Ideal Final Result

The system already records most of what is needed. Third-party ELF files state their own needs, pkgtools keeps the file lists of current and replaced packages (the replaced-package records are unverified on this machine), and the public ChangeLog announces what is coming. The ideal slack-update adds almost no mechanism: a read-only reader that joins these three sources, so the user knows before committing which third-party packages will break and which stock package is responsible. The upgrade itself stays plain slackpkg, wrapped only in guards that fail closed.

### Claims to verify on the target machine

Reviewers relied on these without being able to check them:

- Exit code and first output line of `LC_ALL=C slackpkg check-updates` for: no updates, updates, pending `slackpkg.conf.new`, network down, no mirror selected, lock held, GPG key missing.
- slackpkg exit codes 20 and 50, the code on a cancelled dialog, and the self-upgrade re-run behaviour.
- Whether `slackpkg -batch=on -default_answer=n clean-system` prints the candidate list and removes nothing. Test on a clone.
- Whether `clean-system` candidates are preselected in the dialog, and whether "Overwrite" at the `.new` prompt applies to all files.
- What `check-updates` downloads, and whether it creates a lock as a normal user.
- Whether slackpkg honours `ROOT=` and a `file://` mirror; which download-only mechanism exists.
- Whether `/var/lib/pkgtools/removed_packages` exists, is world-readable, and uses an `-upgraded-<timestamp>` suffix.
- Whether `/var/lib/slackpkg` files are readable without root.
- Whether the ChangeLog uses a fixed phrase for soname bumps.
- The Perl vendor directory layout (`perl -V:vendorarch`), and where installed `_SBo` Perl modules live.
- Whether `aaa_libraries` retains old sonames.
- Whether `screen`, `tmux`, `efibootmgr`, `script`, meson and libgirepository are stock.
- How `pkexec` behaves in a terminal, and what PATH `su -c` provides.
- Whether -current kernel packages regenerate the initrd; what Slackware's `update-grub` is.
- Whether sbotools already performs the breakage check; whether SBo carries the whole Cinnamon set; whether csb packages can be built individually; whether `BUILD_ORDER` names equal package names.
- Tray and notification behaviour on Xfce, on KDE Plasma, and on Cinnamon with `enable-indicators` true.
- Whether SlackBuilds.org accepts submissions only for its stable tree, and whether it requires stock-only dependencies or also allows other SBo packages.
- The false-positive rate of an `ldd`-based scan on the 56 installed third-party packages today.

## Goals vs. Non-Goals

* **In-Scope Goals:**
  * Notify the user, without root, that updates exist for stock packages and for each optional source.
  * Run the slackpkg cycle step by step in a terminal, with pre-flight checks, leaving slackpkg's own dialogs in place.
  * Handle the bootloader step after a kernel change: GRUB with confirmation; lilo and elilo by warning.
  * Update Flatpak system and user installations when flatpak is installed.
  * Detect newer SBo versions and upgrade through sbopkg when sbopkg is installed.
  * After the upgrade, report verifiable breakage of installed third-party packages and offer a rebuild.
  * Detect csb changes and offer a Cinnamon rebuild.
  * Work on Slackware -current and 16.0, with stock Slackware dependencies only, so the package can be submitted to SlackBuilds.org.
  * Conservative behaviour: nothing destructive without confirmation; nothing published without testing.
  * Repository contains README.md, BUILD.md and ROADMAP.md, in English.
* **Out-of-Scope Non-Goals:**
  * Decided by the author:
    * An own GUI window for package selection or `.new` prompts.
    * Forced or automatic rebuilds.
    * Dependencies outside stock Slackware; network access at build time.
    * Detecting breakage that cannot be verified after the upgrade.
    * Automatic downgrade or automatic change of a package's source between SBo and csb (decided after the review).
    * Automation on configurations outside the tested matrix; the tool is advisory there (decided after the review).
    * A tray icon in the first version (decided after the review; it comes in a later milestone).
  * Proposed by reviewers, not yet decided by the author:
    * Predicting breakage before the upgrade (contradiction C1). It was set aside before the review and reopened after it.
    * Rollback of an upgrade (state irreversibility explicitly).
    * Silent edits to `/etc/slackpkg/blacklist` or automatic resolution of `.new` files.
    * A `--yes` or unattended mode; any NOPASSWD or passwordless polkit rule.
    * Running a release upgrade (16.0 to a later release, or stable to -current) through the routine cycle.
    * Symbol-level, struct-layout and `dlopen` breakage detection.
    * Building in an alternate root before committing (C3 option c).

## Alternatives Weighed

### Author decisions

* **Own GUI window for package selection and `.new` prompts.** Rejected by author: it would reimplement or screen-scrape slackpkg's dialogs.
* **Everything in C.** Rejected by author: orchestrating shell tools in C costs more code than Bash.
* **Tray in Python.** Rejected by author: it breaks when -current bumps the Python version.
* **Tray in Rust.** Rejected by author: cargo downloads at build time, which SlackBuilds.org does not allow.
* **Tray in Qt.** Rejected by author: Qt requires C++.
* **Forced automatic rebuilds.** Rejected by author: builds take hours and can fail.
* **"csb wins" as a global precedence rule.** Rejected by author after the review: it would downgrade installed packages and make the SBo and csb modules undo each other. Replaced by "never downgrade and never change a package's source automatically".
* **Tray icon as the first module.** Rejected by author after the review: it addresses neither stated pain. The read-only breakage check comes first.
* **Automating every configuration from the first public version.** Rejected by author after the review: only one configuration can be tested today.

### Raised by reviewers, undecided

* **Predict breakage before the upgrade from data already on disk** (C1: third-party `DT_NEEDED`, package file lists, ChangeLog, downloaded packages). Before the review this was set aside on the grounds that Slackware has no dependency metadata. Reviewers pointed out that the third-party ELF files carry that metadata themselves, so the question is open again. Cost: heuristic, more code, forewarning only.
* **Drop the tray; use `sun` for notification.** Cost: two tools for the user; `sun` knows nothing about SBo, flatpak or csb.
* **No resident tray process:** an XDG-autostart shell loop or user cron job calling `notify-send`. Cost: no persistent icon; cron lacks the session bus address.
* **Checker, state file and thin presenter** instead of check logic inside the GTK process. Cost: more artefacts to package.
* **Other tray back-ends:** `GtkStatusIcon` (gives a left click; X11 only, deprecated) or StatusNotifierItem written directly over GDBus (no libappindicator; more code, no X11 fallback, so no icon in the current Cinnamon configuration).
* **Fetch `ChangeLog.txt` directly instead of `slackpkg check-updates`.** Cost: reimplements mirror handling; unsigned free text.
* **Root cron job that refreshes metadata and writes a world-readable status file.** Cost: unattended root network activity; contradicts the unprivileged-check principle.
* **Breakage check in Bash with `ldd` and `readelf` instead of a libelf C helper**, at least as a prototype and test oracle. Cost: one process per file, slower, departs from the C preference, `readelf` needs binutils.
* **Parse `DT_NEEDED` with `<elf.h>` only**, removing the libelf runtime dependency from the component that must survive every upgrade. Cost: hand-written ELF parsing.
* **Do not call `clean-system`; remove by name only packages the ChangeLog lists as removed.** Cost: misses older orphans; depends on ChangeLog wording.
* **`clean-system` off by default, or off on stable.** Cost: obsolete packages accumulate until the user acts.
* **Run the root phase in `screen` or `tmux`.** Cost: one more runtime dependency and layer.
* **Single root worker instead of per-step elevation.** Cost: a longer continuous root window.
* **No bootloader autodetection:** one user-set command or setting, empty by default, with a reminder when empty. Cost: one manual configuration step.
* **With lilo or elilo, exclude kernel packages from the automated upgrade.** Cost: blacklist manipulation or a manual kernel step.
* **Reduce the SBo module to a report** ("SBo updates exist") and let the user run sbopkg. Cost: less automation of the stated cycle.
* **Cut rebuilds launched by the tool; print the broken packages and the exact command.** Cost: the user runs the rebuild by hand.
* **Cut the csb module**, keep the detector tag-agnostic so csb packages are still covered, and fix the mixed Cinnamon state once by hand. Variants: move Cinnamon fully to SBo if SBo carries the full set (unverified); csb through a slackpkg+ binary repository if one exists (unverified); keep csb outside the public package behind a small module contract.
* **Smallest viable scope** (`egm-zoom-out`): one Bash script run in a terminal, with pre-flight, blacklist guard, slackpkg steps, configured bootloader command, read-only breakage report and reminders for SBo and flatpak. Estimated 150 to 250 lines and one configuration to test.
* **Contribute to `sun`** instead of a new notifier. Cost: solves neither stated pain.
* **slackpkg extension hook for the post-upgrade check.** Cost: fragile; not recommended by the reviewer who raised it.
* **Retain old libraries temporarily** during rebuilds (C3 option b). Cost: outdated libraries stay loadable.

## Key Decisions & Staging for Next Steps

### Decisions already taken by the author

1. The tray and the helper are C. The terminal cycle is Bash.
2. Dependencies are stock Slackware packages only.
3. slackpkg keeps its own dialogs; the tool does not replace them.
4. Rebuilds are offered, never forced.
5. "ABI change" means what can be verified broken after the upgrade.
6. GRUB is automated with confirmation; lilo and elilo are only warned about.
7. When a package exists in both SBo and csb, csb wins.
8. One module at a time; a module is published only after a period of real use.
9. Licence GPLv3+; README.md, BUILD.md and ROADMAP.md in English.
10. The first six alternatives listed under "Author decisions" are rejected.

Reviewers contest decisions 1 (for the helper), 5, 6, 7 and the release order in 8. They do not contest 2, 3, 4 or 9.

### Decisions taken by the author after the review (2026-11-10)

These replace decisions 7 and 8 above and answer open questions 1, 2, 4 and 7 below.

1. **Order.** The read-only breakage check comes first, starting as an `ldd`-based prototype that only reports. The update check and notification come next, then the tray icon, then the privileged slackpkg cycle, then flatpak, SBo upgrades, rebuild offers and csb. The first version has no tray icon.
2. **Public scope.** The tool is published with a table of tested configurations. Inside the table it acts; outside it only reports and prints the command, without running it. The author adds virtual machines later to move more configurations into the table.
3. **csb.** It is the last module and is not part of the first public version. "csb wins" is replaced by: never downgrade and never change a package's source automatically; a package that exists in both SBo and csb with different versions is reported as a conflict.
4. **Machine state.** Before any implementation the author restores `_csb` in the slackpkg blacklist and covers `_wsr`, resolves `slackpkg.conf.new`, and unifies the installed Cinnamon under csb. Verifying these three fixes is the first step of the next session.

Still open from the review: whether breakage is also predicted before the upgrade (C1), and whether the checker stays an `ldd` script or becomes a C helper. Both are decided from the prototype's results. The remaining questions below are carried in `ROADMAP.md` under "Open decisions".

### Open questions, in the order they block work

**Before any code**

1. Which constraint gives way: "public tool for any Slackware user" or "anything published must have been tested"? What is the first published support matrix?
2. Does the release order change so the read-only breakage check comes first or second? Is the tray kept as module 1, moved last, or dropped in favour of `sun`?
3. What classes were the past breakages? Will a throwaway `ldd`-based check be run report-only over the next several real upgrades before the detector is specified? If it finds nothing across real breakages, does the project continue?
4. Is the csb module part of the public tool? Is the mixed Cinnamon state fixed by hand first, and in which direction?
5. Is C a requirement for the helper, or a preference that yields to `ldd` if `ldd` is correct and fast enough?
6. Does "stock only" apply to developer tooling (shellcheck in CI), or only to build and runtime dependencies?
7. Do the three things on the author's machine get fixed now, independent of the tool: restore `_csb` (and cover `_wsr`) in the blacklist, resolve `slackpkg.conf.new`, unify Cinnamon on one source?

**Before module 1 (check and notification)**

8. The per-source state model, including "check failed" and "run incomplete", and the measured exit-code table for `check-updates`.
9. Check source: `slackpkg check-updates`, or a direct ChangeLog fetch?
10. Tray backend, and behaviour when no tray host exists. Is the check a separate CLI that the tray only displays?
11. Menu contents at release 1: what happens to "Show list" and "Update"?
12. Config and state locations and formats, with a format version; build system and install paths; autostart system-wide or opt-in.
13. Check interval, floor, first-check delay, retry, timeout, and notification policy. One default for -current and stable, or two?
14. Which sources module 1 checks. How SBo and csb status is obtained without root, or whether they show "unknown".
15. A measurable exit criterion for "survived a period of real use".

**Before module 2 (slackpkg cycle)**

16. Root acquisition: elevate once or per step; order of sudo, `su -c` and `pkexec`; how the invoking user is passed across.
17. The `clean-system` guard: on by default or opt-in; refusal rule; may the tool ever edit the blacklist?
18. Bootloader: stored setting or detection; blocking acknowledgement for lilo and elilo; kernel-change detection; initrd policy; `update-grub` failure handling.
19. Behaviour when the terminal or session dies: `screen`/`tmux`, HUP handling, or accepted and documented risk. Is a plain console run supported?
20. The exact pre-flight list with block / warn / info per item.
21. Step exit-code table, run exit codes, stop / continue / ask per step, and handling of the slackpkg self-upgrade.
22. Status-file and lock contract between cycle and tray; run log format; the before/after package journal.
23. Test seam, and the result of the `ROOT=` and local-mirror spike.
24. Rule for telling -current from 16.0; behaviour when the mirror target changes; policy table per target; slackpkg+ handling.
25. Self-upgrade safety of the script and restart of the tray.
26. Terminal emulator selection and launch syntax.

**Before modules 3 to 6**

27. Flatpak: system installation as root or through polkit; user installation as the user; whether runtime updates count.
28. SBo: which sbopkg invocation; who handles queue files and dependency order; failure policy for dependents; exclusion list for names owned by another source.
29. Detection scope: every non-stock package or only `_SBo` and `_csb`; typelib, kernel-module and symbol-version checks in or out; baseline and attribution; ignore file.
30. Rebuild offer: per package with now / later / never; order after or before SBo upgrades; kernel-module rebuilds after reboot.
31. csb: checkout location and owner; branch rule; baseline when the built commit is unknown; whole-set rebuild or single package; exact meaning of "csb wins".

### Staging

1. The author fixes the three machine issues in question 7. The next session verifies them first.
2. Clone the VM, then run the verification list under "Claims to verify on the target machine" on the clone and record the results.
3. Questions 1, 2, 4 and 7 are answered above. Questions 3, 5 and 6 are answered during the first milestones.
4. `ROADMAP.md` holds the milestones with their tasks and exit criteria, plus an "Open decisions" section carrying the remaining questions.
5. A milestone starts only after its group of questions is answered.
