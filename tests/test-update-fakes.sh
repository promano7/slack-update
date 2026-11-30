#!/bin/bash
#
# Tests of the fake programs and the fixture helpers that the tests of the
# update check (check, status, watch) are built on.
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
. "${tests_dir}/lib.sh"
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"

update_fixture_new

# --- fake slackpkg -------------------------------------------------------

slackpkg_answer 0 "a"
slackpkg_answer 2 100 "" "b"
out1=$(LC_ALL=C "${SLACK_UPDATE_SLACKPKG}" check-updates 2>"${FIXTURE}/err1")
st1=$?
out2=$("${SLACK_UPDATE_SLACKPKG}" check-updates 2>"${FIXTURE}/err2")
st2=$?
out3=$("${SLACK_UPDATE_SLACKPKG}" check-updates 2>"${FIXTURE}/err3")
st3=$?
assert_equal "slackpkg call 1 prints the default stdout" "a" "${out1}"
assert_equal "slackpkg call 1 exits 0" "0" "${st1}"
assert_equal "slackpkg call 2 prints nothing on stdout" "" "${out2}"
assert_equal "slackpkg call 2 prints on stderr" "b" "$(cat "${FIXTURE}/err2")"
assert_equal "slackpkg call 2 exits 100" "100" "${st2}"
assert_equal "slackpkg call 3 falls back to the default" "a" "${out3}"
assert_equal "slackpkg call 3 exits 0" "0" "${st3}"
assert_equal "slackpkg counts the calls" "3" \
	"$(cat "${FAKE_SLACKPKG_DIR}/check-updates.count")"
assert_equal "slackpkg logs three calls" "3" \
	"$(grep -c '^check-updates' "${FAKE_SLACKPKG_DIR}/calls.log")"
assert_contains "slackpkg logs LC_ALL" "LC_ALL=C" \
	"$(sed -n 1p "${FAKE_SLACKPKG_DIR}/calls.log")"
assert_contains "slackpkg logs the clock" "clock=1794484800" \
	"$(sed -n 1p "${FAKE_SLACKPKG_DIR}/calls.log")"

SLACKPKGPLUS=off "${SLACK_UPDATE_SLACKPKG}" check-updates >/dev/null 2>&1
assert_equal "slackpkg logs SLACKPKGPLUS last" "SLACKPKGPLUS=off" \
	"$(tail -n 1 "${FAKE_SLACKPKG_DIR}/calls.log" | awk -F '\t' '{ print $NF }')"
SLACKPKGPLUS="" "${SLACK_UPDATE_SLACKPKG}" check-updates >/dev/null 2>&1
assert_equal "slackpkg logs an empty SLACKPKGPLUS" "SLACKPKGPLUS=" \
	"$(tail -n 1 "${FAKE_SLACKPKG_DIR}/calls.log" | awk -F '\t' '{ print $NF }')"
env -u SLACKPKGPLUS "${SLACK_UPDATE_SLACKPKG}" check-updates >/dev/null 2>&1
assert_equal "slackpkg logs no SLACKPKGPLUS when it is unset" 0 \
	"$(tail -n 1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -c SLACKPKGPLUS)"

# A .run script and a .sleep file.
printf 'echo ran >"${FAKE_SLACKPKG_DIR}/ran"\n' >"${FAKE_SLACKPKG_DIR}/update.run"
"${SLACK_UPDATE_SLACKPKG}" update >/dev/null 2>&1
assert_equal "slackpkg runs SUB.run" "ran" "$(cat "${FAKE_SLACKPKG_DIR}/ran")"
printf '1\n' >"${FAKE_SLACKPKG_DIR}/update.sleep"
start=$SECONDS
"${SLACK_UPDATE_SLACKPKG}" update >/dev/null 2>&1
[ $((SECONDS - start)) -ge 1 ] && pass "slackpkg sleeps SUB.sleep seconds" ||
	fail "slackpkg sleeps SUB.sleep seconds" "did not sleep"

# The canned answers.
slackpkg_no_updates
out=$("${SLACK_UPDATE_SLACKPKG}" check-updates 2>&1)
assert_equal "no updates: output" "Slackpkg: No updated packages since last check." "${out}"
slackpkg_updates
out=$("${SLACK_UPDATE_SLACKPKG}" check-updates 2>&1 >/dev/null)
assert_equal "updates: stderr" "Slackpkg: Updated packages are available since last check." "${out}"
"${SLACK_UPDATE_SLACKPKG}" check-updates >/dev/null 2>&1
assert_equal "updates: status" "100" "$?"
slackpkg_unreachable
out=$("${SLACK_UPDATE_SLACKPKG}" check-updates 2>&1; echo "st=$?")
assert_equal "unreachable: one empty line, status 0" "$(printf '\nst=0')" "${out}"

# --- fake clock, sleep, bus, notify --------------------------------------

clock_set 1000
assert_equal "clock_now reads the clock" "1000" "$(clock_now)"
assert_equal "fake clock prints the clock" "1000" "$("${SLACK_UPDATE_CLOCK}")"
"${SLACK_UPDATE_SLEEP}" 300
assert_equal "fake sleep moves the clock" "1300" "$(clock_now)"
assert_equal "fake sleep logs the seconds" "300" "$(cat "${FAKE_SLEEP_LOG}")"

(
	FAKE_SLEEP_SIGNAL_AT=1500 bash -c '
		"$1" 100
		"$1" 100
		echo not-reached' _ "${SLACK_UPDATE_SLEEP}" >"${FIXTURE}/sig.out"
	true
) 2>/dev/null
assert_equal "fake sleep signals its parent at the set time" "" "$(cat "${FIXTURE}/sig.out")"
assert_equal "fake sleep advanced to the signal time" "1500" "$(clock_now)"

printf '2\n' >"${FAKE_BUS_ANSWERS}"
"${SLACK_UPDATE_BUS_PROBE}"
a1=$?
"${SLACK_UPDATE_BUS_PROBE}"
a2=$?
"${SLACK_UPDATE_BUS_PROBE}"
a3=$?
assert_equal "fake bus answers 0, 0, 1" "0 0 1" "${a1} ${a2} ${a3}"

"${SLACK_UPDATE_NOTIFY}" a "b c"
assert_equal "fake notify records its arguments" "a|b c" "$(cat "${FAKE_NOTIFY_LOG}")"
: >"${FAKE_NOTIFY_LOG}"
FAKE_NOTIFY_STATUS=1 "${SLACK_UPDATE_NOTIFY}" a "b c"
assert_equal "fake notify exits FAKE_NOTIFY_STATUS" "1" "$?"
assert_equal "fake notify records nothing on failure" "" "$(cat "${FAKE_NOTIFY_LOG}")"

# --- fixture helpers -----------------------------------------------------

clock_set 1794484800
status_seed
assert_equal "status_seed writes format 1" "1" "$(status_get format)"
assert_equal "status_seed default state" "no-new-updates" "$(status_get state)"
assert_equal "status_seed default checked" "1794484740" "$(status_get checked)"
assert_equal "status_seed default notified" "none" "$(status_get notified)"
status_seed state=updates-available failures=2 extra=x
assert_equal "status_seed overrides a default" "updates-available" "$(status_get state)"
assert_equal "status_seed appends unknown keys" "extra=x" \
	"$(tail -n 1 "${XDG_STATE_HOME}/slack-update/status")"
assert_equal "status_seed key order" "format state reason detail checked succeeded failures failing_since notified extra" \
	"$(cut -d= -f1 "${XDG_STATE_HOME}/slack-update/status" | tr '\n' ' ' | sed 's/ $//')"

SLACK_UPDATE=$(printf '%s/fixture-echo' "${FIXTURE}")
printf '#!/bin/sh\necho "out $*"\necho "err $*" >&2\nexit 3\n' >"${SLACK_UPDATE}"
chmod 755 "${SLACK_UPDATE}"
run_update check --quiet
assert_equal "run_update sets OUT" "out check --quiet" "${OUT}"
assert_equal "run_update sets ERR" "err check --quiet" "${ERR}"
assert_equal "run_update sets STATUS" "3" "${STATUS}"

finish
