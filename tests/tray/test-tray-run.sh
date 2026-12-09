#!/bin/bash
#
# Tests for the running slack-update-tray: one tray per user, the wait for a
# tray host, and the icon following the state files. Each case runs on a
# session bus of its own, with a fake tray host.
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

: "${SLACK_UPDATE_TRAY_BUILT:?SLACK_UPDATE_TRAY_BUILT must be the path of the built slack-update-tray}"
: "${TRAY_TEST_BIN:?TRAY_TEST_BIN must be the directory of the built C tests}"

tray_name=io.github.promano7.SlackUpdate.Tray
item_path=/org/ayatana/NotificationItem/slack_update
no_host_line="no tray host on the session bus; updates are still notified by watch"
lost_line="host lost: the StatusNotifierWatcher left the session bus; waiting for it"

# ---------------------------------------------------------------------------
# Inside a session: each case records its checks in $CASE_DIR/checks, one per
# line, "PASS<tab>NAME" or "FAIL<tab>NAME<tab>DETAIL"; the outer run reports
# them.

# now_ms - the time in milliseconds.
now_ms() {
	echo $(($(date +%s%N) / 1000000))
}

# wait_for SECONDS COMMAND... - run COMMAND every 0.1 s until it succeeds,
# for up to SECONDS; 1 when it never did.
wait_for() {
	for _ in $(seq $(($1 * 10))); do
		"${@:2}" && return 0
		sleep 0.1
	done
	return 1
}

# gone PID - true when the process has ended.
gone() {
	! kill -0 "$1" 2>/dev/null
}

# elapsed_at_least START MS - at least MS milliseconds since START.
elapsed_at_least() {
	[ $(($(now_ms) - $1)) -ge "$2" ]
}

# ms_between MS LOW HIGH - MS is a number from LOW to HIGH.
ms_between() {
	[ "$1" != never ] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}

# lines FILE TEXT - the number of lines of FILE that contain TEXT.
lines() {
	grep -c -F -- "$2" "$1" 2>/dev/null
}

# has_lines FILE TEXT COUNT - FILE has COUNT lines that contain TEXT.
has_lines() {
	[ "$(lines "$1" "$2")" = "$3" ]
}

check() {
	if [ "$2" = "$3" ]; then
		printf 'PASS\t%s\n' "$1" >>checks
	else
		printf "FAIL\t%s\texpected '%s', got '%s'\n" "$1" "$2" "$3" >>checks
	fi
}

check_contains() {
	case "$3" in
	*"$2"*) printf 'PASS\t%s\n' "$1" >>checks ;;
	*) printf "FAIL\t%s\texpected text containing '%s', got '%s'\n" \
		"$1" "$2" "$3" >>checks ;;
	esac
}

# check_true NAME COMMAND... - COMMAND succeeds.
check_true() {
	if "${@:2}"; then
		printf 'PASS\t%s\n' "$1" >>checks
	else
		printf 'FAIL\t%s\tit did not\n' "$1" >>checks
	fi
}

# The processes of the case, killed when it ends; then "done" tells the
# outer run that the case is over.
pids=()
cleanup() {
	if [ "${#pids[@]}" -gt 0 ]; then
		kill "${pids[@]}" 2>/dev/null
	fi
	wait
	: >"${CASE_DIR}/done"
}

# start_watcher OPTIONS... - the fake tray host, logging its registrations
# in "registered"; its PID in $watcher.
start_watcher() {
	"${TRAY_TEST_BIN}/fake_watcher" "$@" --log registered \
		>>watcher.out 2>>watcher.err &
	watcher=$!
	pids+=("${watcher}")
	# The name is owned before the tray needs it.
	wait_for 5 watcher_on_bus
}

# watcher_on_bus - org.kde.StatusNotifierWatcher has an owner.
watcher_on_bus() {
	gdbus call --session --dest org.freedesktop.DBus \
		--object-path /org/freedesktop/DBus \
		--method org.freedesktop.DBus.NameHasOwner \
		org.kde.StatusNotifierWatcher 2>/dev/null | grep -q true
}

# stop_watcher - SIGTERM to the fake tray host, and wait for its end.
stop_watcher() {
	kill -TERM "${watcher}" 2>/dev/null
	wait "${watcher}" 2>/dev/null
}

# start_tray ERRFILE - the tray, with its standard error in ERRFILE; its PID
# in $tray.
start_tray() {
	"${SLACK_UPDATE_TRAY_BUILT}" 2>"$1" &
	tray=$!
	pids+=("${tray}")
}

# stop_tray - SIGTERM to the tray; its exit status in $tray_status, or
# "running" when it did not end within 5 seconds, or "ended before" when it
# had already ended.
stop_tray() {
	if gone "${tray}"; then
		tray_status="ended before"
		return
	fi
	kill -TERM "${tray}"
	if wait_for 5 gone "${tray}"; then
		wait "${tray}"
		tray_status=$?
	else
		tray_status=running
	fi
}

# item_get PROPERTY - a property of the item, as gdbus prints it.
item_get() {
	gdbus call --session --dest "${tray_name}" --object-path "${item_path}" \
		--method org.freedesktop.DBus.Properties.Get \
		org.kde.StatusNotifierItem "$1" 2>&1
}

# icon_is NAME - the item's IconName is NAME.
icon_is() {
	[ "$(item_get IconName)" = "(<'$1'>,)" ]
}

# menu_has LABEL - the menu has an entry with this label.
menu_has() {
	gdbus call --session --dest "${tray_name}" --object-path /MenuBar \
		--method com.canonical.dbusmenu.GetLayout -- 0 -1 '[]' 2>&1 |
		grep -q -F "'label': <'$1'>"
}

# menu_line_starts TEXT - the menu has an entry whose label starts with TEXT.
menu_line_starts() {
	gdbus call --session --dest "${tray_name}" --object-path /MenuBar \
		--method com.canonical.dbusmenu.GetLayout -- 0 -1 '[]' 2>&1 |
		grep -q -F "'label': <'$1"
}

# write_status STATE - a valid status file with STATE, replaced by rename as
# the CLI does.
write_status() {
	local now
	now=$(date +%s)
	printf '%s\n' format=1 "state=$1" reason= detail= "checked=${now}" \
		"succeeded=${now}" failures=0 failing_since= notified=none \
		>"${state_dir}/status.tmp"
	mv "${state_dir}/status.tmp" "${state_dir}/status"
}

# The cases. Each starts in $CASE_DIR, with the environment of the tray set.

case_second() {
	local start ms status
	start_watcher --host
	start_tray tray.err
	wait_for 5 grep -q 'registered with the tray host' tray.err
	start=$(now_ms)
	"${SLACK_UPDATE_TRAY_BUILT}" 2>second.err &
	second=$!
	pids+=("${second}")
	if wait_for 2 gone "${second}"; then
		ms=$(($(now_ms) - start))
		wait "${second}"
		status=$?
	else
		ms=never
		status=running
	fi
	check "second tray: exit 0" 0 "${status}"
	check_true "second tray: ends within 2 seconds" \
		test "${ms}" != never
	check_contains "second tray: says another tray runs" \
		"slack-update-tray: another tray of this user runs in this session" \
		"$(cat second.err)"
	check_true "second tray: the first still runs" kill -0 "${tray}"
	stop_tray
	check "second tray: SIGTERM ends the first with 0" 0 "${tray_status}"
}

# expect_no_host_end START NAME - the tray ends by itself after the wait;
# NAME names the case in the checks.
expect_no_host_end() {
	local start=$1 ms status
	if wait_for 5 gone "${tray}"; then
		ms=$(($(now_ms) - start))
		wait "${tray}"
		status=$?
	else
		ms=never
		status=running
	fi
	check "$2: exit 0" 0 "${status}"
	check_true "$2: ends after about 1 second (${ms} ms)" \
		ms_between "${ms}" 900 3000
	check "$2: tray.log has the no-host line" 1 \
		"$(lines "${state_dir}/tray.log" "${no_host_line}")"
}

case_no_watcher() {
	local start
	start=$(now_ms)
	start_tray tray.err
	expect_no_host_end "${start}" "no watcher"
}

case_watcher_no_host() {
	local start
	start_watcher
	start=$(now_ms)
	start_tray tray.err
	expect_no_host_end "${start}" "watcher without host"
	check "watcher without host: no registration" "" \
		"$(cat registered 2>/dev/null)"
}

case_host_after() {
	local start
	start_watcher --host-after 0.5
	start=$(now_ms)
	start_tray tray.err
	wait_for 5 test -s registered
	# Past the wait of 3 seconds.
	wait_for 5 elapsed_at_least "${start}" 3500
	check "host after: one registration" 1 \
		"$(wc -l <registered 2>/dev/null)"
	check_true "host after: the tray still runs after the wait" \
		kill -0 "${tray}"
	stop_tray
	check "host after: SIGTERM ends it with 0" 0 "${tray_status}"
}

case_relaunch() {
	local start round
	start=$(now_ms)
	start_watcher --host
	start_tray tray.err
	wait_for 5 has_lines registered " " 1
	for round in 2 3; do
		stop_watcher
		wait_for 5 has_lines "${state_dir}/tray.log" "${lost_line}" \
			$((round - 1))
		start_watcher --host
		wait_for 5 has_lines registered " " "${round}"
	done
	# Room for a registration too many, and past the wait of 1 second.
	sleep 0.5
	wait_for 5 elapsed_at_least "${start}" 1500
	check "watcher back: three registrations in all" 3 \
		"$(wc -l <registered 2>/dev/null)"
	check "watcher back: three registrations logged" 3 \
		"$(lines "${state_dir}/tray.log" 'registered with the tray host')"
	check "watcher back: two host lost lines" 2 \
		"$(lines "${state_dir}/tray.log" "${lost_line}")"
	check_true "watcher back: the tray still runs" kill -0 "${tray}"
	stop_tray
	check "watcher back: SIGTERM ends it with 0" 0 "${tray_status}"
}

case_refused() {
	local start
	start=$(now_ms)
	# The first registration is refused; a host registers again after
	# half a second.
	start_watcher --host --refuse-first --host-again 0.5
	start_tray tray.err
	wait_for 5 test -s registered
	sleep 0.5
	wait_for 5 elapsed_at_least "${start}" 1500
	check "refused: one registration accepted" 1 \
		"$(wc -l <registered 2>/dev/null)"
	check "refused: the refusal is logged" 1 \
		"$(lines "${state_dir}/tray.log" 'cannot register with the tray host')"
	check "refused: registered on the next StatusNotifierHostRegistered" 1 \
		"$(lines "${state_dir}/tray.log" 'registered with the tray host')"
	check_true "refused: the tray still runs after the wait" \
		kill -0 "${tray}"
	stop_tray
	check "refused: SIGTERM ends it with 0" 0 "${tray_status}"
}

case_host_again() {
	start_watcher --host --host-again 0.5
	start_tray tray.err
	wait_for 5 test -s registered
	# Past the second StatusNotifierHostRegistered.
	sleep 1
	check "host again: registered once" 1 "$(wc -l <registered 2>/dev/null)"
	stop_tray
	check "host again: SIGTERM ends it with 0" 0 "${tray_status}"
}

case_state() {
	local holder
	start_watcher --host
	start_tray tray.err
	wait_for 5 grep -q 'registered with the tray host' tray.err

	write_status updates-available
	check_true "state: updates available within 2 seconds" \
		wait_for 2 icon_is slack-update-available
	check_contains "state: the tooltip says it" "Updates available" \
		"$(item_get ToolTip)"
	check_true "state: the menu line says it" \
		menu_line_starts "Updates available - checked "

	printf 'format=1\nstate=bogus\n' >"${state_dir}/status.tmp"
	mv "${state_dir}/status.tmp" "${state_dir}/status"
	check_true "state: a damaged status gives unknown within 2 seconds" \
		wait_for 2 icon_is slack-update-unknown

	write_status no-new-updates
	check_true "state: no new updates within 2 seconds" \
		wait_for 2 icon_is slack-update-none

	# A run going on: run-state in-progress and the lock held.
	(
		flock -x 9 || exit 1
		: >"${CASE_DIR}/locked"
		while [ ! -e "${CASE_DIR}/release" ]; do
			sleep 0.1
		done
	) 9>"${run_dir}/run.lock" &
	holder=$!
	pids+=("${holder}")
	wait_for 5 test -e locked
	printf 'format=1\nstate=in-progress\n' >"${run_dir}/run-state.tmp"
	mv "${run_dir}/run-state.tmp" "${run_dir}/run-state"
	check_true "state: a run going on within 2 seconds" \
		wait_for 2 icon_is slack-update-running
	check_true "state: the Update entry shows the running update" \
		menu_has "Show the running update"

	: >release
	wait "${holder}"
	check_true "state: the lock released gives the status icon within 2 seconds" \
		wait_for 2 icon_is slack-update-none
	check_true "state: the Update entry is Update again" menu_has Update

	# The user phase of a run: upgrade.lock held in the state directory and
	# no upgrade-exit, as upgrade --in-session leaves them.
	rm -f "${state_dir}/upgrade-exit"
	# shellcheck disable=SC2094 # the lock file is opened for the flock, then renamed
	(
		flock -x 9 || exit 1
		mv -f "${state_dir}/upgrade.lock.new" "${state_dir}/upgrade.lock" || exit 1
		: >"${CASE_DIR}/locked2"
		while [ ! -e "${CASE_DIR}/release2" ]; do
			sleep 0.1
		done
	) 9>>"${state_dir}/upgrade.lock.new" &
	holder=$!
	pids+=("${holder}")
	wait_for 5 test -e locked2
	check_true "state: the user phase of a run within 2 seconds" \
		wait_for 2 icon_is slack-update-running
	check_true "state: the user phase shows the running update" \
		menu_has "Show the running update"
	printf 'format=1\nexit=0\n' >"${state_dir}/upgrade-exit.tmp"
	mv "${state_dir}/upgrade-exit.tmp" "${state_dir}/upgrade-exit"
	check_true "state: upgrade-exit ends the user phase within 2 seconds" \
		wait_for 2 icon_is slack-update-none
	: >release2
	wait "${holder}"
	rm -f "${state_dir}/upgrade-exit"

	# Local files only: GIO must not start the GVfs daemon for the
	# file monitors.
	check "state: the GVfs daemon was not started" "(false,)" \
		"$(gdbus call --session --dest org.freedesktop.DBus \
			--object-path /org/freedesktop/DBus \
			--method org.freedesktop.DBus.NameHasOwner \
			org.gtk.vfs.Daemon 2>&1)"

	stop_tray
	check "state: SIGTERM ends it with 0" 0 "${tray_status}"
	check_contains "state: the log has the start" "started" \
		"$(cat "${state_dir}/tray.log")"
	check_contains "state: the log has the end" "ended" \
		"$(cat "${state_dir}/tray.log")"
}

case_no_state_dir() {
	local start ms
	start_watcher --host
	start_tray tray.err
	wait_for 5 test -s registered
	check_true "no state directory: unknown" icon_is slack-update-unknown
	check_true "no state directory: it is still missing" \
		test ! -e "${state_dir}"
	chmod 755 "${CASE_DIR}/locked"
	mkdir -p "${state_dir}"
	write_status updates-available
	start=$(now_ms)
	if wait_for 3 icon_is slack-update-available; then
		ms=$(($(now_ms) - start))
	else
		ms=never
	fi
	check_true "no state directory: created later, the icon follows within 2 seconds (${ms} ms)" \
		ms_between "${ms}" 0 2000
	check_true "no state directory: available" \
		icon_is slack-update-available
	stop_tray
	check "no state directory: SIGTERM ends it with 0" 0 "${tray_status}"
}

case_bus_closed() {
	local daemon status
	start_watcher --host
	start_tray tray.err
	wait_for 5 grep -q 'registered with the tray host' tray.err
	# The daemon of this session only: a child of the dbus-run-session
	# that runs this script.
	daemon=$(gdbus call --session --dest org.freedesktop.DBus \
		--object-path /org/freedesktop/DBus \
		--method org.freedesktop.DBus.GetConnectionUnixProcessID \
		org.freedesktop.DBus | sed -n 's/^(uint32 \([0-9]*\),)$/\1/p')
	if [ -z "${daemon}" ] ||
		[ "$(ps -o ppid= -p "${daemon}" | tr -d ' ')" != "${PPID}" ] ||
		[ "$(ps -o comm= -p "${daemon}")" != dbus-daemon ]; then
		check "bus closed: the session's daemon found" "a dbus-daemon" \
			"pid '${daemon}'"
		return
	fi
	kill -TERM "${daemon}"
	if wait_for 5 gone "${tray}"; then
		wait "${tray}"
		status=$?
	else
		status=running
	fi
	check "bus closed: exit 0" 0 "${status}"
	check "bus closed: the end is logged" 1 \
		"$(lines "${state_dir}/tray.log" 'ended: the session bus closed')"
}

in_session() {
	cd "${CASE_DIR}" || exit 1
	trap cleanup EXIT
	export SLACK_UPDATE_TRAY_HOST_WAIT=${HOST_WAIT:-1}
	export SLACK_UPDATE_TRAY_READ_EVERY=1
	export SLACK_UPDATE_TRAY_RUN_DIR=${CASE_DIR}/run
	run_dir=${SLACK_UPDATE_TRAY_RUN_DIR}
	mkdir -p "${run_dir}"
	if [ "${CASE_NAME}" = no_state_dir ]; then
		# A parent the tray cannot write to: the state directory is
		# not created by the tray's log.
		mkdir -p locked
		chmod 555 locked
		export XDG_STATE_HOME=${CASE_DIR}/locked/state
	else
		export XDG_STATE_HOME=${CASE_DIR}/state
	fi
	state_dir=${XDG_STATE_HOME}/slack-update
	"case_${CASE_NAME}"
}

if [ "${1:-}" = --in-session ]; then
	in_session
	exit 0
fi

# ---------------------------------------------------------------------------
# Outside: run each case in its own session and report its checks.

work=$(mktemp -d)
trap 'chmod -R u+w "${work}" 2>/dev/null; rm -rf "${work}"' EXIT

# run_case NAME [HOST_WAIT]
run_case() {
	local dir=${work}/$1 result name detail
	mkdir -p "${dir}"
	CASE_NAME=$1 CASE_DIR=${dir} HOST_WAIT=${2:-1} \
		dbus-run-session -- bash "${BASH_SOURCE[0]}" --in-session \
		>"${dir}/session.out" 2>&1
	# dbus-run-session returns at once when the case stops the daemon.
	for _ in $(seq 100); do
		[ -e "${dir}/done" ] && break
		sleep 0.1
	done
	if [ ! -s "${dir}/checks" ]; then
		fail "$1: the case ran" "$(cat "${dir}/session.out")"
		return
	fi
	while IFS=$'\t' read -r result name detail; do
		if [ "${result}" = PASS ]; then
			pass "${name}"
		else
			fail "${name}" "${detail}"
		fi
	done <"${dir}/checks"
}

run_case second
run_case no_watcher
run_case watcher_no_host
run_case host_after 3
run_case relaunch
run_case refused
run_case host_again
run_case state
run_case no_state_dir
run_case bus_closed

finish
