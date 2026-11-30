#!/bin/bash
#
# Tests for slack-update-terminal, the wrapper that keeps the window open.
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

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tests/lib.sh
. "${tests_dir}/../lib.sh"

: "${SLACK_UPDATE_TERMINAL_BUILT:?SLACK_UPDATE_TERMINAL_BUILT must be the path of the built slack-update-terminal}"

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

# The fake CLI prints its arguments and exits with the code in a file.
cat >"${work}/cli" <<'FAKE'
#!/bin/bash
printf 'fake-cli %s\n' "$*"
exit "$(cat "$(dirname "$0")/code")"
FAKE
chmod 755 "${work}/cli"
export SLACK_UPDATE_TRAY_CLI="${work}/cli"

# wrap COMMAND CODE - run the wrapper with a closed line of input.
wrap() {
	printf '%s\n' "$2" >"${work}/code"
	OUT=$(printf '\n' | "${SLACK_UPDATE_TERMINAL_BUILT}" "$1" 2>"${work}/err")
	STATUS=$?
}

wrap upgrade 0
assert_equal "upgrade 0: exit code passed on" 0 "${STATUS}"
assert_contains "upgrade 0: runs the command" "fake-cli upgrade" "${OUT}"
assert_contains "upgrade 0: result" "The update completed." "${OUT}"
assert_contains "upgrade 0: prompt" "Press Enter to close this window." "${OUT}"
assert_equal "upgrade 0: empty line before the result" "" \
	"$(printf '%s\n' "${OUT}" | sed -n 2p)"
wrap upgrade 1
assert_equal "upgrade 1: exit code" 1 "${STATUS}"
assert_contains "upgrade 1: result" "completed with warnings" "${OUT}"
wrap upgrade 2
assert_equal "upgrade 2: exit code" 2 "${STATUS}"
assert_contains "upgrade 2: result" "failed or was cancelled" "${OUT}"
wrap upgrade 3
assert_equal "upgrade 3: exit code" 3 "${STATUS}"
assert_contains "upgrade 3: result" "did not start" "${OUT}"
wrap upgrade 4
assert_equal "upgrade 4: exit code" 4 "${STATUS}"
assert_contains "upgrade 4: result" "The update goes on in the background; choose \"Show the running update\" in the tray to see it again." "${OUT}"
wrap attach 3
assert_equal "attach 3: exit code" 3 "${STATUS}"
assert_contains "attach 3: result" "No run of yours is in progress." "${OUT}"
wrap attach 0
assert_equal "attach 0: exit code" 0 "${STATUS}"
assert_contains "attach 0: result" "slack-update attach exited 0." "${OUT}"
for code in 0 1 2 3; do
	wrap status "${code}"
	assert_equal "status ${code}: exit code" "${code}" "${STATUS}"
	assert_contains "status ${code}: result" \
		"slack-update status exited ${code}." "${OUT}"
done

# The wrapper waits for a line, and ends at once on end of input.
mkfifo "${work}/fifo"
printf '0\n' >"${work}/code"
"${SLACK_UPDATE_TERMINAL_BUILT}" status <"${work}/fifo" >/dev/null 2>&1 &
pid=$!
exec 9>"${work}/fifo"
sleep 1
if kill -0 "${pid}" 2>/dev/null; then
	pass "waits for Enter"
else
	fail "waits for Enter" "the wrapper ended without a line"
fi
printf '\n' >&9
wait "${pid}"
assert_equal "ends after a line: exit code" 0 "$?"
exec 9>&-

"${SLACK_UPDATE_TERMINAL_BUILT}" status </dev/null >/dev/null 2>&1
assert_equal "end of input ends it" 0 "$?"

# Wrong command line.
OUT=$("${SLACK_UPDATE_TERMINAL_BUILT}" bogus </dev/null 2>"${work}/err")
assert_equal "bogus: exit 64" 64 "$?"
assert_contains "bogus: usage on stderr" "usage" "$(cat "${work}/err")"
OUT=$("${SLACK_UPDATE_TERMINAL_BUILT}" </dev/null 2>/dev/null)
assert_equal "no command: exit 64" 64 "$?"

# Root is refused.
if unshare -r true 2>/dev/null; then
	OUT=$(unshare -r "${SLACK_UPDATE_TERMINAL_BUILT}" status </dev/null 2>"${work}/err")
	assert_equal "root: exit 2" 2 "$?"
	assert_contains "root: says why" \
		"slack-update: the terminal wrapper never runs as root" "$(cat "${work}/err")"
else
	printf '# skipped: unshare -r not available\n'
fi

finish
