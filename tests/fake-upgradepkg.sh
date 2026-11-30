#!/bin/bash
#
# A fake upgradepkg for the tests of the csb step. "--install-new --reinstall
# FILE" writes the package database record NAME-VERSION-ARCH-BUILD named by
# FILE (its name without .t?z), after removing an older record of NAME, in the
# package database of ROOT, or of SLACK_UPDATE_ROOT. Every call is logged, its
# arguments on one line, to $SLACK_UPDATE_FAKE_LOG. It never touches the real
# package database: with neither root set it refuses.
#
# Copyright (C) 2026 Pablo Romano Gómez
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

set -u

printf '%s\n' "$*" >>"${SLACK_UPDATE_FAKE_LOG:-/dev/null}"

root=${ROOT:-${SLACK_UPDATE_ROOT:-}}
if [ -z "${root}" ]; then
	printf 'fake-upgradepkg: neither ROOT nor SLACK_UPDATE_ROOT is set\n' >&2
	exit 1
fi
if [ "$#" -ne 3 ] || [ "$1" != --install-new ] || [ "$2" != --reinstall ]; then
	printf 'fake-upgradepkg: usage: --install-new --reinstall FILE\n' >&2
	exit 1
fi
file=$3
if [ ! -f "${file}" ]; then
	printf 'fake-upgradepkg: %s: no such file\n' "${file}" >&2
	exit 1
fi

base=${file##*/}
case "${base}" in
*.tgz | *.txz | *.tbz | *.tlz) record=${base%.t?z} ;;
*)
	printf 'fake-upgradepkg: %s: not a package file\n' "${file}" >&2
	exit 1
	;;
esac
# NAME is the record without its last three fields, VERSION, ARCH and BUILD.
name=${record%-*-*-*}
if [ -z "${name}" ] || [ "${name}" = "${record}" ]; then
	printf 'fake-upgradepkg: %s: not a package name\n' "${base}" >&2
	exit 1
fi

db=${root}/var/lib/pkgtools/packages
mkdir -p "${db}" || exit 1
for old in "${db}/${name}"-*; do
	[ -f "${old}" ] || continue
	old_base=${old##*/}
	[ "${old_base%-*-*-*}" = "${name}" ] || continue
	rm -f -- "${old}" || exit 1
done
printf 'PACKAGE NAME:  %s\nFILE LIST:\n' "${record}" >"${db}/${record}" || exit 1
exit 0
