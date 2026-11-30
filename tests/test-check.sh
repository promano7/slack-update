#!/bin/bash
#
#
# Tests for "slack-update check".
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


# The test of a relative XDG_STATE_HOME changes it in a subshell on purpose,
# so that the tests after it keep the fixture's value.
# shellcheck disable=SC2030,SC2031
set -u

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"
# shellcheck source=tests/elilo-fixture.sh
. "${tests_dir}/elilo-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

# The three recognised answers.
update_fixture_new
slackpkg_no_updates
run_update check
assert_equal "no updates exits 0" 0 "${STATUS}"
assert_equal "no updates prints one line" "No new updates." "${OUT}"
assert_equal "state stored" "no-new-updates" "$(status_get state)"
assert_equal "reason empty" "" "$(status_get reason)"
assert_equal "checked is now" "$(clock_now)" "$(status_get checked)"
assert_equal "succeeded is now" "$(clock_now)" "$(status_get succeeded)"
assert_equal "format stored" "1" "$(status_get format)"
assert_contains "slackpkg ran in the C locale" "LC_ALL=C" \
	"$(cat "${FAKE_SLACKPKG_DIR}/calls.log")"
assert_contains "slackpkg ran check-updates" "check-updates" \
	"$(cat "${FAKE_SLACKPKG_DIR}/calls.log")"
mode=$(stat -c %a "${XDG_STATE_HOME}/slack-update")
assert_equal "state directory has mode 700" 700 "${mode}"
if compgen -G "${XDG_STATE_HOME}/slack-update/*tmp*" >/dev/null; then
	fail "no temporary file is left" "$(ls "${XDG_STATE_HOME}/slack-update")"
else
	pass "no temporary file is left"
fi

slackpkg_updates
run_update check
assert_equal "updates exits 1" 1 "${STATUS}"
assert_equal "updates line" "Updates available." "${OUT}"
assert_equal "updates state" "updates-available" "$(status_get state)"

slackpkg_unreachable
run_update check
assert_equal "unreachable exits 2" 2 "${STATUS}"
assert_equal "unreachable reason" "mirror-unreachable" "$(status_get reason)"
assert_equal "unreachable state" "check-failed" "$(status_get state)"
assert_equal "failed line" "Check failed: the mirror could not be reached." "${OUT}"

# One case per failure row.
check_reason() {
	# NAME REASON - the check has failed with that reason.
	assert_equal "$1 exits 2" 2 "${STATUS}"
	assert_equal "$1 reason" "$2" "$(status_get reason)"
	assert_equal "$1 state" "check-failed" "$(status_get state)"
}

update_fixture_new
slackpkg_answer 1 "" "Another instance of slackpkg is running"
printf '%s\n' "$$" >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.$$"
run_update check
check_reason "live lock" slackpkg-running

update_fixture_new
slackpkg_answer 1 "" "Another instance of slackpkg is running"
sleep 0 &
dead=$!
wait "${dead}"
: >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.${dead}"
run_update check
check_reason "stale lock" stale-lock

update_fixture_new
slackpkg_answer 1 "" "Another instance of slackpkg is running"
run_update check
check_reason "message without a lock file" slackpkg-running

update_fixture_new
slackpkg_answer 1 "" "Another instance of slackpkg is running"
: >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.${dead}"
printf '%s\n' "$$" >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.$$"
run_update check
check_reason "one live lock among stale ones" slackpkg-running

update_fixture_new
slackpkg_answer 1 "WARNING: Your slackpkg.conf is outdated" ""
run_update check
check_reason "outdated config" config-outdated

update_fixture_new
slackpkg_answer 1 "You do not have any mirror selected in /etc/slackpkg/mirrors" ""
run_update check
check_reason "no mirror" no-mirror

update_fixture_new
slackpkg_answer 1 "Slackpkg only works with ONE mirror selected" ""
run_update check
check_reason "several mirrors" several-mirrors

update_fixture_new
slackpkg_no_updates
printf '3\n' >"${FAKE_SLACKPKG_DIR}/check-updates.sleep"
SLACK_UPDATE_TIMEOUT=1 run_update check
check_reason "timeout" timeout
assert_equal "timeout line" "Check failed: slackpkg did not finish in time." "${OUT}"

update_fixture_new
slackpkg_no_updates
SLACK_UPDATE_SLACKPKG=/nonexistent run_update check
check_reason "no slackpkg" no-slackpkg

update_fixture_new
slackpkg_answer 100 "" ""
run_update check
check_reason "exit 100 without the line" unrecognised

update_fixture_new
slackpkg_answer 1 "" "Slackpkg: No updated packages since last check."
run_update check
check_reason "no-updates line with exit 1" unrecognised

update_fixture_new
slackpkg_answer 0 "" "Slackpkg: Updated packages are available since last check."
run_update check
check_reason "updates line with exit 0" unrecognised

update_fixture_new
slackpkg_answer 0 "Slackpkg: No updated packages since last check. Really?" ""
run_update check
check_reason "line that only contains the success line" unrecognised

update_fixture_new
slackpkg_answer 0 "$(printf 'Something new\tand odd')" ""
run_update check
check_reason "odd output" unrecognised
detail=$(status_get detail)
case "${detail}" in
*$'\t'*) fail "detail has no tab" "${detail}" ;;
*) pass "detail has no tab" ;;
esac
assert_contains "detail keeps the text" "Something new" "${detail}"
assert_contains "failed line shows the detail" "unrecognised output from slackpkg: " "${OUT}"

update_fixture_new
slackpkg_answer 0 "$(printf 'x%.0s' $(seq 1 300))" ""
run_update check
detail=$(status_get detail)
assert_equal "detail is cut to 200 characters" 200 "${#detail}"

# A byte that is not valid UTF-8 in the output does not damage the status
# file under a UTF-8 locale: the detail keeps printable ASCII only.
utf8_locale=$(locale -a 2>/dev/null | grep -i 'utf-\?8' | grep -v '^C\.' | head -n 1)
[ -n "${utf8_locale}" ] ||
	utf8_locale=$(locale -a 2>/dev/null | grep -i 'utf-\?8' | head -n 1)
if [ -n "${utf8_locale}" ]; then
	update_fixture_new
	slackpkg_answer 0 "$(printf 'odd \xff output')" ""
	LC_ALL=${utf8_locale} run_update check
	assert_equal "invalid UTF-8: exit 2" 2 "${STATUS}"
	assert_equal "invalid UTF-8: check-failed" check-failed "$(status_get state)"
	assert_equal "invalid UTF-8: unrecognised" unrecognised "$(status_get reason)"
	assert_equal "invalid UTF-8: detail is printable ASCII" "odd  output" \
		"$(status_get detail)"
	LC_ALL=${utf8_locale} run_update status
	assert_equal "invalid UTF-8: status reads the file (exit 2)" 2 "${STATUS}"
	assert_equal "invalid UTF-8: status gives no warning" "" "${ERR}"
	# A file written before the cleaning still reads, byte by byte.
	status_seed state=check-failed reason=unrecognised \
		detail="$(printf 'odd \xff output')" failures=1 failing_since=1794484000
	LC_ALL=${utf8_locale} run_update status
	assert_equal "invalid UTF-8 in the file: status exit 2" 2 "${STATUS}"
else
	printf '# skipped: no UTF-8 locale for the invalid UTF-8 case\n'
fi

# Review Focus 4: a warning before the answer does not hide it.
update_fixture_new
slackpkg_answer 0 "WARNING: something odd
Slackpkg: No updated packages since last check." ""
run_update check
assert_equal "warning before the line exits 0" 0 "${STATUS}"
assert_equal "warning before the line" "no-new-updates" "$(status_get state)"

# The counters.
update_fixture_new
status_seed state=no-new-updates succeeded=1794480000 checked=1794480000
slackpkg_unreachable 1
slackpkg_answer 2 0 "" ""
slackpkg_no_updates 3
clock_set 1794490000
run_update check
assert_equal "first failure counted" 1 "$(status_get failures)"
assert_equal "failing since is the first failure" 1794490000 "$(status_get failing_since)"
assert_equal "succeeded kept" 1794480000 "$(status_get succeeded)"
clock_set 1794491000
run_update check
assert_equal "second failure counted" 2 "$(status_get failures)"
assert_equal "failing since kept" 1794490000 "$(status_get failing_since)"
assert_equal "succeeded kept again" 1794480000 "$(status_get succeeded)"
assert_equal "checked moves" 1794491000 "$(status_get checked)"
clock_set 1794492000
run_update check
assert_equal "success exits 0" 0 "${STATUS}"
assert_equal "success clears failures" 0 "$(status_get failures)"
assert_equal "success clears failing since" "" "$(status_get failing_since)"
assert_equal "success sets succeeded" 1794492000 "$(status_get succeeded)"

# Robustness.
update_fixture_new
slackpkg_no_updates
mkdir -p "${XDG_STATE_HOME}/slack-update"
printf 'garbage\n' >"${XDG_STATE_HOME}/slack-update/status"
run_update check
assert_equal "damaged status is replaced" 0 "${STATUS}"
assert_equal "damaged status gives a valid file" "no-new-updates" "$(status_get state)"
assert_contains "damaged status warns" "damaged" "${ERR}"

update_fixture_new
slackpkg_no_updates
run_update check
status_seed state=updates-available
before=$(cat "${XDG_STATE_HOME}/slack-update/status")
chmod 500 "${XDG_STATE_HOME}/slack-update"
run_update check
chmod 700 "${XDG_STATE_HOME}/slack-update"
assert_equal "read-only state directory exits 2" 2 "${STATUS}"
assert_contains "message names the directory" "${XDG_STATE_HOME}/slack-update" "${ERR}"
assert_contains "message says it cannot save" "cannot save the check result" "${ERR}"
assert_equal "old status unchanged" "${before}" "$(cat "${XDG_STATE_HOME}/slack-update/status")"
if compgen -G "${XDG_STATE_HOME}/slack-update/*status.tmp*" >/dev/null; then
	fail "no status temporary file is left" "$(ls "${XDG_STATE_HOME}/slack-update")"
else
	pass "no status temporary file is left"
fi
assert_equal "every stderr line is prefixed" "" "$(printf '%s\n' "${ERR}" | grep -v '^slack-update: ')"

update_fixture_new
slackpkg_unreachable
status_seed failures=08 failing_since=1794484000
run_update check
assert_equal "leading-zero counter does not crash the check" 2 "${STATUS}"
assert_equal "counter starts over" 1 "$(status_get failures)"
assert_equal "state stored" "check-failed" "$(status_get state)"

# The default slackpkg is /usr/sbin/slackpkg, never one found in PATH.
update_fixture_new
mkdir "${FIXTURE}/bin"
printf '#!/bin/sh\necho called >>"%s/path-slackpkg"\n' "${FIXTURE}" >"${FIXTURE}/bin/slackpkg"
printf '#!/bin/sh\necho "$*" >>"%s/timeout.log"\nexit 0\n' "${FIXTURE}" >"${FIXTURE}/bin/timeout"
chmod +x "${FIXTURE}/bin/slackpkg" "${FIXTURE}/bin/timeout"
(
	unset SLACK_UPDATE_SLACKPKG
	PATH="${FIXTURE}/bin:${PATH}" run_update check
)
if [ -e "${FIXTURE}/path-slackpkg" ]; then
	fail "slackpkg from PATH is not used" "it was called"
else
	pass "slackpkg from PATH is not used"
fi
if [ -e "${FIXTURE}/timeout.log" ]; then
	assert_contains "the default is /usr/sbin/slackpkg" "/usr/sbin/slackpkg check-updates" \
		"$(cat "${FIXTURE}/timeout.log")"
else
	pass "the default is /usr/sbin/slackpkg (absent here, so not run)"
fi

# Root is refused. A user namespace (unshare -r) gives an EUID of 0 without
# real root.
if unshare -r true 2>/dev/null; then
	update_fixture_new
	slackpkg_no_updates
	OUT=$(unshare -r "${SLACK_UPDATE}" check 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
	assert_equal "root: check exits 2" 2 "${STATUS}"
	assert_contains "root: check says why" \
		"slack-update: check never runs as root" "${ERR}"
	assert_equal "root: check runs no slackpkg" "" \
		"$(cat "${FAKE_SLACKPKG_DIR}/calls.log" 2>/dev/null)"
else
	printf '# skipped: unshare -r not available\n'
fi

# status works as root. A user namespace (unshare -r) gives an EUID of 0
# without real root.
if unshare -r true 2>/dev/null; then
	update_fixture_new
	OUT=$(unshare -r "${SLACK_UPDATE}" status 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
	assert_equal "root: status is not refused (exit 3, no state)" 3 "${STATUS}"
	assert_contains "root: status prints the state" "State: unknown" "${OUT}"
else
	printf '# skipped: unshare -r not available\n'
fi

update_fixture_new
run_update check extra
assert_equal "extra argument is a usage error" 64 "${STATUS}"

update_fixture_new
slackpkg_no_updates
(
	unset HOME
	export XDG_STATE_HOME=relative
	run_update check
	printf '%s\n' "${STATUS}" >"${FIXTURE}/rs"
	printf '%s\n' "${ERR}" >"${FIXTURE}/re"
)
assert_equal "no state directory exits 2" 2 "$(cat "${FIXTURE}/rs")"
assert_contains "message names HOME" "HOME" "$(cat "${FIXTURE}/re")"
assert_contains "message names XDG_STATE_HOME" "XDG_STATE_HOME" "$(cat "${FIXTURE}/re")"
if [ -e "${FAKE_SLACKPKG_DIR}/calls.log" ]; then
	fail "slackpkg is not run without a state directory" "it ran"
else
	pass "slackpkg is not run without a state directory"
fi

# Review Focus 3: two checks never run slackpkg at the same time.
update_fixture_new
slackpkg_no_updates
cat >"${FAKE_SLACKPKG_DIR}/check-updates.run" <<'RUN'
[ -e "$FAKE_SLACKPKG_DIR/busy" ] && echo overlap >>"$FAKE_SLACKPKG_DIR/overlap"
: >"$FAKE_SLACKPKG_DIR/busy"
sleep 2
rm -f "$FAKE_SLACKPKG_DIR/busy"
RUN
"${SLACK_UPDATE}" check >"${FIXTURE}/bg.out" 2>&1 &
bg=$!
sleep 0.5
run_update check
wait "${bg}"
bg_status=$?
assert_equal "second check exits 0" 0 "${STATUS}"
assert_equal "background check exits 0" 0 "${bg_status}"
assert_equal "slackpkg ran twice" 2 "$(wc -l <"${FAKE_SLACKPKG_DIR}/calls.log")"
if [ -e "${FAKE_SLACKPKG_DIR}/overlap" ]; then
	fail "the checks did not overlap" "slackpkg ran twice at once"
else
	pass "the checks did not overlap"
fi

# The check log.
LOGF() { printf '%s/slack-update/check.log' "${XDG_STATE_HOME}"; }
update_fixture_new
slackpkg_updates
run_update check
assert_equal "log: one line" 1 "$(wc -l <"$(LOGF)")"
assert_equal "log: fields" \
	"2026-11-12T12:00:00|updates-available|-|100|Slackpkg: Updated packages are available since last check.|sent" \
	"$(tr '\t' '|' <"$(LOGF)")"

update_fixture_new
slackpkg_no_updates
printf '3\n' >"${FAKE_SLACKPKG_DIR}/check-updates.sleep"
SLACK_UPDATE_TIMEOUT=1 run_update check
assert_equal "log: timeout has - as exit code" "-" "$(cut -f4 "$(LOGF)")"
assert_equal "log: timeout has - as line" "-" "$(cut -f5 "$(LOGF)")"
assert_equal "log: no notification is -" "-" "$(cut -f6 "$(LOGF)")"

log_seed() {
	mkdir -p "${XDG_STATE_HOME}/slack-update"
	seq 1 "$1" | sed 's/^/old line /' >"$(LOGF)"
}
update_fixture_new
slackpkg_no_updates
log_seed 1100
run_update check
assert_equal "log: 1100 lines are cut to 1000" 1000 "$(wc -l <"$(LOGF)")"
assert_contains "log: the new line is last" "no-new-updates" "$(tail -n 1 "$(LOGF)")"
assert_equal "log: oldest kept line" "old line 102" "$(head -n 1 "$(LOGF)")"
if ls "${XDG_STATE_HOME}"/slack-update/check.log.tmp.* >/dev/null 2>&1; then
	fail "log: no temporary file left" "found one"
else
	pass "log: no temporary file left"
fi

update_fixture_new
slackpkg_no_updates
log_seed 1099
run_update check
assert_equal "log: 1099 lines grow to 1100" 1100 "$(wc -l <"$(LOGF)")"

update_fixture_new
slackpkg_updates
mkdir -p "$(LOGF)"
run_update check
assert_equal "log: unwritable log keeps the exit code" 1 "${STATUS}"
assert_contains "log: unwritable log warns" "slack-update: warning:" "${ERR}"
assert_equal "log: every stderr line is ours" 0 \
	"$(printf '%s\n' "${ERR}" | grep -vc '^slack-update: ')"

# A status that is a directory is a write that failed: the result must not
# be moved into it, or every later check would read no status and notify.
update_fixture_new
slackpkg_updates
mkdir -p "${XDG_STATE_HOME}/slack-update/status"
run_update check
assert_equal "status directory: exit 2" 2 "${STATUS}"
assert_contains "status directory: says it cannot save" \
	"cannot save the check result" "${ERR}"
assert_equal "status directory: nothing moved into it" "" \
	"$(ls -A "${XDG_STATE_HOME}/slack-update/status")"
if ls "${XDG_STATE_HOME}"/slack-update/status.tmp.* >/dev/null 2>&1; then
	fail "status directory: no temporary file left" "found one"
else
	pass "status directory: no temporary file left"
fi

# A run holds the run lock: no check, and nothing changes.
update_fixture_new
slackpkg_updates
status_seed
before=$(cat "${XDG_STATE_HOME}/slack-update/status")
run_lock_hold -x
run_update check
run_lock_release
assert_equal "run lock held: exit 2" 2 "${STATUS}"
assert_equal "run lock held: says why" \
	"A run of slack-update upgrade is in progress; no check was made." "${OUT}"
assert_equal "run lock held: slackpkg was not called" 0 \
	"$(cat "${FAKE_SLACKPKG_DIR}/calls.log" 2>/dev/null | grep -c '^check-updates')"
assert_equal "run lock held: status unchanged" "${before}" \
	"$(cat "${XDG_STATE_HOME}/slack-update/status")"
assert_equal "run lock held: no check.log" no \
	"$([ -e "${XDG_STATE_HOME}/slack-update/check.log" ] && echo yes || echo no)"

# A run.lock that nobody holds is no run.
update_fixture_new
slackpkg_no_updates
: >"${RUN_STATE_DIR}/run.lock"
run_update check
assert_equal "run lock free: check runs" 0 "${STATUS}"
assert_equal "run lock free: result" "No new updates." "${OUT}"

# A run.lock that exists but cannot be read is held: fail closed.
update_fixture_new
slackpkg_no_updates
: >"${RUN_STATE_DIR}/run.lock"
chmod 000 "${RUN_STATE_DIR}/run.lock"
run_update check
chmod 644 "${RUN_STATE_DIR}/run.lock"
assert_equal "unreadable run lock: exit 2" 2 "${STATUS}"
assert_equal "unreadable run lock: no check" \
	"A run of slack-update upgrade is in progress; no check was made." "${OUT}"
assert_equal "unreadable run lock: slackpkg was not called" 0 \
	"$(cat "${FAKE_SLACKPKG_DIR}/calls.log" 2>/dev/null | grep -c '^check-updates')"

# The check holds the run lock, shared, for the whole of its slackpkg call:
# an exclusive take inside the call fails, and the lock is free after it.
update_fixture_new
slackpkg_no_updates
: >"${RUN_STATE_DIR}/run.lock"
cat >"${FAKE_SLACKPKG_DIR}/check-updates.run" <<EOF
if /usr/bin/flock -n -x 9 9<"${RUN_STATE_DIR}/run.lock"; then
	echo exclusive >"${FIXTURE}/during"
else
	echo refused >"${FIXTURE}/during"
fi
EOF
run_update check
assert_equal "check holds the run lock during slackpkg" refused \
	"$(cat "${FIXTURE}/during" 2>/dev/null)"
assert_equal "check released the run lock" 0 \
	"$(/usr/bin/flock -n -x 9 9<"${RUN_STATE_DIR}/run.lock"; echo $?)"

# slackpkg sees no change once a run has updated the ChangeLog, but while
# run-state says the packages of those entries are not installed, the check
# still says that updates are available.
update_fixture_new
supported_system "${SLACK_UPDATE_ROOT}"
slackpkg_no_updates
run_state_seed state=cancelled upgrade_pending=1
run_update check
assert_equal "pending upgrade: exit 1" 1 "${STATUS}"
assert_equal "pending upgrade: says so" "Updates available." "${OUT}"
assert_equal "pending upgrade: state" updates-available "$(status_get state)"
assert_contains "pending upgrade: the log says why" "not installed" \
	"$(tail -n 1 "${XDG_STATE_HOME}/slack-update/check.log")"

run_state_seed state=completed
run_update check
assert_equal "pending upgrade gone: exit 0" 0 "${STATUS}"
assert_equal "pending upgrade gone: state" no-new-updates "$(status_get state)"

run_state_seed state=not-a-state upgrade_pending=1
run_update check
assert_equal "damaged run-state counts as nothing pending" no-new-updates \
	"$(status_get state)"

run_state_seed state=cancelled upgrade_pending=1
slackpkg_unreachable
run_update check
assert_equal "pending upgrade: a failed check stays failed" check-failed \
	"$(status_get state)"

# Where upgrade refuses, no run can clear it: it does not count there, and
# run-state stays as it is.
# not_pending NAME - the check of the fixture as changed by the caller.
not_pending() {
	run_update check
	assert_equal "pending upgrade, $1: exit 0" 0 "${STATUS}"
	assert_equal "pending upgrade, $1: state" no-new-updates "$(status_get state)"
	assert_contains "pending upgrade, $1: the log has the answer of slackpkg" \
		"No updated packages since last check" "$(tail -n 1 "${XDG_STATE_HOME}/slack-update/check.log")"
	assert_contains "pending upgrade, $1: run-state is kept" upgrade_pending=1 \
		"$(cat "${RUN_STATE_DIR}/run-state")"
}
update_fixture_new
supported_system "${SLACK_UPDATE_ROOT}"
slackpkg_no_updates
run_state_seed state=cancelled upgrade_pending=1
: >"${SLACK_UPDATE_ROOT}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh"
not_pending "slackpkg+"
rm -f "${SLACK_UPDATE_ROOT}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh"
: >"${SLACK_UPDATE_ROOT}/etc/lilo.conf"
not_pending "lilo"
slackpkg_updates
run_update check
assert_equal "pending upgrade, lilo: new entries still count" updates-available \
	"$(status_get state)"
slackpkg_no_updates
rm -f "${SLACK_UPDATE_ROOT}/etc/lilo.conf"
run_update check
assert_equal "pending upgrade: it counts again on a supported system" \
	updates-available "$(status_get state)"
printf 'VERSION_ID=16.0\nVERSION_CODENAME=stable\n' >"${SLACK_UPDATE_ROOT}/etc/os-release"
not_pending "a stable release"

# A mismatch of the gate that can be a passing one does not hide the packages:
# an EFI partition that is not mounted, the mirrors being edited, an os-release
# that cannot be read.
# still_pending NAME - the check of the fixture as changed by the caller.
still_pending() {
	run_update check
	assert_equal "pending upgrade, $1: it still counts" updates-available \
		"$(status_get state)"
	supported_system "${SLACK_UPDATE_ROOT}"
}
supported_system "${SLACK_UPDATE_ROOT}"
rm -f "${SLACK_UPDATE_ROOT}/boot/efi/EFI/GRUB/grubx64.efi"
still_pending "no boot loader found"
: >"${SLACK_UPDATE_ROOT}/etc/slackpkg/mirrors"
still_pending "no mirror"
printf 'https://mirrors.slackware.com/slackware/slackware64-15.0/\n' \
	>"${SLACK_UPDATE_ROOT}/etc/slackpkg/mirrors"
still_pending "a mirror of another release"
rm -f "${SLACK_UPDATE_ROOT}/etc/os-release"
still_pending "an unknown release"

# ELILO that the machine boots is a supported boot loader, so the packages count;
# after a boot from another entry they do too. With a GRUB that comes before it the
# mismatch lasts.
R=${SLACK_UPDATE_ROOT}
elilo_fixture_machine
still_pending "ELILO"
efi_var BootCurrent 0000
still_pending "ELILO, another entry was booted"
efi_var BootCurrent 0400
efi_order 0003 0004 0000
not_pending "ELILO, GRUB before it"

# Under timeout, wget sees a terminal whose foreground group is not its own
# and writes a wget-log in the current directory (fact 116). So slackpkg gets
# no terminal on standard input, whatever the caller has there.
update_fixture_new
slackpkg_no_updates
printf 'readlink /proc/self/fd/0 >"%s/stdin-seen"\n' "${FIXTURE}" \
	>"${FAKE_SLACKPKG_DIR}/check-updates.run"
: >"${FIXTURE}/caller-stdin"
run_update check <"${FIXTURE}/caller-stdin"
assert_equal "slackpkg runs with standard input from /dev/null" /dev/null \
	"$(cat "${FIXTURE}/stdin-seen")"
assert_equal "the check still reads the answer of slackpkg" no-new-updates \
	"$(status_get state)"

finish
