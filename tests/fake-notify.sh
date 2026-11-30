#!/bin/bash
#
# Stand-in for the notification program in the tests of the update check.
# It exits FAKE_NOTIFY_STATUS (default 0); on success it appends its
# arguments, joined with "|", as one line to FAKE_NOTIFY_LOG.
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

status=${FAKE_NOTIFY_STATUS:-0}
if [ "${status}" -eq 0 ]; then
	(
		IFS='|'
		printf '%s\n' "$*" >>"${FAKE_NOTIFY_LOG:?FAKE_NOTIFY_LOG must be set}"
	)
fi
exit "${status}"
