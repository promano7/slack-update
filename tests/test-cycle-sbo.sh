#!/bin/bash
#
# Tests of the sbo step of the root phase run, up to the question: the skip
# conditions, root's sbopkg configuration, the sync with sbopkg -r and its
# check against the remote head, the build set and the question. The fake
# sbopkg is programmed per call; the real sbopkg is never run, and the
# repository of Ponce is a local git repository.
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
repo_dir=$(dirname "${tests_dir}")
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=tests/cycle-fixture.sh
. "${tests_dir}/cycle-fixture.sh"
# shellcheck source=src/cycle-common.sh
. "${repo_dir}/src/cycle-common.sh"
# shellcheck source=tests/sbo-fixture.sh
. "${tests_dir}/sbo-fixture.sh"
trap 'run_lock_release; fixture_cleanup; sbo_fixture_cleanup' EXIT

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

TAB=$'\t'
OLD_TOP="Thu Nov 12 20:00:00 UTC 2026"
NEW_ENTRY="a/foo-1.1-x86_64-1.txz:  Upgraded."
QUESTION="Build and install these packages? [y/n]"

# The fixture helpers below are copies of those of tests/test-cycle-flatpak.sh.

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

# --- helpers of this file ---

# sbo_new - a new run fixture with sbopkg set up for SBo-git current: the
# configuration as sbopkg ships it, a local repository of Ponce, the fake
# sbopkg, whose -r makes root's local copy a clone of that repository, and
# the default packages: fastfetch has an update and needs yyjson (rebuilt at
# the same version), nemo-fileroller has a newer build and needs nemo, which
# is installed from csb.
sbo_new() {
	new_run
	cycle_config
	mkdir -p "${CY_SBO_ETC}/repos.d"
	: >"${CY_SBO_ETC}/blacklist"
	# shellcheck disable=SC2016 # the defaults are written as sbopkg.conf has them
	printf '%s\n' 'REPO_ROOT=${REPO_ROOT:-/var/lib/sbopkg}' \
		'QUEUEDIR=${QUEUEDIR:-/var/lib/sbopkg/queues}' \
		'SRCDIR=${SRCDIR:-/var/cache/sbopkg}' \
		'REPO_NAME=${REPO_NAME:-SBo-git}' \
		'REPO_BRANCH=${REPO_BRANCH:-current}' >"${CY_SBO_ETC}/sbopkg.conf"
	PONCE=${FIXTURE}/ponce
	LOCAL=${R}/var/lib/sbopkg/SBo-git
	sbo_repos_line "SBo-git current \"SBo git repository\" _SBo git file://${PONCE}@current \"\""
	export SLACK_UPDATE_SBOPKG="${tests_dir}/fake-sbopkg.sh"
	export FAKE_SBOPKG_DIR="${FIXTURE}/sbopkg"
	rm -rf "${FAKE_SBOPKG_DIR}"
	mkdir -p "${FAKE_SBOPKG_DIR}"
	sb_program r run "rm -rf '${LOCAL}' && mkdir -p '${R}/var/lib/sbopkg' && HOME='${FIXTURE}' git clone -q '${PONCE}' '${LOCAL}'"
	sbo_repo_pkg "${PONCE}" desktop fastfetch 2.66.1 1 yyjson
	sbo_repo_pkg "${PONCE}" libraries yyjson 0.10.0 1
	sbo_repo_pkg "${PONCE}" desktop nemo-fileroller 6.0.0 2 nemo
	sbo_repo_pkg "${PONCE}" desktop nemo 6.2.0 1
	sbo_pkg_add fastfetch 2.60 1 _SBo
	sbo_pkg_add yyjson 0.10.0 1 _SBo
	sbo_pkg_add nemo-fileroller 6.0.0 1 _SBo
	sbo_pkg_add nemo 6.0.0 1 _csb
}

# ponce_commit - commit what is in the repository of Ponce.
ponce_commit() {
	sbo_git_repo "${PONCE}" current
}

# sb_program KEY EXT CONTENT - write a file of the programmed fake sbopkg.
sb_program() {
	printf '%s' "$3" >"${FAKE_SBOPKG_DIR}/$1.$2"
}

# sb_calls - the arguments of every call of the fake sbopkg, one per line.
sb_calls() {
	[ -f "${FAKE_SBOPKG_DIR}/calls.log" ] || return 0
	cut -f1 "${FAKE_SBOPKG_DIR}/calls.log"
}

# sb_result - the result of the step and the state of the run, on one line.
sb_result() {
	printf '%s %s' "$(state_get result_sbo)" "$(state_get state)"
}

# uname_x86_64 [signal] - point the root phase at a uname whose -m is x86_64;
# with "signal", -m also leaves the mark of a signal in the run directory.
uname_x86_64() {
	local mark=""
	# shellcheck disable=SC2016 # the text is the fake's
	[ "${1:-}" != signal ] || mark=': >"$(ls -d '"'${LOGS}'"'/run-* | tail -n 1)/signal"; '
	printf '#!/bin/bash
case "${1:-}" in -m) %secho x86_64 ;; *) echo "${FAKE_UNAME_R:-}" ;; esac
' \
		"${mark}" >"${FIXTURE}/uname"
	chmod +x "${FIXTURE}/uname"
	export SLACK_UPDATE_UNAME="${FIXTURE}/uname"
}

# both - the standard output and standard error of the last run.
both() {
	printf '%s\n%s\n' "${OUT}" "${ERR}"
}

# --- no sbopkg: the program is missing ---
sbo_new
ponce_commit
export SLACK_UPDATE_SBOPKG="${FIXTURE}/no-such-sbopkg"
run_with $'y\n'
assert_equal "no sbopkg: skipped, completed" "skipped completed" "$(sb_result)"
assert_equal "no sbopkg: exit 0" 0 "${STATUS}"
assert_contains "no sbopkg: the reason is recorded" "not installed" "$(state_get reason_sbo)"
assert_equal "no sbopkg: the output says nothing about SBo" "" "$(both | grep -i sbo)"
assert_equal "no sbopkg: no journal line" 0 "$(grep -c "${TAB}sbo${TAB}" "$(run_dirs)/journal")"
assert_equal "no sbopkg: no sbo-results" no "$([ -e "$(run_dirs)/sbo-results" ] && echo yes || echo no)"

# --- no sbopkg, a run that fails before the step ---
sbo_new
ponce_commit
export SLACK_UPDATE_SBOPKG="${FIXTURE}/no-such-sbopkg"
program upgrade-all status 7
run_with $'y\n'
assert_equal "no sbopkg, failed run: exit 2" 2 "${STATUS}"
assert_equal "no sbopkg, failed run: the output says nothing about SBo" "" "$(both | grep -i sbo)"

# --- the real path under a separate root is never run ---
sbo_new
ponce_commit
unset SLACK_UPDATE_SBOPKG
run_with $'y\n'
assert_equal "real path, separate root: skipped, completed" "skipped completed" "$(sb_result)"
assert_equal "real path, separate root: exit 0" 0 "${STATUS}"
assert_equal "real path, separate root: the output says nothing about SBo" "" "$(both | grep -i sbo)"

# --- no _SBo package ---
sbo_new
ponce_commit
rm -f "${PKGS}"/*_SBo
run_with $'y\n'
assert_equal "no _SBo package: skipped, completed" "skipped completed" "$(sb_result)"
assert_equal "no _SBo package: no sbopkg call" "" "$(sb_calls)"
assert_contains "no _SBo package: the reason" "_SBo" "$(state_get reason_sbo)"
assert_equal "no _SBo package: the output says nothing about SBo" "" "$(both | grep -i sbo)"

# --- the run stopped, the kernel check failed ---
sbo_new
ponce_commit
program upgrade-all status 7
run_with $'y\n'
assert_equal "run stopped: skipped, failed" "skipped failed" "$(sb_result)"
assert_equal "run stopped: no sbopkg call" "" "$(sb_calls)"
assert_contains "run stopped: the reason names the step" "upgrade-all" "$(state_get reason_sbo)"
assert_equal "run stopped: the summary has the skipped row" 1 \
	"$(printf '%s\n' "${OUT}" | grep -cE '^  sbo +skipped')"
assert_equal "run stopped: the end is the one of upgrade-all" "upgrade-all failed 2" \
	"$(state_get step) $(state_get state) ${STATUS}"

sbo_new
ponce_commit
program upgrade-all run "$(kernel_script 7.4.0 0)"
run_with $'y\n'
assert_equal "kernel failed: skipped, failed" "skipped failed" "$(sb_result)"
assert_equal "kernel failed: no sbopkg call" "" "$(sb_calls)"
assert_contains "kernel failed: the reason" "kernel" "$(state_get reason_sbo)"

# --- the configuration ---
sbo_new
ponce_commit
sbo_conf REPO_NAME SBo
sbo_conf REPO_BRANCH master
run_with $'y\n'
assert_equal "unsupported pair: skipped, completed" "skipped completed" "$(sb_result)"
assert_equal "unsupported pair: sbo_skip is config" config "$(state_get sbo_skip)"
assert_equal "unsupported pair: exit 0" 0 "${STATUS}"
assert_equal "unsupported pair: no sbopkg call" "" "$(sb_calls)"
assert_contains "unsupported pair: the reason names the pair" "SBo master" "$(state_get reason_sbo)"
assert_contains "unsupported pair: the reason names the release" "-current" "$(state_get reason_sbo)"
assert_contains "unsupported pair: the output says so" "sbo: skipped (" "${OUT}"
assert_equal "unsupported pair: the summary has the skipped row" 1 \
	"$(printf '%s\n' "${OUT}" | grep -cE '^  sbo +skipped')"

sbo_new
ponce_commit
mkdir -p "${R}/root"
printf 'REPO_BRANCH=master\n' >"${R}/root/.sbopkg.conf"
run_with $'y\n'
assert_equal "root conf changes the pair: skipped" "skipped completed" "$(sb_result)"
assert_equal "root conf changes the pair: sbo_skip is config" config "$(state_get sbo_skip)"
assert_equal "root conf changes the pair: no sbopkg call" "" "$(sb_calls)"
assert_contains "root conf changes the pair: the reason names the file" "/root/.sbopkg.conf" \
	"$(state_get reason_sbo)"
assert_contains "root conf changes the pair: the reason names the pair" "SBo-git master" \
	"$(state_get reason_sbo)"

sbo_new
ponce_commit
mkdir -p "${R}/root"
printf 'QUEUEDIR=/x\n' >"${R}/root/.sbopkg.conf"
run_with $'y\n'
assert_equal "root conf fixes QUEUEDIR: skipped" "skipped completed" "$(sb_result)"
assert_equal "root conf fixes QUEUEDIR: sbo_skip is config" config "$(state_get sbo_skip)"
assert_equal "root conf fixes QUEUEDIR: no sbopkg call" "" "$(sb_calls)"
assert_contains "root conf fixes QUEUEDIR: the reason names QUEUEDIR" "QUEUEDIR" \
	"$(state_get reason_sbo)"

# The root file is read with HOME at root's home, in a clean environment.
sbo_new
ponce_commit
mkdir -p "${R}/root"
printf 'printf "%%s\\n" "$HOME" "${SLACK_UPDATE_TEST_MODE:-unset}" >%q/conf-env\n' "${FIXTURE}" \
	>"${R}/root/.sbopkg.conf"
run_with $'y\nn\n'
assert_equal "root conf: read with HOME at root's home, the environment cleared" \
	"${R}/root unset" "$(tr '\n' ' ' <"${FIXTURE}/conf-env" | sed 's/ $//')"
assert_equal "root conf: a file that only reads leaves the step going" declined \
	"$(state_get result_sbo)"

sbo_new
ponce_commit
mkdir -p "${R}/root/.sbopkg.conf"
run_with $'y\n'
assert_equal "unreadable root conf: failed, completed-with-warnings" "failed completed-with-warnings" \
	"$(sb_result)"
assert_contains "unreadable root conf: the reason names the file" "${R}/root/.sbopkg.conf" \
	"$(state_get reason_sbo)"
assert_equal "unreadable root conf: no sbopkg call" "" "$(sb_calls)"

# --- the sync ---
sbo_new
ponce_commit
sb_program r status 1
run_with $'y\n'
assert_equal "sync fails: failed, completed-with-warnings" "failed completed-with-warnings" "$(sb_result)"
assert_equal "sync fails: exit 1" 1 "${STATUS}"
assert_equal "sync fails: only the sync call" "-r" "$(sb_calls)"
assert_contains "sync fails: the reason has the exit code" "code 1" "$(state_get reason_sbo)"
assert_contains "sync fails: the warning is in the reason of the run" "SBo" "$(state_get reason)"
assert_equal "sync fails: the results of slackpkg stay" "done declined none" \
	"$(state_get result_update) $(state_get result_upgrade_all) $(state_get result_kernel)"

sbo_new
ponce_commit
sb_program r run "rm -rf '${LOCAL}' && mkdir -p '${R}/var/lib/sbopkg' && HOME='${FIXTURE}' git clone -q '${PONCE}' '${LOCAL}' &&
HOME='${FIXTURE}' git -C '${LOCAL}' -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m local"
run_with $'y\n'
assert_equal "sync not at remote: failed" "failed completed-with-warnings" "$(sb_result)"
assert_contains "sync not at remote: the reason" "the local copy is not at the remote head" \
	"$(state_get reason_sbo)"
assert_equal "sync not at remote: no question" "" "$(printf '%s\n' "${OUT}" | grep -F "${QUESTION}")"

sbo_new
ponce_commit
sb_program r run ":"
run_with $'y\n'
assert_equal "no local copy: failed" "failed completed-with-warnings" "$(sb_result)"

sbo_new
ponce_commit
sbo_repos_line "SBo-git current \"SBo git repository\" _SBo git file://${FIXTURE}/no-such-repository@current \"\""
sb_program r run "rm -rf '${LOCAL}' && mkdir -p '${R}/var/lib/sbopkg' && HOME='${FIXTURE}' git clone -q '${PONCE}' '${LOCAL}'"
run_with $'y\n'
assert_equal "remote head unreadable: failed" "failed completed-with-warnings" "$(sb_result)"
assert_contains "remote head unreadable: the reason" "remote head" "$(state_get reason_sbo)"

# --- nothing to build ---
sbo_new
ponce_commit
rm -f "${PKGS}"/fastfetch-* "${PKGS}"/nemo-fileroller-*
run_with $'y\n'
assert_equal "nothing: nothing, completed" "nothing completed" "$(sb_result)"
assert_equal "nothing: sbo_skip is empty" "" "$(state_get sbo_skip)"
assert_equal "nothing: exit 0" 0 "${STATUS}"
assert_equal "nothing: no question" "" "$(printf '%s\n' "${OUT}" | grep -F "${QUESTION}")"
assert_equal "nothing: only the sync call" "-r" "$(sb_calls)"

# --- declined, with the table ---
sbo_new
ponce_commit
run_with $'y\nn\n'
dir=$(run_dirs)
assert_equal "declined: declined, completed" "declined completed" "$(sb_result)"
assert_equal "declined: sbo_skip is empty" "" "$(state_get sbo_skip)"
assert_equal "declined: exit 0" 0 "${STATUS}"
assert_equal "declined: only the sync call" "-r" "$(sb_calls)"
assert_equal "declined: sbopkg -r had the empty queue directory of the run" \
	"-r${TAB}QUEUEDIR=${dir}/sbo-queue" "$(cat "${FAKE_SBOPKG_DIR}/calls.log")"
assert_equal "declined: the queue directory is empty" "" "$(ls -A "${dir}/sbo-queue")"
assert_equal "declined: the question was asked once" 1 \
	"$(printf '%s\n' "${OUT}" | grep -cF "${QUESTION}")"
table=$(printf '%s\n' "${OUT}" | sed -n '/^==> sbo$/,/Build and install/p')
assert_equal "declined: yyjson is rebuilt as a dependency of fastfetch" 1 \
	"$(printf '%s\n' "${table}" | grep -cE '^  yyjson +0\.10\.0-1 +0\.10\.0-1 +rebuilt as a dependency of fastfetch$')"
assert_equal "declined: fastfetch is an update" 1 \
	"$(printf '%s\n' "${table}" | grep -cE '^  fastfetch +2\.60-1 +2\.66\.1-1 +update$')"
assert_equal "declined: nemo-fileroller has a newer build" 1 \
	"$(printf '%s\n' "${table}" | grep -cE '^  nemo-fileroller +6\.0\.0-1 +6\.0\.0-2 +update$')"
assert_equal "declined: the order is the build order" "yyjson fastfetch nemo-fileroller" \
	"$(printf '%s\n' "${table}" | grep -E '^  [a-z]' | grep -v '^  NAME' | awk '{ print $1 }' | tr '\n' ' ' | sed 's/ $//')"
assert_contains "declined: the csb dependency is named" \
	"skipped nemo: installed from _csb (needed by nemo-fileroller)" "${table}"
assert_contains "declined: the reason" "declined" "$(state_get reason_sbo)"
assert_equal "declined: sbo_counts is not written" "" "$(state_get sbo_counts)"
assert_equal "declined: run-state does not keep the step" "" "$(state_get step)"
assert_equal "declined: the journal has one sbo line" 1 "$(grep -c "${TAB}sbo${TAB}" "${dir}/journal")"
assert_equal "declined: that line has seven fields" 7 \
	"$(grep "${TAB}sbo${TAB}" "${dir}/journal" | awk -F '\t' '{ print NF }')"
assert_equal "declined: the journal line has the command, exit code and result" \
	"sbopkg -r${TAB}0${TAB}declined" "$(grep "${TAB}sbo${TAB}" "${dir}/journal" | cut -f3,4,6)"
assert_equal "declined: sbo-results is empty, mode 644" "0 644" \
	"$(stat -c '%s %a' "${dir}/sbo-results")"
assert_contains "declined: the log of the sync is in the run directory" "sbopkg-sync.log" \
	"$(ls "${dir}")"
assert_equal "declined: the summary lists the step after kernel" "kernel sbo" \
	"$(printf '%s\n' "${OUT}" | grep -E '^  (kernel|sbo) ' | awk '{ print $1 }' | tr '\n' ' ' | sed 's/ $//')"

# --- the other notes ---
sbo_new
sbo_repo_pkg "${PONCE}" misc app 2.0 1 "libheld libnew %README% libblack libgone"
sbo_repo_pkg "${PONCE}" libraries libheld 1.0 1
sbo_repo_pkg "${PONCE}" libraries libnew 3.0 1
sbo_repo_pkg "${PONCE}" libraries libblack 1.0 1
sbo_repo_pkg "${PONCE}" misc solo 2.0 1 "" UNSUPPORTED
ponce_commit
sbo_pkg_add app 1.0 1 _SBo
sbo_pkg_add libheld 2.0 1 _SBo
sbo_pkg_add libblack 1.0 1 _SBo
sbo_pkg_add solo 1.0 1 _SBo
printf 'libblack\n' >"${CY_SBO_ETC}/blacklist"
run_with $'y\nn\n'
table=$(printf '%s\n' "${OUT}" | sed -n '/^==> sbo$/,/Build and install/p')
assert_contains "notes: held" "held libheld: installed newer than SBo (needed by app)" "${table}"
assert_contains "notes: blacklisted" "blacklisted libblack (needed by app)" "${table}"
assert_contains "notes: README" "see the README of app" "${table}"
assert_contains "notes: missing dependency" "not built: app: missing dependency libgone" "${table}"
assert_contains "notes: not for this architecture" "not built: solo: not for this architecture" "${table}"
assert_equal "notes: libnew is not built, as app is not" 0 \
	"$(printf '%s\n' "${table}" | grep -cE '^  libnew ')"
assert_equal "notes: still declined" declined "$(state_get result_sbo)"

# --- the answers ---
sbo_new
ponce_commit
run_with $'y\nx\nn\n'
assert_equal "wrong key then n: declined" declined "$(state_get result_sbo)"
assert_equal "wrong key then n: asked twice" 2 "$(printf '%s\n' "${OUT}" | grep -oF "${QUESTION}" | wc -l)"
assert_contains "wrong key then n: told to answer y or n" "Please answer y or n." "${OUT}"

sbo_new
ponce_commit
run_with $'y\n'
assert_equal "end of input: declined, completed" "declined completed" "$(sb_result)"
assert_equal "end of input: exit 0" 0 "${STATUS}"

# --- yes: building is Task 8's ---
sbo_new
ponce_commit
run_with $'y\ny\n'
assert_equal "yes: skipped for now, completed" "skipped completed" "$(sb_result)"
assert_equal "yes: sbo_skip is empty for the placeholder" "" "$(state_get sbo_skip)"
assert_contains "yes: the reason" "not implemented" "$(state_get reason_sbo)"
assert_equal "yes: no -d or -i call" "-r" "$(sb_calls)"
assert_equal "yes: every package skipped in sbo_counts" "0,0,0,3" "$(state_get sbo_counts)"

# A second run clears what the first left.
next_run
run_with $'y\nn\n'
assert_equal "second run: declined, not the old result" declined "$(state_get result_sbo)"
assert_equal "second run: sbo_counts cleared" "" "$(state_get sbo_counts)"
assert_equal "second run: sbo_skip cleared" "" "$(state_get sbo_skip)"
assert_equal "second run: the old reason is gone" 0 "$(grep -c 'not implemented' "${STATE}")"

# --- every update blocked ---
sbo_new
ponce_commit
uname_x86_64
sbo_repo_pkg "${PONCE}" desktop fastfetch 2.66.1 1 "" "" UNSUPPORTED
rm -f "${PKGS}"/nemo-fileroller-*
ponce_commit
run_with $'y\ny\n'
assert_equal "every update blocked: skipped, completed" "skipped completed" "$(sb_result)"
assert_equal "every update blocked: sbo_skip is blocked" blocked "$(state_get sbo_skip)"
assert_equal "every update blocked: exit 0" 0 "${STATUS}"
assert_contains "every update blocked: the reason" "no SBo update can be built" "$(state_get reason_sbo)"
assert_contains "every update blocked: the line is shown" "not built: fastfetch: not for this architecture" "${OUT}"
assert_equal "every update blocked: no question" "" "$(printf '%s\n' "${OUT}" | grep -F "${QUESTION}")"
assert_equal "every update blocked: no warning" 0 "$(grep -c 'SBo' <<<"$(state_get reason)")"

# --- a dependency loop ---
sbo_new
sbo_repo_pkg "${PONCE}" misc loopa 2.0 1 loopb
sbo_repo_pkg "${PONCE}" misc loopb 1.0 1 loopa
ponce_commit
sbo_pkg_add loopa 1.0 1 _SBo
run_with $'y\n'
assert_equal "loop: failed, completed-with-warnings" "failed completed-with-warnings" "$(sb_result)"
assert_equal "loop: sbo_skip is empty" "" "$(state_get sbo_skip)"
assert_contains "loop: the reason names loopa" "loopa" "$(state_get reason_sbo)"
assert_contains "loop: the reason names loopb" "loopb" "$(state_get reason_sbo)"
assert_equal "loop: no question" "" "$(printf '%s\n' "${OUT}" | grep -F "${QUESTION}")"

# A signal while the build set is worked out: uname -m, which only the build
# set calls, leaves the mark of a signal.
sbo_new
sbo_repo_pkg "${PONCE}" misc loopa 2.0 1 loopb
sbo_repo_pkg "${PONCE}" misc loopb 1.0 1 loopa
ponce_commit
sbo_pkg_add loopa 1.0 1 _SBo
uname_x86_64 signal
run_with $'y\n'
assert_equal "signal in the build set: cancelled" "cancelled completed-with-warnings" "$(sb_result)"
assert_contains "signal in the build set: the reason says where" "build set" "$(state_get reason_sbo)"

# --- a signal during sbopkg -r ---
sbo_new
ponce_commit
export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
sb_program r sleep 10
printf 'y\n' >"${FIXTURE}/answers"
set -m
"${SLACK_UPDATE_ROOT_PHASE_BUILT}" run <"${FIXTURE}/answers" >"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" &
BG=$!
set +m
for i in $(seq 1 100); do
	[ -n "$(sb_calls)" ] && break
	sleep 0.1
done
sleep 0.3
kill -INT -- "-${BG}"
wait "${BG}"
STATUS=$?
assert_equal "signal in sbopkg -r: cancelled, completed with warnings" \
	"cancelled completed-with-warnings" "$(sb_result)"
assert_equal "signal in sbopkg -r: exit 1" 1 "${STATUS}"
assert_contains "signal in sbopkg -r: the reason says where" "sbopkg -r" "$(state_get reason_sbo)"
assert_equal "signal in sbopkg -r: flatpak-system skipped" skipped "$(state_get result_flatpak_system)"
assert_equal "signal in sbopkg -r: the journal says cancelled" cancelled \
	"$(awk -F '\t' '$2 == "sbo" { print $6 }' "$(run_dirs)/journal")"

# --- a signal at the question ---
sbo_new
ponce_commit
export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
mkfifo "${FIXTURE}/in"
exec 5<>"${FIXTURE}/in"
printf 'y\n' >&5
set -m
"${SLACK_UPDATE_ROOT_PHASE_BUILT}" run <"${FIXTURE}/in" >"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" 5>&- &
BG=$!
set +m
for i in $(seq 1 100); do
	grep -qF "${QUESTION}" "${FIXTURE}/bg.out" 2>/dev/null && break
	sleep 0.1
done
sleep 0.3
assert_equal "at the question run-state records the step" "in-progress sbo" \
	"$(state_get state) $(state_get step)"
kill -INT -- "-${BG}"
wait "${BG}"
STATUS=$?
exec 5>&-
assert_equal "signal at the question: cancelled, completed with warnings" \
	"cancelled completed-with-warnings" "$(sb_result)"
assert_equal "signal at the question: exit 1" 1 "${STATUS}"
assert_equal "signal at the question: the run did not stop at a step" "" "$(state_get step)"
assert_contains "signal at the question: the warning" "the SBo upgrade was cancelled" "$(state_get reason)"
assert_equal "signal at the question: the release is recorded" "current current" \
	"$(state_get last_release_installed) $(state_get last_release_mirror)"
assert_equal "signal at the question: flatpak-system skipped" skipped "$(state_get result_flatpak_system)"
assert_contains "signal at the question: flatpak-system names the SBo step" "SBo" \
	"$(state_get reason_flatpak_system)"
assert_equal "signal at the question: no -d or -i call" "-r" "$(sb_calls)"
assert_equal "signal at the question: the journal says cancelled" cancelled \
	"$(awk -F '\t' '$2 == "sbo" { print $6 }' "$(run_dirs)/journal")"

finish
