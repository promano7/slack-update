#!/bin/bash
#
# Tests of the run lock and of run-state, through the hidden test commands
# --lock-test and --state-test of the root phase.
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
# shellcheck source=tests/cycle-fixture.sh
. "${tests_dir}/cycle-fixture.sh"
# shellcheck source=src/cycle-common.sh
. "${tests_dir}/../src/cycle-common.sh"

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

holder=""

# hold_lock - hold the run lock exclusively from a background process.
hold_lock() {
	# The subshell itself keeps the lock, so killing it releases the lock.
	(
		exec 8>>"${R}/var/lib/slack-update/run.lock"
		/usr/bin/flock -x 8
		exec sleep 30
	) &
	holder=$!
	sleep 0.3
}

release_lock() {
	if [ -n "${holder}" ]; then
		kill "${holder}" 2>/dev/null
		wait "${holder}" 2>/dev/null
		holder=""
	fi
}
trap release_lock EXIT

# state_file TEXT... - write run-state from lines.
state_file() {
	printf '%s\n' "$@" >"${R}/var/lib/slack-update/run-state"
}

# --- the lock ---
cycle_fixture_new
run_root --lock-test held
assert_equal "no lock file means no run" free "${OUT}"
assert_equal "held creates nothing" "" "$(ls "${R}/var/lib/slack-update")"

run_root --lock-test take
assert_equal "take succeeds on a free lock" 0 "${STATUS}"
assert_equal "take reports" taken "${OUT}"
assert_equal "run.lock is 0644" 644 "$(stat -c %a "${R}/var/lib/slack-update/run.lock")"
run_root --lock-test held
assert_equal "free after the taker exits" free "${OUT}"

run_root --lock-test take-held
assert_equal "a lock taken is seen as held" held "${OUT}"

hold_lock
run_root --lock-test held
assert_equal "held by another process" held "${OUT}"
run_root --lock-test take
assert_equal "take fails while held" 1 "${STATUS}"
assert_contains "take names the reason" "another run or an update check holds the run lock" "${OUT}"
assert_contains "take says to try again" "try again in a minute" "${OUT}"
release_lock

# An update check holds the lock shared; the exclusive take fails the same way.
cycle_fixture_new
run_lock_hold -s
run_root --lock-test take
assert_equal "take fails while a check holds the lock shared" 1 "${STATUS}"
assert_contains "take names the check" "an update check holds the run lock" "${OUT}"
run_lock_release
run_root --lock-test take
assert_equal "take succeeds after the check" 0 "${STATUS}"
run_root --lock-test take
assert_equal "take succeeds after release" 0 "${STATUS}"

# A missing state directory is created with mode 0755.
cycle_fixture_new
rmdir "${R}/var/lib/slack-update"
run_root --lock-test take
assert_equal "take creates the directory" 0 "${STATUS}"
assert_equal "directory is 0755" 755 "$(stat -c %a "${R}/var/lib/slack-update")"

# A directory or a lock file of another safe mode is set to 0755 and 0644,
# so that every user can read the lock.
cycle_fixture_new
chmod 700 "${R}/var/lib/slack-update"
: >"${R}/var/lib/slack-update/run.lock"
chmod 600 "${R}/var/lib/slack-update/run.lock"
run_root --lock-test take
assert_equal "a 0700 directory and a 0600 lock: take succeeds" 0 "${STATUS}"
assert_equal "the directory is made 0755" 755 "$(stat -c %a "${R}/var/lib/slack-update")"
assert_equal "the lock is made 0644" 644 "$(stat -c %a "${R}/var/lib/slack-update/run.lock")"

# The guard: a directory or a file others can write is refused.
cycle_fixture_new
chmod 775 "${R}/var/lib/slack-update"
run_root --lock-test take
assert_equal "group-writable directory refused" 1 "${STATUS}"
assert_contains "refusal names the directory" "var/lib/slack-update" "${OUT}"
chmod 757 "${R}/var/lib/slack-update"
run_root --lock-test take
assert_equal "world-writable directory refused" 1 "${STATUS}"
chmod 755 "${R}/var/lib/slack-update"
: >"${R}/var/lib/slack-update/run.lock"
chmod 666 "${R}/var/lib/slack-update/run.lock"
run_root --lock-test take
assert_equal "world-writable lock file refused" 1 "${STATUS}"
chmod 644 "${R}/var/lib/slack-update/run.lock"
run_root --lock-test take
assert_equal "mode 0644 accepted" 0 "${STATUS}"

# --- the state ---
cycle_fixture_new
run_root --state-test read
assert_equal "no file is none" "RS_STATE=none" "$(printf '%s\n' "${OUT}" | grep '^RS_STATE=')"

run_root --state-test write state=completed-with-warnings step=kernel \
	started=2026-11-14T10:00:00 ended=2026-11-14T10:20:00 \
	journal=/var/log/slack-update/run-x last_release_installed=current \
	last_release_mirror=current result_update=done reason_update=r1 \
	result_install_new=nothing reason_install_new=r2 result_upgrade_all=done \
	reason_upgrade_all=r3 result_clean_system=skipped reason_clean_system=r4 \
	result_kernel=failed reason_kernel=r5 restart_needed=yes dotnew=3 reason=why
assert_equal "write succeeds" 0 "${STATUS}"
run_root --state-test read
for pair in RS_STATE=completed-with-warnings RS_STEP=kernel \
	RS_STARTED=2026-11-14T10:00:00 RS_ENDED=2026-11-14T10:20:00 \
	RS_JOURNAL=/var/log/slack-update/run-x RS_REASON=why \
	RS_LAST_RELEASE_INSTALLED=current RS_LAST_RELEASE_MIRROR=current \
	RS_RESULT_UPDATE=done RS_REASON_UPDATE=r1 RS_RESULT_INSTALL_NEW=nothing \
	RS_REASON_INSTALL_NEW=r2 RS_RESULT_UPGRADE_ALL=done RS_REASON_UPGRADE_ALL=r3 \
	RS_RESULT_CLEAN_SYSTEM=skipped RS_REASON_CLEAN_SYSTEM=r4 \
	RS_RESULT_KERNEL=failed RS_REASON_KERNEL=r5 RS_RESTART_NEEDED=yes RS_DOTNEW=3; do
	assert_contains "reads back ${pair%%=*}" "${pair}" "$(printf '%s\n' "${OUT}")"
done
assert_equal "state file is 0644" 644 "$(stat -c %a "${R}/var/lib/slack-update/run-state")"
assert_equal "no temporary file is left" "run-state" "$(ls "${R}/var/lib/slack-update")"
assert_equal "format comes first" "format=1" "$(head -n 1 "${R}/var/lib/slack-update/run-state")"

# A second write merges into what is there.
run_root --state-test write state=completed step=
assert_equal "merge write succeeds" 0 "${STATUS}"
assert_contains "merge keeps other keys" "RS_JOURNAL=/var/log/slack-update/run-x" "${OUT}"
assert_equal "merge changes the state" "RS_STATE=completed" \
	"$(printf '%s\n' "${OUT}" | grep '^RS_STATE=')"
assert_equal "merge empties a key" "RS_STEP=" \
	"$(printf '%s\n' "${OUT}" | grep '^RS_STEP=')"
assert_equal "an empty key is not written" 0 \
	"$(grep -c '^step=' "${R}/var/lib/slack-update/run-state")"

# Refused writes change nothing.
before=$(cat "${R}/var/lib/slack-update/run-state")
run_root --state-test write "state=in-progress" "reason=a
b"
assert_equal "a newline in a value is refused" 1 "${STATUS}"
run_root --state-test write "reason=a"$'\r'
assert_equal "a carriage return in a value is refused" 1 "${STATUS}"
run_root --state-test write bogus=1
assert_equal "an unknown key is refused" 1 "${STATUS}"
assert_equal "refused writes leave the file alone" "${before}" \
	"$(cat "${R}/var/lib/slack-update/run-state")"
chmod 775 "${R}/var/lib/slack-update"
run_root --state-test write state=failed
assert_equal "a group-writable directory is refused" 1 "${STATUS}"
chmod 755 "${R}/var/lib/slack-update"
assert_equal "nothing is left in a refused directory" "run-state" "$(ls "${R}/var/lib/slack-update")"
assert_equal "nothing written into a refused directory" "${before}" \
	"$(cat "${R}/var/lib/slack-update/run-state")"

# Damaged files.
damaged() {
	run_root --state-test read
	assert_equal "$1" "RS_STATE=damaged" "$(printf '%s\n' "${OUT}" | grep '^RS_STATE=')"
}
state_file format=1 state=completed state=failed
damaged "a repeated key is damaged"
state_file format=1 state=completed step=a step=b
damaged "another repeated key is damaged"
printf 'format=1\nstate=completed\r\n' >"${R}/var/lib/slack-update/run-state"
damaged "a carriage return is damaged"
state_file format=2 state=completed
damaged "format 2 is damaged"
state_file state=completed
damaged "a missing format is damaged"
state_file format=1 state=completed junk
damaged "a line without = is damaged"
state_file format=1 state=bogus
damaged "an unknown state is damaged"
state_file format=1 state=completed =x
damaged "an empty key is damaged"
state_file format=1 state=completed "bad key=x"
damaged "a key with a blank is damaged"
state_file format=1 step=kernel
damaged "a missing state is damaged"
: >"${R}/var/lib/slack-update/run-state"
damaged "an empty file is damaged"

# Unknown keys are ignored.
state_file format=1 state=failed future_key=1 step=update
run_root --state-test read
assert_contains "unknown key ignored, state read" "RS_STATE=failed" "${OUT}"
assert_contains "unknown key ignored, step read" "RS_STEP=update" "${OUT}"

# An interrupted run.
state_file format=1 state=in-progress step=upgrade_all
run_root --state-test interrupted
assert_equal "in progress with no lock is interrupted" interrupted "${OUT}"
hold_lock
run_root --state-test interrupted
assert_equal "in progress with the lock held is running" not-interrupted "${OUT}"
release_lock
state_file format=1 state=completed
run_root --state-test interrupted
assert_equal "a completed run is not interrupted" not-interrupted "${OUT}"
rm -f "${R}/var/lib/slack-update/run-state"
run_root --state-test interrupted
assert_equal "no state is not interrupted" not-interrupted "${OUT}"

finish
