#!/bin/bash
#
# Stand-in for su in the cycle tests: "root -c CMD" logs its arguments to
# FAKE_SU_LOG and runs CMD with bash.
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

printf '%s\n' "$*" >>"${FAKE_SU_LOG:-/dev/null}"
while [ "$#" -gt 0 ]; do
	if [ "$1" = "-c" ]; then
		exec bash -c "${2:-}"
	fi
	shift
done
exit 1
