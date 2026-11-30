#!/bin/bash
#
# Stand-in for tmux in the cycle tests. Every call is logged to FAKE_TMUX_LOG,
# with a last field TMUX=VALUE when TMUX is set in its environment. Global
# options (-L NAME, -f FILE, -S PATH) come before the command. new-session
# runs its command in the foreground, with stdin and stdout passed through:
# a command given as one word runs with bash, as tmux runs it with a shell; a
# command of several words runs directly. has-session exits with the number
# in the file FAKE_TMUX_HAS_SESSION, or 1 when there is no such file.
# list-clients prints FAKE_TMUX_CLIENTS (one client tty per line; nothing when
# it is empty or unset), FAKE_TMUX_CLIENTS_ERR on standard error (when set)
# and exits with FAKE_TMUX_CLIENTS_STATUS (default 0).
# Any other command (attach) only logs.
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

if [ -n "${TMUX+x}" ]; then
	printf '%s\tTMUX=%s\n' "$*" "${TMUX}" >>"${FAKE_TMUX_LOG:-/dev/null}"
else
	printf '%s\n' "$*" >>"${FAKE_TMUX_LOG:-/dev/null}"
fi

while [ "$#" -gt 0 ]; do
	case "$1" in
	-L | -f | -S) shift 2 ;;
	-*) shift ;;
	*) break ;;
	esac
done

case "${1:-}" in
new-session)
	shift
	while [ "$#" -gt 0 ]; do
		case "$1" in
		-s | -n | -c | -t | -x | -y | -e | -F) shift 2 ;;
		-*) shift ;;
		*) break ;;
		esac
	done
	[ "$#" -gt 0 ] || exit 0
	# Real tmux sets TMUX in the session; FAKE_TMUX_SESSION_TMUX is its value.
	[ -z "${FAKE_TMUX_SESSION_TMUX:-}" ] || export TMUX=${FAKE_TMUX_SESSION_TMUX}
	[ "$#" -gt 1 ] || exec bash -c "$1"
	exec "$@"
	;;
has-session)
	exit "$(cat "${FAKE_TMUX_HAS_SESSION:-/nonexistent}" 2>/dev/null || echo 1)"
	;;
list-clients)
	[ -z "${FAKE_TMUX_CLIENTS:-}" ] || printf '%s\n' "${FAKE_TMUX_CLIENTS}"
	[ -z "${FAKE_TMUX_CLIENTS_ERR:-}" ] || printf '%s\n' "${FAKE_TMUX_CLIENTS_ERR}" >&2
	exit "${FAKE_TMUX_CLIENTS_STATUS:-0}"
	;;
esac
exit 0
