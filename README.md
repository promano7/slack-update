# slack-update

slack-update is an update helper for Slackware, modelled on
[Arch Update](https://github.com/Antiz96/arch-update). Its goal is to tell the
user when updates exist, run the update steps in order with safety checks, and
report third-party packages that an update has broken.

## Status

The project has closed milestones 0 to 9. The installed command can run the
stock Slackware update cycle in a terminal with checks, guards and a summary
(`slack-update upgrade` and `attach`, below), report third-party packages that
an upgrade has broken (`slack-update broken`) and tell when new Slackware
updates exist (`slack-update check`, `status` and `watch`). `upgrade` runs
commands as root, so it runs only on the tested configuration: Slackware
-current with GRUB on EFI and plain slackpkg. What has been tested so far: `make
check`, with fakes for slackpkg, su, sudo, tmux and update-grub, and `make
check-root`, which runs a test copy of the root phase as root with the real
slackpkg and `script` on dummy packages in a separate root (first passed on
2026-11-14). The front end, `slack-update upgrade` with the real tmux, su and
sudo, has done 28 real runs on the author's machine (recorded in
[docs/verified-facts.md](docs/verified-facts.md)). Flatpak updates are in the
check and in the cycle, and are tested in `make check` with a fake Flatpak and
in five real runs (facts 115 and 118 to 121). SlackBuilds.org (SBo) updates are
in the check and in the cycle, through sbopkg, and are tested in `make check`
with a fake sbopkg and in real runs (facts 145 to 150). Cinnamon SlackBuilds
(csb) updates are in the check and in the cycle, and are tested in `make check`
with a fake csb repository, fake SlackBuilds and a fake `upgradepkg`; two real
runs, from a text console, updated and rebuilt csb packages (facts 170 and 171).
The tray icon (`slack-update-tray`, see "Tray icon") is tested in `make check`
and ran on Cinnamon, KDE Plasma and Xfce, each under X11 and Wayland. It is not
part of `make install` yet.

[ROADMAP.md](ROADMAP.md) lists what is done and what comes next.

## What it will cover

- Stock Slackware packages, through `slackpkg`.
- SlackBuilds.org packages, through `sbopkg`, when it is installed.
- Flatpak applications, when flatpak is installed.
- The Cinnamon desktop built from
  [Cinnamon SlackBuilds](https://github.com/CinnamonSlackBuilds/csb), when it is
  installed.

It is developed and tested on Slackware -current. Slackware 16.0 is a target
that is not tested yet; the support matrix in [ROADMAP.md](ROADMAP.md) shows
what has been tested. It depends only on packages that are part of Slackware.

## Install

```sh
make
make install        # as root
```

This installs `/usr/bin/slack-update`, the root phase of `upgrade`
`/usr/libexec/slack-update/slack-update-root` (see "Upgrade") and the
autostart entry `/etc/xdg/autostart/slack-update-watch.desktop` (see "Update
check"). To
install somewhere else, or to remove it, see [BUILD.md](BUILD.md).

## Run

```sh
slack-update upgrade
slack-update attach
slack-update check
slack-update status
slack-update watch
slack-update broken
slack-update --help
slack-update --version
```

## Documents

- [ROADMAP.md](ROADMAP.md): the ordered plan and its progress.
- [BUILD.md](BUILD.md): how to build, test and install.
- [docs/design/milestone-4-tray-icon.md](docs/design/milestone-4-tray-icon.md):
  the design of the tray icon.
- [docs/design/milestone-3-slackpkg-cycle.md](docs/design/milestone-3-slackpkg-cycle.md):
  the design of the upgrade cycle.
- [docs/design/milestone-2-update-check.md](docs/design/milestone-2-update-check.md):
  the design of the update check.
- [docs/verified-facts.md](docs/verified-facts.md): behaviour of Slackware's
  tools as checked on a real machine.
- [concepts_brief.md](concepts_brief.md): the design review behind the plan.

## Licence

slack-update is free software, released under the GNU General Public License,
version 3 or later. See [COPYING](COPYING).
