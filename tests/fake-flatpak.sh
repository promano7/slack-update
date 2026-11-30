#!/bin/bash
#
# Stand-in for flatpak in the tests. It is programmed with files in
# FAKE_FLATPAK_DIR, per key SUB.SCOPE (and per call number N of that key).
# SUB is the first argument that does not start with a dash, and SCOPE is
# "system" or "user", from --system or --user. For a call the fake uses
# KEY.N.run or KEY.run (a bash script run first), KEY.sleep (seconds to
# sleep), KEY.N.stdout or KEY.stdout, KEY.N.stderr or KEY.stderr and
# KEY.N.status or KEY.status (default 0). Every call is logged in calls.log
# with its arguments and the LC_ALL it saw.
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

dir=${FAKE_FLATPAK_DIR:?FAKE_FLATPAK_DIR must be set}
sub=""
scope=""
for arg in "$@"; do
	case "${arg}" in
	--system) scope=system ;;
	--user) scope=user ;;
	-*) ;;
	*) [ -n "${sub}" ] || sub=${arg} ;;
	esac
done
key=${sub}.${scope}

n=0
[ -f "${dir}/${key}.count" ] && n=$(cat "${dir}/${key}.count")
n=$((n + 1))
printf '%s\n' "${n}" >"${dir}/${key}.count"

printf '%s\tLC_ALL=%s\n' "$*" "${LC_ALL:-}" >>"${dir}/calls.log"

# pick EXT - print the path of KEY.N.EXT, else KEY.EXT, if either exists.
pick() {
	if [ -f "${dir}/${key}.${n}.$1" ]; then
		printf '%s\n' "${dir}/${key}.${n}.$1"
	elif [ -f "${dir}/${key}.$1" ]; then
		printf '%s\n' "${dir}/${key}.$1"
	fi
}

file=$(pick run)
[ -n "${file}" ] && bash "${file}"

[ -f "${dir}/${key}.sleep" ] && sleep "$(cat "${dir}/${key}.sleep")"

file=$(pick stdout)
[ -n "${file}" ] && cat "${file}"
file=$(pick stderr)
[ -n "${file}" ] && cat "${file}" >&2

status=0
file=$(pick status)
[ -n "${file}" ] && status=$(cat "${file}")
exit "${status}"
