#!/bin/bash
#
# Tests of running a slackpkg step and judging it (D18), through the hidden
# test command --step of the root phase.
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
# shellcheck source=tests/cycle-fixture.sh
. "${tests_dir}/cycle-fixture.sh"

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

TAB=$'\t'

# new_step - a fresh fixture and a fresh programmed fake.
new_step() {
	cycle_fixture_new
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	mkdir -p "${FAKE_SLACKPKG_DIR}"
	unset FAKE_CLOCK_FILE
	add_script="touch \"${R}/var/lib/pkgtools/packages/newpkg-1.0-x86_64-1\""
}

# program SUB EXT CONTENT - write a file of the programmed fake.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# step_is NAME EXPECTED STEP [OPTIONS...] - run a step and compare the result.
step_is() {
	local name=$1 expected=$2
	shift 2
	run_root --step "$1" "${FIXTURE}/step.log" "${@:2}"
	assert_equal "${name}" "${expected}" "${OUT}"
}

# --- install-new ---
new_step
program install-new run "${add_script}"
step_is "exit 0 and a package added is done" done install-new

new_step
step_is "exit 0 and nothing changed is declined" declined install-new

new_step
program install-new status 20
step_is "exit 20 is nothing to do" nothing install-new

new_step
program install-new status 1
program install-new stdout $'DIALOG ERROR\n'
step_is "exit 1 with DIALOG ERROR and no change is cancelled" cancelled install-new

new_step
program install-new status 1
program install-new stdout $'DIALOG ERROR\nWARNING! One or more errors occurred while slackpkg was running:\n'
step_is "DIALOG ERROR with the WARNING block is failed" failed install-new

new_step
program install-new status 1
program install-new stdout $'DIALOG ERROR\n'
program install-new run "${add_script}"
step_is "DIALOG ERROR with a changed list is failed" failed install-new

new_step
program install-new stdout $'Another instance of slackpkg is running\n'
step_is "another instance at exit 0 is failed" failed install-new

new_step
program install-new status 7
step_is "exit 7 is failed" failed install-new

new_step
program install-new status 1
step_is "exit 1 without DIALOG ERROR is failed" failed install-new

# --- exit 50 ---
new_step
program upgrade-all status 50
step_is "upgrade-all exit 50 is self-upgrade" self-upgrade upgrade-all

new_step
program clean-system status 50
step_is "clean-system exit 50 is failed" failed clean-system

# --- update ---
new_step
program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
step_is "update confirmed by check-updates is done" done update

new_step
program check-updates stdout $'Slackpkg: 3 packages available.\n'
step_is "update with updates still available is failed" failed update

new_step
program update stdout $'Error downloading from https://x/ChangeLog.txt\n'
step_is "update with a download error is failed" failed update

new_step
program check-updates stdout $'Slackpkg: No updated packages since last check.\nmore\n'
step_is "the line must be there as a whole line, extra lines are fine" done update

new_step
program check-updates stdout $'xSlackpkg: No updated packages since last check.\n'
step_is "a line that only contains the text is failed" failed update

# --- how slackpkg is called ---
new_step
step_is "a call for the log" declined install-new
assert_equal "slackpkg received LC_ALL=C and ROOT is not needed" \
	"install-new${TAB}LC_ALL=C${TAB}clock=-" "$(cat "${FAKE_SLACKPKG_DIR}/calls.log")"

new_step
step_is "options are passed" declined install-new -dialog=off -batch=on
assert_equal "the options reach slackpkg before the step" \
	"install-new${TAB}LC_ALL=C${TAB}clock=-${TAB}opts=-dialog=off -batch=on" \
	"$(cat "${FAKE_SLACKPKG_DIR}/calls.log")"

new_step
program install-new run 'printf "%s" "${ROOT:-unset}" >"${FAKE_SLACKPKG_DIR}/root.seen"'
step_is "run with ROOT" declined install-new
assert_equal "ROOT is passed when CY_ROOT is not empty" "${R}" "$(cat "${FAKE_SLACKPKG_DIR}/root.seen")"

# --- a real script log: header, footer, \r ---
new_step
export SLACK_UPDATE_SCRIPT=/usr/bin/script
program install-new stdout $'DIALOG ERROR\n'
program install-new status 1
run_root --step install-new "${FIXTURE}/step.log" "-note=Another instance of slackpkg is running DIALOG ERROR" </dev/null
assert_equal "a real script log is judged (header cannot match)" cancelled "${OUT}"
assert_contains "the real log has the header with the command line" "[COMMAND=" "$(head -n 1 "${FIXTURE}/step.log")"
case "$(cat "${FIXTURE}/step.log")" in
*$'\r'*) pass "the real log has \\r line ends" ;;
*) fail "the real log has \\r line ends" "no carriage return found" ;;
esac

finish
