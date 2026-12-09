#!/bin/bash
#
# Tests of the flatpak-user step of "slack-update upgrade" and of the summary
# that reports it together with flatpak-system: every result, the skips, the
# order in the run, the journal of the user's steps, a signal at each point of
# the step, and a machine without Flatpak. tmux, su, script and flatpak are
# fakes; the root phase is the real one built by make.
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

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

unset TMUX

TAB=$'\t'
REF=app/org.a.App/x86_64/stable
REF2=runtime/org.a.Platform/x86_64/23.08
PROMPT="Proceed with these changes to the user installation? [Y/n]:"

# The fixture helpers below, up to summary, are copies of those of
# tests/test-upgrade.sh.

# new_upgrade - a fresh fixture in which "upgrade" with the answers of
# ANSWERS_OK ends completed: update is confirmed by check-updates, every
# package step does nothing, the guard finds nothing to remove, and the
# breakage check sees one third-party package that is not broken.
new_upgrade() {
	cycle_fixture_new
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	mkdir -p "${FAKE_SLACKPKG_DIR}" "${FIXTURE}/ldd" "${FIXTURE}/bin" \
		"${R}/var/log/pkgtools/removed_packages" "${R}/usr/bin"
	PKGS="${R}/var/lib/pkgtools/packages"
	RUN_STATE="${R}/var/lib/slack-update/run-state"
	USER_STATE="${XDG_STATE_HOME}/slack-update"
	{
		printf 'slackware64 aaa_base 16.0 x86_64 1 aaa_base-16.0-x86_64-1 ./slackware64/a txz\n'
		printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n'
		printf 'slackware64 kernel-generic 7.3.4 x86_64 1 kernel-generic-7.3.4-x86_64-1 ./slackware64/a txz\n'
	} >"${R}/var/lib/slackpkg/pkglist"
	program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
	program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n'
	program clean-system.1 status 20

	# The breakage check of Milestone 1b, pointed at the fixture root.
	export FAKE_LDD_DIR="${FIXTURE}/ldd"
	printf '#!/bin/sh\necho 3.12\n' >"${FIXTURE}/bin/python3"
	chmod 755 "${FIXTURE}/bin/python3"
	export SLACK_UPDATE_PKG_DB="${PKGS}"
	export SLACK_UPDATE_STOCK_LIST="${R}/var/lib/slackpkg/pkglist"
	export SLACK_UPDATE_REMOVED_DB="${R}/var/log/pkgtools/removed_packages"
	export SLACK_UPDATE_LDD="${tests_dir}/fake-ldd.sh"
	export SLACK_UPDATE_PYTHON="${FIXTURE}/bin/python3"
	pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo
	printf '\177ELF fixture\n' >"${R}/usr/bin/foo"
}

# The answers of a run that asks nothing before the session: yes to the
# ChangeLog question of the root phase, then Enter to close the session.
ANSWERS_OK=$'y\n\n'

# program SUB EXT CONTENT - write a file of the programmed fake slackpkg.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# run_with ANSWERS ARGS... - run the front end with ARGS and ANSWERS on
# standard input; sets OUT, ERR and STATUS.
run_with() {
	printf '%s' "$1" >"${FIXTURE}/answers"
	shift
	run_cycle "$@" <"${FIXTURE}/answers"
}

# state_get KEY - the value of KEY in run-state.
state_get() {
	[ -f "${RUN_STATE}" ] || return 0
	sed -n "s/^$1=//p" "${RUN_STATE}"
}

# calls - the subcommands slackpkg was called with, on one line.
calls() {
	[ -f "${FAKE_SLACKPKG_DIR}/calls.log" ] || return 0
	cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | tr '\n' ' ' | sed 's/ $//'
}

# summary - the lines of OUT from the summary of the front end on.
summary() {
	printf '%s\n' "${OUT}" | sed -n '/^==> Summary of the run$/,$p'
}

# fp_on - point the run at a new, empty fake Flatpak.
fp_on() {
	export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
	export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
	rm -rf "${FAKE_FLATPAK_DIR}"
	mkdir -p "${FAKE_FLATPAK_DIR}"
}

# fp_program KEY EXT CONTENT - write a file of the programmed fake Flatpak.
fp_program() {
	printf '%s' "$3" >"${FAKE_FLATPAK_DIR}/$1.$2"
}

# fp_pending - one pending ref of the user installation that the update changes.
fp_pending() {
	fp_program remote-ls.user stdout "${REF}"$'\n'
	fp_program list.user.1 stdout "${REF}${TAB}c1"$'\n'
	fp_program list.user.2 stdout "${REF}${TAB}c2"$'\n'
	fp_program update.user stdout $'Updating org.a.App\n'
}

# fp_user_calls - the arguments of every call for the user installation, one
# per line.
fp_user_calls() {
	[ -f "${FAKE_FLATPAK_DIR}/calls.log" ] || return 0
	cut -f1 "${FAKE_FLATPAK_DIR}/calls.log" | grep -e '--user' || true
}

# fp_count SUB - how many calls of "flatpak SUB --user" were made.
fp_count() {
	fp_user_calls | grep -c "^$1 " || true
}

# user_row - the line of the summary for flatpak-user.
user_row() {
	summary | grep -E '^  flatpak-user ' || true
}

# user_journal - the lines of the journal of the user's steps.
user_journal() {
	[ -f "${USER_STATE}/flatpak-journal" ] || return 0
	cat "${USER_STATE}/flatpak-journal"
}

# user_case NAME RESULT CODE - the summary names RESULT for flatpak-user, the
# journal ends with it, and the run exits with CODE.
user_case() {
	assert_contains "$1: the summary row" "flatpak-user   $2" "$(user_row)"
	assert_equal "$1: exit code" "$3" "${STATUS}"
	assert_equal "$1: the journal has the result" "$2" \
		"$(user_journal | awk -F '\t' '{ print $6 }' | tail -n 1)"
}

# run_bg ANSWERS - start the session part of the run in the background, in a
# process group of its own (job control on), so that SIGINT is not ignored.
# Sets BG.
run_bg() {
	printf '%s' "$1" >"${FIXTURE}/answers"
	set -m
	"${SLACK_UPDATE}" upgrade --in-session <"${FIXTURE}/answers" \
		>"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" &
	BG=$!
	set +m
}

# sig_at SUB N - slow down the calls of the fake Flatpak for the user
# installation with the subcommand SUB, send SIGINT to the front end alone
# once the Nth such call began (the call itself ends normally), and set OUT,
# ERR and STATUS from the run.
sig_at() {
	local sub=$1 n=$2 i
	fp_program "${sub}.user" sleep 2
	run_bg "${ANSWERS_OK}"
	for i in $(seq 1 150); do
		[ "$(fp_count "${sub}")" -ge "${n}" ] && break
		sleep 0.1
	done
	sleep 0.4
	kill -INT "${BG}"
	wait "${BG}"
	STATUS=$?
	OUT=$(cat "${FIXTURE}/bg.out")
	ERR=$(cat "${FIXTURE}/bg.err")
}

# sig_check LABEL - the step is cancelled, the run goes on to its summary and
# ends with warnings, and the journal says so.
sig_check() {
	assert_contains "$1: the summary says cancelled" "flatpak-user   cancelled" "$(user_row)"
	assert_equal "$1: exit 1, the summary was reached" 1 "${STATUS}"
	assert_contains "$1: the run completed with warnings" "completed with warnings" "$(summary)"
	assert_equal "$1: the journal says cancelled" cancelled \
		"$(user_journal | awk -F '\t' '{ print $6 }')"
	assert_equal "$1: the breakage check after still ran" 1 \
		"$(printf '%s\n' "${OUT}" | grep -c '^==> Breakage check after')"
}

# --- nothing pending ---
new_upgrade
fp_on
run_with "${ANSWERS_OK}" upgrade
user_case "nothing pending" nothing 0
assert_equal "nothing pending: no update call" 0 "$(fp_count update)"
assert_equal "nothing pending: no list call" 0 "$(fp_count list)"
assert_equal "nothing pending: the slackpkg calls are those of today" \
	"update check-updates install-new upgrade-all clean-system check-updates" "$(calls)"

# --- updated ---
new_upgrade
fp_on
fp_pending
run_with "${ANSWERS_OK}" upgrade
user_case "updated" done 0
assert_contains "updated: the reason counts the refs" "done (1 ref(s) changed)" "$(user_row)"
assert_equal "updated: one update --user call" 1 "$(fp_count update)"
assert_equal "updated: every call saw LC_ALL=C" 0 \
	"$(grep -c -v 'LC_ALL=C$' "${FAKE_FLATPAK_DIR}/calls.log")"
assert_equal "updated: no call passes an answer flag" 0 \
	"$(grep -c -e '-y\|--assumeyes\|--noninteractive\|--cached' "${FAKE_FLATPAK_DIR}/calls.log")"
assert_contains "updated: the log is in the user's state directory" "Updating org.a.App" \
	"$(cat "${USER_STATE}/flatpak-user.log")"

# --- the user lock: held for the tray from the breakage check before ---

# lock_probe_script FILE - print a bash command that appends to FILE whether
# upgrade.lock in the user's state directory is held, free or missing.
lock_probe_script() {
	printf 'f=%q; if [ ! -e "$f" ]; then w=missing; elif /usr/bin/flock -n -s "$f" true; then w=free; else w=held; fi; printf "%%s\\n" "$w" >>%q\n' \
		"${USER_STATE}/upgrade.lock" "$1"
}

# exists PATH - "yes" when PATH exists, else "no".
exists() {
	if [ -e "$1" ]; then echo yes; else echo no; fi
}

# lock_probes_on - record the user lock during flatpak-user (user-lock) and
# at each call of the breakage check's python3 (user-lock-before).
lock_probes_on() {
	fp_program update.user run "$(lock_probe_script "${FIXTURE}/user-lock")"
	{
		printf '#!/bin/bash\n'
		lock_probe_script "${FIXTURE}/user-lock-before"
		printf 'echo 3.12\n'
	} >"${FIXTURE}/bin/python3"
}

new_upgrade
fp_on
fp_pending
lock_probes_on
run_with "${ANSWERS_OK}" upgrade
lock_status=${STATUS}
assert_equal "the user lock is held during flatpak-user" held "$(cat "${FIXTURE}/user-lock")"
assert_equal "the user lock is held during the breakage check before" held \
	"$(head -1 "${FIXTURE}/user-lock-before")"
assert_equal "the user lock: upgrade-exit exists after the run" yes "$(exists "${USER_STATE}/upgrade-exit")"
assert_equal "the user lock: upgrade.lock exists after the run" yes "$(exists "${USER_STATE}/upgrade.lock")"
assert_equal "the user lock: no upgrade.lock.new is left" no "$(exists "${USER_STATE}/upgrade.lock.new")"
assert_equal "the user lock: no warning" 0 "$(grep -c "cannot show this run" <<<"${ERR}")"

# A process of an earlier run that still holds the old lock.
new_upgrade
fp_on
fp_pending
lock_probes_on
fp_program update.user run "$(lock_probe_script "${FIXTURE}/user-lock")
stat -c %i $(printf '%q' "${USER_STATE}/upgrade.lock") >$(printf '%q' "${FIXTURE}/user-lock-inode")"
mkdir -p "${USER_STATE}"
: >"${USER_STATE}/upgrade.lock"
old_inode=$(stat -c %i "${USER_STATE}/upgrade.lock")
(
	exec 8>>"${USER_STATE}/upgrade.lock"
	/usr/bin/flock -x 8
	exec sleep 30
) &
old_holder=$!
sleep 0.3
run_with "${ANSWERS_OK}" upgrade
kill "${old_holder}" 2>/dev/null
wait "${old_holder}" 2>/dev/null
assert_equal "a lock left held by an old holder: the lock is held" held \
	"$(cat "${FIXTURE}/user-lock")"
assert_equal "a lock left held by an old holder: the run locks a new file" yes \
	"$(if [ "$(cat "${FIXTURE}/user-lock-inode" 2>/dev/null)" != "${old_inode}" ]; then echo yes; else echo no; fi)"
assert_equal "a lock left held by an old holder: no warning" 0 \
	"$(grep -c "cannot show this run" <<<"${ERR}")"

# The lock cannot be taken: the run goes on with a warning.
new_upgrade
fp_on
fp_pending
mkdir -p "${USER_STATE}/upgrade.lock.new"
run_with "${ANSWERS_OK}" upgrade
assert_equal "the user lock cannot be taken: the usual exit code" "${lock_status}" "${STATUS}"
assert_contains "the user lock cannot be taken: the warning" \
	"warning: the tray cannot show this run as in progress" "${ERR}"
user_case "the user lock cannot be taken" done 0

# --- answered no ---
new_upgrade
fp_on
fp_pending
fp_program list.user.2 stdout "${REF}${TAB}c1"$'\n'
fp_program update.user stdout "${PROMPT} n"$'\n'
fp_program update.user status 1
run_with "${ANSWERS_OK}" upgrade
user_case "answered no" declined 0
assert_contains "answered no: the reason" "nothing was changed: declined in flatpak" "$(user_row)"

# --- no change ---
new_upgrade
fp_on
fp_program remote-ls.user stdout "${REF}"$'\n'"${REF2}"$'\n'
fp_program list.user stdout "${REF}${TAB}c1"$'\n'
run_with "${ANSWERS_OK}" upgrade
user_case "no change" unchanged 0
assert_contains "no change: the refs still pending" \
	"flatpak changed nothing; still pending: ${REF}, ${REF2})" "$(user_row)"

# --- failed ---
new_upgrade
fp_on
fp_pending
fp_program update.user stdout $'error: something broke\n'
fp_program update.user status 1
run_with "${ANSWERS_OK}" upgrade
user_case "failed" failed 1
assert_contains "failed: the run completed with warnings" \
	"The run completed with warnings: the Flatpak user update failed" "$(summary)"
assert_contains "failed: the reason" "flatpak exited with code 1" "$(user_row)"
assert_contains "failed: Next names Flatpak" "Flatpak" \
	"$(summary | sed -n '/^Next:$/,$p')"

# --- the query fails ---
new_upgrade
fp_on
fp_program remote-ls.user status 1
run_with "${ANSWERS_OK}" upgrade
user_case "query failed" failed 1
assert_contains "query failed: the reason" "the query of the pending updates failed" "$(user_row)"
assert_equal "query failed: no update call" 0 "$(fp_count update)"

# --- a list fails: before, the update does not run; after, it is failed ---
new_upgrade
fp_on
fp_pending
fp_program list.user.1 status 1
run_with "${ANSWERS_OK}" upgrade
user_case "list before failed" failed 1
assert_equal "list before failed: no update call" 0 "$(fp_count update)"

new_upgrade
fp_on
fp_pending
fp_program list.user.2 status 1
run_with "${ANSWERS_OK}" upgrade
user_case "list after failed" failed 1
assert_contains "list after failed: the reason" "could not be read after the update" "$(user_row)"

# --- exit 130 or 143 from flatpak update ---
new_upgrade
fp_on
fp_pending
fp_program update.user status 130
run_with "${ANSWERS_OK}" upgrade
user_case "exit 130" cancelled 1

new_upgrade
fp_on
fp_pending
fp_program update.user status 143
run_with "${ANSWERS_OK}" upgrade
user_case "exit 143" cancelled 1

# --- Ctrl+C inside script: the shell there gets SIGINT, flatpak exits 1 ---
# script keeps a Ctrl+C in its own terminal, so the front end sees no signal,
# and real Flatpak answers one with exit 1. The fake sends SIGINT to the shell
# that runs it, at the question, and then exits 1 as the answer "no" would.
new_upgrade
fp_on
fp_pending
fp_program update.user stdout "${PROMPT} "$'\n'
fp_program update.user status 1
fp_program update.user run 'kill -INT "$(ps -o ppid= -p "${PPID}" | tr -d " ")"'
run_with "${ANSWERS_OK}" upgrade
user_case "Ctrl+C inside script, exit 1" cancelled 1
assert_contains "Ctrl+C inside script: the reason" "during flatpak update" "$(user_row)"
assert_equal "Ctrl+C inside script: the list after is not read" 1 "$(fp_count list)"
# shellcheck disable=SC2010 # the names are the tool's own and have no blanks
assert_equal "Ctrl+C inside script: no marker is left" "" \
	"$(ls "${USER_STATE}" | grep signal)"

# --- the login shell of the user does not matter ---
# script runs the command with $SHELL; the fake does so with
# FAKE_SCRIPT_USE_SHELL=1. A shell that cannot run the update would fail the step.
new_upgrade
fp_on
fp_pending
# A shell that cannot run the update (as csh cannot run LC_ALL=C cmd) and
# runs every other command, such as those of the root phase, as bash does.
printf '#!/bin/bash\ncase "$2" in *"update --user"*) exit 99 ;; esac\nexec bash "$@"\n' >"${FIXTURE}/badshell"
chmod 755 "${FIXTURE}/badshell"
SHELL="${FIXTURE}/badshell" FAKE_SCRIPT_USE_SHELL=1 run_with "${ANSWERS_OK}" upgrade
user_case "a login shell that cannot run the update" done 0

# --- no Flatpak: nothing is printed about it ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
run_with "${ANSWERS_OK}" upgrade
assert_equal "no flatpak: exit 0" 0 "${STATUS}"
assert_equal "no flatpak: nothing about Flatpak in a completed run" "" \
	"$(printf '%s\n%s\n' "${OUT}" "${ERR}" | grep -i flatpak)"
assert_equal "no flatpak: no journal" "" "$(user_journal)"

new_upgrade
export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
program upgrade-all status 7
run_with "${ANSWERS_OK}" upgrade
assert_equal "no flatpak, failed run: exit 2" 2 "${STATUS}"
assert_equal "no flatpak: nothing about Flatpak in a failed run" "" \
	"$(printf '%s\n%s\n' "${OUT}" "${ERR}" | grep -i flatpak)"

# --- a root phase that failed or was cancelled: skipped ---
new_upgrade
fp_on
fp_pending
program upgrade-all status 7
run_with "${ANSWERS_OK}" upgrade
assert_equal "root failed: exit 2" 2 "${STATUS}"
assert_contains "root failed: flatpak-user skipped" "flatpak-user   skipped" "$(user_row)"
assert_contains "root failed: flatpak-system is in the summary" "flatpak-system skipped" "$(summary)"
assert_equal "root failed: no update or list call for the user installation" "0 0" "$(fp_count update) $(fp_count list)"
assert_equal "root failed: no journal" "" "$(user_journal)"

new_upgrade
fp_on
fp_pending
run_with $'n\n\n' upgrade
assert_equal "root cancelled: exit 2" 2 "${STATUS}"
assert_contains "root cancelled: flatpak-user skipped" "flatpak-user   skipped" "$(user_row)"
assert_equal "root cancelled: no update or list call for the user installation" "0 0" "$(fp_count update) $(fp_count list)"

# --- Ctrl+C in the system step: the user asked to stop, so no user step ---
new_upgrade
fp_on
fp_pending
fp_program remote-ls.system stdout "${REF2}"$'\n'
fp_program list.system stdout "${REF2}${TAB}c1"$'\n'
fp_program update.system stdout "${PROMPT/user/system} "$'\n'
fp_program update.system status 1
fp_program update.system run 'kill -INT "$(ps -o ppid= -p "${PPID}" | tr -d " ")"'
run_with "${ANSWERS_OK}" upgrade
assert_equal "system cancelled: exit 1" 1 "${STATUS}"
assert_contains "system cancelled: the run completed with warnings" \
	"The run completed with warnings: the Flatpak system update was cancelled" "$(summary)"
assert_contains "system cancelled: the system row" "flatpak-system cancelled" "$(summary)"
assert_contains "system cancelled: flatpak-user skipped" "flatpak-user   skipped" "$(user_row)"
assert_contains "system cancelled: the reason names the system step" \
	"flatpak-system was cancelled" "$(user_row)"
assert_equal "system cancelled: no update or list call for the user installation" "0 0" \
	"$(fp_count update) $(fp_count list)"
assert_equal "system cancelled: no user journal" "" "$(user_journal)"
assert_equal "system cancelled: the release is recorded" current \
	"$(state_get last_release_installed)"
assert_equal "system cancelled: the breakage check after still ran" 1 \
	"$(printf '%s\n' "${OUT}" | grep -c '^==> Breakage check after')"

# --- a root phase left in-progress: skipped ---
new_upgrade
fp_on
fp_pending
{
	printf '#!/bin/bash\n'
	printf "printf 'format=1\\\\nstate=in-progress\\\\nstep=flatpak-system\\\\nstarted=%%s\\\\njournal=%%s\\\\n' \"\$(date +%%s)\" %q >%q\n" \
		"${R}/var/log/slack-update/run-killed/journal" "${RUN_STATE}"
	printf 'exit 137\n'
} >"${FIXTURE}/killed-root-phase"
chmod 755 "${FIXTURE}/killed-root-phase"
export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/killed-root-phase"
run_with "${ANSWERS_OK}" upgrade
export SLACK_UPDATE_ROOT_PHASE="${SLACK_UPDATE_ROOT_PHASE_BUILT}"
assert_equal "root left in-progress: exit 2" 2 "${STATUS}"
assert_contains "root left in-progress: flatpak-user skipped" "flatpak-user   skipped" "$(user_row)"
assert_contains "root left in-progress: the reason" "did not complete the run" "$(user_row)"
assert_contains "root left in-progress: the system step is interrupted" \
	"flatpak-system interrupted" "$(summary)"
assert_equal "root left in-progress: no update or list call for the user installation" "0 0" \
	"$(fp_count update) $(fp_count list)"

# --- a log left by an earlier run is not judged ---
# script does not start: the log of the last run still holds the question.
new_upgrade
fp_on
fp_pending
fp_program list.user.2 stdout "${REF}${TAB}c1"$'\n'
mkdir -p "${USER_STATE}"
printf '%s\n' "${PROMPT}" >"${USER_STATE}/flatpak-user.log"
printf '#!/bin/bash\ncase "$*" in *"update --user"*) exit 127 ;; esac\nexec %q "$@"\n' \
	"${tests_dir}/fake-script.sh" >"${FIXTURE}/no-script"
chmod 755 "${FIXTURE}/no-script"
SLACK_UPDATE_SCRIPT="${FIXTURE}/no-script" run_with "${ANSWERS_OK}" upgrade
user_case "stale log, script does not start" failed 1
assert_equal "stale log: the log was emptied" 0 "$(wc -c <"${USER_STATE}/flatpak-user.log")"

# A log that cannot be emptied could be judged stale: the update does not run.
new_upgrade
fp_on
fp_pending
mkdir -p "${USER_STATE}/flatpak-user.log"
run_with "${ANSWERS_OK}" upgrade
user_case "log cannot be written" failed 1
assert_contains "log cannot be written: the reason" "could not be written" "$(user_row)"
assert_equal "log cannot be written: no update call" 0 "$(fp_count update)"

# --- Next tells about updates that stay pending ---
# next_block - the lines of the summary from "Next:" on, up to the journal.
next_block() {
	summary | sed -n '/^Next:$/,/^Journal:/p'
}

new_upgrade
fp_on
fp_pending
fp_program list.user.2 stdout "${REF}${TAB}c1"$'\n'
fp_program update.user stdout "${PROMPT} n"$'\n'
fp_program update.user status 1
run_with "${ANSWERS_OK}" upgrade
assert_contains "Next, declined: names the user installation" \
	"Flatpak updates may still be pending in the user installation" "$(next_block)"
assert_equal "Next, declined: does not say nothing" 0 "$(next_block | grep -c 'nothing:')"

new_upgrade
fp_on
fp_program remote-ls.user stdout "${REF}"$'\n'
fp_program list.user stdout "${REF}${TAB}c1"$'\n'
run_with "${ANSWERS_OK}" upgrade
assert_contains "Next, unchanged: names the user installation" \
	"Flatpak updates may still be pending in the user installation" "$(next_block)"
assert_equal "Next, unchanged: does not say nothing" 0 "$(next_block | grep -c 'nothing:')"

new_upgrade
fp_on
fp_program remote-ls.system stdout "${REF2}"$'\n'
fp_program list.system stdout "${REF2}${TAB}c1"$'\n'
fp_program update.system stdout "${PROMPT/user/system} n"$'\n'
fp_program update.system status 1
run_with "${ANSWERS_OK}" upgrade
assert_contains "Next, system declined: names the system installation" \
	"Flatpak updates may still be pending in the system installation" "$(next_block)"

new_upgrade
fp_on
fp_pending
fp_program remote-ls.system stdout "${REF2}"$'\n'
fp_program list.system stdout "${REF2}${TAB}c1"$'\n'
fp_program update.system status 1
fp_program update.system run 'kill -INT "$(ps -o ppid= -p "${PPID}" | tr -d " ")"'
run_with "${ANSWERS_OK}" upgrade
assert_contains "Next, system cancelled: names both installations" \
	"Flatpak updates may still be pending in the system and user installations" "$(next_block)"
assert_equal "Next, system cancelled: does not say nothing" 0 "$(next_block | grep -c 'nothing:')"

new_upgrade
fp_on
fp_pending
fp_program update.user stdout $'error: something broke\n'
fp_program update.user status 1
run_with "${ANSWERS_OK}" upgrade
assert_equal "Next, failed: does not say nothing" 0 "$(next_block | grep -c 'nothing:')"

new_upgrade
fp_on
run_with "${ANSWERS_OK}" upgrade
assert_contains "Next, nothing pending: still says nothing" \
	"nothing: the installed packages match the mirror" "$(next_block)"

# --- the order of the run ---
new_upgrade
fp_on
fp_pending
run_with "${ANSWERS_OK}" upgrade
root_line=$(printf '%s\n' "${OUT}" | grep -n '^==> Root phase$' | cut -d: -f1)
step_line=$(printf '%s\n' "${OUT}" | grep -n '^==> flatpak-user$' | cut -d: -f1)
after_line=$(printf '%s\n' "${OUT}" | grep -n '^==> Breakage check after' | cut -d: -f1)
assert_equal "the step comes after the root phase and before the breakage check" yes \
	"$([ "${root_line}" -lt "${step_line}" ] && [ "${step_line}" -lt "${after_line}" ] && echo yes || echo no)"
assert_equal "the summary lists the steps after kernel, system before user" \
	"kernel flatpak-system flatpak-user" \
	"$(summary | grep -E '^  (kernel|flatpak-system|flatpak-user) ' | awk '{ printf "%s%s", sep, $1; sep = " " }')"

# --- the journal ---
new_upgrade
fp_on
fp_pending
run_with "${ANSWERS_OK}" upgrade
assert_equal "journal: mode 600" 600 "$(stat -c %a "${USER_STATE}/flatpak-journal")"
assert_equal "journal: one line" 1 "$(user_journal | wc -l)"
assert_equal "journal: eight fields" 8 "$(user_journal | awk -F '\t' '{ print NF }')"
assert_equal "journal: the step and the command" "flatpak-user${TAB}flatpak update --user" \
	"$(user_journal | cut -f2-3)"
assert_equal "journal: the exit code, the result and the changed refs" "0${TAB}done${TAB}1" \
	"$(user_journal | cut -f4,6,7)"
assert_equal "journal: the run directory's name" "$(basename "$(dirname "$(state_get journal)")")" \
	"$(user_journal | cut -f8)"

new_upgrade
fp_on
fp_pending
mkdir -p "${USER_STATE}"
for i in $(seq 1 205); do
	printf 'L%s\tflatpak-user\tc\t0\t1\tdone\t1\trun-x\n' "${i}"
done >"${USER_STATE}/flatpak-journal"
run_with "${ANSWERS_OK}" upgrade
assert_equal "journal: 205 lines and one more keep the last 200" 200 "$(user_journal | wc -l)"
assert_equal "journal: the oldest lines are dropped" "L7" "$(user_journal | head -n 1 | cut -f1)"
assert_equal "journal: the new line is last" "done" "$(user_journal | tail -n 1 | cut -f6)"
assert_equal "journal: still mode 600" 600 "$(stat -c %a "${USER_STATE}/flatpak-journal")"

# --- a failed system step with a clean user step ---
new_upgrade
fp_on
fp_program remote-ls.system status 1
run_with "${ANSWERS_OK}" upgrade
assert_equal "system failed, user clean: exit 1" 1 "${STATUS}"
assert_contains "system failed, user clean: completed with warnings" \
	"The run completed with warnings" "$(summary)"
assert_contains "system failed, user clean: the system row" "flatpak-system failed" "$(summary)"
assert_contains "system failed, user clean: the user row" "flatpak-user   nothing" "$(summary)"
assert_contains "system failed, user clean: Next names Flatpak" "Flatpak" \
	"$(summary | sed -n '/^Next:$/,$p')"

# --- a clean run has no Flatpak line in Next ---
new_upgrade
fp_on
fp_pending
run_with "${ANSWERS_OK}" upgrade
assert_equal "a clean run: Next does not name Flatpak" 0 \
	"$(summary | sed -n '/^Next:$/,$p' | grep -c Flatpak)"

# --- the final check sees the state after the update ---
new_upgrade
fp_on
fp_pending
fp_program remote-ls.user.1 stdout "${REF}"$'\n'
fp_program remote-ls.user.2 stdout ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "final check: flatpak none, no new updates" "none no-new-updates" \
	"$(status_get flatpak) $(status_get state)"

# --- a real SIGINT at each point of the step ---
new_upgrade
fp_on
fp_pending
fp_program remote-ls.user status 1
sig_at remote-ls 1
sig_check "SIGINT in a failing query"
assert_equal "SIGINT in a failing query: no update call" 0 "$(fp_count update)"

new_upgrade
fp_on
sig_at remote-ls 1
sig_check "SIGINT in a query that finds nothing"

new_upgrade
fp_on
fp_pending
fp_program list.user.1 status 1
sig_at list 1
sig_check "SIGINT in a failing list before"
assert_equal "SIGINT in a failing list before: no update call" 0 "$(fp_count update)"

new_upgrade
fp_on
fp_pending
sig_at update 1
sig_check "SIGINT in flatpak update"
assert_equal "SIGINT in flatpak update: the list after is not read" 1 "$(fp_count list)"

new_upgrade
fp_on
fp_pending
sig_at list 2
sig_check "SIGINT in the list after"

finish
