#!/bin/bash
#
# Stand-in for the session bus probe in the tests of the update check. The
# file FAKE_BUS_ANSWERS holds how many more times it succeeds; each call
# counts it down by one and exits 0 while it was above 0, else 1.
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

file=${FAKE_BUS_ANSWERS:?FAKE_BUS_ANSWERS must be set}
left=$(cat "${file}")
if [ "${left}" -gt 0 ]; then
	printf '%s\n' $((left - 1)) >"${file}"
	exit 0
fi
exit 1
