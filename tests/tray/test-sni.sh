#!/bin/bash
#
# Tests for the StatusNotifierItem of slack-update-tray and its menu, with a
# fake tray host on a session bus of their own.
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

# item_get PROPERTY - a property of the item, as gdbus prints it.
item_get() {
	gdbus call --session --dest "${name}" --object-path /StatusNotifierItem \
		--method org.freedesktop.DBus.Properties.Get \
		org.kde.StatusNotifierItem "$1" 2>&1
}

# in_session - one case, run inside its own session bus by dbus-run-session.
# It starts the fake watcher with the options in WATCHER_OPTS and the tray,
# reads the item and the menu into files in $CASE_DIR, and stops both.
in_session() {
	cd "${CASE_DIR}" || exit 1
	# shellcheck disable=SC2086 # WATCHER_OPTS is a list of options
	"${TRAY_TEST_BIN}/fake_watcher" ${WATCHER_OPTS} --log registered \
		2>watcher.err &
	watcher=$!
	XDG_STATE_HOME=${CASE_DIR}/state "${SLACK_UPDATE_TRAY_BUILT}" 2>tray.err &
	tray=$!
	trap 'kill "${tray}" "${watcher}" 2>/dev/null; wait' EXIT

	if wait_for test -s registered; then
		name=$(head -n 1 registered)
		item_get IconName >icon-name
		item_get ItemIsMenu >item-is-menu
		item_get Menu >menu
		item_get ToolTip >tool-tip
		gdbus call --session --dest "${name}" \
			--object-path /StatusNotifierItem \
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
	CASE_DIR=${CASE_DIR} WATCHER_OPTS=$2 \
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
assert_contains "host: registered by its unique name" ":" \
	"$(read_file host registered)"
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

# A watcher whose host comes after the tray started: the tray registers once
# the host is there.
run_case host-after "--host-after 0.5"
assert_equal "host after: one registration" 1 \
	"$(read_file host-after registered | wc -l)"
assert_equal "host after: IconName" "(<'slack-update-unknown'>,)" \
	"$(read_file host-after icon-name)"
assert_equal "host after: SIGTERM ends the tray with 0" 0 \
	"$(read_file host-after tray-status)"

finish
