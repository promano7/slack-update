#!/bin/bash
#
# Tests for the StatusNotifierItem of slack-update-tray and its menu, with a
# fake tray host on a session bus of their own.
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

# wait_for COMMAND... - run COMMAND every 0.1 s until it succeeds, for up to
# 5 seconds; 1 when it never did.
wait_for() {
	local i
	for i in $(seq 50); do
		"$@" && return 0
		sleep 0.1
	done
	return 1
}

# The object path of the item: the one appindicator items use, so that
# xapp-sn-watcher opens the menu on a left click too.
item_path=/org/ayatana/NotificationItem/slack_update

# item_get PROPERTY - a property of the item, as gdbus prints it.
item_get() {
	gdbus call --session --dest "${name}" --object-path "${item_path}" \
		--method org.freedesktop.DBus.Properties.Get \
		org.kde.StatusNotifierItem "$1" 2>&1
}

# now_ms - the time in milliseconds.
now_ms() {
	echo $(($(date +%s%N) / 1000000))
}

# in_session - one case, run inside its own session bus by dbus-run-session.
# It starts the fake watcher with the options in WATCHER_OPTS and the tray,
# reads the item and the menu into files in $CASE_DIR, and stops both. The
# watcher logs each registration in "registered" (bus name and object path
# of the item) and prints what it read of
# the item in "watcher.out"; the tray's standard error, which has its log
# lines, is in "tray.err".
in_session() {
	local start
	cd "${CASE_DIR}" || exit 1
	# shellcheck disable=SC2086 # WATCHER_OPTS is a list of options
	"${TRAY_TEST_BIN}/fake_watcher" ${WATCHER_OPTS} --log registered \
		>watcher.out 2>watcher.err &
	watcher=$!
	start=$(now_ms)
	XDG_STATE_HOME=${CASE_DIR}/state SLACK_UPDATE_TRAY_RUN_DIR=${CASE_DIR}/run \
		"${SLACK_UPDATE_TRAY_BUILT}" 2>tray.err &
	tray=$!
	trap 'kill "${tray}" "${watcher}" 2>/dev/null; wait' EXIT

	case "${CASE_NAME}" in
	no-host)
		# The tray has seen the watcher without a host; it must not
		# register in the second after.
		wait_for grep -q 'waiting for one' tray.err
		sleep 1
		;;
	host-after)
		# What the watcher had registered when the tray saw no host.
		wait_for grep -q 'waiting for one' tray.err
		cat registered >before-host 2>/dev/null
		;;
	esac

	if [ "${CASE_NAME}" != no-host ] && wait_for test -s registered &&
		wait_for grep -q 'registered with the tray host' tray.err; then
		echo $(($(now_ms) - start)) >register-ms
		name=$(head -n 1 registered | cut -d ' ' -f 1)
		item_get IconName >icon-name
		item_get ItemIsMenu >item-is-menu
		item_get Menu >menu
		item_get ToolTip >tool-tip
		gdbus call --session --dest "${name}" \
			--object-path "${item_path}" \
			--method org.freedesktop.DBus.Properties.GetAll \
			org.kde.StatusNotifierItem >all 2>&1
		gdbus call --session --dest "${name}" --object-path /MenuBar \
			--method com.canonical.dbusmenu.GetLayout -- 0 -1 '[]' \
			>layout 2>&1
	fi
	if kill -0 "${tray}" 2>/dev/null; then
		kill -TERM "${tray}"
		wait "${tray}"
		echo "$?" >tray-status
	else
		echo "the tray had ended" >tray-status
	fi
}

if [ "${1:-}" = --in-session ]; then
	in_session
	exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

# run_case NAME WATCHER_OPTIONS - run one case in $work/NAME.
run_case() {
	CASE_DIR=${work}/$1
	mkdir -p "${CASE_DIR}"
	CASE_NAME=$1 CASE_DIR=${CASE_DIR} WATCHER_OPTS=$2 \
		dbus-run-session -- bash "${BASH_SOURCE[0]}" --in-session
}

# read_file CASE FILE - a file the case wrote, or nothing.
read_file() {
	cat "${work}/$1/$2" 2>/dev/null
}

# A watcher with a host from the start.
run_case host --host
assert_equal "host: one registration" 1 \
	"$(read_file host registered | wc -l)"
reg=$(read_file host registered)
assert_equal "host: registered by the object path, from its unique name" \
	":1.* ${item_path}" "$(printf '%s\n' "${reg}" | sed 's/^:1\.[0-9]* /:1.* /')"
assert_equal "host: IconName" "(<'slack-update-unknown'>,)" \
	"$(read_file host icon-name)"
assert_equal "host: ItemIsMenu" "(<true>,)" "$(read_file host item-is-menu)"
assert_equal "host: Menu" "(<objectpath '/MenuBar'>,)" \
	"$(read_file host menu)"
assert_equal "host: ToolTip" \
	"(<('slack-update-unknown', @a(iiay) [], 'No check result yet', '')>,)" \
	"$(read_file host tool-tip)"
all=$(read_file host all)
assert_contains "host: GetAll Category" "'Category': <'SystemServices'>" "${all}"
assert_contains "host: GetAll Id" "'Id': <'slack-update'>" "${all}"
assert_contains "host: GetAll Title" "'Title': <'slack-update'>" "${all}"
assert_contains "host: GetAll Status" "'Status': <'Active'>" "${all}"
assert_contains "host: GetAll WindowId" "'WindowId': <0>" "${all}"
assert_contains "host: GetAll IconThemePath" "'IconThemePath': <''>" "${all}"
assert_contains "host: GetAll IconPixmap" "'IconPixmap': <@a(iiay) []>" "${all}"
assert_contains "host: GetAll OverlayIconName" "'OverlayIconName': <''>" "${all}"
assert_contains "host: GetAll AttentionIconName" "'AttentionIconName': <''>" "${all}"
assert_contains "host: GetAll OverlayIconPixmap" \
	"'OverlayIconPixmap': <@a(iiay) []>" "${all}"
assert_contains "host: GetAll AttentionIconPixmap" \
	"'AttentionIconPixmap': <@a(iiay) []>" "${all}"
assert_contains "host: GetAll AttentionMovieName" \
	"'AttentionMovieName': <''>" "${all}"
assert_contains "host: the tray logs the registration" \
	"registered with the tray host" "$(read_file host tray.err)"

# The menu: each entry as "id, {properties}", in order.
entries=$(read_file host layout | grep -o '<([0-9]*, {[^}]*}')
assert_equal "menu: four entries" 4 "$(printf '%s\n' "${entries}" | grep -c .)"
assert_equal "menu: labels in order" \
	"'No check result yet' 'Check now' 'Show status' 'Update'" \
	"$(printf '%s\n' "${entries}" | grep -o "'label': <'[^']*'>" |
		sed -e "s/'label': <\(.*\)>/\1/" | paste -s -d ' ')"
assert_contains "menu: the status line is disabled" "'enabled': <false>" \
	"$(printf '%s\n' "${entries}" | sed -n 1p)"
assert_equal "menu: the other entries are enabled" 0 \
	"$(printf '%s\n' "${entries}" | sed 1d | grep -c "'enabled': <false>")"
assert_equal "host: SIGTERM ends the tray with 0" 0 \
	"$(read_file host tray-status)"

# A watcher with no host counts as no tray host: the tray waits.
run_case no-host ""
assert_equal "no host: no registration" "" "$(read_file no-host registered)"
assert_contains "no host: the tray says it waits" \
	"the watcher has no tray host yet; waiting for one" \
	"$(read_file no-host tray.err)"
assert_equal "no host: SIGTERM ends the tray with 0" 0 \
	"$(read_file no-host tray-status)"

# A watcher whose host comes after the tray started: nothing is registered
# while there is no host, and the tray registers on
# StatusNotifierHostRegistered.
run_case host-after "--host-after 1.5"
assert_contains "host after: the tray waited for the host" \
	"waiting for one" "$(read_file host-after tray.err)"
assert_equal "host after: no registration before the host" "" \
	"$(read_file host-after before-host)"
assert_equal "host after: one registration" 1 \
	"$(read_file host-after registered | wc -l)"
assert_equal "host after: IconName" "(<'slack-update-unknown'>,)" \
	"$(read_file host-after icon-name)"
assert_equal "host after: SIGTERM ends the tray with 0" 0 \
	"$(read_file host-after tray-status)"

# A watcher that reads the item (GetAll) before it answers the registration,
# as some hosts may: the tray must answer while it registers.
run_case read-first "--host --read-first"
assert_equal "read first: one registration" 1 \
	"$(read_file read-first registered | wc -l)"
ms=$(read_file read-first register-ms)
if [ -n "${ms}" ] && [ "${ms}" -lt 2000 ]; then
	pass "read first: registered within 2 seconds"
else
	fail "read first: registered within 2 seconds" "took '${ms}' ms"
fi
assert_contains "read first: the watcher read the item" \
	"'Id': <'slack-update'>" "$(read_file read-first watcher.out)"
err=$(read_file read-first tray.err)
assert_contains "read first: the tray logs the registration" \
	"registered with the tray host" "${err}"
case "${err}" in
*"cannot register"*) fail "read first: no registration error" "${err}" ;;
*) pass "read first: no registration error" ;;
esac

finish
