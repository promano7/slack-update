#!/bin/bash
#
# Tests of the flatpak-system step of the root phase run: the update of the
# Flatpak system installation after the slackpkg steps, with the fake slackpkg
# and the fake Flatpak programmed per step. The real flatpak is never run.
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

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

TAB=$'\t'
OLD_TOP="Thu Nov 12 20:00:00 UTC 2026"
NEW_ENTRY="a/foo-1.1-x86_64-1.txz:  Upgraded."
REF=app/org.a.App/x86_64/stable
PROMPT="Proceed with these changes to the system installation? [Y/n]:"

# The fixture helpers below are copies of those of tests/test-cycle-root.sh.

# new_run - a fresh fixture in which a run with the answer "y" to the
# ChangeLog question ends completed: update is confirmed by check-updates
# and brings one ChangeLog entry, every package step does nothing, and the
# guard finds nothing to remove.
new_run() {
	cycle_fixture_new
	unset FAKE_CLOCK_FILE FAKE_UPDATE_GRUB_RUN
	PKGS="${R}/var/lib/pkgtools/packages"
	STATE="${R}/var/lib/slack-update/run-state"
	LOGS="${R}/var/log/slack-update"
	CHANGELOG="${R}/var/lib/slackpkg/ChangeLog.txt"
	printf 'a aaa_base 16.0 x86_64 1 aaa_base-16.0-x86_64-1 ./a txz\n' \
		>"${R}/var/lib/slackpkg/pkglist"
	printf '%s\na/old-1.0-x86_64-1.txz:  Upgraded.\n+----+\n' "${OLD_TOP}" >"${CHANGELOG}"
	next_run
}

# next_run - keep the fake root as the last run left it and program a new
# fake slackpkg, as new_run does, for a second run.
next_run() {
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	rm -rf "${FAKE_SLACKPKG_DIR}"
	mkdir -p "${FAKE_SLACKPKG_DIR}"
	program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
	program update run "{ printf 'Fri Nov 13 20:00:00 UTC 2026\\n%s\\n+----+\\n' '${NEW_ENTRY}'
cat '${CHANGELOG}'; } >'${FIXTURE}/cl.tmp' && mv '${FIXTURE}/cl.tmp' '${CHANGELOG}'"
	program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n'
	program clean-system.1 status 20
}

# program SUB EXT CONTENT - write a file of the programmed fake.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# state_get KEY - the value of KEY in run-state.
state_get() {
	[ -f "${STATE}" ] || return 0
	sed -n "s/^$1=//p" "${STATE}"
}

# run_dirs - the run directories, one per line.
run_dirs() {
	local dir
	for dir in "${LOGS}"/run-*; do
		[ -d "${dir}" ] && [ ! -L "${dir}" ] && printf '%s\n' "${dir}"
	done
}

# kernel_script VER INITRD - the text of a fake step that installs
# kernel-generic-VER with its modules, an initrd when INITRD is 1, and a
# grub.cfg that names it and is newer than the record.
kernel_script() {
	local ver=$1 record="${PKGS}/kernel-generic-$1-x86_64-1"
	printf "printf 'PACKAGE NAME:  x\\\\nFILE LIST:\\\\nboot/vmlinuz-%s\\\\nlib/modules/%s/\\\\n' >'%s'\n" \
		"${ver}" "${ver}" "${record}"
	printf "mkdir -p '%s/lib/modules/%s'\n" "${R}" "${ver}"
	[ "$2" -eq 1 ] && printf ": >'%s/boot/initrd-%s.img'\n" "${R}" "${ver}"
	printf "touch -d '2026-01-01 00:00:00' '%s'\n" "${record}"
	printf "printf 'linux /vmlinuz-%s root=/dev/sda2\\\\n' >'%s/boot/grub/grub.cfg'\n" "${ver}" "${R}"
	printf "touch -d '2026-01-02 00:00:00' '%s/boot/grub/grub.cfg'\n" "${R}"
}

# run_with ANSWERS ARGS... - run "run ARGS" with ANSWERS on standard input.
run_with() {
	local answers=$1
	shift
	printf '%s' "${answers}" >"${FIXTURE}/answers"
	run_root run "$@" <"${FIXTURE}/answers"
}

# run_background ANSWERS ARGS... - start "run ARGS" in the background, in a
# process group of its own (job control on), so that SIGINT is not ignored
# and can be sent to the whole group as a terminal does. Sets BG.
run_background() {
	printf '%s' "$1" >"${FIXTURE}/answers"
	shift
	set -m
	"${SLACK_UPDATE_ROOT_PHASE_BUILT}" run "$@" <"${FIXTURE}/answers" \
		>"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" &
	BG=$!
	set +m
}

# fp_on - point the root phase at a new, empty fake Flatpak.
fp_on() {
	export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
	export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
	rm -rf "${FAKE_FLATPAK_DIR}"
	mkdir -p "${FAKE_FLATPAK_DIR}"
}

# fp_off - the real path of Flatpak, which a separate root never reaches.
fp_off() {
	unset SLACK_UPDATE_FLATPAK FAKE_FLATPAK_DIR
}

# fp_program KEY EXT CONTENT - write a file of the programmed fake Flatpak.
fp_program() {
	printf '%s' "$3" >"${FAKE_FLATPAK_DIR}/$1.$2"
}

# fp_pending - program one pending ref that the update changes.
fp_pending() {
	fp_program remote-ls.system stdout "${REF}"$'\n'
	fp_program list.system.1 stdout "${REF}${TAB}c1"$'\n'
	fp_program list.system.2 stdout "${REF}${TAB}c2"$'\n'
	fp_program update.system stdout $'Updating org.a.App\n'
}

# fp_calls - the arguments of every call of the fake Flatpak, one per line.
fp_calls() {
	[ -f "${FAKE_FLATPAK_DIR}/calls.log" ] || return 0
	cut -f1 "${FAKE_FLATPAK_DIR}/calls.log"
}

# fp_updates - the number of calls of "flatpak update".
fp_updates() {
	fp_calls | grep -c '^update ' || true
}

# fp_result - the result of the step and the state of the run, on one line.
fp_result() {
	printf '%s %s' "$(state_get result_flatpak_system)" "$(state_get state)"
}

# --- no flatpak: the program is missing ---
new_run
export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
run_with $'y\n'
assert_equal "no flatpak: skipped, completed" "skipped completed" "$(fp_result)"
assert_equal "no flatpak: exit 0" 0 "${STATUS}"
assert_contains "no flatpak: the reason is recorded" "not installed" "$(state_get reason_flatpak_system)"
assert_equal "no flatpak: the output says nothing about Flatpak" "" \
	"$(printf '%s\n%s\n' "${OUT}" "${ERR}" | grep -i flatpak)"
assert_equal "no flatpak: the skip is in run-state" skipped "$(state_get result_flatpak_system)"
assert_equal "no flatpak: no journal line" 0 "$(grep -c "${TAB}flatpak-system${TAB}" "$(run_dirs)/journal")"

# --- no flatpak, a run that fails before the step ---
new_run
export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
program upgrade-all status 7
run_with $'y\n'
assert_equal "no flatpak, failed run: exit 2" 2 "${STATUS}"
assert_equal "no flatpak, failed run: the output says nothing about Flatpak" "" \
	"$(printf '%s\n%s\n' "${OUT}" "${ERR}" | grep -i flatpak)"

# --- the real path under a separate root is never run ---
new_run
fp_off
run_with $'y\n'
assert_equal "real path, separate root: skipped, completed" "skipped completed" "$(fp_result)"
assert_equal "real path, separate root: exit 0" 0 "${STATUS}"

# --- nothing pending ---
new_run
fp_on
run_with $'y\n'
assert_equal "nothing pending: nothing, completed" "nothing completed" "$(fp_result)"
assert_equal "nothing pending: exit 0" 0 "${STATUS}"
assert_equal "nothing pending: no update call" 0 "$(fp_updates)"
assert_equal "nothing pending: the journal line says nothing" nothing \
	"$(awk -F '\t' '$2 == "flatpak-system" { print $6 }' "$(run_dirs)/journal")"

# --- updated ---
new_run
fp_on
fp_pending
run_with $'y\n'
assert_equal "updated: done, completed" "done completed" "$(fp_result)"
assert_equal "updated: exit 0" 0 "${STATUS}"
assert_contains "updated: the reason names 1 ref" "1 ref" "$(state_get reason_flatpak_system)"
assert_contains "updated: the terminal showed the update" "Updating org.a.App" "${OUT}"
assert_equal "updated: one update call" 1 "$(fp_updates)"
assert_equal "updated: the command is update --system" "update --system" \
	"$(fp_calls | grep '^update ')"
for flag in -y --assumeyes --noninteractive --cached; do
	assert_equal "updated: ${flag} is never passed" 0 "$(fp_calls | grep -c -e " ${flag}\$" -e " ${flag} " || true)"
done
assert_equal "updated: every call ran under LC_ALL=C" 0 \
	"$(grep -vc "${TAB}LC_ALL=C\$" "${FAKE_FLATPAK_DIR}/calls.log" || true)"
assert_equal "updated: run-state does not keep the step" "" "$(state_get step)"
dir=$(run_dirs)
assert_equal "updated: the journal has one flatpak-system line" 1 \
	"$(grep -c "${TAB}flatpak-system${TAB}" "${dir}/journal")"
assert_equal "updated: that line has seven fields" 7 \
	"$(grep "${TAB}flatpak-system${TAB}" "${dir}/journal" | awk -F '\t' '{ print NF }')"
assert_equal "updated: the journal line has the command, exit code, result and count" \
	"flatpak update --system${TAB}0${TAB}done${TAB}1" \
	"$(grep "${TAB}flatpak-system${TAB}" "${dir}/journal" | cut -f3,4,6,7)"
assert_equal "updated: flatpak-system is the last journal line" flatpak-system \
	"$(tail -n 1 "${dir}/journal" | cut -f2)"
assert_contains "updated: flatpak-system.log is in the run directory" "Updating org.a.App" \
	"$(cat "${dir}/flatpak-system.log")"
assert_equal "updated: the summary lists the step" 1 \
	"$(printf '%s\n' "${OUT}" | grep -cE '^  flatpak-system +done')"

# --- flatpak update holds none of the descriptors 6 to 9 ---
new_run
fp_on
fp_pending
fp_program update.system run "for fd in 6 7 8 9; do [ -e /proc/\$PPID/fd/\${fd} ] && echo open-\${fd} >>'${FIXTURE}/fds'; done; true"
# The root phase takes 7 itself; the other three are open from its start.
: >"${FIXTURE}/held"
exec 6<"${FIXTURE}/held" 8<"${FIXTURE}/held" 9<"${FIXTURE}/held"
run_with $'y\n'
exec 6<&- 8<&- 9<&-
assert_equal "descriptors 6 to 9 are closed in flatpak update" "" "$(cat "${FIXTURE}/fds" 2>/dev/null)"
assert_equal "descriptors: the run still completed" "done completed" "$(fp_result)"

# --- answered no, and end of input ---
new_run
fp_on
fp_pending
fp_program update.system stdout "${PROMPT}"$'\n'
fp_program update.system status 1
fp_program list.system.2 stdout "${REF}${TAB}c1"$'\n'
run_with $'y\nn\n'
assert_equal "answered no: declined, completed" "declined completed" "$(fp_result)"
assert_equal "answered no: exit 0" 0 "${STATUS}"
assert_contains "answered no: the prompt was on the terminal" "Proceed with these changes" "${OUT}"

new_run
fp_on
fp_pending
fp_program update.system stdout "${PROMPT}"$'\n'
fp_program update.system status 1
fp_program list.system.2 stdout "${REF}${TAB}c1"$'\n'
run_with $'y\n'
assert_equal "end of input: declined, completed" "declined completed" "$(fp_result)"
assert_equal "end of input: exit 0" 0 "${STATUS}"

# --- no change ---
new_run
fp_on
fp_pending
fp_program list.system.2 stdout "${REF}${TAB}c1"$'\n'
run_with $'y\n'
assert_equal "no change: unchanged, completed" "unchanged completed" "$(fp_result)"
assert_equal "no change: exit 0" 0 "${STATUS}"
assert_contains "no change: the reason names the pending ref" "${REF}" "$(state_get reason_flatpak_system)"

# --- update failed ---
new_run
fp_on
fp_pending
fp_program update.system stdout $'error: Failed to install org.a.App: no space\n'
fp_program update.system status 1
fp_program list.system.2 stdout "${REF}${TAB}c1"$'\n'
run_with $'y\n'
assert_equal "update failed: failed, completed-with-warnings" "failed completed-with-warnings" "$(fp_result)"
assert_equal "update failed: exit 1" 1 "${STATUS}"
assert_contains "update failed: the reason has the exit code" "code 1" "$(state_get reason_flatpak_system)"
assert_contains "update failed: the warning is in the reason of the run" \
	"the Flatpak system update failed:" "$(state_get reason)"
assert_equal "update failed: run-state does not keep the step" "" "$(state_get step)"
assert_equal "update failed: the result of upgrade-all stays" declined "$(state_get result_upgrade_all)"
assert_equal "update failed: the kernel result stays" none "$(state_get result_kernel)"
assert_contains "update failed: the summary says so" "The run completed with warnings" "${OUT}"

# some refs changed before the failure: still failed
new_run
fp_on
fp_pending
fp_program update.system status 1
run_with $'y\n'
assert_equal "failed after a change: failed" "failed completed-with-warnings" "$(fp_result)"

# --- the program is broken ---
new_run
fp_on
fp_pending
fp_program update.system status 127
fp_program list.system.2 stdout "${REF}${TAB}c1"$'\n'
run_with $'y\n'
assert_equal "broken program: failed, completed-with-warnings" "failed completed-with-warnings" "$(fp_result)"
assert_equal "broken program: exit 1" 1 "${STATUS}"

# --- the query failed ---
new_run
fp_on
fp_pending
fp_program remote-ls.system status 1
run_with $'y\n'
assert_equal "query failed: failed, completed-with-warnings" "failed completed-with-warnings" "$(fp_result)"
assert_equal "query failed: no update call" 0 "$(fp_updates)"
assert_equal "query failed: exit 1" 1 "${STATUS}"

# --- the list before failed: update does not run ---
new_run
fp_on
fp_pending
fp_program list.system.1 status 1
fp_program list.system.1 stdout ""
run_with $'y\n'
assert_equal "list failed: failed, completed-with-warnings" "failed completed-with-warnings" "$(fp_result)"
assert_equal "list failed: no update call" 0 "$(fp_updates)"
assert_equal "list failed: exit 1" 1 "${STATUS}"

# --- the list after failed: never judged as done ---
new_run
fp_on
fp_pending
fp_program list.system.2 status 1
fp_program list.system.2 stdout ""
run_with $'y\n'
assert_equal "list after failed: failed, completed-with-warnings" "failed completed-with-warnings" "$(fp_result)"
assert_equal "list after failed: update ran once" 1 "$(fp_updates)"
assert_equal "list after failed: exit 1" 1 "${STATUS}"

# --- the step is skipped after a stop ---
new_run
fp_on
fp_pending
program upgrade-all status 7
run_with $'y\n'
assert_equal "upgrade-all failed: flatpak-system skipped, run failed" "skipped failed" "$(fp_result)"
assert_equal "upgrade-all failed: no Flatpak call" "" "$(fp_calls)"
assert_equal "upgrade-all failed: the summary has the skipped row" 1 \
	"$(printf '%s\n' "${OUT}" | grep -cE '^  flatpak-system +skipped')"
assert_equal "upgrade-all failed: the end is that of a run without Flatpak" \
	"upgrade-all failed 2" "$(state_get step) $(state_get state) ${STATUS}"

new_run
fp_on
fp_pending
run_with $'n\n'
assert_equal "cancelled after the ChangeLog: flatpak-system skipped, run cancelled" \
	"skipped cancelled" "$(fp_result)"
assert_equal "cancelled after the ChangeLog: no Flatpak call" "" "$(fp_calls)"
assert_equal "cancelled after the ChangeLog: exit 2" 2 "${STATUS}"

new_run
fp_on
fp_pending
program upgrade-all run "$(kernel_script 7.4.0 0)"
run_with $'y\n'
assert_equal "kernel failed: flatpak-system skipped, run failed" "skipped failed" "$(fp_result)"
assert_equal "kernel failed: no Flatpak call" "" "$(fp_calls)"
assert_equal "kernel failed: the end is the kernel's" "kernel failed 2" \
	"$(state_get step) $(state_get state) ${STATUS}"

# --- a signal during flatpak update ---
new_run
fp_on
fp_pending
fp_program update.system sleep 10
run_background $'y\n'
for i in $(seq 1 100); do
	[ -f "${FAKE_FLATPAK_DIR}/calls.log" ] && fp_calls | grep -q '^update ' && break
	sleep 0.1
done
sleep 0.3
assert_equal "during the step run-state records it" "in-progress flatpak-system" \
	"$(state_get state) $(state_get step)"
kill -INT -- "-${BG}"
wait "${BG}"
STATUS=$?
assert_equal "SIGINT in flatpak update: cancelled, completed with warnings" \
	"cancelled completed-with-warnings" "$(fp_result)"
assert_equal "SIGINT in flatpak update: the run did not stop at a step" "" "$(state_get step)"
assert_equal "SIGINT in flatpak update: exit 1" 1 "${STATUS}"
assert_contains "SIGINT in flatpak update: the warning is in the reason of the run" \
	"the Flatpak system update was cancelled" "$(state_get reason)"
assert_equal "SIGINT in flatpak update: the release is recorded" "current current" \
	"$(state_get last_release_installed) $(state_get last_release_mirror)"
assert_equal "SIGINT in flatpak update: the results of slackpkg stay" "done declined" \
	"$(state_get result_update) $(state_get result_upgrade_all)"

# sig_at KEY N - run with the calls of the fake Flatpak key KEY slowed down, send SIGINT
# to the root phase alone once the Nth call began (the call itself ends
# normally, as a program that ignores the signal), and set STATUS.
sig_at() {
	local key=$1 n=$2 i
	fp_program "${key}" sleep 2
	run_background $'y\n'
	for i in $(seq 1 100); do
		[ "$(fp_calls | grep -c "^${key%%.*} ")" -ge "${n}" ] && break
		sleep 0.1
	done
	sleep 0.3
	kill -INT "${BG}"
	wait "${BG}"
	STATUS=$?
}

# sig_check LABEL - the step is cancelled, the completed slackpkg run ends with
# a warning and its release recorded, and the journal says so.
sig_check() {
	assert_equal "$1: cancelled, completed with warnings" \
		"cancelled completed-with-warnings" "$(fp_result)"
	assert_equal "$1: the run did not stop at a step" "" "$(state_get step)"
	assert_equal "$1: exit 1" 1 "${STATUS}"
	assert_contains "$1: the warning" "the Flatpak system update was cancelled" \
		"$(state_get reason)"
	assert_equal "$1: the release is recorded" current "$(state_get last_release_installed)"
	assert_equal "$1: the journal says cancelled" cancelled \
		"$(awk -F '\t' '$2 == "flatpak-system" { print $6 }' "$(run_dirs)/journal")"
}

# --- a signal in the query, the lists ---
new_run
fp_on
fp_pending
fp_program remote-ls.system status 1
sig_at remote-ls.system 1
sig_check "SIGINT in a failing query"
assert_equal "SIGINT in a failing query: no update call" 0 "$(fp_updates)"

new_run
fp_on
sig_at remote-ls.system 1
sig_check "SIGINT in a query that finds nothing"

new_run
fp_on
fp_pending
fp_program list.system.1 status 1
sig_at list.system 1
sig_check "SIGINT in a failing first list"
assert_equal "SIGINT in a failing first list: no update call" 0 "$(fp_updates)"

new_run
fp_on
fp_pending
sig_at list.system 2
sig_check "SIGINT in the second list"

# --- a signal just before the step ---
# update-grub, the last program before the step, leaves the mark of a signal.
new_run
fp_on
fp_pending
program upgrade-all run "$(kernel_script 7.4.0 1)
printf 'linux /vmlinuz-7.3.4 root=/dev/sda2\\n' >'${R}/boot/grub/grub.cfg'"
export FAKE_UPDATE_GRUB_RUN="printf 'linux /vmlinuz-7.4.0 root=/dev/sda2\\n' >'${R}/boot/grub/grub.cfg'
touch -d '2026-01-02 00:00:00' '${R}/boot/grub/grub.cfg'
: >\"\$(ls -d '${LOGS}'/run-*)/signal\""
run_with $'y\ny\n'
unset FAKE_UPDATE_GRUB_RUN
sig_check "a signal just before the step"
assert_equal "a signal just before the step: the kernel result stays" fixed \
	"$(state_get result_kernel)"
assert_contains "a signal just before the step: the reason says when" \
	"before the step began" "$(state_get reason_flatpak_system)"
assert_equal "a signal just before the step: no Flatpak call" "" "$(fp_calls)"

# --- a second run clears the previous result ---
new_run
fp_on
fp_pending
run_with $'y\n'
assert_equal "first run: done" done "$(state_get result_flatpak_system)"
next_run
fp_off
run_with $'y\n'
assert_equal "second run without flatpak: skipped, not the old done" skipped \
	"$(state_get result_flatpak_system)"
assert_equal "second run: the old reason is gone" 0 "$(grep -c 'ref(s) changed' "${STATE}")"

finish
