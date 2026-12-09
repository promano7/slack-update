#!/bin/bash
#
# Tests of the sbo step of the root phase run: the skip conditions, root's
# sbopkg configuration, the sync with sbopkg -r and its check against the
# remote head, the build set, the question, the download and build passes and
# the judgement of each package. The fake
# sbopkg is programmed per call; the real sbopkg is never run, and the
# repository of Ponce is a local git repository.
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
sbo_repo_pkg "${PONCE}" misc app2 2.0 1 libbad
sbo_repo_pkg "${PONCE}" libraries libbad 1.0-rc1 1
ponce_commit
sbo_pkg_add app 1.0 1 _SBo
sbo_pkg_add app2 1.0 1 _SBo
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
assert_contains "notes: version not recognised" "not built: libbad: version not recognised" "${table}"
assert_contains "notes: what needs it" "not built: app2 needs libbad" "${table}"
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

# --- yes: the download pass, the build pass and the judgement ---

# src_pkg CATEGORY NAME VERSION BUILD [REQUIRES] - add NAME to the repository
# of Ponce with one source, https://example.invalid/src/NAME-VERSION.tar.gz,
# whose MD5SUM is the one of the text "source of NAME-VERSION".
src_pkg() {
	local sum
	sbo_repo_pkg "${PONCE}" "$1" "$2" "$3" "$4" "${5:-}" "https://example.invalid/src/$2-$3.tar.gz"
	sum=$(printf 'source of %s-%s\n' "$2" "$3" | md5sum | cut -d ' ' -f 1)
	sed -i "s/^MD5SUM=.*/MD5SUM=\"${sum}\"/" "${PONCE}/$1/$2/$2.info"
}

# sb_ok NAME VERSION BUILD - program the fake sbopkg for NAME: -d puts the
# source of src_pkg into SRCDIR, -i installs NAME-VERSION-x86_64-BUILD_SBo in
# place of the installed NAME.
sb_ok() {
	sb_program "d.$1" run "mkdir -p '${SRC}' && printf 'source of %s-%s\\n' '$1' '$2' >'${SRC}/$1-$2.tar.gz'"
	sb_program "i.$1" run "find '${PKGS}' -name '$1-*_SBo' -delete && printf 'PACKAGE NAME:  %s\\nFILE LIST:\\n' '$1-$2-x86_64-$3_SBo' >'${PKGS}/$1-$2-x86_64-$3_SBo'"
}

# build_new - a run fixture for the passes: A (update 1.0-1 to 2.0-1) requires
# B (_SBo, rebuilt at 1.0-1) and C (installed from csb), Z (update 1.0-1 to
# 1.1-1) has a README note and no dependency. Every package database entry is
# old, and the fake sbopkg downloads and installs each package.
build_new() {
	sbo_new
	rm -f "${PKGS}"/fastfetch-* "${PKGS}"/yyjson-* "${PKGS}"/nemo-fileroller-*
	SRC=${R}/var/cache/sbopkg
	src_pkg misc A 2.0 1 "B C"
	src_pkg libraries B 1.0 1
	src_pkg misc Z 1.1 1 "%README%"
	ponce_commit
	sbo_pkg_add A 1.0 1 _SBo
	sbo_pkg_add B 1.0 1 _SBo
	sbo_pkg_add Z 1.0 1 _SBo
	sbo_pkg_add C 3.0 1 _csb
	touch -d '2026-01-01 00:00:00' "${PKGS}"/*
	sb_ok A 2.0 1
	sb_ok B 1.0 1
	sb_ok Z 1.1 1
}

# b_x86_64 - give B two sources for x86_64, the first a URL with a query,
# whose files hold "one" and "two".
b_x86_64() {
	local info=${PONCE}/libraries/B/B.info sum1 sum2
	sum1=$(printf 'one\n' | md5sum | cut -d ' ' -f 1)
	sum2=$(printf 'two\n' | md5sum | cut -d ' ' -f 1)
	grep -v -e '^DOWNLOAD_x86_64=' -e '^MD5SUM_x86_64=' "${info}" >"${info}.new"
	printf 'DOWNLOAD_x86_64="https://example.invalid/get?code=1&filename=b.zip \\\n  https://example.invalid/b-two.tar.gz"\n' \
		>>"${info}.new"
	printf 'MD5SUM_x86_64="%s \\\n  %s"\n' "${sum1}" "${sum2}" >>"${info}.new"
	mv "${info}.new" "${info}"
	ponce_commit
}

# rows - the lines of sbo-results of the last run.
rows() {
	cat "$(run_dirs | tail -n 1)/sbo-results"
}

# row NAME - the package line of NAME in sbo-results (not a note).
row() {
	rows | awk -F '\t' -v n="$1" '$1 == n && $5 != "note"'
}

# field NAME N - field N of the package line of NAME.
field() {
	row "$1" | cut -f "$2"
}

# results - NAME:RESULT of each package line, in order, on one line.
results() {
	rows | awk -F '\t' '$5 != "note" { printf "%s%s:%s", sep, $1, $5; sep = " " }'
}

# signal_text - the text of a fake call that leaves the mark of a signal in
# the run directory.
signal_text() {
	# shellcheck disable=SC2016 # the text is the fake's
	printf ': >"$(ls -d %q/run-* | tail -n 1)/signal"' "${LOGS}"
}

build_new
sb_program d.B stdout $'Downloading B\n'
sb_program i.B stdout $'Building B\n'
run_with $'y\ny\n'
dir=$(run_dirs)
assert_equal "all built: done, completed" "done completed" "$(sb_result)"
assert_equal "all built: exit 0" 0 "${STATUS}"
assert_equal "all built: sbo_counts" "3,0,0,0" "$(state_get sbo_counts)"
assert_equal "all built: sbo_skip is empty" "" "$(state_get sbo_skip)"
assert_equal "all built: every package done, in the build order" "B:done A:done Z:done" "$(results)"
assert_equal "all built: the line of B" \
	"B${TAB}1.0-1${TAB}1.0-1${TAB}rebuilt as a dependency of A${TAB}done${TAB}-${TAB}sbo-B.log" "$(row B)"
assert_equal "all built: the line of A" \
	"A${TAB}1.0-1${TAB}2.0-1${TAB}update${TAB}done${TAB}-${TAB}sbo-A.log" "$(row A)"
assert_equal "all built: the note of the csb dependency" \
	"C${TAB}-${TAB}-${TAB}skipped${TAB}note${TAB}installed from _csb${TAB}-" \
	"$(rows | awk -F '\t' '$1 == "C"')"
assert_equal "all built: the note of the README" \
	"Z${TAB}-${TAB}-${TAB}readme${TAB}note${TAB}see the README of Z${TAB}-" \
	"$(rows | awk -F '\t' '$1 == "Z" && $5 == "note"')"
assert_equal "all built: seven fields, none empty" 0 \
	"$(rows | awk -F '\t' 'NF != 7 || /\t\t/ || /^\t/ || /\t$/' | wc -l)"
assert_equal "all built: the calls, every -d before the first -i, -i in the build order" \
	"-r|-B -e stop -d B|-B -e stop -d A|-B -e stop -d Z|-B -e stop -i B|-B -e stop -i A|-B -e stop -i Z" \
	"$(sb_calls | paste -sd '|')"
assert_equal "all built: every call had the empty queue directory of the run" 7 \
	"$(grep -c "${TAB}QUEUEDIR=${dir}/sbo-queue\$" "${FAKE_SBOPKG_DIR}/calls.log")"
assert_equal "all built: the queue directory is still empty" "" "$(ls -A "${dir}/sbo-queue")"
# shellcheck disable=SC2012 # the names are the tool's own and have no blanks
assert_equal "all built: the logs of the packages" "sbo-A.log sbo-B.log sbo-Z.log" \
	"$(cd "${dir}" && ls sbo-?.log | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all built: the log of B has both calls" "Downloading B|Building B" \
	"$(grep -e '^Downloading B' -e '^Building B' "${dir}/sbo-B.log" | paste -sd '|')"
assert_equal "all built: no call log left" no "$([ -e "${dir}/sbo-call.log" ] && echo yes || echo no)"
assert_equal "all built: two journal lines per package" 6 "$(grep -c "${TAB}sbo:[ABZ]${TAB}" "${dir}/journal")"
assert_equal "all built: the journal lines of B" \
	"sbo:B${TAB}sbopkg -B -e stop -d B${TAB}0${TAB}done|sbo:B${TAB}sbopkg -B -e stop -i B${TAB}0${TAB}done" \
	"$(grep "${TAB}sbo:B${TAB}" "${dir}/journal" | cut -f2,3,4,6 | paste -sd '|')"
assert_equal "all built: every sbo journal line has seven fields" 7 \
	"$(grep "${TAB}sbo" "${dir}/journal" | awk -F '\t' '{ print NF }' | sort -u)"
assert_equal "all built: the sbo line counts the packages changed" "done${TAB}3" \
	"$(grep "${TAB}sbo${TAB}" "${dir}/journal" | cut -f6,7)"
assert_contains "all built: the reason" "3 of 3" "$(state_get reason_sbo)"
assert_contains "all built: the output has the result" "sbo: done (" "${OUT}"

# A second run clears what the first left: everything is built now.
next_run
run_with $'y\n'
assert_equal "second run: nothing, not the old result" nothing "$(state_get result_sbo)"
assert_equal "second run: sbo_counts cleared" "" "$(state_get sbo_counts)"
assert_equal "second run: sbo_skip cleared" "" "$(state_get sbo_skip)"
assert_equal "second run: sbo-results is empty" 0 "$(rows | wc -l)"

# A blocked update beside a set that is built: the step is done, the blocked
# name has its skipped line.
build_new
sbo_repo_pkg "${PONCE}" misc solo 2.0 1 "" UNSUPPORTED
ponce_commit
sbo_pkg_add solo 1.0 1 _SBo
run_with $'y\ny\n'
assert_equal "a blocked update beside: done" done "$(state_get result_sbo)"
assert_equal "a blocked update beside: sbo_counts" "3,0,0,1" "$(state_get sbo_counts)"
assert_equal "a blocked update beside: its line" "skipped not for this architecture -" \
	"$(row solo | cut -f5-7 | tr '\t' ' ')"
assert_contains "a blocked update beside: the reason" "3 of 3 SBo packages built; 1 could not be built" \
	"$(state_get reason_sbo)"
assert_equal "a blocked update beside: no call for it" 0 "$(sb_calls | grep -c ' solo$')"

# --- B does not build ---
build_new
sb_program i.B run ":"
sb_program i.B status 1
run_with $'y\ny\n'
assert_equal "B fails: incomplete, completed with warnings" "incomplete completed-with-warnings" "$(sb_result)"
assert_equal "B fails: exit 1" 1 "${STATUS}"
assert_equal "B fails: B failed, A skipped, Z done" "B:failed A:skipped Z:done" "$(results)"
assert_equal "B fails: A needs B" "needs B" "$(field A 6)"
assert_contains "B fails: the reason of B" "not installed" "$(field B 6)"
assert_equal "B fails: the log of B" sbo-B.log "$(field B 7)"
assert_equal "B fails: the log of A is its download" sbo-A.log "$(field A 7)"
assert_equal "B fails: no -i A" 0 "$(sb_calls | grep -c -- '-i A$')"
assert_equal "B fails: A was downloaded" 1 "$(sb_calls | grep -c -- '-d A$')"
assert_equal "B fails: sbo_counts" "1,1,0,1" "$(state_get sbo_counts)"
assert_equal "B fails: sbo_skip is empty" "" "$(state_get sbo_skip)"
assert_contains "B fails: the warning is in the reason of the run" "SBo" "$(state_get reason)"
assert_equal "B fails: the results of slackpkg and the kernel stay" "done declined none" \
	"$(state_get result_update) $(state_get result_upgrade_all) $(state_get result_kernel)"
assert_equal "B fails: the journal says failed for -i B" "1${TAB}failed${TAB}0" \
	"$(grep "${TAB}sbo:B${TAB}sbopkg -B -e stop -i B${TAB}" "$(run_dirs)/journal" | cut -f4,6,7)"

# --- exit 0 and no entry: judged from the package database ---
build_new
sb_program i.Z run ":"
run_with $'y\ny\n'
assert_equal "exit 0, no entry: Z failed" "B:done A:done Z:failed" "$(results)"
assert_equal "exit 0, no entry: incomplete" incomplete "$(state_get result_sbo)"

# --- the same version rebuilt: the entry must be newer than the stamp ---
build_new
sb_program i.B run "touch -d '2026-01-01 00:00:00' '${PKGS}/B-1.0-x86_64-1_SBo'"
run_with $'y\ny\n'
assert_equal "B entry not rewritten: B failed, A skipped" "B:failed A:skipped Z:done" "$(results)"

# --- the download fails ---
build_new
sb_program d.B run ":"
run_with $'y\ny\n'
assert_equal "download fails: B without source, A skipped, Z done" "B:source-missing A:skipped Z:done" \
	"$(results)"
assert_contains "download fails: the reason names the URL" "https://example.invalid/src/B-1.0.tar.gz" \
	"$(field B 6)"
assert_contains "download fails: the reason names SRCDIR" "${SRC}" "$(field B 6)"
assert_equal "download fails: A needs B" "needs B" "$(field A 6)"
assert_equal "download fails: A has no log" - "$(field A 7)"
assert_equal "download fails: no -d A, no -i A or B" 0 \
	"$(sb_calls | grep -c -e '-d A$' -e '-i A$' -e '-i B$')"
assert_equal "download fails: sbo_counts" "1,0,1,1" "$(state_get sbo_counts)"
assert_equal "download fails: incomplete" incomplete "$(state_get result_sbo)"
assert_equal "download fails: the journal says source-missing for -d B" source-missing \
	"$(grep "${TAB}sbo:B${TAB}" "$(run_dirs)/journal" | cut -f6)"

# The exit code of -d does not count: a file with other content.
build_new
sb_program d.B run "mkdir -p '${SRC}' && echo other >'${SRC}/B-1.0.tar.gz'"
run_with $'y\ny\n'
assert_equal "wrong checksum: B without source" "B:source-missing A:skipped Z:done" "$(results)"
assert_contains "wrong checksum: the reason says so" "MD5" "$(field B 6)"

# The download of this architecture, two sources, and a URL with a query:
# the file is the last part of the URL as it is.
build_new
uname_x86_64
b_x86_64
sb_program d.B run "mkdir -p '${SRC}' && echo one >'${SRC}/get?code=1&filename=b.zip' && echo two >'${SRC}/b-two.tar.gz'"
run_with $'y\ny\n'
assert_equal "x86_64 sources with a query: B done" "B:done A:done Z:done" "$(results)"

build_new
uname_x86_64
b_x86_64
sb_program d.B run "mkdir -p '${SRC}' && echo one >'${SRC}/get?code=1&filename=b.zip' && echo one >'${SRC}/b-two.tar.gz'"
run_with $'y\ny\n'
assert_equal "x86_64 sources, the second sum wrong: B without source" "B:source-missing A:skipped Z:done" \
	"$(results)"
assert_contains "x86_64 sources, the second sum wrong: the reason names the second URL" \
	"https://example.invalid/b-two.tar.gz" "$(field B 6)"
assert_equal "x86_64 sources, the second sum wrong: not the first" 0 \
	"$(field B 6 | grep -c 'filename=b.zip')"
export SLACK_UPDATE_UNAME="${tests_dir}/fake-uname.sh"

# --- a /download URL: the name sbopkg gives, or the one the server gave ---

# b_download - make the source of B a SourceForge style URL ending in
# /download, with the sum of src_pkg.
b_download() {
	sed -i 's|^DOWNLOAD=.*|DOWNLOAD="https://sourceforge.net/projects/b/files/B-1.0.tar.gz/download"|' \
		"${PONCE}/libraries/B/B.info"
	ponce_commit
}

build_new
b_download
run_with $'y\ny\n'
assert_equal "/download URL, stored as sbopkg names it: done" "B:done A:done Z:done" "$(results)"

build_new
b_download
sb_program d.B run "mkdir -p '${SRC}' && printf 'source of B-1.0\\n' >'${SRC}/download'"
run_with $'y\ny\n'
assert_equal "/download URL, stored under the name of the server: the one new file with the sum" \
	"B:done A:done Z:done" "$(results)"

build_new
b_download
sb_program d.B run "mkdir -p '${SRC}' && printf 'source of B-1.0\\n' >'${SRC}/download' && cp '${SRC}/download' '${SRC}/copy'"
run_with $'y\ny\n'
assert_equal "/download URL, two new files with the sum: no source" "B:source-missing A:skipped Z:done" \
	"$(results)"
assert_contains "/download URL, two new files: the reason names the URL" \
	"https://sourceforge.net/projects/b/files/B-1.0.tar.gz/download" "$(field B 6)"

# --- the kernel changed in this run: decided with the build set ---
build_new
sbo_pkg_add B 1.0 1 _SBo lib/modules/7.3.6/x.ko
touch -d '2026-01-01 00:00:00' "${PKGS}"/*
program upgrade-all run "$(kernel_script 7.4.0 1)"
run_with $'y\ny\n'
table=$(printf '%s\n' "${OUT}" | sed -n '/^==> sbo$/,/Build and install/p')
assert_equal "kernel changed: the kernel check passed with a restart" "ok 1" \
	"$(state_get result_kernel) $(state_get restart_needed)"
assert_equal "kernel changed: Z done, A and B skipped" "Z:done A:skipped B:skipped" "$(results)"
assert_equal "kernel changed: B is restart first" "restart first" "$(field B 6)"
assert_equal "kernel changed: A needs B" "needs B" "$(field A 6)"
assert_contains "kernel changed: the table says B waits for a restart" "not built: B: restart first" "${table}"
assert_contains "kernel changed: the table says A needs B" "not built: A needs B" "${table}"
assert_equal "kernel changed: only Z in the build order" 0 \
	"$(printf '%s\n' "${table}" | grep -cE '^  [AB] ')"
assert_equal "kernel changed: no call for B or A" 0 "$(sb_calls | grep -c -e ' B$' -e ' A$')"
assert_equal "kernel changed: done, the set is built" done "$(state_get result_sbo)"
assert_equal "kernel changed: sbo_counts" "1,0,0,2" "$(state_get sbo_counts)"

# Every update waits for the restart: the all-blocked skip, no question.
build_new
sbo_pkg_add B 1.0 1 _SBo lib/modules/7.3.6/x.ko
rm -f "${PKGS}"/Z-*
touch -d '2026-01-01 00:00:00' "${PKGS}"/*
program upgrade-all run "$(kernel_script 7.4.0 1)"
run_with $'y\ny\n'
assert_equal "kernel changed, all blocked: skipped, blocked" "skipped blocked" \
	"$(state_get result_sbo) $(state_get sbo_skip)"
assert_equal "kernel changed, all blocked: no question" "" "$(printf '%s\n' "${OUT}" | grep -F "${QUESTION}")"
assert_equal "kernel changed, all blocked: only the sync call" "-r" "$(sb_calls)"
assert_equal "kernel changed, all blocked: the lines" "A:skipped B:skipped" "$(results)"
assert_equal "kernel changed, all blocked: B is restart first" "restart first" "$(field B 6)"

# Without a new kernel the module rule does not apply.
build_new
sbo_pkg_add B 1.0 1 _SBo lib/modules/7.3.6/x.ko
touch -d '2026-01-01 00:00:00' "${PKGS}"/*
run_with $'y\ny\n'
assert_equal "modules, no new kernel: every package done" "B:done A:done Z:done" "$(results)"

# A restart pending from an earlier run: no kernel change in this run, but the
# running kernel is not the installed one.
build_new
sbo_pkg_add B 1.0 1 _SBo lib/modules/7.3.6/x.ko
touch -d '2026-01-01 00:00:00' "${PKGS}"/*
export FAKE_UNAME_R=7.2.0
run_with $'y\ny\n' --accepted=reboot-pending
export FAKE_UNAME_R=7.3.4
table=$(printf '%s\n' "${OUT}" | sed -n '/^==> sbo$/,/Build and install/p')
assert_equal "restart pending: no kernel change in this run" "none 0" \
	"$(state_get result_kernel) $(state_get restart_needed)"
assert_equal "restart pending: Z done, A and B skipped" "Z:done A:skipped B:skipped" "$(results)"
assert_equal "restart pending: B is restart first" "restart first" "$(field B 6)"
assert_contains "restart pending: the table says B waits for a restart" "not built: B: restart first" "${table}"
assert_equal "restart pending: no call for B or A" 0 "$(sb_calls | grep -c -e ' B$' -e ' A$')"

# A kernel-module package: its version carries the kernel it is built for
# (7.1.3_7.3.4), compared without it, and the new one, 7.1.4_7.3.4, is done.
build_new
src_pkg system V 7.1.4 1
ponce_commit
sbo_pkg_add V 7.1.3_7.3.4 1 _SBo lib/modules/7.3.4/misc/v.ko
touch -d '2026-01-01 00:00:00' "${PKGS}"/*
sb_ok V 7.1.4 1
sb_program i.V run "find '${PKGS}' -name 'V-*_SBo' -delete && printf 'PACKAGE NAME:  V-7.1.4_7.3.4-x86_64-1_SBo\\nFILE LIST:\\nlib/modules/7.3.4/misc/v.ko\\n' >'${PKGS}/V-7.1.4_7.3.4-x86_64-1_SBo'"
run_with $'y\ny\n'
assert_equal "kernel-module package: the update is built" "7.1.3_7.3.4-1 7.1.4-1" "$(field V 2) $(field V 3)"
assert_equal "kernel-module package: done" done "$(field V 5)"
assert_equal "kernel-module package: the step is done" done "$(state_get result_sbo)"

# --- nothing built ---
build_new
sb_program i.B run ":"
sb_program i.Z run ":"
sb_program i.Z status 2
run_with $'y\ny\n'
assert_equal "nothing built: failed, completed with warnings" "failed completed-with-warnings" "$(sb_result)"
assert_equal "nothing built: the results" "B:failed A:skipped Z:failed" "$(results)"
assert_equal "nothing built: sbo_counts" "0,2,0,1" "$(state_get sbo_counts)"
assert_equal "nothing built: sbo_skip is empty" "" "$(state_get sbo_skip)"
assert_equal "nothing built: the results of slackpkg and the kernel stay" "declined none" \
	"$(state_get result_upgrade_all) $(state_get result_kernel)"

# --- another sbopkg is running ---
build_new
mkdir -p "${R}/var/run"
echo 1 >"${R}/var/run/sbopkg.pid"
sb_program d.A run ":"
sb_program d.A stdout $'ERROR\nAnother instance of sbopkg appears to be running with process id 1.\n'
sb_program d.A status 1
run_with $'y\ny\n'
assert_equal "lock: failed, completed with warnings" "failed completed-with-warnings" "$(sb_result)"
assert_contains "lock: the reason" "Another instance of sbopkg appears to be running" "$(state_get reason_sbo)"
assert_equal "lock: no later call" "-r|-B -e stop -d B|-B -e stop -d A" "$(sb_calls | paste -sd '|')"
assert_equal "lock: A failed, the others skipped" "B:skipped A:failed Z:skipped" "$(results)"
assert_equal "lock: the lockfile stays" 1 "$(cat "${R}/var/run/sbopkg.pid")"
assert_equal "lock: sbo_counts" "0,1,0,2" "$(state_get sbo_counts)"

# --- a signal during sbopkg -i Z ---
build_new
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
sb_program i.Z run "$(signal_text)"
run_with $'y\ny\n'
assert_equal "signal in -i Z: cancelled, completed with warnings" "cancelled completed-with-warnings" \
	"$(sb_result)"
assert_equal "signal in -i Z: exit 1" 1 "${STATUS}"
assert_equal "signal in -i Z: Z skipped, the others done" "B:done A:done Z:skipped" "$(results)"
assert_contains "signal in -i Z: Z was stopped by a signal" "signal" "$(field Z 6)"
assert_contains "signal in -i Z: the reason says where" "sbopkg -i Z" "$(state_get reason_sbo)"
assert_equal "signal in -i Z: sbo_counts" "2,0,0,1" "$(state_get sbo_counts)"
assert_equal "signal in -i Z: flatpak-system skipped" skipped "$(state_get result_flatpak_system)"
assert_contains "signal in -i Z: flatpak-system names the SBo step" "SBo" \
	"$(state_get reason_flatpak_system)"
assert_equal "signal in -i Z: flatpak was not called" no \
	"$([ -s "${FAKE_FLATPAK_DIR}/calls.log" ] && echo yes || echo no)"
assert_equal "signal in -i Z: the journal says cancelled for -i Z" cancelled \
	"$(grep "${TAB}sbo:Z${TAB}sbopkg -B -e stop -i Z${TAB}" "$(run_dirs)/journal" | cut -f6)"
unset SLACK_UPDATE_FLATPAK FAKE_FLATPAK_DIR

# A signal during sbopkg -i Z, after Z was installed: Z is done.
build_new
sb_program i.Z run "find '${PKGS}' -name 'Z-*_SBo' -delete && printf 'PACKAGE NAME:  Z-1.1-x86_64-1_SBo\\nFILE LIST:\\n' >'${PKGS}/Z-1.1-x86_64-1_SBo' && $(signal_text)"
run_with $'y\ny\n'
assert_equal "signal in -i Z after the install: cancelled" cancelled "$(state_get result_sbo)"
assert_equal "signal in -i Z after the install: every package done" "B:done A:done Z:done" "$(results)"
assert_equal "signal in -i Z after the install: sbo_counts" "3,0,0,0" "$(state_get sbo_counts)"
assert_equal "signal in -i Z after the install: the journal says done, changed" "done 1" \
	"$(grep "${TAB}sbo:Z${TAB}sbopkg -B -e stop -i Z${TAB}" "$(run_dirs)/journal" | cut -f6,7 | tr '\t' ' ')"

# A signal during -d: nothing is built.
build_new
sb_program d.A run "$(signal_text)"
run_with $'y\ny\n'
assert_equal "signal in -d A: cancelled" cancelled "$(state_get result_sbo)"
assert_equal "signal in -d A: no -i call" 0 "$(sb_calls | grep -c -- '-i ')"
assert_equal "signal in -d A: every package skipped" "B:skipped A:skipped Z:skipped" "$(results)"

# --- SRCDIR must be absolute ---
sbo_new
ponce_commit
sbo_conf SRCDIR var/cache/sbopkg
run_with $'y\n'
assert_equal "relative SRCDIR: skipped" "skipped completed" "$(sb_result)"
assert_equal "relative SRCDIR: sbo_skip is config" config "$(state_get sbo_skip)"
assert_contains "relative SRCDIR: the reason" "SRCDIR" "$(state_get reason_sbo)"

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
assert_equal "every update blocked: the skipped line" \
	"fastfetch${TAB}2.60-1${TAB}2.66.1-1${TAB}update${TAB}skipped${TAB}not for this architecture${TAB}-" \
	"$(row fastfetch)"
assert_equal "every update blocked: sbo_counts" "0,0,0,1" "$(state_get sbo_counts)"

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
