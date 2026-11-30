#!/bin/bash
#
# Stand-in for sbopkg in the tests. It is programmed with files in
# FAKE_SBOPKG_DIR, per key (and per call number N of that key): "r" for
# sbopkg -r, "d.NAME" for -d NAME and "i.NAME" for -i NAME. For a call the
# fake uses KEY.N.run or KEY.run (a bash script run first), KEY.sleep
# (seconds to sleep), KEY.N.stdout or KEY.stdout, KEY.N.stderr or KEY.stderr
# and KEY.N.status or KEY.status (default 0). Every call is logged in
# calls.log with its arguments and the QUEUEDIR it saw.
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

dir=${FAKE_SBOPKG_DIR:?FAKE_SBOPKG_DIR must be set}
args="$*"
key=""
while [ "$#" -gt 0 ] && [ -z "${key}" ]; do
	case "$1" in
	-r) key=r ;;
	-d | -i) key=${1#-}.${2:-} ;;
	esac
	shift
done

[ -n "${key}" ] || key=other

n=0
[ -f "${dir}/${key}.count" ] && n=$(cat "${dir}/${key}.count")
n=$((n + 1))
printf '%s\n' "${n}" >"${dir}/${key}.count"

printf '%s\tQUEUEDIR=%s\n' "${args}" "${QUEUEDIR:-}" >>"${dir}/calls.log"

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
