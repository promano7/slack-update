#!/bin/bash
#
# Stand-in for sudo in the cycle tests: "-- CMD ARGS..." logs its arguments to
# FAKE_SUDO_LOG and runs CMD ARGS....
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

printf '%s\n' "$*" >>"${FAKE_SUDO_LOG:-/dev/null}"
while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
	shift
done
[ "$#" -gt 0 ] || exit 1
shift
exec "$@"
