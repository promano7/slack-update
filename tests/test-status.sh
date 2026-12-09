#!/bin/bash
#
#
# Tests for the status file reader and "slack-update status".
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
repo_dir=$(dirname "${tests_dir}")
# shellcheck source=src/cycle-common.sh
. "${repo_dir}/src/cycle-common.sh"
# shellcheck source=src/sbo-common.sh
. "${repo_dir}/src/sbo-common.sh"
# shellcheck source=tests/sbo-fixture.sh
. "${tests_dir}/sbo-fixture.sh"
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"
trap 'run_lock_release; fixture_cleanup; sbo_fixture_cleanup' EXIT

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

supported_system "${SLACK_UPDATE_ROOT}"
run_state_seed state=cancelled upgrade_pending=1
run_update status
assert_equal "pending upgrade: exits 1" 1 "${STATUS}"
assert_contains "pending upgrade: says what is left" \
	"their packages are not installed yet" "${OUT}"

# Where upgrade refuses, the packages are not counted, and status says so.
not_counted="  The last update run did not install the packages of its ChangeLog entries.
  They are not counted, because slack-update upgrade does not run on this system."
# not_counted_is NAME YES|NO - whether status has the two lines, whatever the
# state of the last check.
not_counted_is() {
	local seed have
	for seed in "state=no-new-updates" "state=updates-available" \
		"state=check-failed reason=timeout failures=1 failing_since=1794484800"; do
		# shellcheck disable=SC2086 # the words of seed are the arguments
		status_seed ${seed}
		run_update status
		case "${OUT}" in
		*"${not_counted}"*) have=yes ;;
		*) have=no ;;
		esac
		assert_equal "$1, ${seed%% *}: the packages that are not counted" "$2" "${have}"
	done
}
not_counted_is "supported system" no
plugin="${SLACK_UPDATE_ROOT}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh"
: >"${plugin}"
not_counted_is "slackpkg+" yes
status_seed state=no-new-updates
run_update status
assert_equal "slackpkg+, pending: exit 0" 0 "${STATUS}"
status_seed state=updates-available
run_update status
assert_contains "slackpkg+, pending: what the check found" \
	"The last check found Slackware updates." "${OUT}"
assert_equal "slackpkg+, pending: no claim about the ChangeLog" 0 \
	"$(printf '%s\n' "${OUT}" | grep -c "new ChangeLog entries")"
rm -f "${RUN_STATE_DIR}/run-state"
status_seed state=updates-available
run_update status
assert_contains "slackpkg+, nothing pending: the entries are those of the check" \
	"There are new ChangeLog entries" "${OUT}"
not_counted_is "slackpkg+, nothing pending" no
rm -f "${plugin}"
run_state_seed state=cancelled upgrade_pending=1
: >"${SLACK_UPDATE_ROOT}/etc/lilo.conf"
not_counted_is "lilo" yes
rm -f "${SLACK_UPDATE_ROOT}/etc/lilo.conf" "${SLACK_UPDATE_ROOT}/boot/efi/EFI/GRUB/grubx64.efi"
not_counted_is "no boot loader found" no
supported_system "${SLACK_UPDATE_ROOT}"
rm -f "${RUN_STATE_DIR}/run-state"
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

# The SBo kernel-module packages to rebuild for the running kernel.
MODULES_LINE="SBo kernel modules to rebuild for the running kernel 7.3.6: foo (as root: sbopkg -i foo)"
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed state=no-new-updates
run_update status
assert_equal "modules: no new updates exits 0" 0 "${STATUS}"
assert_contains "modules: the line" "${MODULES_LINE}" "${OUT}"
assert_equal "modules: between the state and Last check" \
	"State|modules|Last check" \
	"$(printf '%s\n' "${OUT}" | grep -E '^(State:|SBo kernel|Last check)' | sed -e 's/^State:.*/State/' -e 's/^SBo kernel.*/modules/' -e 's/^Last check.*/Last check/' | paste -sd'|')"
status_seed state=updates-available
run_update status
assert_equal "modules: updates exits 1" 1 "${STATUS}"
assert_contains "modules: the line with updates" "${MODULES_LINE}" "${OUT}"
status_seed state=check-failed reason=mirror-unreachable failures=1 failing_since=1794484800
run_update status
assert_equal "modules: failed exits 2" 2 "${STATUS}"
assert_contains "modules: the line when the check failed" "${MODULES_LINE}" "${OUT}"
# shellcheck disable=SC2010 # the names are the tool's own and have no blanks
assert_equal "modules: nothing created" "" \
	"$(ls "${XDG_STATE_HOME}/slack-update" | grep -v '^status$' || true)"
rm -f "${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_equal "modules: unknown exits 3" 3 "${STATUS}"
assert_contains "modules: the line when the state is unknown" "${MODULES_LINE}" "${OUT}"
assert_equal "modules: unknown, no check result line first" "State|modules" \
	"$(printf '%s\n' "${OUT}" | grep -E '^(State:|SBo kernel)' | sed -e 's/^State:.*/State/' -e 's/^SBo kernel.*/modules/' | paste -sd'|')"
printf 'garbage\n' >"${XDG_STATE_HOME}/slack-update/status"
run_update status
assert_equal "modules: damaged status exits 3" 3 "${STATUS}"
assert_contains "modules: the line when the status file is damaged" "${MODULES_LINE}" "${OUT}"
rm -f "${XDG_STATE_HOME}/slack-update/status"

# Without a state directory the line is printed too: the record is root's.
saved_home=${HOME}
saved_state=${XDG_STATE_HOME}
unset HOME
export XDG_STATE_HOME=relative
run_update status
export HOME=${saved_home}
export XDG_STATE_HOME=${saved_state}
assert_equal "modules, no state directory: exits 3" 3 "${STATUS}"
assert_contains "modules, no state directory: the state" "give no state directory" "${OUT}"
assert_contains "modules, no state directory: the line" "${MODULES_LINE}" "${OUT}"

# A package without a command is not in the line.
status_seed state=no-new-updates
sbo_pkg_add baz 2.0 1 _SBo lib/modules/7.3.5/kernel/baz.ko
run_state_seed state=completed modules_kernels=7.3.6 "modules_packages=baz foo"
run_update status
assert_contains "modules, no command for baz: the line names foo only" "${MODULES_LINE}" "${OUT}"
assert_equal "modules, no command for baz: baz is not named" "" \
	"$(printf '%s\n' "${OUT}" | grep 'baz' || true)"
rm -f "${CY_PKG_DB}"/foo-*
run_update status
assert_equal "modules, none with a command: no line" "" \
	"$(printf '%s\n' "${OUT}" | grep 'SBo kernel modules' || true)"

# No record, or the running kernel not in it: no line.
sbo_pkg_add foo 1.0 1 _SBo lib/modules/7.3.5/kernel/foo.ko
rm -f "${RUN_STATE_DIR}/run-state"
run_update status
assert_equal "modules, no record: exits 0" 0 "${STATUS}"
assert_equal "modules, no record: no line" "" \
	"$(printf '%s\n' "${OUT}" | grep 'SBo kernel modules' || true)"
run_state_seed state=completed modules_kernels=7.3.5 modules_packages=foo
run_update status
assert_equal "modules, other kernel: no line" "" \
	"$(printf '%s\n' "${OUT}" | grep 'SBo kernel modules' || true)"

# A note of the advice follows the line, indented.
modules_env_new
export FAKE_UNAME_R=7.3.6
mkdir -p "${SLACK_UPDATE_ROOT}/var/lib/sbopkg/queues"
: >"${SLACK_UPDATE_ROOT}/var/lib/sbopkg/queues/foo.sqf"
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed state=no-new-updates
run_update status
assert_equal "modules, queue file: the note line" \
	"  foo: sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P" \
	"$(printf '%s\n' "${OUT}" | grep -A1 '^SBo kernel modules' | tail -n 1)"

# The advice dies (test-only seam): no line, and no complaint.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed state=no-new-updates
: >"${FIXTURE}/advice-fail"
SLACK_UPDATE_TEST_ADVICE_FAIL="${FIXTURE}/advice-fail" run_update status
assert_equal "advice failed: status exits 0" 0 "${STATUS}"
assert_equal "advice failed: no line" "" \
	"$(printf '%s\n' "${OUT}" | grep 'SBo kernel modules' || true)"
assert_equal "advice failed: no standard error" "" "${ERR}"

finish
