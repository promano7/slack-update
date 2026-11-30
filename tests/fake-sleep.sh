#!/bin/bash
#
# Stand-in for sleep in the tests of the update check. It does not wait: it
# adds SECONDS to the clock in FAKE_CLOCK_FILE and logs SECONDS to
# FAKE_SLEEP_LOG. When the new time reaches FAKE_SLEEP_SIGNAL_AT, it sends
# SIGTERM to its parent. When FAKE_SLEEP_RUN is set, it runs that bash
# command with the new time in FAKE_SLEEP_NOW.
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

clock_file=${FAKE_CLOCK_FILE:?FAKE_CLOCK_FILE must be set}
now=$(cat "${clock_file}")
now=$((now + $1))
printf '%s\n' "${now}" >"${clock_file}"
printf '%s\n' "$1" >>"${FAKE_SLEEP_LOG:?FAKE_SLEEP_LOG must be set}"

if [ -n "${FAKE_SLEEP_RUN:-}" ]; then
	FAKE_SLEEP_NOW=${now} bash -c "${FAKE_SLEEP_RUN}"
fi

if [ -n "${FAKE_SLEEP_SIGNAL_AT:-}" ] && [ "${now}" -ge "${FAKE_SLEEP_SIGNAL_AT}" ]; then
	kill -TERM "${PPID}"
fi
exit 0
