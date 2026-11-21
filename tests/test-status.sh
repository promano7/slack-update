#!/bin/bash
#
#
# Tests for the status file reader and "slack-update status".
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

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

update_fixture_new
run_update status
assert_equal "no file is unknown" 3 "${STATUS}"
assert_contains "no file says no check" "no check result" "${OUT}"
assert_contains "no file says why" "no check has run yet" "${OUT}"
assert_equal "no file gives no warning" "" "${ERR}"
if [ -e "${XDG_STATE_HOME}/slack-update" ]; then
	fail "status does not create the state directory" "directory exists"
else
	pass "status does not create the state directory"
fi

status_seed state=no-new-updates checked=1794484800 succeeded=1794484800
run_update status
assert_equal "no new updates exits 0" 0 "${STATUS}"
assert_contains "wording" \
	"no new ChangeLog entries since the last \`slackpkg update\`" "${OUT}"
assert_contains "time" "Last check: 2026-11-12 12:00, succeeded" "${OUT}"

status_seed state=updates-available
run_update status
assert_equal "updates exits 1" 1 "${STATUS}"
assert_contains "updates state" "State: updates available" "${OUT}"
assert_contains "updates wording" "There are new ChangeLog entries" "${OUT}"

run_state_seed state=cancelled upgrade_pending=1
run_update status
assert_equal "pending upgrade: exits 1" 1 "${STATUS}"
assert_contains "pending upgrade: says what is left" \
	"their packages are not installed yet" "${OUT}"
rm -f "${RUN_STATE_DIR}/run-state"

status_seed state=check-failed reason=mirror-unreachable failures=2 \
	failing_since=1794481200 succeeded=0
run_update status
assert_equal "failed exits 2" 2 "${STATUS}"
assert_contains "reason" "the mirror could not be reached" "${OUT}"
assert_contains "since" "2026-11-12 11:00" "${OUT}"
assert_contains "never succeeded" "never" "${OUT}"
assert_contains "failed check" ", failed" "${OUT}"

status_seed state=check-failed reason=unrecognised detail="odd line" \
	failures=1 failing_since=1794484800 succeeded=1794481200
run_update status
assert_contains "unrecognised shows detail" \
	"unrecognised output from slackpkg: odd line" "${OUT}"
assert_contains "last success shown" "2026-11-12 11:00" "${OUT}"

status_seed state=check-failed reason=bogus failures=1 failing_since=1
run_update status
assert_equal "bad reason is damaged" 3 "${STATUS}"

status_seed state=no-new-updates reason=timeout
run_update status
assert_equal "reason with a success state is damaged" 3 "${STATUS}"

status_seed failures=08
run_update status
assert_equal "leading-zero counter is damaged" 3 "${STATUS}"
assert_contains "leading-zero counter says damaged" "damaged" "${OUT}"
status_seed checked=12345678901234567890
run_update status
assert_equal "20-digit time is damaged" 3 "${STATUS}"

status_seed colour=red
run_update status
assert_equal "unknown key is ignored" 0 "${STATUS}"

status_seed state=bogus
run_update status
assert_equal "bad state exits 3" 3 "${STATUS}"
assert_contains "bad state says damaged" "damaged" "${OUT}"
assert_contains "bad state warns" "slack-update: warning: " "${ERR}"

status_seed
sed -i 's/^format=1/format=2/' "${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_equal "format 2 exits 3" 3 "${STATUS}"
assert_contains "format 2 says newer format" "newer format" "${OUT}"
assert_contains "format 2 warns" "warning" "${ERR}"

status_seed
sed -i 's/^format=1/format=x/' "${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_contains "format x is damaged" "damaged" "${OUT}"

status_seed
printf 'state=updates-available\n' >>"${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_equal "a key twice exits 3" 3 "${STATUS}"

status_seed failures=2 failing_since=
run_update status
assert_equal "failures without failing_since exits 3" 3 "${STATUS}"

status_seed failures=0 failing_since=5
run_update status
assert_equal "failing_since without failures exits 3" 3 "${STATUS}"

status_seed checked=abc
run_update status
assert_equal "bad number exits 3" 3 "${STATUS}"

status_seed notified=maybe
run_update status
assert_equal "bad notified exits 3" 3 "${STATUS}"

status_seed
printf 'not a pair\n' >>"${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_equal "a line without = exits 3" 3 "${STATUS}"

status_seed
sed -i 's/$/\r/' "${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_equal "CR line ends exit 3" 3 "${STATUS}"
assert_contains "CR line ends are damaged" "damaged" "${OUT}"

status_seed state=updates-available
printf 'format=1\nstate=check-failed\n' \
	>"${XDG_STATE_HOME}/slack-update/status.tmp.12345"
run_update status
assert_equal "stray temporary file is ignored" 1 "${STATUS}"

: >"${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_equal "empty file exits 3" 3 "${STATUS}"

saved_home=${HOME-}
saved_state=${XDG_STATE_HOME}
unset HOME
export XDG_STATE_HOME=relative
run_update status
assert_equal "no state directory exits 3" 3 "${STATUS}"
assert_contains "no state directory says so" "state directory" "${OUT}"
export HOME=${saved_home}
export XDG_STATE_HOME=${saved_state}

run_update status extra
assert_equal "extra argument exits 64" 64 "${STATUS}"

help_text=$("${SLACK_UPDATE}" --help)
assert_contains "--help lists check" "  check" "${help_text}"
assert_contains "--help lists status" "  status" "${help_text}"
assert_contains "--help lists watch" "  watch" "${help_text}"

finish
