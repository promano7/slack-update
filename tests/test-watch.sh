#!/bin/bash
#
# Tests for "slack-update watch" and its autostart entry.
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
repo_dir=$(dirname "${tests_dir}")
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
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

# check_times - the offsets from T0 of every slackpkg check, on one line.
check_times() {
	sed -n 's/^check-updates.*clock=\([0-9]*\)$/\1/p' \
		"${FAKE_SLACKPKG_DIR}/calls.log" 2>/dev/null |
		while read -r t; do printf '%s ' $((t - T0)); done
}

# Every case bounds the loop with the number of answers of the fake bus.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
printf '76\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "no status: exit 0 when the bus ends" 0 "${STATUS}"
assert_equal "no status: nothing on stdout" "" "${OUT}"
assert_equal "no status: checks at start+120 and +6h" "120 21720 " "$(check_times)"
assert_equal "first sleep is the start delay" 120 "$(head -n 1 "${FAKE_SLEEP_LOG}")"
assert_equal "other sleeps are 300" "" \
	"$(tail -n +2 "${FAKE_SLEEP_LOG}" | grep -vx 300)"

# Failed checks are retried after 15 and 30 minutes, then it succeeds.
update_fixture_new
T0=$(clock_now)
slackpkg_unreachable 1
slackpkg_unreachable 2
slackpkg_no_updates
printf '20\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "retries: exit 0" 0 "${STATUS}"
assert_equal "retries: checks at 120, 1020, 2820" "120 1020 2820 " "$(check_times)"

# A status from the future is due at once.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
status_seed checked=$((T0 + 1000))
printf '3\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "future checked: exit 0" 0 "${STATUS}"
assert_equal "future checked: check at 120" "120 " "$(check_times)"

# An old status becomes due at the first wake after checked + 6 h.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
status_seed checked=$((T0 - 21000))
printf '6\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "old status: first check at 720" "720 " "$(check_times)"

# A damaged status does not stop the loop.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
mkdir -p "${XDG_STATE_HOME}/slack-update"
printf 'garbage\n' >"${XDG_STATE_HOME}/slack-update/status"
printf '4\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "damaged status: exit 0" 0 "${STATUS}"
assert_equal "damaged status: checked at 120" "120 " "$(check_times)"

# A status that cannot be written keeps every check due; watch still waits
# 900 s between the checks it starts, and nothing is notified.
update_fixture_new
T0=$(clock_now)
slackpkg_updates
status_seed checked=$((T0 - 25200)) notified=none
: >"${XDG_STATE_HOME}/slack-update/check.lock"
: >"${XDG_STATE_HOME}/slack-update/watch.lock"
chmod 500 "${XDG_STATE_HOME}/slack-update"
printf '13\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
chmod 700 "${XDG_STATE_HOME}/slack-update"
assert_equal "unwritable status: exit 0" 0 "${STATUS}"
assert_equal "unwritable status: checks 900 s apart" "120 1020 1920 2820 " \
	"$(check_times)"
assert_equal "unwritable status: no notification" 0 \
	"$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"

# A run holds the run lock: two wakes make no call and write no check.log.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
status_seed checked=$((T0 - 21000))
printf '8\n' >"${FAKE_BUS_ANSWERS}"
before=$(cat "${XDG_STATE_HOME}/slack-update/status")
run_lock_hold -x
run_update watch
run_lock_release
assert_equal "run lock held: watch exits 0" 0 "${STATUS}"
assert_equal "run lock held: no check" "" "$(check_times)"
assert_equal "run lock held: status unchanged" "${before}" \
	"$(cat "${XDG_STATE_HOME}/slack-update/status")"
assert_equal "run lock held: no check.log" no \
	"$([ -e "${XDG_STATE_HOME}/slack-update/check.log" ] && echo yes || echo no)"

# A wake skipped because a run held the run lock does not count as a check:
# the run lock is free at the next wake, which checks at once instead of
# waiting WATCH_MIN_GAP after the skipped wake.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
status_seed checked=$((T0 - 25200))
printf '4\n' >"${FAKE_BUS_ANSWERS}"
run_lock_hold -x
export FAKE_SLEEP_RUN="[ \"\${FAKE_SLEEP_NOW}\" -lt $((T0 + 420)) ] || { kill ${RUN_HOLDER} 2>/dev/null; /usr/bin/sleep 0.3; }"
run_update watch
unset FAKE_SLEEP_RUN
run_lock_release
assert_equal "a skipped wake, then the lock is free: check at the next wake" "420 " "$(check_times)"

# A run that ended after the last check makes the next wake due, though
# the normal wait is not over; one that ended before it changes nothing.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
status_seed checked=$((T0 - 60))
run_state_seed state=completed ended=$((T0 + 30))
printf '3\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "run ended after the check: check at the first wake" "120 " "$(check_times)"

update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
status_seed checked=$((T0 - 60))
run_state_seed state=completed ended=$((T0 - 100))
printf '3\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "run ended before the check: no check" "" "$(check_times)"

update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
status_seed checked=$((T0 - 60))
printf 'garbage\n' >"${RUN_STATE_DIR}/run-state"
printf '3\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "damaged run-state: no check" "" "$(check_times)"

# No bus at start.
update_fixture_new
slackpkg_no_updates
printf '0\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "no bus: exit 2" 2 "${STATUS}"
assert_contains "no bus: says why" "session bus" "${ERR}"
assert_equal "no bus: no check" "" "$(check_times)"

# Another watch holds the lock for longer than the wait.
update_fixture_new
slackpkg_no_updates
printf '5\n' >"${FAKE_BUS_ANSWERS}"
mkdir -p -m 700 "${XDG_STATE_HOME}/slack-update"
exec 8>"${XDG_STATE_HOME}/slack-update/watch.lock"
flock 8
SLACK_UPDATE_WATCH_LOCK_WAIT=1 run_update watch
exec 8>&-
assert_equal "lock held: exit 0" 0 "${STATUS}"
assert_contains "lock held: note" "another watch is already running" "${ERR}"
assert_equal "lock held: no check" "" "$(check_times)"

# The watch of the last session lets the lock go within the wait (a quick
# new login): the new watch takes it and runs.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
printf '3\n' >"${FAKE_BUS_ANSWERS}"
mkdir -p -m 700 "${XDG_STATE_HOME}/slack-update"
(
	exec 8>"${XDG_STATE_HOME}/slack-update/watch.lock"
	flock 8
	: >"${FIXTURE}/held"
	sleep 1
) &
holder=$!
tries=0
while [ ! -e "${FIXTURE}/held" ] && [ "${tries}" -lt 100 ]; do
	sleep 0.1
	tries=$((tries + 1))
done
SLACK_UPDATE_WATCH_LOCK_WAIT=5 run_update watch
wait "${holder}"
assert_equal "lock released: exit 0" 0 "${STATUS}"
assert_equal "lock released: no note" "" "${ERR}"
assert_equal "lock released: check at 120" "120 " "$(check_times)"

# The children of watch do not inherit the watch lock (descriptor 8): a
# slackpkg or sleep left behind would keep the next watch out.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
printf '3\n' >"${FAKE_BUS_ANSWERS}"
mkdir "${FIXTURE}/bin"
for fake in sleep slackpkg; do
	printf '#!/bin/bash\n[ -e /proc/self/fd/8 ] && printf "%%s\\n" %s >>"%s/fd8.log"\nexec "%s/fake-%s.sh" "$@"\n' \
		"${fake}" "${FIXTURE}" "${tests_dir}" "${fake}" >"${FIXTURE}/bin/${fake}"
	chmod +x "${FIXTURE}/bin/${fake}"
done
SLACK_UPDATE_SLEEP="${FIXTURE}/bin/sleep" SLACK_UPDATE_SLACKPKG="${FIXTURE}/bin/slackpkg" \
	run_update watch
assert_equal "fd 8: the wrappers ran a check" "120 " "$(check_times)"
assert_equal "fd 8: sleep and slackpkg do not inherit the watch lock" "" \
	"$(cat "${FIXTURE}/fd8.log" 2>/dev/null)"

# SIGTERM ends it with 0.
update_fixture_new
T0=$(clock_now)
slackpkg_no_updates
printf '50\n' >"${FAKE_BUS_ANSWERS}"
FAKE_SLEEP_SIGNAL_AT=$((T0 + 420)) run_update watch
assert_equal "SIGTERM: exit 0" 0 "${STATUS}"
checks=$(check_times | wc -w)
if [ "${checks}" -le 1 ]; then
	pass "SIGTERM: at most one check"
else
	fail "SIGTERM: at most one check" "got ${checks}"
fi

# A wake on which no check is due sends the notification about the SBo
# kernel-module packages to rebuild, once; a wake while another check holds
# check.lock sends none.
modules_env_new
export FAKE_UNAME_R=7.3.6
T0=$(clock_now)
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed checked=$((T0 + 60)) succeeded=$((T0 + 60))
printf '4\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "modules: exit 0" 0 "${STATUS}"
assert_equal "modules: no check ran" "" "$(check_times)"
assert_equal "modules: one notification" \
	"--app-name=slack-update|SBo kernel modules to rebuild|The kernel 7.3.6 is running. These SBo packages have modules for another kernel: foo. As root: sbopkg -i foo" \
	"$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "modules: the record" 7.3.6 "$(cat "${XDG_STATE_HOME}/slack-update/modules-notified")"

modules_env_new
export FAKE_UNAME_R=7.3.6
T0=$(clock_now)
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed checked=$((T0 + 60)) succeeded=$((T0 + 60))
printf '3\n' >"${FAKE_BUS_ANSWERS}"
(
	exec 7>>"${XDG_STATE_HOME}/slack-update/check.lock"
	/usr/bin/flock -x 7
	exec sleep 30
) &
holder=$!
sleep 0.3
run_update watch
kill "${holder}" 2>/dev/null
wait "${holder}" 2>/dev/null
assert_equal "modules, check lock busy: exit 0" 0 "${STATUS}"
assert_equal "modules, check lock busy: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"

# A notification that cannot be sent is tried again on each wake, but warned
# about once; a warning of another kind is written.
modules_env_new
export FAKE_UNAME_R=7.3.6
T0=$(clock_now)
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed checked=$((T0 + 60)) succeeded=$((T0 + 60))
printf '4\n' >"${FAKE_BUS_ANSWERS}"
printf '#!/bin/sh\nprintf "x\\n" >>"%s/tries"\nprintf "no daemon\\n" >&2\nexit 1\n' "${FIXTURE}" >"${FIXTURE}/notify"
chmod +x "${FIXTURE}/notify"
UPD_MODULES_WARNED="7.3.6: no daemon" SLACK_UPDATE_NOTIFY="${FIXTURE}/notify" run_update watch
assert_equal "failed send: exit 0" 0 "${STATUS}"
tries=$(wc -l <"${FIXTURE}/tries")
if [ "${tries}" -ge 3 ]; then
	pass "failed send: tried on each wake"
else
	fail "failed send: tried on each wake" "got ${tries}"
fi
assert_equal "failed send: one warning" 1 \
	"$(printf '%s\n' "${ERR}" | grep -c 'cannot send the notification: no daemon')"

modules_env_new
export FAKE_UNAME_R=7.3.6
T0=$(clock_now)
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed checked=$((T0 + 60)) succeeded=$((T0 + 60))
printf '4\n' >"${FAKE_BUS_ANSWERS}"
printf '#!/bin/sh\nprintf "x\\n" >>"%s/tries"\nprintf "failure %%s\\n" "$(wc -l <"%s/tries")" >&2\nexit 1\n' \
	"${FIXTURE}" "${FIXTURE}" >"${FIXTURE}/notify"
chmod +x "${FIXTURE}/notify"
SLACK_UPDATE_NOTIFY="${FIXTURE}/notify" run_update watch
assert_equal "failed send for another reason: warned again" "$(wc -l <"${FIXTURE}/tries")" \
	"$(printf '%s\n' "${ERR}" | grep -c 'cannot send the notification: failure')"

# A run holds the run lock on a wake with no check due: no notification and
# no record; after the lock is released, the next wake sends.
modules_env_new
export FAKE_UNAME_R=7.3.6
T0=$(clock_now)
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
status_seed checked=$((T0 + 60)) succeeded=$((T0 + 60))
printf '3\n' >"${FAKE_BUS_ANSWERS}"
run_lock_hold -x
run_update watch
run_lock_release
assert_equal "modules, run lock held: exit 0" 0 "${STATUS}"
assert_equal "modules, run lock held: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "modules, run lock held: no record" no \
	"$([ -e "${XDG_STATE_HOME}/slack-update/modules-notified" ] && echo yes || echo no)"
printf '3\n' >"${FAKE_BUS_ANSWERS}"
run_update watch
assert_equal "modules, run lock free: the notification" \
	"--app-name=slack-update|SBo kernel modules to rebuild|The kernel 7.3.6 is running. These SBo packages have modules for another kernel: foo. As root: sbopkg -i foo" \
	"$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "modules, run lock free: the record" 7.3.6 "$(cat "${XDG_STATE_HOME}/slack-update/modules-notified")"

# The notification leaves nothing in the environment of the watch: a later
# check still sees GIT_NO_LAZY_FETCH unset (its SBo query needs lazy fetching
# on a git copy), and its SBo answer is not "failed".
modules_env_new
export FAKE_UNAME_R=7.3.6
T0=$(clock_now)
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
slackpkg_unreachable 1
slackpkg_no_updates
mkdir -p "${FIXTURE}/bin"
printf '#!/bin/bash\nprintf "%%s\\n" "${GIT_NO_LAZY_FETCH-unset}" >>"%s/lazy.log"\nexec "%s/fake-slackpkg.sh" "$@"\n' \
	"${FIXTURE}" "${tests_dir}" >"${FIXTURE}/bin/slackpkg"
chmod +x "${FIXTURE}/bin/slackpkg"
printf '8\n' >"${FAKE_BUS_ANSWERS}"
SLACK_UPDATE_SLACKPKG="${FIXTURE}/bin/slackpkg" run_update watch
assert_equal "lazy fetch: the notification was sent" 1 "$(grep -c . "${FAKE_NOTIFY_LOG}")"
assert_equal "lazy fetch: two checks ran" "120 1020 " "$(check_times)"
assert_equal "lazy fetch: unset in every check" "unset unset" "$(paste -sd' ' "${FIXTURE}/lazy.log")"
assert_equal "lazy fetch: the SBo answer of the last check" "none" "$(status_get sbo)"

# Root is refused. A user namespace (unshare -r) gives an EUID of 0 without
# real root.
if unshare -r true 2>/dev/null; then
	update_fixture_new
	slackpkg_no_updates
	OUT=$(unshare -r "${SLACK_UPDATE}" watch 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
	assert_equal "root: watch exits 2" 2 "${STATUS}"
	assert_contains "root: watch says why" \
		"slack-update: watch never runs as root" "${ERR}"
	assert_equal "root: watch runs no slackpkg" "" \
		"$(cat "${FAKE_SLACKPKG_DIR}/calls.log" 2>/dev/null)"
else
	printf '# skipped: unshare -r not available\n'
fi

# Usage.
update_fixture_new
run_update watch extra
assert_equal "argument: exit 64" 64 "${STATUS}"

# The autostart entry.
update_fixture_new
make -s -C "${repo_dir}" install DESTDIR="${FIXTURE}/dest" >/dev/null 2>&1
entry="${FIXTURE}/dest/etc/xdg/autostart/slack-update-watch.desktop"
if [ -f "${entry}" ]; then
	pass "install puts the autostart entry in place"
	assert_contains "entry runs watch" "Exec=slack-update watch" "$(cat "${entry}")"
	assert_equal "entry mode" 644 "$(stat -c %a "${entry}")"
else
	fail "install puts the autostart entry in place" "missing ${entry}"
fi

finish
