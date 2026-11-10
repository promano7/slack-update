# Breakage journal

This journal collects evidence for Milestone 1a of the [roadmap](../ROADMAP.md).
The prototype `prototype/check-broken.sh` is run before and after each real
system upgrade. Each run is recorded here, together with any breakage the user
noticed, whether or not the prototype reported it. The final breakage check is
specified from these results.

## Procedure for each upgrade

The prototype needs no root and changes nothing on the system. Snapshots are
kept outside the repository, because they list the packages installed on one
machine.

1. Before the upgrade, save a snapshot:

   ```sh
   prototype/check-broken.sh scan --save ~/.local/state/slack-update/snapshots
   ```

2. Run the upgrade as usual.

3. After the upgrade, save another snapshot with the same command.

4. Compare the two snapshots, using the directory names the two runs printed:

   ```sh
   prototype/check-broken.sh compare OLD_SNAPSHOT NEW_SNAPSHOT
   ```

5. Add an entry below with the date, the packages that changed, the findings
   that appeared, and anything that stopped working, including what the
   prototype did not report.

## What the prototype checks

- Every installed package whose name is not in the stock package list
  (`/var/lib/slackpkg/pkglist`) counts as third-party, whatever its tag.
- For each ELF file of those packages, `ldd` is asked which needed libraries do
  not resolve.
- Files installed under a Python directory of another version than the system
  `python3` are reported.

It does not check: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python imports,
JavaScript modules, or kernel modules.

## Known false positives

| Seen | Case | Handling |
| --- | --- | --- |
| 2026-11-10 | `muffin`: the plugin `/usr/lib64/muffin/plugins/libdefault.so` needs `libmuffin-clutter-0.so.0`, which lives in the private directory `/usr/lib64/muffin`. The plugin has no search path of its own; the `muffin` program that loads it has already loaded that library. `ldd` on the plugin alone reports "not found". | A library that does not resolve but is shipped by the same package is reported as `bundled-lib`, which is informational and does not count as breakage. The package lists the real file (`.so.0.0.0`) while the needed name (`.so.0`) is a symlink made by the install script, so the match accepts a file name that extends the needed name. |

## Entries

### 2026-11-10 - baseline

- System: Slackware64 -current, kernel 6.18.45, Python 3.12.
- No upgrade was run for this entry. It records the starting state.
- Third-party packages: 53. These are 39 `_csb`, 12 `_SBo`, 1 `_wsr` and
  `grantlee`, which has no tag: it is a former stock package that is no longer
  in the stock list.
- ELF files checked: 156. The scan took about 9 seconds.
- Findings: 0.
- Informational: 1 (`bundled-lib`, the `muffin` plugin described above).
- Breakage noticed by the user: none reported.

Upgrades recorded so far: 0 of the 5 the roadmap asks for.
