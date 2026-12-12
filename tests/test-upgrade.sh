#!/bin/bash
#
# Tests of the front end of the slackpkg cycle, "slack-update upgrade" and
# "slack-update attach": the refusals before the password, the tmux session,
# the root phase started with su or sudo, the breakage check before and after,
# the check at the end and the summary. tmux, su and sudo are fakes; the root
# phase is the real one built by make.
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
# shellcheck source=tests/elilo-fixture.sh
. "${tests_dir}/elilo-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

holder=""
# The root phase gets --graphical and --tmux-socket from these: the tests below
# count its arguments.
unset TMUX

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

# ldd_key PATH - the file name prefix of the fake ldd for an installed file.
ldd_key() {
	local key="${R}$1"
	printf '%s\n' "${FAKE_LDD_DIR}/${key//\//_}"
}

# ldd_missing PATH LIBRARY - the fake ldd reports LIBRARY not found for PATH.
ldd_missing() {
	printf '\t%s => not found\n' "$2" >"$(ldd_key "$1").out"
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

# logged FILE - the content of a fake's log, or nothing when it was not called.
logged() {
	[ -f "$1" ] || return 0
	cat "$1"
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

# count TEXT HAYSTACK - how many lines of HAYSTACK contain TEXT.
count() {
	printf '%s\n' "$2" | grep -c -F -e "$1"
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

# hold_lock / release_lock - hold the run lock from a background process.
hold_lock() {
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

# wait_for_call SUB - wait up to ten seconds until slackpkg was called
# with SUB.
wait_for_call() {
	local _
	for _ in $(seq 1 100); do
		if [ -f "${FAKE_SLACKPKG_DIR}/calls.log" ] &&
			cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -qx "$1"; then
			sleep 0.2
			return 0
		fi
		sleep 0.1
	done
	return 1
}

# --- a full run ---
new_upgrade
export TMUX=/tmp/tmux-1000/default,1,0
run_with "${ANSWERS_OK}" upgrade
unset TMUX
assert_equal "a full run exits 0" 0 "${STATUS}"
assert_equal "su is called once with root -c and the root phase" \
	"root -c ${SLACK_UPDATE_ROOT_PHASE_BUILT} run --python-use=3.12:" "$(logged "${FAKE_SU_LOG}")"
assert_equal "sudo is not called" "" "$(logged "${FAKE_SUDO_LOG}")"
assert_equal "the run starts one tmux session running this program" 1 \
	"$(count "-L slack-update -f /dev/null new-session -s slack-update ${SLACK_UPDATE} upgrade --in-session" \
		"$(logged "${FAKE_TMUX_LOG}")")"
assert_equal "TMUX is removed for every tmux call" 0 "$(count TMUX= "$(logged "${FAKE_TMUX_LOG}")")"
assert_equal "the root phase ran every step" \
	"update check-updates install-new upgrade-all clean-system check-updates" "$(calls)"
assert_equal "run-state says completed" completed "$(state_get state)"
for step in update install-new upgrade-all clean-system kernel; do
	assert_equal "the summary names ${step}" 1 "$(summary | grep -c -E "^  ${step} +[a-z]")"
done
assert_contains "the summary gives the result" "The run completed." "$(summary)"
assert_contains "the summary names the journal" "Journal: $(state_get journal)" "$(summary)"
assert_contains "the summary says there is no new breakage" "No new breakage" "$(summary)"
assert_contains "the summary gives the next action" "Next:" "$(summary)"
assert_equal "the session ends with Press Enter" 1 "$(count "Press Enter to close." "${OUT}")"
assert_equal "the session recorded its exit code" "format=1
exit=0
summary=1" "$(cat "${USER_STATE}/upgrade-exit")"
assert_equal "the breakage check before is kept" yes \
	"$([ -f "${USER_STATE}/upgrade-broken-before" ] && echo yes || echo no)"
assert_equal "nothing is asked before the session" 0 "$(count "Continue anyway?" "${OUT}")"

# --- the check at the end ---
new_upgrade
slackpkg_answer 2 100 "" "Slackpkg: Updated packages are available since last check."
run_with "${ANSWERS_OK}" upgrade
assert_equal "a run whose end check finds updates still exits 0" 0 "${STATUS}"
assert_equal "the front end runs one check after the root phase" 2 \
	"$(cat "${FAKE_SLACKPKG_DIR}/check-updates.count")"
run_cycle status
assert_equal "status shows the check made at the end" "1 State: updates available" \
	"${STATUS} $(printf '%s\n' "${OUT}" | head -n 1)"

# --- su or sudo, and the options ---
new_upgrade
run_with "${ANSWERS_OK}" upgrade --sudo
assert_equal "--sudo: sudo is called with the root phase" \
	"-- ${SLACK_UPDATE_ROOT_PHASE_BUILT} run --python-use=3.12:" "$(logged "${FAKE_SUDO_LOG}")"
assert_equal "--sudo: su is not called" "" "$(logged "${FAKE_SU_LOG}")"
assert_equal "--sudo: exit 0" 0 "${STATUS}"
assert_contains "--sudo reaches the session" "upgrade --in-session --sudo" "$(logged "${FAKE_TMUX_LOG}")"

new_upgrade
run_with "${ANSWERS_OK}" upgrade --no-clean-system
assert_equal "--no-clean-system reaches the root phase" \
	"root -c ${SLACK_UPDATE_ROOT_PHASE_BUILT} run --no-clean-system --python-use=3.12:" "$(logged "${FAKE_SU_LOG}")"
assert_equal "--no-clean-system: clean-system skipped" skipped "$(state_get result_clean_system)"
assert_contains "--no-clean-system: the summary gives the reason" "--no-clean-system was given" "$(summary)"

new_upgrade
run_with "${ANSWERS_OK}" upgrade --sudo --no-clean-system
assert_equal "both options reach sudo" \
	"-- ${SLACK_UPDATE_ROOT_PHASE_BUILT} run --no-clean-system --python-use=3.12:" "$(logged "${FAKE_SUDO_LOG}")"

# --- a warning confirmed before the session ---
new_upgrade
export FAKE_UNAME_R=7.2.0
run_with $'y\n'"${ANSWERS_OK}" upgrade
assert_contains "a pending reboot is a warning" "a reboot is pending" "${ERR}"
assert_equal "the warning is passed by code to the root phase" \
	"root -c ${SLACK_UPDATE_ROOT_PHASE_BUILT} run --accepted=reboot-pending --python-use=3.12:" "$(logged "${FAKE_SU_LOG}")"
assert_equal "the warning is asked once" 1 "$(count "Continue anyway?" "${OUT}")"
assert_equal "a confirmed warning: the run completes" "0 completed" "${STATUS} $(state_get state)"

new_upgrade
export FAKE_UNAME_R=7.2.0
run_with $'n\n' upgrade
assert_equal "a warning answered no: exit 3" 3 "${STATUS}"
assert_equal "a warning answered no: su not called" "" "$(logged "${FAKE_SU_LOG}")"
assert_equal "a warning answered no: no tmux session" 0 "$(count new-session "$(logged "${FAKE_TMUX_LOG}")")"

# --- refusals before the password ---
new_upgrade
export SLACK_UPDATE_EUID=0
run_with "${ANSWERS_OK}" upgrade
assert_equal "run as root: exit 3" 3 "${STATUS}"
assert_contains "run as root: the reason" "normal user" "${ERR}"
assert_equal "run as root: su not called" "" "$(logged "${FAKE_SU_LOG}")"
assert_equal "run as root: no tmux call" "" "$(logged "${FAKE_TMUX_LOG}")"

new_upgrade
export SLACK_UPDATE_EUID=0
hold_lock
run_with "${ANSWERS_OK}" upgrade
release_lock
assert_equal "run as root is refused before the lock is looked at" 0 "$(count "in progress" "${ERR}")"
unset SLACK_UPDATE_EUID

new_upgrade
printf 'https://a.example/slackware64-current/\nhttps://b.example/slackware64-current/\n' \
	>"${R}/etc/slackpkg/mirrors"
run_with "${ANSWERS_OK}" upgrade
assert_equal "two mirrors: exit 3" 3 "${STATUS}"
assert_contains "two mirrors: the reason is printed" "slack-update: 2 usable mirror lines" "${ERR}"
assert_equal "two mirrors: su not called" "" "$(logged "${FAKE_SU_LOG}")"
assert_equal "two mirrors: no tmux session" 0 "$(count new-session "$(logged "${FAKE_TMUX_LOG}")")"

# The gate, one refusal at a time, before the password (exit criterion 2).
# gate_refused NAME REASON - upgrade in the fixture as changed by the caller
# is refused with exit 3, names REASON, calls no su and starts no session.
gate_refused() {
	run_with "${ANSWERS_OK}" upgrade
	assert_equal "gate, $1: exit 3" 3 "${STATUS}"
	assert_contains "gate, $1: the reason is printed" "$2" "${ERR}"
	assert_equal "gate, $1: su not called" "" "$(logged "${FAKE_SU_LOG}")"
	assert_equal "gate, $1: no tmux session" 0 "$(count new-session "$(logged "${FAKE_TMUX_LOG}")")"
}

new_upgrade
printf 'VERSION_ID=16.0\n' >"${R}/etc/os-release"
gate_refused "an unknown release" "installed release is unknown"

new_upgrade
printf 'https://mirrors.slackware.com/slackware/slackware64-15.0/\n' >"${R}/etc/slackpkg/mirrors"
gate_refused "a mirror of another release" "mirror release is 15.0"

new_upgrade
: >"${R}/etc/lilo.conf"
gate_refused "a lilo configuration" "bootloader is several"

new_upgrade
: >"${R}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh"
gate_refused "a slackpkg+ file" "slackpkg variant is slackpkg+"
# What slackpkg+ means for upgrade, after the blocks.
assert_equal "slackpkg+: the whole refusal" \
	"slack-update: slackpkg variant is slackpkg+; only plain is supported
slack-update: slackpkg+ is installed, and upgrade does not run on a system that has it; its SBo, Flatpak and csb steps do not run there either
slack-update: check, status, watch, broken and the tray still run here without root; check, status and broken were measured with slackpkg+ 1.8.4
slack-update: the run was not started" "${ERR}"

new_upgrade
: >"${R}/usr/libexec/slackpkg/functions.d/other.sh"
gate_refused "another plug-in" "slackpkg variant is unknown:other.sh"
assert_equal "another plug-in: nothing about slackpkg+" 0 "$(count "slackpkg+" "${ERR}")"

new_upgrade
hold_lock
run_with "${ANSWERS_OK}" upgrade
release_lock
assert_equal "a held run lock: exit 3" 3 "${STATUS}"
assert_contains "a held run lock: the reason" "another run of slack-update is in progress" "${ERR}"
assert_equal "a held run lock: su not called" "" "$(logged "${FAKE_SU_LOG}")"
assert_equal "a held run lock: no new session" 0 "$(count new-session "$(logged "${FAKE_TMUX_LOG}")")"

new_upgrade
export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/no-such-root-phase"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a missing root phase: exit 3" 3 "${STATUS}"
assert_contains "a missing root phase: the reason" "no-such-root-phase" "${ERR}"
assert_equal "a missing root phase: no tmux call" "" "$(logged "${FAKE_TMUX_LOG}")"

# su runs the root phase as root: a root phase that others could change is
# refused before the password. Test mode skips the owner test only.
new_upgrade
mkdir -p "${FIXTURE}/gw"
cp -p "${SLACK_UPDATE_ROOT_PHASE_BUILT}" "${FIXTURE}/gw/slack-update-root"
chmod 0775 "${FIXTURE}/gw"
export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/gw/slack-update-root"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a group-writable directory of the root phase: exit 3" 3 "${STATUS}"
assert_contains "a group-writable directory of the root phase: the reason" \
	"${FIXTURE}/gw can be written by group or others" "${ERR}"
assert_equal "a group-writable directory of the root phase: su not called" "" "$(logged "${FAKE_SU_LOG}")"
assert_equal "a group-writable directory of the root phase: no tmux call" "" "$(logged "${FAKE_TMUX_LOG}")"

new_upgrade
mkdir -p "${FIXTURE}/ok"
cp -p "${SLACK_UPDATE_ROOT_PHASE_BUILT}" "${FIXTURE}/ok/slack-update-root"
chmod 0757 "${FIXTURE}/ok/slack-update-root"
export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/ok/slack-update-root"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a world-writable root phase: exit 3" 3 "${STATUS}"
assert_contains "a world-writable root phase: the reason" \
	"${FIXTURE}/ok/slack-update-root can be written by group or others" "${ERR}"

new_upgrade
mkdir -p "${FIXTURE}/gw" "${FIXTURE}/ok"
cp -p "${SLACK_UPDATE_ROOT_PHASE_BUILT}" "${FIXTURE}/gw/slack-update-root"
chmod 0777 "${FIXTURE}/gw"
ln -s "${FIXTURE}/gw/slack-update-root" "${FIXTURE}/ok/slack-update-root"
export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/ok/slack-update-root"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a link to a root phase in a writable directory: exit 3" 3 "${STATUS}"
assert_contains "a link to a root phase in a writable directory: the reason names the target" \
	"${FIXTURE}/gw can be written by group or others" "${ERR}"
assert_equal "a link to a root phase in a writable directory: su not called" "" "$(logged "${FAKE_SU_LOG}")"

# Outside test mode the SLACK_UPDATE_* variables of the fixture are still
# set: the front end must refuse before it runs the real tmux or su.
new_upgrade
unset SLACK_UPDATE_TEST_MODE
OUT=$(timeout 20 "${SLACK_UPDATE}" upgrade </dev/null 2>"${FIXTURE}/stderr")
STATUS=$?
ERR=$(cat "${FIXTURE}/stderr")
export SLACK_UPDATE_TEST_MODE=1
assert_equal "SLACK_UPDATE_ variables outside test mode: exit 3" 3 "${STATUS}"
assert_contains "SLACK_UPDATE_ variables outside test mode: the reason" "SLACK_UPDATE_" "${ERR}"

# --- the program path given to tmux ---
new_upgrade
cp -p "${SLACK_UPDATE}" "${FIXTURE}/bin/slack-update"
printf '%s' "${ANSWERS_OK}" >"${FIXTURE}/answers"
OUT=$(cd "${FIXTURE}/bin" && bash ./slack-update upgrade <"${FIXTURE}/answers" 2>"${FIXTURE}/stderr")
STATUS=$?
assert_equal "run by a relative path: exit 0" 0 "${STATUS}"
assert_contains "run by a relative path: tmux gets the absolute path" \
	"new-session -s slack-update ${FIXTURE}/bin/./slack-update upgrade --in-session" \
	"$(logged "${FAKE_TMUX_LOG}")"

new_upgrade
cp "${SLACK_UPDATE}" "${FIXTURE}/bin/slack-update"
chmod 644 "${FIXTURE}/bin/slack-update"
OUT=$(bash "${FIXTURE}/bin/slack-update" upgrade </dev/null 2>"${FIXTURE}/stderr")
STATUS=$?
ERR=$(cat "${FIXTURE}/stderr")
assert_equal "a program that is not executable: exit 3" 3 "${STATUS}"
assert_contains "a program that is not executable: the reason" "${FIXTURE}/bin/slack-update" "${ERR}"
assert_equal "a program that is not executable: no tmux call" "" "$(logged "${FAKE_TMUX_LOG}")"

# --- declined after the ChangeLog, and the guard in the summary ---
# Declined at "Continue with the upgrade?" with no new ChangeLog entries: the
# reason does not speak of new entries, and the hint about slackpkg's dialog,
# which was not cancelled, is not given.
new_upgrade
run_with $'n\n\n' upgrade
assert_equal "declined after the ChangeLog: cancelled" cancelled "$(state_get state)"
assert_equal "declined with no new ChangeLog entries: the reason says so" \
	"the upgrade was not confirmed (no new ChangeLog entries)" "$(state_get reason)"
assert_equal "declined after the ChangeLog: no hint about slackpkg's dialog" 0 \
	"$(summary | grep -c -F 'nothing selected')"

# The guard skips clean-system: the next actions say what to do with the
# packages it named.
new_upgrade
pkg_add foo-1.0-x86_64-1_sut
program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nfoo-1.0-x86_64-1_sut\n\nTotal package(s): 1\n\nDo you wish to remove selected packages (Y/n)? n\n'
program clean-system.1 status 0
# Yes to the warning that no blacklist line covers the tag, then the usual.
run_with $'y\n'"${ANSWERS_OK}" upgrade
assert_contains "guard skip: the tag is a warning first" "Continue anyway?" "${OUT}"
assert_equal "guard skip: clean-system skipped" skipped "$(state_get result_clean_system)"
assert_contains "guard skip: the next actions name the blacklist" \
	"add its line to ${R}/etc/slackpkg/blacklist" "$(summary | sed -n '/^Next:$/,$p')"
assert_contains "guard skip: the next actions name removepkg" \
	"remove it with removepkg" "$(summary | sed -n '/^Next:$/,$p')"

# --- the wording of the summary ---
# The front end gives each result in the words of the root phase, and the
# section of the breakage check after the upgrade says what it found.

# after_section - the section of the breakage check after the upgrade.
after_section() {
	printf '%s\n' "${OUT}" | sed -n '/^==> Breakage check after the upgrade$/,/^==> Update check$/p'
}

new_upgrade
run_with "${ANSWERS_OK}" upgrade
assert_equal "a result is given in the words of the root phase" 1 \
	"$(summary | grep -c -E '^  clean-system +nothing \(')"
assert_contains "the breakage check after: no new breakage is said" \
	"No new breakage found." "$(after_section)"

new_upgrade
program upgrade-all run "printf '\\tlibbar.so.2 => not found\\n' >'$(ldd_key /usr/bin/foo).out'"
run_with "${ANSWERS_OK}" upgrade
assert_contains "the breakage check after: new breakage is said" \
	"New breakage found; it is listed in the summary." "$(after_section)"

# --- a root phase that stops without recording its end ---
# The root phase is killed while slackpkg waits at a prompt: slackpkg lives
# on in the same terminal, with its lock. The front end must say so and wait
# for it to end before it goes on, so that the window is not closed under it.
new_upgrade
{
	printf '#!/bin/bash\n'
	printf "printf 'format=1\\\\nstate=in-progress\\\\nstep=update\\\\nstarted=%%s\\\\njournal=%%s\\\\n' \"\$(date +%%s)\" %q >%q\n" \
		"${R}/var/log/slack-update/run-killed/journal" "${RUN_STATE}"
	printf 'sleep 4 </dev/null >/dev/null 2>&1 &\n'
	printf 'printf "%%s\\n" "$!" >%q\n' "${FIXTURE}/slackpkg.pid"
	printf ': >%q"$!"\n' "${FIXTURE}/lock/slackpkg."
	printf 'exit 137\n'
} >"${FIXTURE}/killed-root-phase"
chmod 755 "${FIXTURE}/killed-root-phase"
export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/killed-root-phase"
run_with "${ANSWERS_OK}" upgrade
export SLACK_UPDATE_ROOT_PHASE="${SLACK_UPDATE_ROOT_PHASE_BUILT}"
assert_equal "killed root phase: exit 2" 2 "${STATUS}"
assert_contains "killed root phase: slackpkg still running is said" \
	"slackpkg is still running in this window" "${ERR}"
assert_equal "killed root phase: the front end waited for slackpkg to end" no \
	"$(kill -0 "$(cat "${FIXTURE}/slackpkg.pid")" 2>/dev/null && echo yes || echo no)"
assert_contains "killed root phase: the run did not finish" "The run did not finish" "$(summary)"
assert_equal "killed root phase: the step it stopped at is interrupted" 1 \
	"$(summary | grep -c -E '^  update +interrupted$')"
assert_equal "killed root phase: the later steps are not run" 1 \
	"$(summary | grep -c -E '^  upgrade-all +not run$')"

# --- the breakage check before and after ---
new_upgrade
ldd_missing /usr/bin/foo libold.so.1
run_with "${ANSWERS_OK}" upgrade
assert_contains "a finding before the run is shown" "/usr/bin/foo needs libold.so.1" "${OUT}"
assert_equal "a finding present before and after: exit 0" 0 "${STATUS}"
assert_contains "a finding present before and after is not new" "No new breakage" "$(summary)"

new_upgrade
program upgrade-all run "printf '\\tlibbar.so.2 => not found\\n' >'$(ldd_key /usr/bin/foo).out'"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a new missing library: exit 1" 1 "${STATUS}"
assert_contains "a new missing library is listed" "/usr/bin/foo needs libbar.so.2" "$(summary)"
assert_contains "a new missing library is a warning of the run" "completed with warnings" "$(summary)"
assert_equal "run-state keeps the result of the root phase" completed "$(state_get state)"

new_upgrade
program upgrade-all run "printf 'libbundled.so.1 => not found\\n' >'$(ldd_key /usr/bin/foo).out'
: >'${R}/usr/bin/libbundled.so.1'
printf 'PACKAGE NAME:  x\\nFILE LIST:\\nusr/bin/foo\\nusr/bin/libbundled.so.1\\n' >'${PKGS}/foo-1.0-x86_64-1_SBo'"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a new bundled library is not new breakage: exit 0" 0 "${STATUS}"

new_upgrade
export SLACK_UPDATE_PYTHON="${FIXTURE}/bin/no-python"
run_with $'n\n' upgrade
assert_equal "breakage check before fails, answered no: exit 3" 3 "${STATUS}"
assert_contains "breakage check before fails: the user is told" "cannot be compared" "${OUT}${ERR}"
assert_equal "breakage check before fails, answered no: su not called" "" "$(logged "${FAKE_SU_LOG}")"
assert_equal "breakage check before fails, answered no: the code is recorded" "format=1
exit=3" "$(cat "${USER_STATE}/upgrade-exit")"

new_upgrade
export SLACK_UPDATE_PYTHON="${FIXTURE}/bin/no-python"
run_with $'y\n'"${ANSWERS_OK}" upgrade
assert_equal "breakage check fails, answered yes: su is called" 1 "$(logged "${FAKE_SU_LOG}" | wc -l)"
assert_equal "breakage check fails, answered yes: completed, exit 1" "1 completed" \
	"${STATUS} $(state_get state)"

# --- the summary ---
new_upgrade
program install-new status 1
program install-new stdout $'DIALOG ERROR\n'
run_with "${ANSWERS_OK}" upgrade
assert_equal "Cancel in install-new: exit 2" 2 "${STATUS}"
assert_contains "Cancel: the summary names the step" "cancelled at step install-new" "$(summary)"
assert_contains "Cancel: the summary says how to skip one step" "nothing selected" "$(summary)"
assert_equal "Cancel: the later steps are not run" 1 "$(summary | grep -c -E '^  upgrade-all +not run$')"

new_upgrade
program upgrade-all status 7
run_with "${ANSWERS_OK}" upgrade
assert_equal "a failed step: exit 2" 2 "${STATUS}"
assert_contains "a failed step: the summary names it" "failed at step upgrade-all" "$(summary)"
assert_contains "a failed step: the reason" "slackpkg exited with code 7" "$(summary)"
assert_contains "a failed step: the breakage check after still ran" "No new breakage" "$(summary)"

new_upgrade
program upgrade-all run "$(kernel_script 7.4.0 0)"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a kernel without initrd: exit 2" 2 "${STATUS}"
assert_contains "a failed kernel check: do not restart" "Do not restart the machine" "$(summary)"
assert_contains "a failed kernel check: what is missing" "initrd-7.4.0.img does not exist" "$(summary)"
assert_contains "a failed kernel check: update-grub" "update-grub" "$(summary)"
assert_contains "a failed kernel check: geninitrd for the initrd" "geninitrd" "$(summary)"
assert_contains "a failed kernel check: what is next" \
	"  - fix the kernel and bootloader as shown above before you restart the machine" "$(summary)"

new_upgrade
program upgrade-all run "$(kernel_script 7.4.0 1)
touch -d '2025-01-01 00:00:00' '${R}/boot/grub/grub.cfg'"
run_with $'y\nn\n\n' upgrade
assert_equal "update-grub declined: exit 2" 2 "${STATUS}"
assert_contains "update-grub declined: do not restart" "Do not restart the machine" "$(summary)"
assert_contains "update-grub declined: the point" "is not newer than" "$(summary)"
assert_equal "update-grub declined: no geninitrd for a present initrd" 0 "$(count geninitrd "$(summary)")"

new_upgrade
program upgrade-all run "$(kernel_script 7.4.0 1)
printf '[0-9]+_SBo\\n' >'${R}/etc/slackpkg/blacklist'
: >'${R}/etc/slackpkg/mirrors.new'"
run_with "${ANSWERS_OK}" upgrade
assert_equal "warnings of the root phase: exit 1" 1 "${STATUS}"
assert_contains "a restart is needed" "restart" "$(summary)"
assert_contains "the lost blacklist lines are listed" "[0-9]+_csb" "$(summary)"
assert_contains "every lost blacklist line is listed" "[0-9]+_wsr" "$(summary)"
assert_contains "the .new files are counted" "1 .new file" "$(summary)"

# The root phase never started a run: su failed, say on a wrong password.
new_upgrade
printf '#!/bin/bash\necho "su: Authentication failure" >&2\nexit 1\n' >"${FIXTURE}/bin/su"
chmod 755 "${FIXTURE}/bin/su"
export SLACK_UPDATE_SU="${FIXTURE}/bin/su"
printf 'format=1\nstate=completed\nstarted=1\nended=2\n' >"${RUN_STATE}"
run_with "${ANSWERS_OK}" upgrade
assert_equal "su fails: exit 3" 3 "${STATUS}"
assert_contains "su fails: no run was started" "no run was started" "${OUT}${ERR}"
assert_equal "su fails: no summary of an old run" "" "$(summary)"
assert_equal "su fails: no check at the end" "" "$(calls)"

# --- the session after tmux returns ---
new_upgrade
program upgrade-all status 7
program upgrade-all run "printf '0\\n' >'${FAKE_TMUX_HAS_SESSION}'"
run_with "${ANSWERS_OK}" upgrade
assert_equal "the session lives on after tmux returns: exit 4" 4 "${STATUS}"
assert_contains "the session lives on: the attach hint" "slack-update attach" "${OUT}"

new_upgrade
printf '0\n' >"${FAKE_TMUX_HAS_SESSION}"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a session that exists already: attached and detached, exit 4" 4 "${STATUS}"
assert_contains "a session that exists already: the user is told" "already" "${OUT}"
assert_equal "a session that exists already: attach is called" 1 \
	"$(count "-L slack-update attach -t slack-update" "$(logged "${FAKE_TMUX_LOG}")")"
assert_equal "a session that exists already: no new session" 0 \
	"$(count new-session "$(logged "${FAKE_TMUX_LOG}")")"
assert_equal "a session that exists already: su not called" "" "$(logged "${FAKE_SU_LOG}")"

# The session ends while attached: the exit code is the one it recorded.
new_upgrade
printf '0\n' >"${FAKE_TMUX_HAS_SESSION}"
mkdir -p "${USER_STATE}"
printf 'format=1\nexit=1\n' >"${USER_STATE}/upgrade-exit"
printf '#!/bin/bash\n[ "$3" != attach ] || echo 1 >"%s"\nexec "%s" "$@"\n' \
	"${FAKE_TMUX_HAS_SESSION}" "${tests_dir}/fake-tmux.sh" >"${FIXTURE}/bin/tmux"
chmod 755 "${FIXTURE}/bin/tmux"
export SLACK_UPDATE_TMUX="${FIXTURE}/bin/tmux"
run_with "" upgrade
assert_equal "an existing session that ends while attached: its exit code" 1 "${STATUS}"

new_upgrade
printf '#!/bin/bash\nexit 1\n' >"${FIXTURE}/bin/tmux"
chmod 755 "${FIXTURE}/bin/tmux"
export SLACK_UPDATE_TMUX="${FIXTURE}/bin/tmux"
mkdir -p "${USER_STATE}"
printf 'format=1\nexit=0\n' >"${USER_STATE}/upgrade-exit"
# A process of an earlier run that still holds its upgrade.lock: with no
# session, the lock is stale and must not keep the tray on "in progress".
: >"${USER_STATE}/upgrade.lock"
(
	exec 8>>"${USER_STATE}/upgrade.lock"
	/usr/bin/flock -x 8
	exec sleep 30
) &
stale_holder=$!
sleep 0.3
run_with "" upgrade
kill "${stale_holder}" 2>/dev/null
wait "${stale_holder}" 2>/dev/null
assert_equal "tmux fails: a result of an earlier run is not used, exit 2" 2 "${STATUS}"
assert_equal "tmux fails: a stale upgrade.lock is removed" no \
	"$(if [ -e "${USER_STATE}/upgrade.lock" ]; then echo yes; else echo no; fi)"

# --- the saved summary, and what is printed after the session ---

# What a failed or declined check says last: to check again before the restart.
AGAIN_ROOT="When you are done, and before you restart the machine, run slack-update upgrade again, as yourself and not as root (with --sudo when you use sudo): it checks the kernel again."
AGAIN_USER="When you are done, and before you restart the machine, run slack-update upgrade again, as yourself and not as root: it checks the kernel again."

# saved_is NAME - the saved summary is what the summary printed, all of it.
saved_is() {
	SAVED="${USER_STATE}/upgrade-summary.txt"
	assert_equal "$1: the saved summary is what was printed" \
		"$(printf '%s\n' "${OUT}" | sed -n '/^==> Summary of the run$/,/^This summary is saved in /p')" \
		"$(sed 1d "${SAVED}" 2>&1)"
	assert_equal "$1: its last line" "This summary is saved in ${SAVED}" "$(tail -n 1 "${SAVED}" 2>&1)"
	assert_equal "$1: its mode" 600 "$(stat -c %a "${SAVED}" 2>&1)"
	assert_equal "$1: nothing else is left" 0 "$(find "${USER_STATE}" -name 'upgrade-summary.txt.*' | grep -c '')"
}

# after_session - what is printed after the session has closed.
after_session() {
	printf '%s\n' "${OUT##*Press Enter to close.}"
}
new_upgrade
run_with "${ANSWERS_OK}" upgrade
assert_equal "saved: exit 0" 0 "${STATUS}"
saved_is "saved"
assert_equal "saved: the line after the session" "The summary of the run is in ${SAVED}" "$(after_session)"
# The next run replaces it; its file is a new one.
before=$(cat "${SAVED}")
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
chmod 644 "${SAVED}"
program upgrade-all status 7
run_with "${ANSWERS_OK}" upgrade
assert_equal "saved, the next run: exit 2" 2 "${STATUS}"
saved_is "saved, the next run"
assert_equal "saved, the next run: another text" no "$([ "${before}" = "$(cat "${SAVED}")" ] && echo yes || echo no)"
# A run that is not started has no summary, and shows none of an earlier run.
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
printf '#!/bin/bash\nexit 1\n' >"${FIXTURE}/bin/su"
chmod 755 "${FIXTURE}/bin/su"
sed -i -e '/^result_kernel=/d' -e '$a result_kernel=failed' "${RUN_STATE}"
: >"$(dirname "$(state_get journal)")/kernel-by-hand.txt"
SLACK_UPDATE_SU="${FIXTURE}/bin/su" run_with "${ANSWERS_OK}" upgrade
assert_equal "refused: exit 3" 3 "${STATUS}"
assert_equal "refused: nothing of an earlier run" "" "$(after_session)"

# A GRUB failure: the texts are as before, and the file has the commands in the
# order in which they work.
new_upgrade
program upgrade-all run "$(kernel_script 7.4.0 0)
rmdir '${R}/lib/modules/7.4.0'"
run_with "${ANSWERS_OK}" upgrade
FILE="$(dirname "$(state_get journal)")/kernel-by-hand.txt"
assert_contains "GRUB, failed: the commands" "To fix it by hand, as root:
  update-grub   writes grub.cfg again for the installed kernels
  geninitrd     makes the missing initrd
  upgradepkg --reinstall with the kernel package brings back its modules
${AGAIN_USER}
These commands are also in ${FILE}

" "$(summary)"
assert_contains "GRUB, failed: the root phase" \
	"and make the initrd again with geninitrd when it is missing.
slack-update: ${AGAIN_ROOT}
slack-update: These commands are also in ${FILE}" "${ERR}"
assert_equal "GRUB, failed: the file" "geninitrd
update-grub" "$(grep -v '^# ' "${FILE}")"
assert_contains "GRUB, failed: the modules" \
	"# upgradepkg --reinstall with the kernel package brings back its modules" "$(cat "${FILE}")"
assert_equal "GRUB, failed: the mode of the file" 644 "$(stat -c %a "${FILE}")"
saved_is "GRUB, failed"
assert_equal "GRUB, failed: the lines after the session" \
	"Do not restart the machine yet: the kernel and bootloader check failed. What to do is in ${FILE}
${AGAIN_USER}
The summary of the run is in ${SAVED}" "$(after_session)"
# Check again before the restart: the command is that of the run.
AGAIN="When you are done, and before you restart the machine, run slack-update upgrade"
assert_contains "GRUB, failed: check again, in the summary" "
${AGAIN} again, as yourself and not as root: it checks the kernel again.
These commands are also in ${FILE}" "$(summary)"
assert_contains "GRUB, failed: check again, after the session" "
${AGAIN} again, as yourself and not as root: it checks the kernel again." "$(after_session)"
assert_contains "GRUB, failed: check again, in the root phase" \
	"slack-update: ${AGAIN} again, as yourself and not as root (with --sudo when you use sudo): it checks the kernel again." "${ERR}"
assert_equal "GRUB, failed: check again, at the end of the file" \
	"# ${AGAIN} again, as yourself and not as root (with --sudo when you use sudo): it checks the kernel again." "$(tail -n 1 "${FILE}")"
assert_equal "GRUB, failed: slack-update is never a command of the file" 0 "$(grep -v '^#' "${FILE}" | grep -c -i 'slack-update upgrade')"
new_upgrade
program upgrade-all run "$(kernel_script 7.4.0 0)
rmdir '${R}/lib/modules/7.4.0'"
run_with "${ANSWERS_OK}" upgrade --sudo
assert_equal "GRUB, failed, sudo: the result" failed "$(state_get result_kernel)"
assert_contains "GRUB, failed, sudo: check again, in the summary" \
	"
${AGAIN} --sudo again, as yourself and not as root: it checks the kernel again." "$(summary)"
assert_contains "GRUB, failed, sudo: check again, after the session" \
	"${AGAIN} --sudo again, as yourself and not as root: it checks the kernel again." "$(after_session)"
assert_equal "GRUB, failed, sudo: the record" "format=1 exit=2 summary=1 kernel=failed sudo=1" \
	"$(grep -v '^byhand=' "${USER_STATE}/upgrade-exit" | tr '\n' ' ' | sed 's/ $//')"
new_upgrade
program upgrade-all run "$(kernel_script 7.4.0 1)
touch -d '2025-01-01 00:00:00' '${R}/boot/grub/grub.cfg'"
run_with $'y\nn\n\n' upgrade
FILE="$(dirname "$(state_get journal)")/kernel-by-hand.txt"
assert_equal "GRUB, declined: the file" "update-grub" "$(grep -v '^# ' "${FILE}")"
assert_contains "GRUB, declined: the line after the session" "Do not restart the machine yet" "$(after_session)"

# The saving alone, many times, with the functions of the program and a summary of
# the test. SAVE_CALLS calls; SAVE_KILL is the target of the signals ($$ or 0, the
# whole group), or empty; a tee in SAVE_PATH comes first.
cat >"${FIXTURE_BASE_TMP}/save.$$" <<'END'
#!/bin/bash
. "$1"
dir=$2
upgrade_summary() {
	printf 'one %s\n' "${call}"
	# Another process that the shell knows after tee. What it prints is not used, as
	# a signal to the group can end it.
	: < <(printf 'x\n')
	printf 'two\nthree\n'
}
trap ':' INT
if [ -n "${SAVE_KILL}" ]; then
	(
		trap '' INT
		while kill -0 "$$" && kill -INT -- "${SAVE_KILL/main/$$}"; do
			sleep "0.00$((RANDOM % 9))"
		done 2>/dev/null
	) &
	killer=$!
fi
good=0 refused=0 wrong=0
[ -z "${SAVE_PATH:-}" ] || PATH=${SAVE_PATH}:${PATH}
for ((call = 0; call < SAVE_CALLS; call++)); do
	UPGRADE_SAVED=""
	upgrade_summary_save "${dir}" >>"${dir}.out"
	if [ "${UPGRADE_SAVED}" = 1 ]; then
		text=""
		while IFS= read -r line; do
			text+="${line}|"
		done <"${dir}/upgrade-summary.txt"
		case "${text}" in
		"one ${call}|two|three|This summary is saved in ${dir}/upgrade-summary.txt|") good=$((good + 1)) ;;
		*) wrong=$((wrong + 1)) ;;
		esac
	elif [ ! -e "${dir}/upgrade-summary.txt" ]; then
		refused=$((refused + 1))
	else
		wrong=$((wrong + 1))
	fi
done
trap '' INT
[ -z "${SAVE_KILL}" ] || { kill -KILL "${killer}"; wait "${killer}"; } 2>/dev/null
printf '%s good, %s refused, %s wrong, %s left\n' "${good}" "${refused}" "${wrong}" \
	"$(find "${dir}" -name 'upgrade-summary.txt.*' | grep -c '')" >"${dir}.result"
END
sed '$d' "${SLACK_UPDATE}" >"${FIXTURE_BASE_TMP}/functions.$$"

# save_calls NAME CALLS KILL EXPECTED [TEE] - the result of the calls, with a tee
# that is the script TEE.
save_calls() {
	new_upgrade
	mkdir -p "${FIXTURE}/save" "${FIXTURE}/tee"
	if [ -n "${5:-}" ]; then
		printf '#!/bin/bash\n%s\n' "$5" >"${FIXTURE}/tee/tee"
		chmod 755 "${FIXTURE}/tee/tee"
	fi
	set -m
	LC_ALL=C SAVE_CALLS=$2 SAVE_KILL=$3 SAVE_PATH="${FIXTURE}/tee" bash "${FIXTURE_BASE_TMP}/save.$$" \
		"${FIXTURE_BASE_TMP}/functions.$$" "${FIXTURE}/save" 2>"${FIXTURE}/save.err" &
	wait "$!"
	set +m
	assert_equal "saving, $1" "$4" "$(cat "${FIXTURE}/save.result" 2>&1)"
	assert_equal "saving, $1: no word of bash" 0 "$(grep -c -e 'not a child' -e 'line [0-9]*:' "${FIXTURE}/save.err")"
}
save_calls "no signal" 20 "" "20 good, 0 refused, 0 wrong, 0 left"
save_calls "Ctrl+C all the time" 300 main "300 good, 0 refused, 0 wrong, 0 left"
save_calls "Ctrl+C all the time, for the whole group" 100 0 "100 good, 0 refused, 0 wrong, 0 left"
for target in "" main 0; do
	save_calls "a tee that fails, signals for '${target}'" 10 "${target}" "0 good, 10 refused, 0 wrong, 0 left" \
		'/usr/bin/tee "$@"; exit 1'
	save_calls "a tee that is killed, signals for '${target}'" 10 "${target}" "0 good, 10 refused, 0 wrong, 0 left" \
		'/usr/bin/tee "$@"; kill -KILL $$'
	save_calls "a slow tee, signals for '${target}'" 3 "${target}" "3 good, 0 refused, 0 wrong, 0 left" \
		'/usr/bin/tee "$@"; for i in 1 2 3 4 5 6; do sleep 0.1; done; exit 0'
done
# The recorder is killed with its tee: no status.
save_calls "a recorder that is killed" 5 "" "0 good, 5 refused, 0 wrong, 0 left" \
	'/usr/bin/tee "$@"; kill -KILL "${PPID}" $$'
rm -f "${FIXTURE_BASE_TMP}/save.$$" "${FIXTURE_BASE_TMP}/functions.$$"

# A summary that cannot be saved.
new_upgrade
mkdir -p "${USER_STATE}/upgrade-summary.txt/x"
run_with "${ANSWERS_OK}" upgrade
assert_equal "not saved: exit 0" 0 "${STATUS}"
assert_contains "not saved: the summary is printed" "Journal: " "$(summary)"
assert_contains "not saved: a warning" "warning: the summary could not be saved in ${USER_STATE}/upgrade-summary.txt" "${ERR}"
assert_equal "not saved: no path of it" 0 "$(count "summary.txt" "${OUT}")"
assert_equal "not saved: nothing is left" 0 "$(find "${USER_STATE}" -name 'upgrade-summary.txt.*' | grep -c '')"
# The kernel line comes all the same.
new_upgrade
mkdir -p "${USER_STATE}/upgrade-summary.txt/x"
program upgrade-all run "$(kernel_script 7.4.0 0)"
run_with "${ANSWERS_OK}" upgrade
assert_equal "not saved, and a failed kernel check: exit 2" 2 "${STATUS}"
assert_equal "not saved, and a failed kernel check: the line after the session" \
	"Do not restart the machine yet: the kernel and bootloader check failed. What to do is in $(dirname "$(state_get journal)")/kernel-by-hand.txt
${AGAIN_USER}" "$(after_session)"
# The root phase was killed before it had a run directory of its own.
new_upgrade
printf '#!/bin/bash\nprintf "format=1\\nstate=in-progress\\nstep=prepare\\nstarted=5\\nresult_kernel=failed\\nreason_kernel=x\\n" >%q\n' \
	"${RUN_STATE}" >"${FIXTURE}/bin/su"
chmod 755 "${FIXTURE}/bin/su"
SLACK_UPDATE_SU="${FIXTURE}/bin/su" run_with "${ANSWERS_OK}" upgrade
assert_equal "killed at prepare: no file of commands" \
	"Do not restart the machine yet: the kernel and bootloader check failed.
${AGAIN_USER}
The summary of the run is in ${USER_STATE}/upgrade-summary.txt" "$(after_session)"

# recorded NAME EXPECTED LINE... - what is printed for a record of a session that
# ended while attached.
recorded() {
	local name=$1 expected=$2
	shift 2
	new_upgrade
	printf '0\n' >"${FAKE_TMUX_HAS_SESSION}"
	mkdir -p "${USER_STATE}"
	printf '%s\n' "$@" >"${USER_STATE}/upgrade-exit"
	: >"${USER_STATE}/upgrade-summary.txt"
	: >"${FIXTURE}/hand"
	sed -i "s|@F@|${FIXTURE}|" "${USER_STATE}/upgrade-exit"
	printf '#!/bin/bash\n[ "$3" != attach ] || echo 1 >"%s"\nexec "%s" "$@"\n' \
		"${FAKE_TMUX_HAS_SESSION}" "${tests_dir}/fake-tmux.sh" >"${FIXTURE}/bin/tmux"
	chmod 755 "${FIXTURE}/bin/tmux"
	SLACK_UPDATE_TMUX="${FIXTURE}/bin/tmux" run_with "" upgrade
	OUT=${OUT//"${FIXTURE}"/@F@}
	assert_equal "recorded, ${name}" "${expected}" "${STATUS}${OUT#*attaching to it.}"
}
NOT_YET="Do not restart the machine yet: the kernel and bootloader check failed."
# What follows the line of a failure, and of a failure with a file.
AND=$'\n'"${AGAIN_USER}"
IN="The summary of the run is in @F@/state/slack-update/upgrade-summary.txt"
recorded "no more keys" 1 format=1 exit=1
recorded "a summary" $'1\n'"${IN}" format=1 exit=1 summary=1
recorded "a failure" $'2\n'"${NOT_YET} What to do is in @F@/hand${AND}"$'\n'"${IN}" \
	format=1 exit=2 summary=1 kernel=failed byhand=@F@/hand
recorded "a failure, a file that is gone" $'2\n'"${NOT_YET}${AND}" format=1 exit=2 kernel=failed byhand=@F@/gone
recorded "a path that is not absolute" $'2\n'"${NOT_YET}${AND}" format=1 exit=2 kernel=failed byhand=hand
recorded "a control character" $'2\n'"${NOT_YET}${AND}" format=1 exit=2 kernel=failed $'byhand=@F@/\033[2Jhand'
recorded "a failure, with sudo" $'2\n'"${NOT_YET}${AND/upgrade again/upgrade --sudo again}" \
	format=1 exit=2 kernel=failed sudo=1
recorded "sudo of another value" 2 format=1 exit=2 kernel=failed sudo=yes
recorded "an edit of elilo.conf" $'2\n'"${NOT_YET}"$'\n'"When you are done, and before you restart the machine, run slack-update upgrade again, as yourself and not as root. If it says ok, the copy and the edit are right, and only the restart is left. If it says failed or unchecked, the copy or the edit is missing: check both, as the summary says." \
	format=1 exit=2 kernel=failed edit=1
recorded "edit of another value" 2 format=1 exit=2 kernel=failed edit=2
recorded "unchecked, the files found" $'1\n'"Restart the machine from the default entry of ELILO: its files are those of an installed kernel. What slack-update found is in @F@/hand" \
	format=1 exit=1 kernel=unchecked found=1 byhand=@F@/hand
recorded "unchecked, the files found, no file" $'1\n'"Restart the machine from the default entry of ELILO: its files are those of an installed kernel." \
	format=1 exit=1 kernel=unchecked found=1
recorded "found of another value" 2 format=1 exit=1 kernel=unchecked found=2
recorded "found after failed" 2 format=1 exit=2 kernel=failed found=1
recorded "another result" 2 format=1 exit=2 kernel=good
recorded "an unknown key" 2 format=1 exit=0 other=1
recorded "a key twice" 2 format=1 exit=0 summary=1 summary=1
recorded "no exit" 2 format=1 summary=1

# --- attach ---
new_upgrade
mkdir -p "${USER_STATE}"
: >"${USER_STATE}/upgrade.lock"
run_cycle attach
assert_equal "attach with no session: exit 3" 3 "${STATUS}"
assert_equal "attach with no session: a stale upgrade.lock is removed" no \
	"$(if [ -e "${USER_STATE}/upgrade.lock" ]; then echo yes; else echo no; fi)"
assert_contains "attach with no session: the message" "No run is in progress." "${OUT}${ERR}"
assert_equal "attach with no session: no attach call" 0 "$(count " attach" "$(logged "${FAKE_TMUX_LOG}")")"

new_upgrade
printf '0\n' >"${FAKE_TMUX_HAS_SESSION}"
export TMUX=/tmp/tmux-1000/default,1,0
run_cycle attach
unset TMUX
assert_equal "attach to a session: exit 0" 0 "${STATUS}"
assert_contains "attach to a session: tmux attach" "-L slack-update attach -t slack-update" \
	"$(logged "${FAKE_TMUX_LOG}")"
assert_equal "attach: TMUX is removed" 0 "$(count TMUX= "$(logged "${FAKE_TMUX_LOG}")")"

# --- the command line ---
for args in "upgrade extra" "upgrade --bogus" "upgrade --sudo --sudo" "upgrade --accepted=space-warn" \
	"attach extra"; do
	new_upgrade
	# shellcheck disable=SC2086
	run_with "${ANSWERS_OK}" ${args}
	assert_equal "${args} is a usage error" 64 "${STATUS}"
	assert_equal "${args}: no tmux call" "" "$(logged "${FAKE_TMUX_LOG}")"
done
run_cycle --help
assert_contains "the usage names upgrade" "upgrade [--sudo] [--no-clean-system]" "${OUT}"
assert_contains "the usage names attach" "attach" "${OUT}"

# --- Ctrl+C during a step ---
# The background job gets a process group of its own (job control on), so
# SIGINT is not ignored and reaches the whole group, as from a terminal.
new_upgrade
program upgrade-all sleep 10
printf '%s' "${ANSWERS_OK}" >"${FIXTURE}/answers"
set -m
"${SLACK_UPDATE}" upgrade <"${FIXTURE}/answers" >"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" &
BG=$!
set +m
if wait_for_call upgrade-all; then
	kill -INT -- "-${BG}"
else
	fail "upgrade-all was called" "no call within ten seconds"
fi
wait "${BG}"
STATUS=$?
OUT=$(cat "${FIXTURE}/bg.out")
assert_equal "Ctrl+C in a step: the run is cancelled, exit 2" "2 cancelled" "${STATUS} $(state_get state)"
assert_contains "Ctrl+C in a step: the front end still gives the summary" "cancelled at step upgrade-all" \
	"$(summary)"
assert_equal "Ctrl+C in a step: the front end still runs the check" 2 \
	"$(cat "${FAKE_SLACKPKG_DIR}/check-updates.count")"

# --- Ctrl+C after the root phase ---
# The fake ldd of the breakage check after the run sends SIGINT to the whole
# process group, as a Ctrl+C typed in the session would: the breakage check
# stops, but the front end still gives the summary and records its code.
new_upgrade
program upgrade-all run "printf 'kill -INT 0\\n' >'$(ldd_key /usr/bin/foo).run'"
printf '%s' "${ANSWERS_OK}" >"${FIXTURE}/answers"
set -m
"${SLACK_UPDATE}" upgrade <"${FIXTURE}/answers" >"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" &
BG=$!
set +m
wait "${BG}"
STATUS=$?
OUT=$(cat "${FIXTURE}/bg.out")
assert_equal "Ctrl+C in the breakage check after: the hook ran" yes \
	"$([ -f "$(ldd_key /usr/bin/foo).run" ] && echo yes || echo no)"
assert_contains "Ctrl+C in the breakage check after: the summary is given" "Journal: " "$(summary)"
assert_contains "Ctrl+C in the breakage check after: it did not finish" \
	"breakage check after the upgrade did not finish" "$(summary)"
# D42 (fact 214): a check that did not finish found nothing to rebuild.
assert_contains "Ctrl+C in the breakage check after: the warning says it did not finish" \
	"The run completed with warnings: the breakage check did not finish." "$(summary)"
assert_contains "Ctrl+C in the breakage check after: Next says to run broken" \
	"run slack-update broken: the breakage check after the upgrade did not finish, so which packages the upgrade broke is not known yet" \
	"$(summary)"
assert_equal "Ctrl+C in the breakage check after: no problems are claimed" 0 \
	"$(count 'found problems' "$(summary)")"
assert_equal "Ctrl+C in the breakage check after: no rebuild is asked" 0 \
	"$(count 'rebuild' "$(summary)")"
assert_equal "Ctrl+C in the breakage check after: the code is recorded" "format=1
exit=1
summary=1" "$(cat "${USER_STATE}/upgrade-exit" 2>/dev/null)"
assert_equal "Ctrl+C in the breakage check after: exit 1" 1 "${STATUS}"
assert_equal "Ctrl+C in the breakage check after: the check still runs" 2 \
	"$(cat "${FAKE_SLACKPKG_DIR}/check-updates.count")"
# The same in a cancelled run (D42): the summary says the run was cancelled and that
# the check did not finish, and claims no problems.
new_upgrade
program install-new status 1
program install-new stdout $'DIALOG ERROR\n'
program install-new run "printf 'kill -INT 0\\n' >'$(ldd_key /usr/bin/foo).run'"
printf '%s' "${ANSWERS_OK}" >"${FIXTURE}/answers"
set -m
"${SLACK_UPDATE}" upgrade <"${FIXTURE}/answers" >"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" &
BG=$!
set +m
wait "${BG}"
STATUS=$?
OUT=$(cat "${FIXTURE}/bg.out")
assert_equal "cancelled, and Ctrl+C in the breakage check after: the hook ran" yes \
	"$([ -f "$(ldd_key /usr/bin/foo).run" ] && echo yes || echo no)"
assert_equal "cancelled, and Ctrl+C in the breakage check after: exit 2" "2 cancelled" \
	"${STATUS} $(state_get state)"
assert_contains "cancelled, and Ctrl+C in the breakage check after: the step is named" \
	"cancelled at step install-new" "$(summary)"
assert_contains "cancelled, and Ctrl+C in the breakage check after: it did not finish" \
	"breakage check after the upgrade did not finish" "$(summary)"
assert_contains "cancelled, and Ctrl+C in the breakage check after: Next says to run broken" \
	"run slack-update broken: the breakage check after the upgrade did not finish, so which packages the upgrade broke is not known yet" \
	"$(summary)"
assert_equal "cancelled, and Ctrl+C in the breakage check after: no problems are claimed" 0 \
	"$(count 'found problems' "$(summary)")"
assert_equal "cancelled, and Ctrl+C in the breakage check after: no rebuild is asked" 0 \
	"$(count 'rebuild' "$(summary)")"
assert_equal "cancelled, and Ctrl+C in the breakage check after: the code is recorded" "format=1
exit=2
summary=1" "$(cat "${USER_STATE}/upgrade-exit" 2>/dev/null)"

# --- replacing the programs during a run ---
# Copies of both built programs run; while a step sleeps, each copy is
# overwritten in place (same inode) with lines that each create a marker
# file. A program that read any of the new bytes would leave the marker.
new_upgrade
cp -p "${SLACK_UPDATE}" "${FIXTURE}/bin/slack-update"
cp -p "${SLACK_UPDATE_ROOT_PHASE_BUILT}" "${FIXTURE}/bin/slack-update-root"
export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/bin/slack-update-root"
program upgrade-all sleep 2
yes ": >>${FIXTURE}/garbage-ran" | head -n 20000 >"${FIXTURE}/garbage"
inode=$(stat -c %i "${FIXTURE}/bin/slack-update-root")
printf '%s' "${ANSWERS_OK}" >"${FIXTURE}/answers"
"${FIXTURE}/bin/slack-update" upgrade <"${FIXTURE}/answers" >"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" &
BG=$!
if wait_for_call upgrade-all; then
	cp "${FIXTURE}/garbage" "${FIXTURE}/bin/slack-update-root"
	cp "${FIXTURE}/garbage" "${FIXTURE}/bin/slack-update"
else
	fail "upgrade-all was called" "no call within ten seconds"
fi
wait "${BG}"
STATUS=$?
OUT=$(cat "${FIXTURE}/bg.out")
assert_equal "the root phase was replaced in place" "${inode} yes" \
	"$(stat -c %i "${FIXTURE}/bin/slack-update-root") $(cmp -s "${FIXTURE}/garbage" "${FIXTURE}/bin/slack-update-root" && echo yes)"
assert_equal "replaced during the run: the run ends normally, exit 0" "0 completed" \
	"${STATUS} $(state_get state)"
assert_contains "replaced during the run: the summary is complete" "Journal: " "$(summary)"
assert_equal "replaced during the run: no new byte was run" no \
	"$([ -e "${FIXTURE}/garbage-ran" ] && echo yes || echo no)"

# --- ELILO ---

# new_elilo - new_upgrade on a machine that boots ELILO, where upgrade-all brings
# the kernel 7.3.7, as upgradepkg and geninitrd do.
new_elilo() {
	new_upgrade
	ESP_DIR="${R}/boot/efi/EFI/Slackware"
	printf 'kernel 7.3.4\n' >"${R}/boot/vmlinuz-7.3.4"
	printf 'initrd 7.3.4\n' >"${R}/boot/initrd-7.3.4.img"
	elilo_fixture_machine
	esp_file EFI/Slackware/vmlinuz 'kernel 7.3.4'
	esp_file EFI/Slackware/initrd.gz 'initrd 7.3.4'
	program upgrade-all run "cd '${R}' || exit 1
rm -r lib/modules/7.3.4 boot/vmlinuz-7.3.4 boot/initrd-7.3.4.img
rm '${PKGS}/kernel-generic-7.3.4-x86_64-1'
mkdir lib/modules/7.3.7
echo kernel 7.3.7 >boot/vmlinuz-7.3.7
echo initrd 7.3.7 >boot/initrd-7.3.7.img
printf 'FILE LIST:\\nboot/vmlinuz-7.3.7\\nlib/modules/7.3.7/\\n' >'${PKGS}/kernel-generic-7.3.7-x86_64-1'
"
}

# elilo_result - the exit code, the result of the run and that of the check.
elilo_result() {
	printf '%s %s %s\n' "${STATUS}" "$(state_get state)" "$(state_get result_kernel)"
}

# on_esp - the kernel and the initrd of the EFI partition.
on_esp() {
	cat "${ESP_DIR}/vmlinuz" "${ESP_DIR}/initrd.gz" | tr '\n' ' '
}

new_elilo
elilo_conf_before=$(cat "${ESP_DIR}/elilo.conf")
run_with $'y\ny\n\n' upgrade
assert_equal "ELILO, a kernel change and a yes" "1 completed-with-warnings fixed" "$(elilo_result)"
assert_equal "ELILO, yes: the files of the new kernel" "kernel 7.3.7 initrd 7.3.7 " "$(on_esp)"
assert_equal "ELILO, yes: nothing else is in the directory" "elilo.conf elilo.efi initrd.gz vmlinuz" \
	"$(cd "${ESP_DIR}" && printf '%s ' * | sed 's/ $//')"
assert_equal "ELILO, yes: elilo.conf is as it was" "${elilo_conf_before}" "$(cat "${ESP_DIR}/elilo.conf")"
assert_equal "ELILO, yes: run-state" \
	"elilo-efi kernel-generic /EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz" \
	"$(state_get bootloader) $(state_get elilo_package) $(state_get elilo_files)"
assert_equal "ELILO, yes: the question is asked once" 1 \
	"$(count "Copy these files to the EFI partition now? [y/N]" "${ERR}")"
assert_contains "ELILO, yes: the result in the summary" \
	"The run completed with warnings: a restart is needed for the new kernel." "$(summary)"
assert_contains "ELILO, yes: the line of the kernel" \
	"kernel        fixed (files copied to the EFI partition; ELILO boots the installed kernel 7.3.7, with its modules and initrd)" \
	"$(summary)"
assert_contains "ELILO, yes: a restart" "restart the machine to use the new kernel" "$(summary)"
assert_equal "ELILO, yes: update-grub is not run" "" "$(logged "${FAKE_UPDATE_GRUB_LOG}")"
# The run after the restart. The fake slackpkg begins anew.
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
program upgrade-all run ""
export FAKE_UNAME_R=7.3.7
run_with "${ANSWERS_OK}" upgrade
assert_equal "ELILO, the run after the restart" "0 completed none" "$(elilo_result)"
assert_equal "ELILO, the run after the restart: nothing is asked" 0 "$(count "Copy these files" "${ERR}")"
assert_equal "ELILO, the run after the restart: what is followed" kernel-generic "$(state_get elilo_package)"

new_elilo
run_with $'y\nn\n\n' upgrade
assert_equal "ELILO, a kernel change and a no" "2 failed declined" "$(elilo_result)"
assert_equal "ELILO, no: nothing is copied" "kernel 7.3.4 initrd 7.3.4 " "$(on_esp)"
assert_contains "ELILO, no: do not restart" "Do not restart the machine" "$(summary)"
assert_contains "ELILO, no: the command" "  cp ${R}/boot/vmlinuz-7.3.7 ${ESP_DIR}/vmlinuz" "$(summary)"
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
program upgrade-all run ""
run_with $'y\ny\ny\n\n' upgrade
assert_equal "ELILO, the run after a no: copied with a yes" "1 completed-with-warnings fixed" "$(elilo_result)"
assert_equal "ELILO, the run after a no: the files" "kernel 7.3.7 initrd 7.3.7 " "$(on_esp)"

# No kernel change, and an image that follows none.
new_elilo
program upgrade-all run ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "ELILO, no kernel change" "0 completed none" "$(elilo_result)"
new_elilo
sed -i 's/^\( *append="\).*$/\1ro"/' "${ESP_DIR}/elilo.conf"
run_with "${ANSWERS_OK}" upgrade
assert_equal "ELILO, a kernel change and an image that follows none" \
	"1 completed-with-warnings unchecked" "$(elilo_result)"
assert_equal "ELILO, none followed: nothing is copied" "kernel 7.3.4 initrd 7.3.4 " "$(on_esp)"

# A kernel upgraded outside of a run, and then a run with nothing else to do.
new_elilo
outside_script=$(cat "${FAKE_SLACKPKG_DIR}/upgrade-all.run")
program upgrade-all run ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "ELILO, outside: the run before" "0 completed none" "$(elilo_result)"
(eval "${outside_script}")
NOTE="Note: do not restart the machine yet: ELILO does not boot the installed kernel of the package kernel-generic"
assert_equal "ELILO, outside: no note in the run before" 0 "$(count "${NOTE}" "${OUT}")"
# The note is read before the question, whose no starts no run.
rm -f "${FAKE_SU_LOG}"
printf 'n\n' >"${FIXTURE}/answers"
OUT=$("${SLACK_UPDATE}" upgrade <"${FIXTURE}/answers" 2>&1)
assert_equal "ELILO, outside: a no to the pending reboot" "3 " "$? $(logged "${FAKE_SU_LOG}")"
assert_equal "ELILO, outside: the note and then the question" "note reboot question" \
	"$(sed -n -e "s/^${NOTE}.*/note/p" -e 's/.*a reboot is pending.*/reboot/p' -e 's/^Continue anyway?.*/question/p' <<<"${OUT}" | paste -sd ' ')"
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
run_with $'y\ny\nn\n\n' upgrade
assert_equal "ELILO, outside: the next run asks, and a no" "2 failed declined" "$(elilo_result)"
assert_equal "ELILO, outside: the note in both phases" 2 "$(count "${NOTE}" "${OUT}")"
assert_contains "ELILO, outside, a no: do not restart" "Do not restart the machine" "$(summary)"
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
run_with $'y\ny\ny\n\n' upgrade
assert_equal "ELILO, outside: the run after it, and a yes" "1 completed-with-warnings fixed" "$(elilo_result)"
assert_equal "ELILO, outside: the files" "kernel 7.3.7 initrd 7.3.7 " "$(on_esp)"
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
run_with $'y\ny\n\n' upgrade
assert_equal "ELILO, outside: the run after fixed" "0 completed none" "$(elilo_result)"
assert_equal "ELILO, outside: no note after fixed" 0 "$(count "Note: do not restart" "${OUT}")"
assert_contains "ELILO, outside: the pending reboot is still asked about" "a reboot is pending" "${ERR}"

# The same with GRUB: no note.
new_upgrade
export FAKE_UNAME_R=7.3.1
run_with $'y\ny\n\n' upgrade
assert_contains "GRUB, a pending reboot" "a reboot is pending" "${ERR}"
assert_equal "GRUB, a pending reboot: no word of ELILO" 0 "$(printf '%s\n' "${OUT}${ERR}" | grep -c -e ELILO -e 'Note: do not')"
export FAKE_UNAME_R=7.3.4

# The same when the kernel check is owed: a note before the question, in both
# phases, until the check was good.
NOTE="Note: do not restart the machine before this run has checked the kernel and the boot loader again: update-grub was declined in the previous run"
new_upgrade
program upgrade-all run "$(kernel_script 7.4.0 1)
touch -d '2025-01-01 00:00:00' '${R}/boot/grub/grub.cfg'"
run_with $'y\nn\n\n' upgrade
assert_equal "GRUB, owed: the run before, a no" "2 failed declined" "$(elilo_result)"
assert_equal "GRUB, owed: no note in it" 0 "$(count "Note: do not" "${OUT}")"
program upgrade-all run ""
export FAKE_UNAME_R=7.3.1
rm -f "${FAKE_SU_LOG}"
printf 'n\n' >"${FIXTURE}/answers"
OUT=$("${SLACK_UPDATE}" upgrade <"${FIXTURE}/answers" 2>&1)
assert_equal "GRUB, owed: a no to the pending reboot" "3 " "$? $(logged "${FAKE_SU_LOG}")"
assert_equal "GRUB, owed: the note and then the question" "note reboot question" \
	"$(sed -n -e "s/^${NOTE}.*/note/p" -e 's/.*a reboot is pending$/reboot/p' -e 's/^Continue anyway?.*/question/p' <<<"${OUT}" | paste -sd ' ')"
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
export FAKE_UPDATE_GRUB_RUN="echo linux /vmlinuz-7.3.4 >>'${R}/boot/grub/grub.cfg'"
run_with $'y\ny\ny\n\n' upgrade
assert_equal "GRUB, owed: the run checks it" fixed "$(state_get result_kernel)"
assert_equal "GRUB, owed: the note in both phases" 2 "$(count "${NOTE}" "${OUT}")"
assert_equal "GRUB, owed: one question, about the reboot" 1 "$(count "Continue anyway?" "${OUT}")"
rm -f "${FAKE_SLACKPKG_DIR}"/*.count
run_with $'y\ny\n\n' upgrade
assert_equal "GRUB, owed: no note after a good check" 0 "$(count "Note: do not" "${OUT}")"
unset FAKE_UPDATE_GRUB_RUN
export FAKE_UNAME_R=7.3.4

# What is refused, before the password.
new_elilo
efi_order 0003 0004 0000
gate_refused "ELILO, GRUB before it" \
	"bootloader is several; only grub-efi and elilo-efi are supported"
new_elilo
efi_var BootNext 0300
gate_refused "ELILO, another entry next" \
	"bootloader is unknown; only grub-efi and elilo-efi are supported"

finish
