#!/bin/bash
#
# Tests of the root phase run, "slack-update-root run": the flow of the
# design from the run lock to the end of the run, with the fake slackpkg
# programmed per step.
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
holder=""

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

# dry_run RECORD... - program the guard's dry run of clean-system (call 1)
# to list RECORDs, in the form of tests/test-cycle-guard.sh.
dry_run() {
	local out=$'Looking for packages to remove. Please wait... DONE\n\n' record
	for record in "$@"; do
		out+="${record}"$'\n'
	done
	out+=$'\nTotal package(s): '"$#"$'\n\nDo you wish to remove selected packages (Y/n)? n\n'
	program clean-system.1 stdout "${out}"
	program clean-system.1 status 0
}

# run_with ANSWERS ARGS... - run "run ARGS" with ANSWERS on standard input.
run_with() {
	local answers=$1
	shift
	printf '%s' "${answers}" >"${FIXTURE}/answers"
	run_root run "$@" <"${FIXTURE}/answers"
}

# state_get KEY - the value of KEY in run-state.
state_get() {
	[ -f "${STATE}" ] || return 0
	sed -n "s/^$1=//p" "${STATE}"
}

# calls - the subcommands slackpkg was called with, on one line.
calls() {
	[ -f "${FAKE_SLACKPKG_DIR}/calls.log" ] || return 0
	cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | tr '\n' ' ' | sed 's/ $//'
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

# good_grub - a grub.cfg that names the kernel 7.3.4 of the fixture and is
# newer than its record, so that a check of every kernel passes.
good_grub() {
	printf 'linux /vmlinuz-7.3.4 root=/dev/sda2\n' >"${R}/boot/grub/grub.cfg"
	touch -d '2026-01-01 00:00:00' "${PKGS}/kernel-generic-7.3.4-x86_64-1"
	touch -d '2026-01-02 00:00:00' "${R}/boot/grub/grub.cfg"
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

# wait_for_call SUB - wait up to ten seconds until slackpkg was called
# with SUB.
wait_for_call() {
	local i
	for i in $(seq 1 100); do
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
new_run
printf 'format=1\nstate=completed\nreason_update=stale\nresult_kernel=stale\n' >"${STATE}"
pkg_add foo-1.0-x86_64-1
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
program install-new run "touch '${PKGS}/newpkg-1.0-x86_64-1'"
program upgrade-all run "rm -f '${PKGS}/foo-1.0-x86_64-1' && touch '${PKGS}/foo-1.1-x86_64-1'"
dry_run grantlee-5.3.1-x86_64-2
program clean-system.2 run "rm -f '${PKGS}/grantlee-5.3.1-x86_64-2'"
run_with $'y\n'
assert_equal "a full run exits 0" 0 "${STATUS}"
assert_equal "a full run ends completed" completed "$(state_get state)"
assert_equal "slackpkg was called for every step" \
	"update check-updates install-new upgrade-all clean-system clean-system" "$(calls)"
assert_contains "the guard listed before the real clean-system" \
	"clean-system${TAB}LC_ALL=C${TAB}clock=-${TAB}opts=-dialog=off -batch=on -default_answer=n" \
	"$(sed -n 5p "${FAKE_SLACKPKG_DIR}/calls.log")"
assert_equal "the real clean-system has no options" "clean-system${TAB}LC_ALL=C${TAB}clock=-" \
	"$(sed -n 6p "${FAKE_SLACKPKG_DIR}/calls.log")"
assert_equal "result of update" done "$(state_get result_update)"
assert_equal "result of install-new" done "$(state_get result_install_new)"
assert_equal "result of upgrade-all" done "$(state_get result_upgrade_all)"
assert_equal "result of clean-system" done "$(state_get result_clean_system)"
assert_equal "result of the kernel check" none "$(state_get result_kernel)"
assert_equal "the values of the previous run are gone" 0 "$(grep -c stale "${STATE}")"
assert_equal "no restart needed" 0 "$(state_get restart_needed)"
assert_equal "no .new file" 0 "$(state_get dotnew)"
assert_equal "the installed release is stored" current "$(state_get last_release_installed)"
assert_equal "the mirror release is stored" current "$(state_get last_release_mirror)"
case "$(state_get started):$(state_get ended)" in
[0-9]*:[0-9]*) pass "started and ended are times in seconds" ;;
*) fail "started and ended are times in seconds" "got $(state_get started):$(state_get ended)" ;;
esac
assert_equal "the new ChangeLog entry is shown" yes \
	"$(printf '%s\n' "${OUT}" | grep -qxF "${NEW_ENTRY}" && echo yes)"
assert_equal "the old ChangeLog entries are not shown" "" \
	"$(printf '%s\n' "${OUT}" | grep -F 'a/old-1.0-x86_64-1.txz')"
assert_contains "the run asks to continue after the ChangeLog" "Continue with the upgrade? [y/n]" "${OUT}"
dir=$(run_dirs)
assert_equal "one run directory" 1 "$(run_dirs | wc -l)"
assert_equal "run-state names the journal" "${dir}/journal" "$(state_get journal)"
assert_equal "the run directory is 0755" 755 "$(stat -c %a "${dir}")"
assert_equal "the journal is 0644" 644 "$(stat -c %a "${dir}/journal")"
assert_equal "the journal has five lines" 5 "$(wc -l <"${dir}/journal")"
assert_equal "the journal names the steps" "update install-new upgrade-all clean-system kernel" \
	"$(cut -f2 "${dir}/journal" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "every journal line has seven fields" 7 \
	"$(awk -F '\t' '{ print NF }' "${dir}/journal" | sort -u)"
assert_equal "the journal counts the packages changed" "0 1 1 1 -" \
	"$(cut -f7 "${dir}/journal" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "the journal has the results" "done done done done none" \
	"$(cut -f6 "${dir}/journal" | tr '\n' ' ' | sed 's/ $//')"
case "$(head -n 1 "${dir}/journal")" in
20[0-9][0-9]-[01][0-9]-[0-3][0-9]T[0-2][0-9]:[0-5][0-9]:[0-5][0-9]*"${TAB}update${TAB}"*"${TAB}0${TAB}"[0-9]*"${TAB}done${TAB}0")
	pass "a journal line starts with an ISO time and has the exit code" ;;
*) fail "a journal line starts with an ISO time and has the exit code" "$(head -n 1 "${dir}/journal")" ;;
esac
assert_equal "packages-before is the list before the run" yes \
	"$(grep -qx foo-1.0-x86_64-1 "${dir}/packages-before" && ! grep -q newpkg "${dir}/packages-before" && echo yes)"
assert_equal "kernel-before holds the kernel records" "kernel-generic-7.3.4-x86_64-1${TAB}7.3.4" \
	"$(cat "${dir}/kernel-before")"
for name in blacklist mirrors slackpkg.conf; do
	assert_equal "the run directory has a copy of ${name}" yes \
		"$(cmp -s "${R}/etc/slackpkg/${name}" "${dir}/${name}" && echo yes)"
	assert_equal "the copy of ${name} is 0644" 644 "$(stat -c %a "${dir}/${name}")"
done
assert_equal "run-state is 0644" 644 "$(stat -c %a "${STATE}")"

# --- a declined step does not stop the run ---
new_run
run_with $'y\n'
assert_equal "install-new declined: the later steps still run" \
	"update check-updates install-new upgrade-all clean-system" "$(calls)"
assert_equal "install-new declined is recorded" declined "$(state_get result_install_new)"
assert_equal "nothing to remove is recorded" nothing "$(state_get result_clean_system)"
assert_equal "a run with declined steps is completed" completed "$(state_get state)"
assert_equal "and exits 0" 0 "${STATUS}"

# --- a failed step stops the slackpkg steps, not the kernel check ---
new_run
program upgrade-all status 7
program upgrade-all run "$(kernel_script 7.4.0 0)"
run_with $'y\n'
assert_equal "upgrade-all failed: clean-system is not called" \
	"update check-updates install-new upgrade-all" "$(calls)"
assert_equal "upgrade-all failed exits 2" 2 "${STATUS}"
assert_equal "upgrade-all failed: state failed" failed "$(state_get state)"
assert_equal "upgrade-all failed: the step is upgrade-all" upgrade-all "$(state_get step)"
assert_equal "upgrade-all failed: the result" failed "$(state_get result_upgrade_all)"
assert_contains "the reason has the exit code" 7 "$(state_get reason_upgrade_all)"
assert_equal "clean-system has no result" "" "$(state_get result_clean_system)"
assert_equal "the kernel check still ran" failed "$(state_get result_kernel)"
assert_contains "the user is told not to restart" "Do not restart" "${ERR}"
assert_contains "the reason of the run says not to restart" "do not restart" "$(state_get reason)"
assert_equal "the releases are not stored after a failed run" "" "$(state_get last_release_installed)"

new_run
program update stdout $'Error downloading from https://x/ChangeLog.txt\n'
program check-updates stdout $'Slackpkg: Updated packages are available since last check.\n'
run_with $'y\n'
assert_equal "update failed: no package step runs" "update check-updates" "$(calls)"
assert_equal "update failed: state and step" "failed update" "$(state_get state) $(state_get step)"
assert_equal "update failed: no ChangeLog question" "" \
	"$(printf '%s\n' "${OUT}" | grep -F 'Continue with the upgrade?')"
assert_equal "update failed: the kernel check ran" none "$(state_get result_kernel)"
assert_equal "update failed: exit 2" 2 "${STATUS}"

new_run
program install-new status 1
program install-new stdout $'DIALOG ERROR\n'
run_with $'y\n'
assert_equal "Cancel in install-new: no further step" "update check-updates install-new" "$(calls)"
assert_equal "Cancel in install-new: cancelled at install-new" "cancelled install-new" \
	"$(state_get state) $(state_get step)"
assert_equal "Cancel in install-new: exit 2" 2 "${STATUS}"

# --- exit 50 ---
new_run
program upgrade-all.1 status 50
program upgrade-all.2 run "touch '${PKGS}/newpkg-1.0-x86_64-1'"
run_with $'y\n'
assert_equal "exit 50 then 0: upgrade-all is called twice" 2 \
	"$(cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -cx upgrade-all)"
assert_equal "exit 50 then 0: done" done "$(state_get result_upgrade_all)"
assert_equal "exit 50 then 0: completed, its own in-progress is not asked" completed "$(state_get state)"
assert_equal "exit 50 then 0: the journal has both calls" "self-upgrade done" \
	"$(awk -F '\t' '$2 == "upgrade-all" { print $6 }' "$(run_dirs)/journal" | tr '\n' ' ' | sed 's/ $//')"

new_run
program upgrade-all status 50
run_with $'y\n'
assert_equal "exit 50 twice: called twice" 2 \
	"$(cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -cx upgrade-all)"
assert_equal "exit 50 twice: failed" "failed upgrade-all failed" \
	"$(state_get state) $(state_get step) $(state_get result_upgrade_all)"
assert_equal "exit 50 twice: no clean-system" "" \
	"$(cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -x clean-system)"

new_run
program upgrade-all.1 status 50
program upgrade-all.1 run "printf '# v16.0\\nBATCH=on\\nDEFAULT_ANSWER=n\\nCHECKGPG=on\\n' >'${R}/etc/slackpkg/slackpkg.conf'"
run_with $'y\n'
assert_equal "a block after exit 50: upgrade-all is not run again" 1 \
	"$(cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -cx upgrade-all)"
assert_equal "a block after exit 50 fails the step" "failed upgrade-all failed" \
	"$(state_get state) $(state_get step) $(state_get result_upgrade_all)"
assert_contains "the reason names the block" BATCH "$(state_get reason_upgrade_all)"

new_run
program upgrade-all.1 status 50
program upgrade-all.1 run "printf '# v16.0\\nBATCH=off\\nDEFAULT_ANSWER=n\\nCHECKGPG=off\\n' >'${R}/etc/slackpkg/slackpkg.conf'"
run_with $'y\nn\n'
assert_contains "a new warning after exit 50 is asked" "CHECKGPG=off" "${ERR}"
assert_equal "a new warning answered no cancels upgrade-all" "cancelled upgrade-all" \
	"$(state_get state) $(state_get step)"
assert_equal "and upgrade-all is not run again" 1 \
	"$(cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -cx upgrade-all)"

new_run
program upgrade-all.1 status 50
program upgrade-all.1 run "printf '# v16.0\\nBATCH=off\\nDEFAULT_ANSWER=n\\nCHECKGPG=off\\n' >'${R}/etc/slackpkg/slackpkg.conf'"
run_with $'y\ny\n'
assert_equal "a new warning answered yes runs upgrade-all again" 2 \
	"$(cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -cx upgrade-all)"

# --- the clean-system guard ---
new_run
pkg_add foo-1.0-x86_64-1_test
dry_run foo-1.0-x86_64-1_test
run_with $'y\n' --accepted=blacklist-gap
assert_equal "a tagged candidate: clean-system is only listed" 1 \
	"$(cut -f1 "${FAKE_SLACKPKG_DIR}/calls.log" | grep -cx clean-system)"
assert_equal "a tagged candidate: skipped" skipped "$(state_get result_clean_system)"
assert_contains "the reason names the package" foo-1.0-x86_64-1_test "$(state_get reason_clean_system)"
assert_contains "the blacklist line is shown" "[0-9]+_test" "${OUT}${ERR}"
assert_equal "a tagged candidate: completed with warnings" completed-with-warnings "$(state_get state)"
assert_equal "a tagged candidate: exit 1" 1 "${STATUS}"
assert_equal "an accepted warning is not asked" 0 \
	"$(printf '%s\n' "${OUT}" | grep -o '\[y/N\]' | wc -l)"

new_run
run_with $'y\n' --no-clean-system
assert_equal "--no-clean-system: clean-system is not called" \
	"update check-updates install-new upgrade-all" "$(calls)"
assert_equal "--no-clean-system: skipped" skipped "$(state_get result_clean_system)"
assert_contains "--no-clean-system: the reason" "--no-clean-system" "$(state_get reason_clean_system)"
assert_equal "--no-clean-system alone is completed" completed "$(state_get state)"
assert_equal "--no-clean-system alone exits 0" 0 "${STATUS}"

# --- the ChangeLog question ---
new_run
printf 'format=1\nstate=completed\nlast_release_installed=15.0\nlast_release_mirror=15.0\n' >"${STATE}"
run_with $'n\n' --accepted=release-changed
assert_equal "ChangeLog answered no: cancelled at update" "cancelled update" \
	"$(state_get state) $(state_get step)"
assert_equal "ChangeLog answered no: nothing after it" "update check-updates" "$(calls)"
assert_equal "ChangeLog answered no: the releases are unchanged" "15.0 15.0" \
	"$(state_get last_release_installed) $(state_get last_release_mirror)"
assert_equal "ChangeLog answered no: exit 2" 2 "${STATUS}"

new_run
run_with ""
assert_equal "end of input at the ChangeLog question: cancelled" "cancelled update" \
	"$(state_get state) $(state_get step)"

new_run
program update run "printf 'Fri Nov 13 20:00:00 UTC 2026\\nall new\\n' >'${CHANGELOG}'"
run_with $'y\n'
assert_contains "an old first line not found is said" "is not in the new ChangeLog" "${OUT}"
assert_equal "and the top of the new file is shown" yes \
	"$(printf '%s\n' "${OUT}" | grep -qx 'all new' && echo yes)"

new_run
rm -f "${CHANGELOG}"
program update run "printf 'Fri Nov 13 20:00:00 UTC 2026\\nall new\\n' >'${CHANGELOG}'"
run_with $'y\n'
assert_contains "no ChangeLog before the update is said" "no ChangeLog before the update" "${OUT}"
assert_equal "and the new file is shown" yes \
	"$(printf '%s\n' "${OUT}" | grep -qx 'all new' && echo yes)"

# --- questions before the run ---
new_run
export FAKE_DF_FREE=7340032
run_root run </dev/null
assert_equal "stdin closed at the first warning: exit 3" 3 "${STATUS}"
assert_equal "stdin closed: no run-state written" no "$([ -e "${STATE}" ] && echo yes || echo no)"
assert_equal "stdin closed: slackpkg not called" "" "$(calls)"
assert_equal "stdin closed: no run directory" 0 "$(run_dirs | wc -l)"

new_run
export FAKE_DF_FREE=7340032
run_with $'n\n'
assert_equal "a warning answered no: exit 3" 3 "${STATUS}"
assert_equal "a warning answered no: no run-state" no "$([ -e "${STATE}" ] && echo yes || echo no)"

new_run
export FAKE_DF_FREE=7340032
run_with $'y\ny\n'
assert_equal "a warning answered yes: the run goes on" "0 completed" "${STATUS} $(state_get state)"

new_run
export FAKE_DF_FREE=7340032
run_with $'y\n' --accepted=space-warn
assert_equal "an accepted warning: the run goes on" "0 completed" "${STATUS} $(state_get state)"
assert_equal "an accepted warning: only the ChangeLog question" 0 \
	"$(printf '%s\n' "${OUT}" | grep -o '\[y/N\]' | wc -l)"

new_run
printf '# v16.0\nBATCH=on\nDEFAULT_ANSWER=n\nCHECKGPG=on\n' >"${R}/etc/slackpkg/slackpkg.conf"
run_with $'y\n'
assert_equal "a block: exit 3" 3 "${STATUS}"
assert_contains "a block: the reason is printed" "slack-update: " "${ERR}"
assert_contains "a block: the reason names it" BATCH "${ERR}"
assert_equal "a block: no run-state" no "$([ -e "${STATE}" ] && echo yes || echo no)"
assert_equal "a block: slackpkg not called" "" "$(calls)"

new_run
hold_lock
run_with $'y\n'
release_lock
assert_equal "a held lock: exit 3" 3 "${STATUS}"
assert_contains "a held lock: the reason" "another run or an update check holds the run lock" "${ERR}"
assert_equal "a held lock: no run-state" no "$([ -e "${STATE}" ] && echo yes || echo no)"
assert_equal "a held lock: slackpkg not called" "" "$(calls)"
assert_equal "a held lock: no run directory" 0 "$(run_dirs | wc -l)"

new_run
printf 'format=1\nstate=in-progress\nstep=upgrade-all\n' >"${STATE}"
good_grub
run_with $'y\ny\n'
assert_contains "an interrupted previous run is asked about" "it stopped at step upgrade-all" "${ERR}"
assert_contains "the warning says the kernel is checked again" "checks the kernel" "${ERR}"
assert_equal "an interrupted previous run: the kernel is checked again" ok "$(state_get result_kernel)"
assert_equal "an interrupted previous run confirmed: completed" "0 completed" "${STATUS} $(state_get state)"

new_run
chmod 0775 "${LOGS}"
run_with $'y\n'
assert_equal "a log directory others can write: failed at prepare" "failed prepare" \
	"$(state_get state) $(state_get step)"
assert_equal "a log directory others can write: slackpkg not called" "" "$(calls)"
assert_equal "a log directory others can write: nothing written there" 0 "$(run_dirs | wc -l)"
assert_equal "a log directory others can write: exit 2" 2 "${STATUS}"

# --- the command line ---
for args in --bogus --accepted=nope --accepted=space-warn,nope extra; do
	new_run
	run_with $'y\n' "${args}"
	assert_equal "run ${args} is a usage error" 64 "${STATUS}"
	assert_equal "run ${args} writes nothing" no "$([ -e "${STATE}" ] && echo yes || echo no)"
done

# --- warnings at the end ---
new_run
program upgrade-all run "printf '[0-9]+_SBo\\n[0-9]+_csb\\n' >'${R}/etc/slackpkg/blacklist'"
run_with $'y\n'
assert_contains "a lost blacklist line is reported" "[0-9]+_wsr" "${ERR}"
assert_equal "a lost blacklist line is counted" 1 "$(state_get blacklist_lost)"
assert_equal "the lost lines are in the run directory" "[0-9]+_wsr" "$(cat "$(run_dirs)/blacklist-lost")"
assert_equal "a lost blacklist line: completed with warnings" "1 completed-with-warnings" \
	"${STATUS} $(state_get state)"

new_run
program upgrade-all run ": >'${R}/etc/slackpkg/blacklist.new'"
run_with $'y\n'
assert_equal "a .new file left is counted" 1 "$(state_get dotnew)"
assert_equal "a .new file left: completed with warnings" "1 completed-with-warnings" \
	"${STATUS} $(state_get state)"

new_run
program upgrade-all run "$(kernel_script 7.4.0 1)"
run_with $'y\n'
assert_equal "a new kernel that checks out: ok" ok "$(state_get result_kernel)"
assert_equal "a new kernel: restart needed" 1 "$(state_get restart_needed)"
assert_equal "a new kernel: completed with warnings" "1 completed-with-warnings" \
	"${STATUS} $(state_get state)"
assert_equal "a new kernel: the releases are stored" current "$(state_get last_release_installed)"

new_run
program upgrade-all run "$(kernel_script 7.4.0 0)"
run_with $'y\n'
assert_equal "a new kernel without initrd: failed at kernel" "failed kernel failed" \
	"$(state_get state) $(state_get step) $(state_get result_kernel)"
assert_contains "the reason names the initrd" initrd-7.4.0.img "$(state_get reason_kernel)"
assert_contains "the user is told not to restart" "Do not restart" "${ERR}"
assert_equal "no restart counted for a failed kernel" 0 "$(state_get restart_needed)"
assert_equal "a failed kernel exits 2" 2 "${STATUS}"

new_run
program upgrade-all run "$(kernel_script 7.4.0 1)
touch -d '2025-01-01 00:00:00' '${R}/boot/grub/grub.cfg'"
run_with $'y\nn\n'
assert_contains "a stale grub.cfg: update-grub is offered" "Run update-grub now?" "${OUT}${ERR}"
assert_equal "update-grub declined: failed at kernel" "failed kernel declined" \
	"$(state_get state) $(state_get step) $(state_get result_kernel)"
assert_contains "update-grub declined: the point is the reason" "is not newer than" "$(state_get reason_kernel)"

# A signal in the write of run-state after the printed verdict does not lose it:
# with GRUB nothing else would be owed to the next run.
for signal in INT TERM HUP; do
	new_run
	program upgrade-all run "$(kernel_script 7.4.0 0)"
	sed 's|/usr/bin/stat|stat|g' "${SLACK_UPDATE_ROOT_PHASE_BUILT}" >"${FIXTURE}/root-phase"
	chmod 755 "${FIXTURE}/root-phase"
	mkdir "${FIXTURE}/bin"
	cat >"${FIXTURE}/bin/stat" <<END
#!/bin/bash
if [ ! -e '${FIXTURE}/sent' ] && grep -q -s kernel.and.bootloader.check '${LOGS}'/run-*/journal; then
	: >'${FIXTURE}/sent'
	kill -${signal} 0
	sleep 0.3
fi
exec /usr/bin/stat "\$@"
END
	chmod 755 "${FIXTURE}/bin/stat"
	printf 'y\n' >"${FIXTURE}/answers"
	set -m
	PATH="${FIXTURE}/bin:${PATH}" "${FIXTURE}/root-phase" run <"${FIXTURE}/answers" \
		>"${FIXTURE}/out" 2>"${FIXTURE}/err" &
	BG=$!
	set +m
	wait "${BG}"
	assert_equal "SIG${signal} after the verdict: it came" yes "$([ -e "${FIXTURE}/sent" ] && echo yes || echo no)"
	assert_equal "SIG${signal} after the verdict: it is recorded" "failed kernel failed" \
		"$(state_get state) $(state_get step) $(state_get result_kernel)"
	assert_contains "SIG${signal} after the verdict: the reason is" "initrd-7.4.0.img does not exist" "$(state_get reason_kernel)"
	next_run
	run_with $'y\ny\n' --accepted=reboot-pending,run-interrupted
	assert_contains "SIG${signal} after the verdict: the next run owes it" \
		"checked again: the kernel and bootloader check of the previous run failed" "${OUT}"
done

# --- a kernel check that failed, was declined or never ran is done again ---
# The fake upgrade-all replaces kernel 7.3.4 by 7.4.0, as upgradepkg does;
# the machine still runs 7.3.4, so the next runs accept reboot-pending.
new_run
program upgrade-all run "rm -f '${PKGS}/kernel-generic-7.3.4-x86_64-1'
$(kernel_script 7.4.0 0)"
run_with $'y\n'
assert_equal "run 1 of a failed kernel check: failed at kernel" "failed kernel failed" \
	"$(state_get state) $(state_get step) $(state_get result_kernel)"
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run 2 after a failed kernel check: the kernel is checked again" \
	"2 failed kernel failed" "${STATUS} $(state_get state) $(state_get step) $(state_get result_kernel)"
assert_contains "run 2: the reason names the initrd" initrd-7.4.0.img "$(state_get reason_kernel)"
assert_contains "run 2: the user is told not to restart" "Do not restart" "${ERR}"
assert_contains "run 2: the reason of the run says not to restart" "do not restart" "$(state_get reason)"
assert_contains "run 2: the check says why it runs again" "checked again" "${OUT}"
: >"${R}/boot/initrd-7.4.0.img"
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run 3 after the fix: ok, completed with warnings" "1 completed-with-warnings ok" \
	"${STATUS} $(state_get state) $(state_get result_kernel)"
assert_equal "run 3: a restart is needed, the running kernel is not installed" 1 \
	"$(state_get restart_needed)"
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run 4 after an ok kernel check: none" none "$(state_get result_kernel)"
assert_equal "run 4: no restart counted" 0 "$(state_get restart_needed)"

new_run
program upgrade-all run "$(kernel_script 7.4.0 1)
touch -d '2025-01-01 00:00:00' '${R}/boot/grub/grub.cfg'"
run_with $'y\nn\n'
assert_equal "run 1 of a declined update-grub: declined" declined "$(state_get result_kernel)"
next_run
run_with $'y\ny\n'
assert_contains "run 2 after a declined update-grub: update-grub is offered again" \
	"Run update-grub now?" "${OUT}${ERR}"
assert_equal "run 2: update-grub ran" yes "$([ -s "${FAKE_UPDATE_GRUB_LOG}" ] && echo yes || echo no)"
assert_equal "run 2: update-grub alone cannot make grub.cfg newer here: failed" "failed kernel failed" \
	"$(state_get state) $(state_get step) $(state_get result_kernel)"
assert_equal "run 2: no restart counted for a failed kernel" 0 "$(state_get restart_needed)"
export FAKE_UPDATE_GRUB_RUN="printf 'linux /vmlinuz-7.3.4\\nlinux /vmlinuz-7.4.0\\n' >'${R}/boot/grub/grub.cfg'"
next_run
run_with $'y\ny\n'
assert_equal "run 3: update-grub fixes it" "0 completed fixed" \
	"${STATUS} $(state_get state) $(state_get result_kernel)"
assert_equal "run 3: the running kernel is installed: no restart counted" 0 \
	"$(state_get restart_needed)"
unset FAKE_UPDATE_GRUB_RUN

# A run killed after upgrade-all installed a new kernel: run-state is left
# in progress and no kernel check ran.
new_run
printf 'format=1\nstate=in-progress\nstep=upgrade-all\n' >"${STATE}"
rm -f "${PKGS}/kernel-generic-7.3.4-x86_64-1"
bash -c "$(kernel_script 7.4.0 0)"
run_with $'y\n' --accepted=run-interrupted,reboot-pending
assert_equal "after a killed run the kernel is checked: failed at kernel" "2 failed kernel failed" \
	"${STATUS} $(state_get state) $(state_get step) $(state_get result_kernel)"
assert_contains "after a killed run: the user is told not to restart" "Do not restart" "${ERR}"
new_run
printf 'format=1\nstate=in-progress\nstep=upgrade-all\n' >"${STATE}"
rm -f "${PKGS}/kernel-generic-7.3.4-x86_64-1"
bash -c "$(kernel_script 7.4.0 1)"
run_with $'y\n' --accepted=run-interrupted,reboot-pending
assert_equal "after a killed run with a good kernel: ok" "1 completed-with-warnings ok" \
	"${STATUS} $(state_get state) $(state_get result_kernel)"
assert_equal "after a killed run with a good kernel: a restart is needed" 1 "$(state_get restart_needed)"

# A run that cannot even prepare keeps the kernel check owed.
new_run
printf 'format=1\nstate=failed\nstep=kernel\nresult_kernel=failed\nreason_kernel=x\n' >"${STATE}"
chmod 0775 "${LOGS}"
run_with $'y\n'
assert_equal "a failed prepare after a failed kernel check: the check is still owed" "failed prepare failed" \
	"$(state_get state) $(state_get step) $(state_get result_kernel)"
chmod 0755 "${LOGS}"
good_grub
next_run
run_with $'y\n'
assert_equal "the run after it checks the kernel again: ok, no restart" "0 completed ok 0" \
	"${STATUS} $(state_get state) $(state_get result_kernel) $(state_get restart_needed)"

# --- the run lock is not passed to the children ---
# A daemon started by a package script (here a background sleep started by
# the fake slackpkg, and one started by the fake update-grub) must not keep
# the run lock after the root phase has ended.
new_run
program install-new run "sleep 30 >/dev/null 2>&1 </dev/null & echo \$! >'${FIXTURE}/daemon-slackpkg.pid'"
program upgrade-all run "$(kernel_script 7.4.0 1)
touch -d '2025-01-01 00:00:00' '${R}/boot/grub/grub.cfg'"
export FAKE_UPDATE_GRUB_RUN="sleep 30 >/dev/null 2>&1 </dev/null & echo \$! >'${FIXTURE}/daemon-grub.pid'
touch '${R}/boot/grub/grub.cfg'"
run_with $'y\ny\n'
unset FAKE_UPDATE_GRUB_RUN
assert_equal "the daemons were started" yes \
	"$([ -s "${FIXTURE}/daemon-slackpkg.pid" ] && [ -s "${FIXTURE}/daemon-grub.pid" ] && echo yes)"
assert_equal "the run with the daemons ended" "fixed" "$(state_get result_kernel)"
run_root --lock-test held
assert_equal "after the run a daemon started by a step does not hold the run lock" free "${OUT}"
for name in slackpkg grub; do
	pid=$(cat "${FIXTURE}/daemon-${name}.pid" 2>/dev/null)
	assert_equal "the daemon started by ${name} has no descriptor of run.lock" no \
		"$([ -n "${pid}" ] && [ "$(readlink "/proc/${pid}/fd/7" 2>/dev/null)" = "${R}/var/lib/slack-update/run.lock" ] && echo yes || echo no)"
	[ -n "${pid}" ] && kill "${pid}" 2>/dev/null
done

# --- pruning ---
new_run
for i in $(seq -w 1 50); do
	mkdir "${LOGS}/run-2000-01-01T00-00-${i}"
done
: >"${LOGS}/notes"
mkdir "${FIXTURE}/outside"
ln -s "${FIXTURE}/outside" "${LOGS}/run-0000-link"
run_with $'y\n'
assert_equal "pruning keeps 50 run directories" 50 "$(run_dirs | wc -l)"
assert_equal "pruning removes the oldest name" no \
	"$([ -e "${LOGS}/run-2000-01-01T00-00-01" ] && echo yes || echo no)"
assert_equal "pruning keeps the next one" yes \
	"$([ -d "${LOGS}/run-2000-01-01T00-00-02" ] && echo yes || echo no)"
assert_equal "pruning leaves other files" yes "$([ -f "${LOGS}/notes" ] && echo yes || echo no)"
assert_equal "pruning leaves a symbolic link and its target" yes \
	"$([ -L "${LOGS}/run-0000-link" ] && [ -d "${FIXTURE}/outside" ] && echo yes || echo no)"

# --- a run directory that exists already ---
new_run
now=$(date +%s)
for i in 0 1 2 3; do
	mkdir "${LOGS}/$(date -u -d "@$((now + i))" +run-%Y-%m-%dT%H-%M-%S)"
done
run_with $'y\n'
assert_equal "an existing run directory: the run uses a -2 name" yes \
	"$(case "$(state_get journal)" in "${LOGS}"/run-*-2/journal) echo yes ;; esac)"
assert_equal "and the journal is there" 5 "$(wc -l <"$(state_get journal)")"

# --- signals ---
new_run
program upgrade-all sleep 10
run_background $'y\n'
if wait_for_call upgrade-all; then
	assert_equal "during a step run-state records it" "in-progress upgrade-all" \
		"$(state_get state) $(state_get step)"
	assert_equal "during a step the earlier results are recorded" "done declined" \
		"$(state_get result_update) $(state_get result_install_new)"
	kill -INT -- "-${BG}"
else
	fail "upgrade-all was called" "no call within ten seconds"
fi
wait "${BG}"
STATUS=$?
assert_equal "SIGINT in upgrade-all: cancelled at upgrade-all" "cancelled upgrade-all cancelled" \
	"$(state_get state) $(state_get step) $(state_get result_upgrade_all)"
assert_equal "SIGINT: no further slackpkg step" "update check-updates install-new upgrade-all" "$(calls)"
assert_equal "SIGINT: the kernel check still ran" none "$(state_get result_kernel)"
assert_equal "SIGINT: exit 2" 2 "${STATUS}"

new_run
program upgrade-all sleep 1
run_background $'y\n'
if wait_for_call upgrade-all; then
	kill -TERM "${BG}"
fi
wait "${BG}"
STATUS=$?
assert_equal "SIGTERM to the root phase: the step ends, then cancelled" "cancelled upgrade-all" \
	"$(state_get state) $(state_get step)"
assert_equal "SIGTERM: no further slackpkg step" "update check-updates install-new upgrade-all" "$(calls)"
assert_equal "SIGTERM: exit 2" 2 "${STATUS}"

# The ChangeLog question has no default: an answer that is not y or n, or an
# empty line, asks again, so a stray key cannot cancel the run.
new_run
run_with $'maybe\n\nq\ny\n'
assert_equal "question: stray answers, then y: the run goes on" \
	"0 completed" "${STATUS} $(state_get state)"
assert_equal "question: each stray answer asks again" 3 \
	"$(printf '%s\n' "${OUT}" | grep -c 'Please answer y or n\.')"

new_run
run_with $'x\nn\n'
assert_equal "question: a stray answer, then n: cancelled at update" \
	"cancelled update" "$(state_get state) $(state_get step)"

# upgrade_pending: the local ChangeLog has entries whose packages no run has
# installed yet. slackpkg check-updates cannot tell, because update already
# brought the ChangeLog up to date.
new_run
run_with $'n\n'
assert_equal "pending: set when the new entries are not installed" 1 \
	"$(state_get upgrade_pending)"
next_run
rm -f "${FAKE_SLACKPKG_DIR}/update.run"
run_with $'n\n'
assert_equal "pending: kept by a later run that also stops" 1 \
	"$(state_get upgrade_pending)"
next_run
rm -f "${FAKE_SLACKPKG_DIR}/update.run"
program upgrade-all status 20
run_with $'y\n'
assert_equal "pending: the later run completes" completed "$(state_get state)"
assert_equal "pending: cleared when upgrade-all has nothing left" "" \
	"$(state_get upgrade_pending)"

new_run
program upgrade-all run "touch '${PKGS}/foo-1.1-x86_64-1'"
run_with $'y\n'
assert_equal "pending: cleared when upgrade-all changed packages" "" \
	"$(state_get upgrade_pending)"

# Exit 0 with no package changed: declined in slackpkg's dialog.
new_run
run_with $'y\n'
assert_equal "pending: kept when upgrade-all is declined" \
	"declined 1" "$(state_get result_upgrade_all) $(state_get upgrade_pending)"

new_run
rm -f "${FAKE_SLACKPKG_DIR}/update.run"
run_with $'n\n'
assert_equal "pending: not set when there were no new entries" "" \
	"$(state_get upgrade_pending)"

new_run
program install-new status 1
program install-new stdout $'DIALOG ERROR\n'
run_with $'y\n'
assert_equal "pending: kept when a step before upgrade-all fails" 1 \
	"$(state_get upgrade_pending)"

new_run
program upgrade-all status 1
program upgrade-all stdout $'DIALOG ERROR\n'
run_with $'y\n'
assert_equal "pending: kept when upgrade-all fails" 1 \
	"$(state_get upgrade_pending)"

# The ChangeLog pager at a real terminal: its prompt names the keys, and only
# q leaves it, so a Space or an Enter too many stays in less and cannot reach
# the question. The feeder types those keys, q, two stray answers and y.
feed_pager() {
	local i
	wait_for_call check-updates || return 0
	sleep 0.5
	printf ' '
	sleep 0.3
	printf ' '
	sleep 0.3
	printf '\n'
	sleep 0.3
	printf 'q'
	sleep 0.5
	printf 'x\n'
	sleep 0.3
	printf '\n'
	sleep 0.3
	printf 'y\n'
	for i in $(seq 1 100); do
		[ "$(state_get state)" = in-progress ] || break
		sleep 0.1
	done
	sleep 0.3
}

if [ -x /usr/bin/script ] && [ -x /usr/bin/less ]; then
	new_run
	feed_pager | SHELL=/bin/bash TERM=vt100 timeout 30 /usr/bin/script -q -e -c \
		"$(printf '%q ' "${SLACK_UPDATE_ROOT_PHASE_BUILT}" run)" "${FIXTURE}/terminal.log" \
		>/dev/null 2>&1
	assert_contains "pager: the prompt at the end names the key" \
		"(END) q: continue" "$(cat "${FIXTURE}/terminal.log")"
	assert_equal "pager: keys too many do not cancel the run" \
		completed "$(state_get state)"
else
	fail "the ChangeLog pager at a terminal" "/usr/bin/script or /usr/bin/less is missing"
fi

# A Ctrl+C typed at a real terminal. The outer script is that terminal; the
# root phase runs each step in the real /usr/bin/script, which clears ISIG on
# the outer terminal, so only the processes inside its own terminal get the
# SIGINT. The fake step traps it and exits 0, as slackpkg can. The feeder
# types q (to leave less), y (the ChangeLog question), then Ctrl+C during
# upgrade-all, and keeps the terminal open until the run has ended.
feed_terminal() {
	local i
	wait_for_call check-updates || return 0
	sleep 0.5
	printf 'q'
	sleep 0.5
	printf 'y\n'
	wait_for_call upgrade-all || return 0
	sleep 0.5
	printf '\003'
	for i in $(seq 1 150); do
		[ "$(state_get state)" = in-progress ] || break
		sleep 0.1
	done
}

if [ -x /usr/bin/script ] && [ -x /usr/bin/less ]; then
	new_run
	export SLACK_UPDATE_SCRIPT=/usr/bin/script
	program upgrade-all run "trap 'exit 0' INT; for i in \$(seq 100); do sleep 0.1; done"
	feed_terminal | SHELL=/bin/bash TERM=vt100 timeout 60 /usr/bin/script -q -e -c \
		"$(printf '%q ' "${SLACK_UPDATE_ROOT_PHASE_BUILT}" run)" "${FIXTURE}/terminal.log" \
		>/dev/null 2>&1
	STATUS=$?
	unset SLACK_UPDATE_SCRIPT
	assert_equal "Ctrl+C at a terminal inside script: upgrade-all is cancelled" cancelled \
		"$(state_get result_upgrade_all)"
	assert_equal "Ctrl+C at a terminal: the run is cancelled at upgrade-all" "cancelled upgrade-all" \
		"$(state_get state) $(state_get step)"
	assert_equal "Ctrl+C at a terminal: no further slackpkg step" \
		"update check-updates install-new upgrade-all" "$(calls)"
	assert_equal "Ctrl+C at a terminal: the marker is removed" no \
		"$([ -e "$(run_dirs)/signal" ] && echo yes || echo no)"
	assert_equal "Ctrl+C at a terminal: exit 2" 2 "${STATUS}"
else
	fail "Ctrl+C at a terminal inside script" "/usr/bin/script or /usr/bin/less is missing"
fi

finish
