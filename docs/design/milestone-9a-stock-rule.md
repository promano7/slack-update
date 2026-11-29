# Milestone 9a: corrections that need no measurement

* **Author:** promano7
* **Date:** 2026-11-29

This is the design of stage 9a of Milestone 9. It records decision D28. The
brief is
[milestone-9-slackpkgplus-brief.md](milestone-9-slackpkgplus-brief.md); it says
why each correction is needed. slackpkg+ has been read in source and not run.

## Goals

On a system with slackpkg+ installed, slack-update does not give a wrong answer
that local code alone shows to be wrong, and does not send the user to a command
that refuses. A plain system sees no change, except where the stock rule changes
a result on purpose.

Not in this stage: any reading of the output of slackpkg+, the safety of the
check (B2 and D31 of the brief), D29 to D32, and any change to the root readers
of `pkglist`, to exit codes or to `broken --tsv`.

## The stock rule (D28)

A line of `pkglist` is a **stock line** when its first field is `slackware`,
`slackware64`, `extra`, `pasture`, `patches` or `testing`. The first field is the
first directory of the package's path (`/usr/libexec/slackpkg/pkglist.awk`), and
`PRIORITY` of `slackpkg.conf` names the same directories. Any other first field
is not stock, whatever the variant says: `pkglist` is rewritten only by
`slackpkg update`, so the lines of a repository remain after slackpkg+ is removed.

A package is **stock** when its name and its tag are on one stock line. The tag
is the build field without its leading digits, and may be empty. Stock packages
can carry a tag (`emacs 2_regular`, `slackpkg+ 1alien`, and `_slack15.0` in the
patches of a stable release), so "a tag means third-party" is not used.

On the test machine (2026-11-29, 1976 installed packages) the rule by name gives
1915 stock packages and the rule by name and tag gives the same 1915.

### Approaches

- **Name and tag on a stock line.** Chosen. It works for a package older than the
  list and needs no repository line. It newly checks a local rebuild, with a tag,
  of a stock package.
- **The full name is on a repository line and not on a stock one.** Fails for a
  package that is older than the list.
- **The tag is on a repository line.** Needs repository lines to be there, and
  `alien` is also a stock tag.

### Limit

A repository package without a tag that has the name of a stock package is still
taken as stock and is not checked. The README says so.

## `broken`

The preflight keeps the pairs of name and tag of the stock lines. A list with no
stock line ends the check with exit 2, as an empty list does. The baseline files
do not change; a finding in a package that the rule newly checks is marked like
any other. Two consequences on a plain system: a broken `_csb` package whose name
Slackware also ships now gets the csb advice, and the step `csb` of a run rebuilds
it; an `_SBo` package whose name has become stock gets the `sbopkg -i` advice.

## The csb conflict

`csb_stock_version` reads stock lines only, the first one with the name, so the
word "stock" and the version next to it belong together. Repository lines are
ignored: conflicts with the repositories are not part of the milestone. The key of
the cached result begins with a format word, so a result that older code wrote is
not used.

## `upgrade_pending`

`run-state` keeps `upgrade_pending` until a run ends `upgrade-all`. Where
`upgrade` refuses, no run can clear it, and the check would answer "updates
available" for ever. So the check ignores it where a mismatch of the gate lasts:
a variant that is not `plain`, a known release other than current, or a lilo or
elilo configuration next to GRUB (the brief named the variant only). `status` says
so in two lines, in each of its three states:

```
  The last update run did not install the packages of its ChangeLog entries.
  They are not counted, because slack-update upgrade does not run on this system.
```

`run-state` itself is not changed, and it counts again when the mismatch is gone.
The first version used `cycle_gate` as a whole. The review of the branch found that
an EFI partition that is not mounted would then turn "updates available" into "no
new updates" on a plain system, so a boot loader that is not found, an unknown
release and the mirrors do not count as a mismatch here. A system with lilo and no
GRUB at all is therefore still stuck.

With a result stored before the mismatch appeared, `status` cannot tell new entries
from the packages that were counted; until the next check it says "The last check
found Slackware updates."

## The csb advice of `broken`

`cycle_gate` decides the line about `_csb` packages. Where it finds any mismatch,
`upgrade` refuses now, and the line is:

```
The broken csb packages are not rebuilt here: slack-update upgrade does not run on this system.
```

No command is given. The `sbopkg -i` advice stays as it is.

## The refusal

The line of the gate (`slackpkg variant is slackpkg+; only plain is supported`)
stays, with every other block. When the variant is slackpkg+, two lines follow the
blocks:

```
slack-update: slackpkg+ is installed, and upgrade does not run on a system that has it; its SBo, Flatpak and csb steps do not run there either
slack-update: check, status, watch, broken and the tray still run here without root; they have not been tested with slackpkg+
```

The second line does not say that they work. B2, B3 and M1 of the brief are not
measured: `check` and `watch` could become a `slackpkg update`, and `broken` could
stop with exit 2. Stage 9b changes the line from what the measurement shows.

## Tests

Each rule has its test in `make check`: the scan (a repository package with the
name of a stock one, a stock package with a tag, a list with repository lines
only), `csb_stock_version` and the cached result, `check` and `status` with
`upgrade_pending`, the advice, and the refusal. `cycle-common.sh` and
`csb-common.sh` are part of the root program, so the author runs `sudo make
check-root` once.
