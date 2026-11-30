#!/bin/bash
#
# Stand-in for script in the cycle tests, called as "-q -e -c CMD LOG": runs
# CMD with bash without reading stdin itself, copies its output to LOG and to
# the terminal, and exits with the code of CMD. With FAKE_SCRIPT_USE_SHELL=1 it
# runs CMD with $SHELL, as script does.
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

command=""
shell=bash
[ "${FAKE_SCRIPT_USE_SHELL:-}" != 1 ] || shell=${SHELL:-bash}
log=/dev/null
while [ "$#" -gt 0 ]; do
	case "$1" in
	-c)
		command=$2
		shift 2
		;;
	-*) shift ;;
	*)
		log=$1
		shift
		;;
	esac
done
"${shell}" -c "${command}" 2>&1 | tee "${log}"
exit "${PIPESTATUS[0]}"
