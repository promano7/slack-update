#!/bin/bash
#
# Tests for the menu actions of slack-update-tray: Check now, Show status
# and Update. Each case runs on a session bus of its own, with a fake tray
# host, a fake CLI, a fake wrapper and a fixture konsole.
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

# ---------------------------------------------------------------------------
# Inside a session: each case records its checks in $CASE_DIR/checks, one per
# line, "PASS<tab>NAME" or "FAIL<tab>NAME<tab>DETAIL"; the outer run reports
# them.

# wait_for SECONDS COMMAND... - run COMMAND every 0.1 s until it succeeds,
# for up to SECONDS; 1 when it never did.
wait_for() {
	local i
	for i in $(seq $(($1 * 10))); do
		"${@:2}" && return 0
		sleep 0.1
	done
	return 1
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

pids=()
cleanup() {
	if [ "${#pids[@]}" -gt 0 ]; then
		kill "${pids[@]}" 2>/dev/null
	fi
	wait
	: >"${CASE_DIR}/done"
}

start_watcher() {
	"${TRAY_TEST_BIN}/fake_watcher" "$@" --log registered \
		>>watcher.out 2>>watcher.err &
	pids+=("$!")
	wait_for 5 watcher_on_bus
}

watcher_on_bus() {
	gdbus call --session --dest org.freedesktop.DBus \
		--object-path /org/freedesktop/DBus \
		--method org.freedesktop.DBus.NameHasOwner \
		org.kde.StatusNotifierWatcher 2>/dev/null | grep -q true
}

start_tray() {
	"${SLACK_UPDATE_TRAY_BUILT}" 2>tray.err &
	tray=$!
	pids+=("${tray}")
	wait_for 5 grep -q 'registered with the tray host' tray.err
}

stop_tray() {
	kill -TERM "${tray}" 2>/dev/null
	wait "${tray}" 2>/dev/null
}

layout() {
	gdbus call --session --dest "${tray_name}" --object-path /MenuBar \
		--method com.canonical.dbusmenu.GetLayout -- 0 -1 '[]' 2>&1
}

# entry LABEL - the layout text of the entry with this label: "ID,
# {properties".
entry() {
	layout | grep -o -E "\([0-9]+, \{[^}]*'label': <'$1'>[^}]*\}" | head -n 1
}

# entry_present LABEL - the menu has this entry.
entry_present() {
	[ -n "$(entry "$1")" ]
}

# menu_id LABEL - the id of the entry.
menu_id() {
	entry "$1" | sed -n 's/^(\([0-9]*\),.*/\1/p'
}

# entry_enabled ID - the entry is enabled (it has no 'enabled': false).
entry_enabled() {
	! layout | grep -o -E "\(${1}, \{[^}]*\}" | grep -q "'enabled': <false>"
}

entry_disabled() {
	! entry_enabled "$1"
}

# click ID - choose the entry, as a tray host does.
click() {
	gdbus call --session --dest "${tray_name}" --object-path /MenuBar \
		--method com.canonical.dbusmenu.Event -- "$1" clicked '<0>' 0 \
		>/dev/null 2>&1
}

# The fixtures: a CLI and a wrapper that record their arguments, and a
# konsole that records its argv.
make_fixtures() {
	mkdir -p fixbin
	cat >cli <<'CLI'
#!/bin/bash
echo "$*" >>"${CASE_DIR}/cli.args"
sleep 2
exit "${CLI_EXIT:-0}"
CLI
	cat >wrapper <<'WRAPPER'
#!/bin/bash
exit 0
WRAPPER
	cat >fixbin/konsole <<'KONSOLE'
#!/bin/bash
echo "$*" >>"${CASE_DIR}/konsole.args"
KONSOLE
	cat >fixbin/xterm <<'XTERM'
#!/bin/bash
echo "$*" >>"${CASE_DIR}/xterm.args"
XTERM
	chmod 755 cli wrapper fixbin/konsole fixbin/xterm
	export SLACK_UPDATE_TRAY_CLI=${CASE_DIR}/cli
	export SLACK_UPDATE_TRAY_WRAPPER=${CASE_DIR}/wrapper
	export XDG_CURRENT_DESKTOP=KDE
	# Nothing of the real desktop: empty configuration and data
	# directories, and no display, so no real terminal can open.
	mkdir -p xdg-config xdg-config-dirs xdg-data xdg-data-dirs
	export XDG_CONFIG_HOME=${CASE_DIR}/xdg-config
	export XDG_CONFIG_DIRS=${CASE_DIR}/xdg-config-dirs
	export XDG_DATA_HOME=${CASE_DIR}/xdg-data
	export XDG_DATA_DIRS=${CASE_DIR}/xdg-data-dirs
	unset DISPLAY WAYLAND_DISPLAY
	PATH=${CASE_DIR}/fixbin:${PATH}
}

# The cases.

case_check() {
	local check_id update_id
	start_watcher --host
	start_tray
	check_id=$(menu_id "Check now")
	update_id=$(menu_id Update)
	check_true "check: the entries have ids" test -n "${check_id}" -a -n "${update_id}"
	click "${check_id}"
	check_true "check: the CLI ran" wait_for 2 test -s cli.args
	check "check: with the argument check" "check" "$(cat cli.args)"
	check_true "check: Check now is disabled meanwhile" \
		wait_for 1 entry_disabled "${check_id}"
	check_true "check: Update is disabled meanwhile" \
		entry_disabled "${update_id}"
	click "${check_id}"
	click "${update_id}"
	check_true "check: both are enabled again afterwards" \
		wait_for 5 entry_enabled "${check_id}"
	check_true "check: Update is enabled again" entry_enabled "${update_id}"
	check "check: a click while it ran started nothing more" 1 \
		"$(wc -l <cli.args)"
	check "check: no terminal for the click on Update while disabled" "" \
		"$(cat konsole.args 2>/dev/null)"
	check_contains "check: the log has the argv and the exit code" \
		"check now: ${SLACK_UPDATE_TRAY_CLI} check: exit 0" \
		"$(cat "${state_dir}/tray.log")"
	stop_tray
}

case_check_failed() {
	local check_id
	export CLI_EXIT=3
	start_watcher --host
	start_tray
	check_id=$(menu_id "Check now")
	click "${check_id}"
	check_true "check failed: enabled again" \
		wait_for 5 entry_enabled "${check_id}"
	check_contains "check failed: the exit code is logged" \
		"check now: ${SLACK_UPDATE_TRAY_CLI} check: exit 3" \
		"$(cat "${state_dir}/tray.log")"
	stop_tray
}

case_terminal() {
	local status_id update_id holder
	start_watcher --host
	start_tray
	status_id=$(menu_id "Show status")
	update_id=$(menu_id Update)
	click "${status_id}"
	check_true "terminal: Show status opened the terminal" \
		wait_for 3 test -s konsole.args
	check "terminal: Show status runs the wrapper with status" \
		"-e ${SLACK_UPDATE_TRAY_WRAPPER} status" "$(tail -n 1 konsole.args)"
	click "${update_id}"
	check_true "terminal: Update opened the terminal" \
		wait_for 3 has_lines konsole.args upgrade 1
	check "terminal: Update runs the wrapper with upgrade" \
		"-e ${SLACK_UPDATE_TRAY_WRAPPER} upgrade" "$(tail -n 1 konsole.args)"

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
	check_true "terminal: the Update entry shows the running update" \
		wait_for 3 entry_present "Show the running update"
	click "${update_id}"
	check_true "terminal: Update with a run going opened the terminal" \
		wait_for 3 has_lines konsole.args attach 1
	check "terminal: Update with a run going runs the wrapper with attach" \
		"-e ${SLACK_UPDATE_TRAY_WRAPPER} attach" "$(tail -n 1 konsole.args)"
	check "terminal: three terminals in all" 3 "$(wc -l <konsole.args)"
	check "terminal: no xterm ran" "" "$(cat xterm.args 2>/dev/null)"
	check_contains "terminal: the log has the launch of status" \
		"show status: ${SLACK_UPDATE_TRAY_WRAPPER} status: started" \
		"$(cat "${state_dir}/tray.log")"
	check_contains "terminal: the log has the launch of attach" \
		"update: ${SLACK_UPDATE_TRAY_WRAPPER} attach: started" \
		"$(cat "${state_dir}/tray.log")"
	: >release
	stop_tray
}

in_session() {
	cd "${CASE_DIR}" || exit 1
	trap cleanup EXIT
	export SLACK_UPDATE_TRAY_HOST_WAIT=10
	export SLACK_UPDATE_TRAY_READ_EVERY=1
	export SLACK_UPDATE_TRAY_RUN_DIR=${CASE_DIR}/run
	run_dir=${SLACK_UPDATE_TRAY_RUN_DIR}
	mkdir -p "${run_dir}"
	export XDG_STATE_HOME=${CASE_DIR}/state
	state_dir=${XDG_STATE_HOME}/slack-update
	export CASE_DIR
	make_fixtures
	"case_${CASE_NAME}"
}

if [ "${1:-}" = --in-session ]; then
	in_session
	exit 0
fi

# ---------------------------------------------------------------------------
# Outside: run each case in its own session and report its checks.

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

run_case() {
	local dir=${work}/$1 result name detail i
	mkdir -p "${dir}"
	CASE_NAME=$1 CASE_DIR=${dir} \
		dbus-run-session -- bash "${BASH_SOURCE[0]}" --in-session \
		>"${dir}/session.out" 2>&1
	for i in $(seq 100); do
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

run_case check
run_case check_failed
run_case terminal

finish
