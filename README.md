# slack-update

slack-update is an update helper for Slackware, modelled on
[Arch Update](https://github.com/Antiz96/arch-update). Its goal is to tell the
user when updates exist, run the update steps in order with safety checks, and
report third-party packages that an update has broken.

## Status

The project is in its groundwork stage. The installed command only reports its
version and help text. **It does not check for or install any update yet.**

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

This installs `/usr/bin/slack-update`. To install somewhere else, or to remove
it, see [BUILD.md](BUILD.md).

## Run

```sh
slack-update --help
slack-update --version
```

## Documents

- [ROADMAP.md](ROADMAP.md): the ordered plan and its progress.
- [BUILD.md](BUILD.md): how to build, test and install.
- [docs/verified-facts.md](docs/verified-facts.md): behaviour of Slackware's
  tools as checked on a real machine.
- [concepts_brief.md](concepts_brief.md): the design review behind the plan.

## Licence

slack-update is free software, released under the GNU General Public License,
version 3 or later. See [COPYING](COPYING).
