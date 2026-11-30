#!/bin/bash
#
# Stand-in for slackpkg in the tests of the update check. It is programmed
# with files in FAKE_SLACKPKG_DIR, per subcommand SUB (and per call number N):
# SUB.N.run or SUB.run (a bash script run first), SUB.sleep (seconds to
# sleep), SUB.N.stdout or SUB.stdout, SUB.N.stderr or SUB.stderr and
# SUB.N.status or SUB.status (default 0). Every call is logged in calls.log.
# SUB is the first argument that does not start with a dash; the options
# before it are logged as one extra field, opts=OPTIONS.
# SLACKPKGPLUS of the environment, when it is set, is logged as the last field.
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

dir=${FAKE_SLACKPKG_DIR:?FAKE_SLACKPKG_DIR must be set}
sub=""
opts=()
for arg in "$@"; do
	case "${arg}" in
	-*) opts+=("${arg}") ;;
	*)
		sub=${arg}
		break
		;;
	esac
done

n=0
[ -f "${dir}/${sub}.count" ] && n=$(cat "${dir}/${sub}.count")
n=$((n + 1))
printf '%s\n' "${n}" >"${dir}/${sub}.count"

clock=-
[ -n "${FAKE_CLOCK_FILE:-}" ] && [ -f "${FAKE_CLOCK_FILE}" ] && clock=$(cat "${FAKE_CLOCK_FILE}")
extra=""
[ "${#opts[@]}" -eq 0 ] || extra=$(printf '\topts=%s' "${opts[*]}")
[ -z "${SLACKPKGPLUS+x}" ] || extra=${extra}$(printf '\tSLACKPKGPLUS=%s' "${SLACKPKGPLUS}")
printf '%s\tLC_ALL=%s\tclock=%s%s\n' "${sub}" "${LC_ALL:-}" "${clock}" "${extra}" >>"${dir}/calls.log"

# pick EXT - print the path of SUB.N.EXT, else SUB.EXT, if either exists.
pick() {
	if [ -f "${dir}/${sub}.${n}.$1" ]; then
		printf '%s\n' "${dir}/${sub}.${n}.$1"
	elif [ -f "${dir}/${sub}.$1" ]; then
		printf '%s\n' "${dir}/${sub}.$1"
	fi
}

file=$(pick run)
[ -n "${file}" ] && bash "${file}"

[ -f "${dir}/${sub}.sleep" ] && sleep "$(cat "${dir}/${sub}.sleep")"

file=$(pick stdout)
[ -n "${file}" ] && cat "${file}"
file=$(pick stderr)
[ -n "${file}" ] && cat "${file}" >&2

status=0
file=$(pick status)
[ -n "${file}" ] && status=$(cat "${file}")
exit "${status}"
