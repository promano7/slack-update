#!/bin/bash
#
# Stand-in for tmux in the cycle tests. Every call is logged to FAKE_TMUX_LOG.
# new-session runs its command (the last argument) in the foreground, with
# stdin and stdout passed through. has-session exits with the number in the
# file FAKE_TMUX_HAS_SESSION, or 1 when there is no such file.
#
# Copyright (C) 2026 promano7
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

printf '%s\n' "$*" >>"${FAKE_TMUX_LOG:-/dev/null}"
case "${1:-}" in
new-session)
	eval "last=\${$#}"
	exec bash -c "${last}"
	;;
has-session)
	exit "$(cat "${FAKE_TMUX_HAS_SESSION:-/nonexistent}" 2>/dev/null || echo 1)"
	;;
esac
exit 0
