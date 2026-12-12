#!/bin/bash
#
# Tests of the csb step of the root phase run: the skip conditions, the
# branch, the free space, root's own checkout and its sync against the remote
# head, the build set and its table, the check of the tmux clients, the
# question, and the builds: install, judgement, results and csb-built. The
# csb repository is a local git repository reached by file://; its
# SlackBuilds are fakes (tests/csb-fixture.sh) and upgradepkg is
# tests/fake-upgradepkg.sh: no real SlackBuild and no real upgradepkg is run.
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
# shellcheck source=tests/csb-fixture.sh
. "${tests_dir}/csb-fixture.sh"
trap 'run_lock_release; fixture_cleanup; sbo_fixture_cleanup' EXIT

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

TAB=$'\t'
OLD_TOP="Thu Nov 12 20:00:00 UTC 2026"
NEW_ENTRY="a/foo-1.1-x86_64-1.txz:  Upgraded."
QUESTION="Build and install these packages? [y/n]"
BASE_PATH=${PATH}
REAL_GIT=$(command -v git)
GIT_SPEED="-c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60"

# The fixture helpers below are copies of those of tests/test-cycle-sbo.sh.

# new_run - a fresh fixture in which a run with the answer "y" to the
# ChangeLog question ends completed.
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

# both - the standard output and standard error of the last run.
both() {
	printf '%s\n%s\n' "${OUT}" "${ERR}"
}

# --- helpers of this file ---

# csb_new - a new run fixture with the csb repository CSB on master and its
# default packages. BUILD_ORDER is cinnamon-desktop muffin xapp cinnamon, then
# cinnamon-sounds, added by a second commit; csb-built names the first commit
# (FIRST). Installed: cinnamon-desktop is current, muffin has an update, xapp
# is from SBo, cinnamon is current and caribou is a _csb package csb dropped.
# The fake tmux lists one client on /dev/tty2, no cinnamon process runs, and
# git is a wrapper that logs every call to GIT_LOG; when a call has the word
# FAKE_GIT_ON, it first evaluates FAKE_GIT_RUN.
csb_new() {
	new_run
	cycle_config
	mkdir -p "${CY_REMOVED_DB}"
	CSB=${FIXTURE}/csb
	SOCKET=${FIXTURE}/tmux.socket
	GIT_LOG=${FIXTURE}/git.log
	export SLACK_UPDATE_CSB_URL="file://${CSB}"
	export SLACK_UPDATE_UPGRADEPKG="${tests_dir}/fake-upgradepkg.sh"
	export SLACK_UPDATE_FAKE_LOG="${FIXTURE}/upgradepkg.log"
	export SLACK_UPDATE_PGREP="${FIXTURE}/pgrep"
	export FAKE_TMUX_CLIENTS=/dev/tty2
	export FAKE_GIT_LOG=${GIT_LOG}
	unset FAKE_TMUX_CLIENTS_STATUS FAKE_GIT_HEAD FAKE_GIT_ON FAKE_GIT_RUN
	pgrep_set 1
	mkdir -p "${FIXTURE}/bin"
	printf '#!/bin/bash
printf "%%s\\n" "$*" >>"${FAKE_GIT_LOG:-/dev/null}"
if [ -n "${FAKE_GIT_ON:-}" ]; then
	case " $* " in
	*" ${FAKE_GIT_ON} "*) eval "${FAKE_GIT_RUN:-}" ;;
	esac
fi
if [ "${1:-}" = ls-remote ] && [ -n "${FAKE_GIT_HEAD:-}" ]; then
	printf "%%s\\t%%s\\n" "${FAKE_GIT_HEAD}" "${3:-}"
	exit 0
fi
exec %q "$@"
' "${REAL_GIT}" >"${FIXTURE}/bin/git"
	chmod +x "${FIXTURE}/bin/git"
	export PATH="${FIXTURE}/bin:${BASE_PATH}"

	csb_repo_new "${CSB}" master cinnamon-desktop muffin xapp cinnamon
	csb_repo_pkg "${CSB}" cinnamon-desktop 6.8.0 1
	csb_repo_pkg "${CSB}" muffin 6.8.6 1
	csb_repo_pkg "${CSB}" xapp 3.4.2 1
	csb_repo_pkg "${CSB}" cinnamon 6.8.3 1
	csb_repo_commit "${CSB}" "First commit"
	FIRST=$(git -C "${CSB}" rev-parse HEAD)
	printf 'cinnamon-sounds\n' >>"${CSB}/BUILD_ORDER"
	csb_repo_pkg "${CSB}" cinnamon-sounds 1.9.2 1
	csb_repo_commit "${CSB}" "Add cinnamon-sounds"
	csb_built_write "${FIRST}" cinnamon-desktop muffin xapp cinnamon

	csb_pkg_add cinnamon-desktop 6.8.0 1 _csb
	csb_pkg_add muffin 6.8.4 1 _csb
	csb_pkg_add xapp 3.4.2 1 _SBo
	csb_pkg_add cinnamon 6.8.3 1 _csb
	csb_pkg_add caribou 0.4.21 1 _csb
}

# pgrep_set STATUS - a fake pgrep that exits with STATUS: 0 when a cinnamon
# process runs. Its arguments are logged to FIXTURE/pgrep.log.
pgrep_set() {
	printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>%q\nexit %s\n' "${FIXTURE}/pgrep.log" "$1" \
		>"${FIXTURE}/pgrep"
	chmod +x "${FIXTURE}/pgrep"
}

# csb_run ANSWERS ARGS... - run_with, with the git log emptied first.
csb_run() {
	: >"${GIT_LOG}"
	run_with "$@"
}

# cs_result - the result of the step and the state of the run, on one line.
cs_result() {
	printf '%s %s' "$(state_get result_csb)" "$(state_get state)"
}

# table - the output of the step, from its heading to the question.
table() {
	printf '%s\n' "${OUT}" | sed -n '/^==> csb$/,/Build and install/p'
}

# asked - how many times the question was asked.
asked() {
	printf '%s\n' "${OUT}" | grep -cF "${QUESTION}"
}

# git_calls - the git calls of the last run, one per line.
git_calls() {
	cat "${GIT_LOG}"
}

# signal_text - the text of a fake call that leaves the mark of a signal in
# the run directory.
signal_text() {
	# shellcheck disable=SC2016 # the text is the fake's
	printf ': >"$(ls -d %q/run-* | tail -n 1)/signal"' "${LOGS}"
}

# grub_signal - the upgrade installs a kernel and update-grub, the last
# program before the steps after the kernel check, leaves the mark of a
# signal. The run then needs the answers "y" (ChangeLog) and "y" (update-grub).
grub_signal() {
	program upgrade-all run "$(kernel_script 7.4.0 1)
printf 'linux /vmlinuz-7.3.4 root=/dev/sda2\\n' >'${R}/boot/grub/grub.cfg'"
	# shellcheck disable=SC2155 # signal_text only prints a fixed script, it cannot fail
	export FAKE_UPDATE_GRUB_RUN="printf 'linux /vmlinuz-7.4.0 root=/dev/sda2\\n' >'${R}/boot/grub/grub.cfg'
touch -d '2026-01-02 00:00:00' '${R}/boot/grub/grub.cfg'
$(signal_text)"
}

# --- the fake upgradepkg ---
csb_new
mkdir -p "${FIXTURE}/out"
: >"${FIXTURE}/out/muffin-6.8.6-x86_64-1_csb.txz"
csb_pkg_add muffin-extra 1.0 1 _csb
"${tests_dir}/fake-upgradepkg.sh" --install-new --reinstall "${FIXTURE}/out/muffin-6.8.6-x86_64-1_csb.txz"
assert_equal "fake upgradepkg: exit 0" 0 "$?"
# shellcheck disable=SC2012 # the names are the tool's own and have no blanks
assert_equal "fake upgradepkg: the new record replaces the old one of the name" \
	"muffin-6.8.6-x86_64-1_csb muffin-extra-1.0-x86_64-1_csb" \
	"$(cd "${PKGS}" && ls -d muffin-* | tr '\n' ' ' | sed 's/ $//')"
assert_equal "fake upgradepkg: the arguments are logged" \
	"--install-new --reinstall ${FIXTURE}/out/muffin-6.8.6-x86_64-1_csb.txz" \
	"$(cat "${SLACK_UPDATE_FAKE_LOG}")"
"${tests_dir}/fake-upgradepkg.sh" --install-new --reinstall "${FIXTURE}/out/none.txz" 2>/dev/null
assert_equal "fake upgradepkg: a missing file fails" 1 "$?"
env -u SLACK_UPDATE_ROOT "${tests_dir}/fake-upgradepkg.sh" --install-new --reinstall \
	"${FIXTURE}/out/muffin-6.8.6-x86_64-1_csb.txz" 2>/dev/null
assert_equal "fake upgradepkg: without a root it refuses" 1 "$?"

# --- the arguments of run ---
csb_new
run_with $'y\n' --tmux-socket=relative/socket
assert_equal "a relative --tmux-socket is a usage error" 64 "${STATUS}"
run_with $'y\n' "--tmux-socket=/a"$'\n'"b"
assert_equal "a --tmux-socket with a newline is a usage error" 64 "${STATUS}"
run_with $'y\n' --tmux-socket=
assert_equal "an empty --tmux-socket is a usage error" 64 "${STATUS}"
run_with $'y\n' --csb-broken=cinnamon,a/b
assert_equal "a --csb-broken name with a / is a usage error" 64 "${STATUS}"
run_with $'y\n' "--csb-broken=a b"
assert_equal "a --csb-broken name with a blank is a usage error" 64 "${STATUS}"
run_with $'y\n' --graphicalx
assert_equal "an unknown argument is still a usage error" 64 "${STATUS}"
assert_equal "a usage error: no run" "" "$(run_dirs)"

# --- a graphical session ---
csb_new
csb_run $'y\n' --graphical --tmux-socket="${SOCKET}"
assert_equal "graphical: skipped, completed" "skipped completed" "$(cs_result)"
assert_equal "graphical: exit 0" 0 "${STATUS}"
assert_equal "graphical: csb_skip is graphical" graphical "$(state_get csb_skip)"
assert_equal "graphical: the reason describes the skip" \
	"the run was started from a graphical session; csb packages are built only from a text console (tty)" \
	"$(state_get reason_csb)"
assert_equal "graphical: the output asks for no run, which may have nothing pending" 0 \
	"$(both | grep -c 'run slack-update upgrade')"
assert_equal "graphical: no git call" "" "$(git_calls)"
assert_equal "graphical: no checkout" no "$([ -e "${CY_CSB_DIR}" ] && echo yes || echo no)"
assert_equal "graphical: no question" 0 "$(asked)"
assert_equal "graphical: the summary has the skipped row" 1 \
	"$(printf '%s\n' "${OUT}" | grep -cE '^  csb +skipped \(.*text console')"

# --- the run stopped, the kernel check failed ---
csb_new
program upgrade-all status 7
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "run stopped: skipped, failed" "skipped failed" "$(cs_result)"
assert_contains "run stopped: the reason names the step" "upgrade-all" "$(state_get reason_csb)"
assert_equal "run stopped: no git call" "" "$(git_calls)"
assert_equal "run stopped: no heading" 0 "$(printf '%s\n' "${OUT}" | grep -c '^==> csb$')"

csb_new
program upgrade-all run "$(kernel_script 7.4.0 0)"
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "kernel failed: skipped, failed" "skipped failed" "$(cs_result)"
assert_contains "kernel failed: the reason" "kernel" "$(state_get reason_csb)"
assert_equal "kernel failed: no git call" "" "$(git_calls)"

# --- the user asked to stop in an earlier step ---
csb_new
export SLACK_UPDATE_SBOPKG="${tests_dir}/fake-sbopkg.sh"
export FAKE_SBOPKG_DIR="${FIXTURE}/sbopkg"
mkdir -p "${FAKE_SBOPKG_DIR}"
grub_signal
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
unset SLACK_UPDATE_SBOPKG FAKE_SBOPKG_DIR FAKE_UPDATE_GRUB_RUN
assert_equal "sbo cancelled: the SBo step is cancelled" cancelled "$(state_get result_sbo)"
assert_equal "sbo cancelled: skipped" skipped "$(state_get result_csb)"
assert_contains "sbo cancelled: the user asked to stop" "the user asked to stop" "$(state_get reason_csb)"
assert_equal "sbo cancelled: no git call" "" "$(git_calls)"

csb_new
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
grub_signal
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
unset SLACK_UPDATE_FLATPAK FAKE_FLATPAK_DIR FAKE_UPDATE_GRUB_RUN
assert_equal "flatpak cancelled: the Flatpak step is cancelled" cancelled \
	"$(state_get result_flatpak_system)"
assert_equal "flatpak cancelled: skipped" skipped "$(state_get result_csb)"
assert_contains "flatpak cancelled: the user asked to stop" "the user asked to stop" \
	"$(state_get reason_csb)"
assert_equal "flatpak cancelled: no git call" "" "$(git_calls)"

# --- no _csb package ---
csb_new
rm -f "${PKGS}"/*_csb
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "no _csb package: skipped, completed" "skipped completed" "$(cs_result)"
assert_equal "no _csb package: exit 0" 0 "${STATUS}"
assert_contains "no _csb package: the reason" "_csb" "$(state_get reason_csb)"
assert_equal "no _csb package: no git call" "" "$(git_calls)"
assert_equal "no _csb package: the output says nothing about csb" "" "$(both | grep -iw csb)"
assert_equal "no _csb package: no journal line" 0 "$(grep -c "${TAB}csb${TAB}" "$(run_dirs)/journal")"
assert_equal "no _csb package: no csb-results" no \
	"$([ -e "$(run_dirs)/csb-results" ] && echo yes || echo no)"
assert_equal "no _csb package: csb_skip is empty" "" "$(state_get csb_skip)"

# --- the real csb under a separate root is never used ---
csb_new
unset SLACK_UPDATE_CSB_URL
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "real URL, separate root: skipped, completed" "skipped completed" "$(cs_result)"
assert_contains "real URL, separate root: the reason" "separate root" "$(state_get reason_csb)"
assert_equal "real URL, separate root: no git call" "" "$(git_calls)"
assert_equal "real URL, separate root: the output says nothing about csb" "" "$(both | grep -iw csb)"

# --- no branch for the release ---
# The run refuses a release other than -current in its pre-flight, so the
# fixture has no master branch instead (as csb has no 16.0 branch).
csb_new
git -C "${CSB}" branch -q -m master 15.0
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "no branch: skipped, completed" "skipped completed" "$(cs_result)"
assert_equal "no branch: csb_skip is config" config "$(state_get csb_skip)"
assert_contains "no branch: the reason" "csb has no branch for Slackware -current" "$(state_get reason_csb)"
assert_contains "no branch: the output has the heading" "==> csb" "${OUT}"
assert_contains "no branch: the output says so" "csb: skipped (csb has no branch for Slackware -current" "${OUT}"
assert_equal "no branch: the remote was asked for master" 1 \
	"$(git_calls | grep -cxF "ls-remote file://${CSB} refs/heads/master")"
assert_equal "no branch: no clone" "" "$(git_calls | grep clone)"
assert_equal "no branch: no question" 0 "$(asked)"

# --- free space ---

# low_df - a fake df in the fixture with one KiB less than the step needs in
# /var/lib/slack-update.
low_df() {
	printf '#!/bin/bash
printf "Filesystem 1024-blocks Used Available Capacity Mounted on\\n"
case "$2" in
*/var/lib/slack-update) free=4194303 ;;
*) free=36700160 ;;
esac
printf "fake 104857600 1 %%s 1%%%% %%s\\n" "${free}" "$2"
' >"${FIXTURE}/df"
	chmod +x "${FIXTURE}/df"
}

csb_new
low_df
SLACK_UPDATE_DF="${FIXTURE}/df" csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "low space: skipped, completed" "skipped completed" "$(cs_result)"
assert_contains "low space: the reason names the free space" 4194303 "$(state_get reason_csb)"
assert_contains "low space: the reason names the space needed" 4194304 "$(state_get reason_csb)"
assert_equal "low space: csb_skip is empty" "" "$(state_get csb_skip)"
assert_equal "low space: checked once the build set is known, before the table" 0 \
	"$(printf '%s\n' "${OUT}" | grep -c 'csb packages to build')"
assert_equal "low space: no question" 0 "$(asked)"
assert_equal "low space: the checkout was synced for the build set" 1 "$(git_calls | grep -c ' clone ')"

# Low space with nothing to build: nothing, not a skip for the space.
csb_new
rm -f "${PKGS}"/muffin-*
csb_pkg_add muffin 6.8.6 1 _csb
csb_pkg_add cinnamon-sounds 1.9.2 1 _csb
low_df
SLACK_UPDATE_DF="${FIXTURE}/df" csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "low space, nothing to build: nothing, completed" "nothing completed" "$(cs_result)"
assert_equal "low space, nothing to build: no word of the space" 0 \
	"$(state_get reason_csb | grep -c 'KiB')"

# --- the sync fails ---
csb_new
export SLACK_UPDATE_CSB_URL="file://${FIXTURE}/no-such-csb"
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "unreachable: failed, completed with warnings" "failed completed-with-warnings" "$(cs_result)"
assert_equal "unreachable: exit 1" 1 "${STATUS}"
assert_contains "unreachable: the reason names the URL" "file://${FIXTURE}/no-such-csb" "$(state_get reason_csb)"
assert_contains "unreachable: the warning is in the reason of the run" "csb" "$(state_get reason)"
assert_equal "unreachable: no question" 0 "$(asked)"

csb_new
export FAKE_GIT_HEAD=0123456789abcdef0123456789abcdef01234567
csb_run $'y\n' --tmux-socket="${SOCKET}"
unset FAKE_GIT_HEAD
assert_equal "not at the remote head: failed" "failed completed-with-warnings" "$(cs_result)"
assert_contains "not at the remote head: the reason" "not at the remote head" "$(state_get reason_csb)"
assert_contains "not at the remote head: the reason names the remote head" \
	0123456789abcdef0123456789abcdef01234567 "$(state_get reason_csb)"
assert_equal "not at the remote head: no question" 0 "$(asked)"

# --- the checkout ---
csb_new
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "checkout: declined" declined "$(state_get result_csb)"
assert_equal "checkout: a clone at CY_CSB_DIR" "$(git -C "${CSB}" rev-parse HEAD)" \
	"$(git -C "${CY_CSB_DIR}" rev-parse HEAD)"
assert_equal "checkout: owned by the user that ran the step, mode 755" "$(id -u) 755" \
	"$(stat -c '%u %a' "${CY_CSB_DIR}")"
assert_equal "checkout: cloned with the branch, with a low-speed limit" 1 \
	"$(git_calls | grep -cxF -- "${GIT_SPEED} clone -q --branch master file://${CSB} ${CY_CSB_DIR}")"
: >"${CY_CSB_DIR}/muffin/muffin-6.8.6.tar.xz.part"
mkdir -p "${CY_CSB_DIR}/left-over"
: >"${CY_CSB_DIR}/left-over/file"
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "second sync: declined" declined "$(state_get result_csb)"
assert_equal "second sync: no clone" "" "$(git_calls | grep clone)"
assert_equal "second sync: a fetch" 1 "$(git_calls | grep -c fetch)"
assert_equal "second sync: the fetch has the low-speed limit" 1 \
	"$(git_calls | grep -cF -- "${GIT_SPEED} -C ${CY_CSB_DIR} fetch -q ")"
assert_equal "second sync: the file left in the checkout is gone" no \
	"$([ -e "${CY_CSB_DIR}/muffin/muffin-6.8.6.tar.xz.part" ] && echo yes || echo no)"
assert_equal "second sync: the directory left in the checkout is gone" no \
	"$([ -e "${CY_CSB_DIR}/left-over" ] && echo yes || echo no)"

# --- nothing to build ---
csb_new
rm -f "${PKGS}"/muffin-*
csb_pkg_add muffin 6.8.6 1 _csb
csb_pkg_add cinnamon-sounds 1.9.2 1 _csb
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "nothing: nothing, completed" "nothing completed" "$(cs_result)"
assert_equal "nothing: exit 0" 0 "${STATUS}"
assert_equal "nothing: no question" 0 "$(asked)"
assert_equal "nothing: csb_skip is empty" "" "$(state_get csb_skip)"

# --- the table, declined ---
csb_new
csb_run $'y\nn\n' --tmux-socket="${SOCKET}" --csb-broken=cinnamon
dir=$(run_dirs)
assert_equal "declined: declined, completed" "declined completed" "$(cs_result)"
assert_equal "declined: exit 0" 0 "${STATUS}"
assert_equal "declined: csb_skip is empty" "" "$(state_get csb_skip)"
assert_equal "declined: the question was asked once" 1 "$(asked)"
assert_contains "declined: the reason" "declined" "$(state_get reason_csb)"
assert_equal "declined: muffin is an update" 1 \
	"$(table | grep -cE '^  muffin +6\.8\.4-1 +-> +6\.8\.6-1 +update$')"
assert_equal "declined: cinnamon is rebuilt as broken" 1 \
	"$(table | grep -cE '^  cinnamon +6\.8\.3-1 +-> +6\.8\.3-1 +broken$')"
assert_equal "declined: cinnamon-sounds is new" 1 \
	"$(table | grep -cE '^  cinnamon-sounds +- +-> +1\.9\.2-1 +new$')"
assert_equal "declined: the order is BUILD_ORDER" "muffin cinnamon cinnamon-sounds" \
	"$(table | grep -E '^  [a-z].* -> ' | awk '{ print $1 }' | tr '\n' ' ' | sed 's/ $//')"
assert_equal "declined: xapp is from SBo, after the packages" 1 \
	"$(table | sed -n '/cinnamon-sounds .* new$/,$p' | grep -cF 'xapp: installed from SBo (_SBo), not touched')"
assert_equal "declined: caribou is not in csb, after xapp" 1 \
	"$(table | sed -n '/xapp: installed from SBo/,$p' | grep -cF 'caribou: not in csb')"
assert_equal "declined: cinnamon-desktop, current, is not named" 0 \
	"$(table | grep -c cinnamon-desktop)"
assert_contains "declined: the commits since the last build" "Add cinnamon-sounds" "$(table)"
assert_equal "declined: the first commit is not among them" 0 "$(table | grep -c 'First commit')"
assert_equal "declined: no Cinnamon line" 0 "$(table | grep -c 'Cinnamon session')"
assert_equal "declined: the tmux clients were listed on the run's socket" 1 \
	"$(grep -cxF -- "-S ${SOCKET} list-clients -F #{client_tty}" "${FAKE_TMUX_LOG}")"
assert_equal "declined: csb-results is empty, mode 644" "0 644" "$(stat -c '%s %a' "${dir}/csb-results")"
assert_equal "declined: csb_counts is not written" "" "$(state_get csb_counts)"
assert_equal "declined: the journal has one csb line" 1 "$(grep -c "${TAB}csb${TAB}" "${dir}/journal")"
assert_equal "declined: that line has seven fields and says declined" "7 declined" \
	"$(grep "${TAB}csb${TAB}" "${dir}/journal" | awk -F '\t' '{ print NF, $6 }')"
assert_equal "declined: no upgradepkg call" no \
	"$([ -e "${SLACK_UPDATE_FAKE_LOG}" ] && echo yes || echo no)"
assert_equal "declined: the summary lists the step last" "kernel csb" \
	"$(printf '%s\n' "${OUT}" | grep -E '^  (kernel|sbo|flatpak-system|csb) ' | awk '{ print $1 }' | tr '\n' ' ' | sed 's/ $//')"

# The first run: no csb-built; cinnamon-sounds is new since it was never
# installed, unless it was removed once.
csb_new
rm -f "${CY_CSB_BUILT}"
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "first run: cinnamon-sounds is new" 1 \
	"$(table | grep -cE '^  cinnamon-sounds +- +-> +1\.9\.2-1 +new$')"
assert_equal "first run: no commits line" 0 "$(table | grep -c 'Add cinnamon-sounds')"
assert_equal "first run: the synced head is named above the table" \
	"csb master at $(git -C "${CY_CSB_DIR}" rev-parse --short HEAD)" \
	"$(table | sed -n '2p')"
assert_equal "first run: the head is that of csb" "$(git -C "${CSB}" rev-parse HEAD)" \
	"$(git -C "${CY_CSB_DIR}" rev-parse HEAD)"
csb_new
rm -f "${CY_CSB_BUILT}"
csb_removed_add cinnamon-sounds-1.9.1-x86_64-1_csb-removed-2026-11-01,10:00:00
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "first run, removed once: cinnamon-sounds is not new" 0 \
	"$(table | grep -cE '^  cinnamon-sounds .* new$')"
assert_contains "first run, removed once: a note says it is not installed" \
	"cinnamon-sounds: not installed" "$(table)"

# --- Review Focus 2: the head moved after the user's query ---
csb_new
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
# The user's cache is at that head; upstream moves on.
mkdir -p "${FIXTURE}/cache/slack-update/csb/master"
git clone -q "${CSB}" "${FIXTURE}/cache/slack-update/csb/master/repo"
# The fixture's cache (update_fixture_new), named here as the user's.
assert_equal "moved head: the user's cache is the fixture's" "${FIXTURE}/cache" "${XDG_CACHE_HOME}"
csb_repo_pkg "${CSB}" muffin 6.8.7 1
csb_repo_commit "${CSB}" "Update muffin to 6.8.7"
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "moved head: the table has the version of the synced head" 1 \
	"$(table | grep -cE '^  muffin +6\.8\.4-1 +-> +6\.8\.7-1 +update$')"
assert_equal "moved head: the checkout is at the new head" "$(git -C "${CSB}" rev-parse HEAD)" \
	"$(git -C "${CY_CSB_DIR}" rev-parse HEAD)"
assert_contains "moved head: the new commit is listed" "Update muffin to 6.8.7" "$(table)"

# --- Review Focus 4: a broken name no longer installed with _csb ---
csb_new
rm -f "${PKGS}"/cinnamon-6.8.3-*
pkg_add cinnamon-6.8.4-x86_64-1
csb_run $'y\nn\n' --tmux-socket="${SOCKET}" --csb-broken=cinnamon,nemo
assert_equal "broken, now stock: not in the set" 0 "$(table | grep -cE '^  cinnamon .* -> ')"
assert_contains "broken, now stock: a note says why" \
	"cinnamon: reported broken, but not installed with the tag _csb: not rebuilt" "$(table)"
assert_contains "broken, now stock: the other source is named" \
	"cinnamon: installed without a tag, not touched" "$(table)"
assert_contains "broken, not installed: a note says why" \
	"nemo: reported broken, but not installed with the tag _csb: not rebuilt" "$(table)"
assert_equal "broken, now stock: the update is still there" 1 \
	"$(table | grep -cE '^  muffin .* update$')"

# --- the tmux clients and a Cinnamon session ---
csb_new
export FAKE_TMUX_CLIENTS=$'/dev/tty2\n/dev/pts/3'
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "a pseudo-terminal client: skipped, completed" "skipped completed" "$(cs_result)"
assert_equal "a pseudo-terminal client: csb_skip is graphical" graphical "$(state_get csb_skip)"
assert_equal "a pseudo-terminal client: the reason" \
	"a terminal attached to the run is not a text console (tty); csb packages are built only from a text console (tty)" \
	"$(state_get reason_csb)"
assert_equal "a pseudo-terminal client: no question" 0 "$(asked)"
assert_contains "a pseudo-terminal client: the table was shown" "muffin" "$(table)"

csb_new
export FAKE_TMUX_CLIENTS_STATUS=1 FAKE_TMUX_CLIENTS_ERR="no server running on ${SOCKET}"
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
unset FAKE_TMUX_CLIENTS_STATUS FAKE_TMUX_CLIENTS_ERR
assert_equal "tmux fails: skipped" skipped "$(state_get result_csb)"
assert_equal "tmux fails: csb_skip is graphical" graphical "$(state_get csb_skip)"
assert_equal "tmux fails: no question" 0 "$(asked)"
assert_contains "tmux fails: the reason names the failure and its code" \
	"the terminals attached to the run could not be listed (tmux exited with code 1); see $(run_dirs)/csb-tmux.log" \
	"$(state_get reason_csb)"
assert_equal "tmux fails: not the reason of a pseudo-terminal" 0 \
	"$(state_get reason_csb | grep -c 'not a text console (tty)')"
assert_contains "tmux fails: the log has what tmux said" "no server running on ${SOCKET}" \
	"$(cat "$(run_dirs)/csb-tmux.log" 2>/dev/null)"

csb_new
csb_run $'y\nn\n'
assert_equal "no --tmux-socket: skipped" skipped "$(state_get result_csb)"
assert_equal "no --tmux-socket: csb_skip is graphical" graphical "$(state_get csb_skip)"
assert_equal "no --tmux-socket: no question" 0 "$(asked)"
assert_contains "no --tmux-socket: the reason of a client not on a text console" \
	"a terminal attached to the run is not a text console (tty)" "$(state_get reason_csb)"
assert_equal "no --tmux-socket: no git call" "" "$(git_calls)"
assert_equal "no --tmux-socket: no checkout" no "$([ -e "${CY_CSB_DIR}" ] && echo yes || echo no)"

csb_new
export FAKE_TMUX_CLIENTS=""
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "no client: skipped, graphical" "skipped graphical" \
	"$(state_get result_csb) $(state_get csb_skip)"
assert_contains "no client: its own reason" "no terminal is attached to the run" "$(state_get reason_csb)"
assert_equal "no client: not the reason of a pseudo-terminal" 0 \
	"$(state_get reason_csb | grep -c 'not a text console (tty)')"

csb_new
pgrep_set 0
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "a Cinnamon session: still asked" 1 "$(asked)"
assert_contains "a Cinnamon session: the line" "close the open Cinnamon session first" "$(table)"
assert_equal "a Cinnamon session: pgrep looked for cinnamon of any user" "-x cinnamon" \
	"$(cat "${FIXTURE}/pgrep.log")"
assert_equal "a Cinnamon session: declined" declined "$(state_get result_csb)"

# --- a signal at the question ---
csb_new
mkfifo "${FIXTURE}/in"
exec 5<>"${FIXTURE}/in"
printf 'y\n' >&5
set -m
"${SLACK_UPDATE_ROOT_PHASE_BUILT}" run --tmux-socket="${SOCKET}" <"${FIXTURE}/in" \
	>"${FIXTURE}/bg.out" 2>"${FIXTURE}/bg.err" 5>&- &
BG=$!
set +m
for i in $(seq 1 100); do
	grep -qF "${QUESTION}" "${FIXTURE}/bg.out" 2>/dev/null && break
	sleep 0.1
done
sleep 0.3
assert_equal "at the question run-state records the step" "in-progress csb" \
	"$(state_get state) $(state_get step)"
kill -INT -- "-${BG}"
wait "${BG}"
STATUS=$?
exec 5>&-
assert_equal "signal at the question: cancelled, completed with warnings" \
	"cancelled completed-with-warnings" "$(cs_result)"
assert_equal "signal at the question: exit 1" 1 "${STATUS}"
assert_contains "signal at the question: the reason" "at the question" "$(state_get reason_csb)"
assert_contains "signal at the question: the warning" "the csb step was cancelled" "$(state_get reason)"
assert_equal "signal at the question: the journal says cancelled" cancelled \
	"$(awk -F '\t' '$2 == "csb" { print $6 }' "$(run_dirs)/journal")"
assert_equal "signal at the question: no upgradepkg call" no \
	"$([ -e "${SLACK_UPDATE_FAKE_LOG}" ] && echo yes || echo no)"

# --- the sync: reset and clean fail or are interrupted ---
csb_new
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
export FAKE_GIT_ON=reset FAKE_GIT_RUN="exit 5"
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
unset FAKE_GIT_ON FAKE_GIT_RUN
assert_equal "reset fails: failed" "failed completed-with-warnings" "$(cs_result)"
assert_contains "reset fails: the reason names git reset and its code" \
	"git reset in ${CY_CSB_DIR} exited with code 5" "$(state_get reason_csb)"
assert_equal "reset fails: the journal records git reset and its code" "git reset 5 failed" \
	"$(awk -F '\t' '$2 == "csb" { print $3, $4, $6 }' "$(run_dirs | tail -n 1)/journal")"
FAKE_GIT_RUN=$(signal_text)
export FAKE_GIT_ON=clean FAKE_GIT_RUN
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
unset FAKE_GIT_ON FAKE_GIT_RUN
assert_equal "clean interrupted: cancelled" "cancelled completed-with-warnings" "$(cs_result)"
assert_contains "clean interrupted: the cancel text names git clean" "during git clean" "$(state_get reason_csb)"
assert_equal "clean interrupted: the journal records git clean" "git clean 0 cancelled" \
	"$(awk -F '\t' '$2 == "csb" { print $3, $4, $6 }' "$(run_dirs | tail -n 1)/journal")"
assert_equal "clean interrupted: no question" 0 "$(asked)"

# --- the builds ---

# slackbuild_add NAME TEXT - add the line TEXT to the fake SlackBuild of NAME
# in CSB, just before its last line (exit 0). Nothing is committed.
slackbuild_add() {
	local file=${CSB}/$1/$1.SlackBuild
	sed '$d' "${file}" >"${file}.new"
	printf '%s\nexit 0\n' "$2" >>"${file}.new"
	mv "${file}.new" "${file}"
	chmod 0755 "${file}"
}

# res NAME - the fields after NAME of its package line in csb-results of the
# last run, separated by "|".
res() {
	awk -F '\t' -v n="$1" '$1 == n && $5 != "note" { print $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7 }' \
		"$(run_dirs | tail -n 1)/csb-results"
}

# pkgs NAME - the records of the package database for the package NAME, on
# one line.
pkgs() {
	local record
	for record in "${PKGS}/$1"-*; do
		[ -f "${record}" ] || continue
		record=${record##*/}
		[ "${record%-*-*-*}" = "$1" ] && printf '%s\n' "${record}"
	done | tr '\n' ' ' | sed 's/ $//'
}

# work_dirs - the entries of CY_CSB_WORK, one per line.
work_dirs() {
	[ -d "${CY_CSB_WORK}" ] || return 0
	ls -A "${CY_CSB_WORK}"
}

# journal_pkg NAME - the command, exit code, result and changed fields of the
# journal line csb:NAME of the last run.
journal_pkg() {
	awk -F '\t' -v s="csb:$1" '$2 == s { print $3 "|" $4 "|" $6 "|" $7 }' "$(run_dirs | tail -n 1)/journal"
}

# Every package builds.
csb_new
slackbuild_add cinnamon-sounds "cp \"\${TMP}/../calls\" '${FIXTURE}/calls'"
csb_repo_commit "${CSB}" "Copy the calls"
mkdir -p "${CY_CSB_WORK}/run-old/tmp"
: >"${CY_CSB_WORK}/run-old/tmp/left"
csb_run $'y\ny\n' --tmux-socket="${SOCKET}" --csb-broken=cinnamon
dir=$(run_dirs)
work=${CY_CSB_WORK}/${dir##*/}
assert_equal "all done: done, completed" "done completed" "$(cs_result)"
assert_equal "all done: exit 0" 0 "${STATUS}"
assert_equal "all done: the question was asked once" 1 "$(asked)"
assert_equal "all done: muffin" "6.8.4-1|6.8.6-1|update|done|-|csb-muffin.log" "$(res muffin)"
assert_equal "all done: cinnamon" "6.8.3-1|6.8.3-1|broken|done|-|csb-cinnamon.log" "$(res cinnamon)"
assert_equal "all done: cinnamon-sounds" "-|1.9.2-1|new|done|-|csb-cinnamon-sounds.log" "$(res cinnamon-sounds)"
assert_equal "all done: the package lines in build order" "muffin cinnamon cinnamon-sounds" \
	"$(awk -F '\t' '$5 != "note" { print $1 }' "${dir}/csb-results" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: a note line for xapp" 1 \
	"$(grep -cxF "xapp${TAB}-${TAB}-${TAB}-${TAB}note${TAB}installed from SBo (_SBo), not touched${TAB}-" "${dir}/csb-results")"
assert_equal "all done: a note line for caribou" 1 \
	"$(grep -cxF "caribou${TAB}-${TAB}-${TAB}-${TAB}note${TAB}not in csb${TAB}-" "${dir}/csb-results")"
assert_equal "all done: no desktop note" 0 "$(grep -c "${TAB}desktop${TAB}" "${dir}/csb-results")"
assert_equal "all done: every line has seven fields" 7 \
	"$(awk -F '\t' '{ print NF }' "${dir}/csb-results" | sort -u)"
assert_equal "all done: csb-results is mode 644" 644 "$(stat -c '%a' "${dir}/csb-results")"
assert_equal "all done: muffin is in the package database" "muffin-6.8.6-x86_64-1_csb" "$(pkgs muffin)"
assert_equal "all done: cinnamon is in the package database" "cinnamon-6.8.3-x86_64-1_csb" "$(pkgs cinnamon)"
assert_equal "all done: cinnamon-sounds is in the package database" "cinnamon-sounds-1.9.2-x86_64-1_csb" \
	"$(pkgs cinnamon-sounds)"
assert_equal "all done: upgradepkg once per package, in BUILD_ORDER order" \
	"--install-new --reinstall ${work}/out/muffin-6.8.6-x86_64-1_csb.txz
--install-new --reinstall ${work}/out/cinnamon-6.8.3-x86_64-1_csb.txz
--install-new --reinstall ${work}/out/cinnamon-sounds-1.9.2-x86_64-1_csb.txz" \
	"$(cat "${SLACK_UPDATE_FAKE_LOG}")"
assert_equal "all done: TMP of each SlackBuild is under CY_CSB_WORK" \
	"TMP=${work}/tmp TMP=${work}/tmp TMP=${work}/tmp" \
	"$(grep '^TMP=' "${FIXTURE}/calls" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: OUTPUT of each SlackBuild is under CY_CSB_WORK" \
	"OUTPUT=${work}/out OUTPUT=${work}/out OUTPUT=${work}/out" \
	"$(grep '^OUTPUT=' "${FIXTURE}/calls" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: TMP and OUTPUT are never the defaults under /tmp" 0 \
	"$(grep -cE '^(TMP|OUTPUT)=/tmp(/csb)?$' "${FIXTURE}/calls")"
assert_equal "all done: each SlackBuild ran in its directory of the checkout" \
	"PWD=${CY_CSB_DIR}/muffin PWD=${CY_CSB_DIR}/cinnamon PWD=${CY_CSB_DIR}/cinnamon-sounds" \
	"$(grep '^PWD=' "${FIXTURE}/calls" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: the version, build and tag of the SlackBuild are its own" \
	"VERSION=6.8.6 BUILD=1 TAG=_csb" \
	"$(grep -m 3 -E '^(VERSION|BUILD|TAG)=' "${FIXTURE}/calls" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: the work directories are removed" "" "$(work_dirs)"
assert_equal "all done: the reason" "3 of 3 csb packages built" "$(state_get reason_csb)"
assert_equal "all done: csb_counts" "3 0 0" "$(state_get csb_counts)"
assert_equal "all done: csb-built has the synced head" "$(git -C "${CSB}" rev-parse HEAD)" \
	"$(head -n 1 "${CY_CSB_BUILT}" | awk '{ print $1 }')"
assert_equal "all done: csb-built has a time" 1 "$(head -n 1 "${CY_CSB_BUILT}" | grep -cE '^[0-9a-f]{40} [0-9]+$')"
assert_equal "all done: csb-built has the BUILD_ORDER of the head" \
	"cinnamon-desktop muffin xapp cinnamon cinnamon-sounds" \
	"$(tail -n +2 "${CY_CSB_BUILT}" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: csb-built is mode 644" 644 "$(stat -c '%a' "${CY_CSB_BUILT}")"
# shellcheck disable=SC2012 # the names are the tool's own and have no blanks
assert_equal "all done: no temporary file is left" "csb-built" \
	"$(cd "${CY_STATE_DIR}" && ls -d csb-built* | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: the log of each package" "yes yes yes" \
	"$(for n in muffin cinnamon cinnamon-sounds; do [ -f "${dir}/csb-${n}.log" ] && echo yes || echo no; done | tr '\n' ' ' | sed 's/ $//')"
assert_equal "all done: no part log is left" no "$([ -e "${dir}/csb-call.log" ] && echo yes || echo no)"
assert_equal "all done: no stamp is left" no "$([ -e "${dir}/csb-stamp" ] && echo yes || echo no)"
assert_equal "all done: the journal line of muffin" \
	"upgradepkg --install-new --reinstall ${work}/out/muffin-6.8.6-x86_64-1_csb.txz|0|done|1" "$(journal_pkg muffin)"
assert_equal "all done: the journal line of the step" "done 3" \
	"$(awk -F '\t' '$2 == "csb" { print $6, $7 }' "${dir}/journal")"
assert_equal "all done: the summary row" 1 \
	"$(printf '%s\n' "${OUT}" | grep -cE '^  csb +done \(3 of 3 csb packages built\)$')"
assert_contains "all done: the build of each package is announced" \
	"csb: building and installing cinnamon-sounds" "${OUT}"
# The next run: the recorded order now has cinnamon-sounds, and it is installed.
csb_run $'y\n' --tmux-socket="${SOCKET}"
assert_equal "after the builds: nothing" nothing "$(state_get result_csb)"

# A Cinnamon session ran at the question.
csb_new
pgrep_set 0
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
assert_equal "desktop: done" "done completed" "$(cs_result)"
assert_equal "desktop: one desktop note" 1 \
	"$(grep -cxF -- "-${TAB}-${TAB}-${TAB}desktop${TAB}note${TAB}-${TAB}-" "$(run_dirs)/csb-results")"
csb_new
pgrep_set 0
csb_repo_pkg "${CSB}" muffin 6.8.6 1 fail
csb_repo_commit "${CSB}" "Break muffin"
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
assert_equal "desktop, nothing done: failed" "failed completed-with-warnings" "$(cs_result)"
assert_equal "desktop, nothing done: no desktop note" 0 \
	"$(grep -c "${TAB}desktop${TAB}" "$(run_dirs)/csb-results")"

# The second package fails.
csb_new
csb_repo_pkg "${CSB}" cinnamon 6.8.3 1 fail
csb_repo_commit "${CSB}" "Break cinnamon"
built_before=$(cat "${CY_CSB_BUILT}")
csb_run $'y\ny\n' --tmux-socket="${SOCKET}" --csb-broken=cinnamon
dir=$(run_dirs)
work=${CY_CSB_WORK}/${dir##*/}
assert_equal "second fails: incomplete, completed with warnings" "incomplete completed-with-warnings" "$(cs_result)"
assert_equal "second fails: exit 1" 1 "${STATUS}"
assert_equal "second fails: muffin done" "6.8.4-1|6.8.6-1|update|done|-|csb-muffin.log" "$(res muffin)"
assert_equal "second fails: cinnamon failed with its log" \
	"6.8.3-1|6.8.3-1|broken|failed|the SlackBuild exited with code 1|csb-cinnamon.log" "$(res cinnamon)"
assert_equal "second fails: cinnamon-sounds skipped" \
	"-|1.9.2-1|new|skipped|the build of cinnamon failed|-" "$(res cinnamon-sounds)"
assert_equal "second fails: the log of cinnamon exists" yes \
	"$([ -f "${dir}/csb-cinnamon.log" ] && echo yes || echo no)"
assert_equal "second fails: upgradepkg only for muffin" 1 "$(wc -l <"${SLACK_UPDATE_FAKE_LOG}")"
assert_equal "second fails: cinnamon-sounds is not installed" "" "$(pkgs cinnamon-sounds)"
assert_equal "second fails: csb_counts" "1 1 1" "$(state_get csb_counts)"
assert_equal "second fails: the work directory is kept" "${dir##*/}" "$(work_dirs)"
assert_equal "second fails: the work directory is mode 700" 700 "$(stat -c '%a' "${work}")"
assert_contains "second fails: the reason counts" "1 of 3 csb packages built, 1 failed, 1 skipped" \
	"$(state_get reason_csb)"
assert_contains "second fails: the reason names the work directory" "${work}" "$(state_get reason_csb)"
assert_contains "second fails: the warning of the run" "the csb step was incomplete" "$(state_get reason)"
assert_equal "second fails: TMP and OUTPUT under CY_CSB_WORK" \
	"TMP=${work}/tmp OUTPUT=${work}/out TMP=${work}/tmp OUTPUT=${work}/out" \
	"$(grep -E '^(TMP|OUTPUT)=' "${work}/calls" | tr '\n' ' ' | sed 's/ $//')"
assert_equal "second fails: the journal line of cinnamon" "sh ./cinnamon.SlackBuild|1|failed|0" \
	"$(journal_pkg cinnamon)"
assert_equal "second fails: no journal line for cinnamon-sounds" "" "$(journal_pkg cinnamon-sounds)"
assert_equal "second fails: the journal line of the step" "incomplete 1" \
	"$(awk -F '\t' '$2 == "csb" { print $6, $7 }' "${dir}/journal")"
assert_equal "second fails: csb-built has the synced head" "$(git -C "${CSB}" rev-parse HEAD)" \
	"$(head -n 1 "${CY_CSB_BUILT}" | awk '{ print $1 }')"
assert_equal "second fails: csb-built changed" 1 \
	"$([ "$(cat "${CY_CSB_BUILT}")" != "${built_before}" ] && echo 1)"
assert_equal "second fails: csb-built has BUILD_ORDER less the new name not built (Ruling R6)" \
	"cinnamon-desktop muffin xapp cinnamon" "$(tail -n +2 "${CY_CSB_BUILT}" | tr '\n' ' ' | sed 's/ $//')"
# The next step csb removes the work directory it kept, and cinnamon-sounds,
# skipped, is still new in csb.
csb_run $'y\nn\n' --tmux-socket="${SOCKET}"
assert_equal "after a failure: declined" declined "$(state_get result_csb)"
assert_equal "after a failure: cinnamon-sounds is new again" 1 \
	"$(table | grep -cE '^  cinnamon-sounds +- +-> +1\.9\.2-1 +new$')"
assert_equal "after a failure: no not-installed note for cinnamon-sounds" 0 \
	"$(table | grep -c 'cinnamon-sounds: not installed')"
assert_equal "after a failure: the next step removed the kept work directory" "" "$(work_dirs)"

# The new package itself is built (Ruling R6): it is in the recorded order.
csb_new
csb_repo_pkg "${CSB}" muffin 6.8.6 1 fail
printf 'cinnamon-sounds\nmuffin\n' >"${FIXTURE}/order"
grep -vxF -e cinnamon-sounds -e muffin "${CSB}/BUILD_ORDER" >>"${FIXTURE}/order"
cp "${FIXTURE}/order" "${CSB}/BUILD_ORDER"
csb_repo_commit "${CSB}" "Build cinnamon-sounds first, break muffin"
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
assert_equal "new done, then a failure: incomplete" incomplete "$(state_get result_csb)"
assert_equal "new done, then a failure: cinnamon-sounds done" "-|1.9.2-1|new|done|-|csb-cinnamon-sounds.log" \
	"$(res cinnamon-sounds)"
assert_equal "new done, then a failure: csb-built has the whole BUILD_ORDER" \
	"cinnamon-sounds muffin cinnamon-desktop xapp cinnamon" \
	"$(tail -n +2 "${CY_CSB_BUILT}" | tr '\n' ' ' | sed 's/ $//')"

# A new name whose SlackBuild gives a version that is not one, one whose
# SlackBuild gives none, and a name of BUILD_ORDER that is not a package
# name: none is built, and once the rest is done none is in csb-built, so
# that the first two stay new (the user check does not count them either).
csb_new
printf 'odd-ver\nno-ver\nwei@rd\n' >>"${CSB}/BUILD_ORDER"
csb_repo_pkg "${CSB}" odd-ver '1.0;x' 1
mkdir -p "${CSB}/no-ver"
printf '#!/bin/bash\nexit 0\n' >"${CSB}/no-ver/no-ver.SlackBuild"
csb_repo_pkg "${CSB}" 'wei@rd' 1.0 1
csb_repo_commit "${CSB}" "Add odd names"
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
assert_equal "odd names: done, completed" "done completed" "$(cs_result)"
assert_equal "odd names: the package lines" "muffin cinnamon-sounds" \
	"$(awk -F '\t' '$5 != "note" { print $1 }' "$(run_dirs | tail -n 1)/csb-results" | tr '\n' ' ' | sed 's/ $//')"
assert_contains "odd names: a bad version is not compared" \
	"odd-ver: new in csb, but its SlackBuild gives no version that can be compared, not built" "${OUT}"
assert_contains "odd names: no version is not compared" \
	"no-ver: new in csb, but its SlackBuild gives no version that can be compared, not built" "${OUT}"
assert_contains "odd names: the name that is not a package name is ignored" \
	"1 name(s) of BUILD_ORDER are not package names and were ignored" "${OUT}"
assert_equal "odd names: csb-built has neither" "cinnamon-desktop muffin xapp cinnamon cinnamon-sounds" \
	"$(tail -n +2 "${CY_CSB_BUILT}" | tr '\n' ' ' | sed 's/ $//')"

# Review Focus 3: the SlackBuild exits 0 but writes no package, or one of
# another version; or it fails. The first package fails, so nothing is built.
for kind in nopkg wrongver fail; do
	csb_new
	csb_repo_pkg "${CSB}" muffin 6.8.6 1 "${kind}"
	csb_repo_commit "${CSB}" "Break muffin"
	built_before=$(cat "${CY_CSB_BUILT}")
	csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
	dir=$(run_dirs)
	work=${CY_CSB_WORK}/${dir##*/}
	assert_equal "${kind}: the step failed" "failed completed-with-warnings" "$(cs_result)"
	assert_equal "${kind}: exit 1" 1 "${STATUS}"
	case "${kind}" in
	fail) why="the SlackBuild exited with code 1" ;;
	*) why="no package muffin-6.8.6-*-1_csb in ${work}/out" ;;
	esac
	assert_equal "${kind}: muffin failed" "6.8.4-1|6.8.6-1|update|failed|${why}|csb-muffin.log" "$(res muffin)"
	assert_equal "${kind}: cinnamon-sounds skipped" "-|1.9.2-1|new|skipped|the build of muffin failed|-" \
		"$(res cinnamon-sounds)"
	assert_equal "${kind}: no upgradepkg call" no "$([ -e "${SLACK_UPDATE_FAKE_LOG}" ] && echo yes || echo no)"
	assert_equal "${kind}: muffin is still the old one" "muffin-6.8.4-x86_64-1_csb" "$(pkgs muffin)"
	assert_equal "${kind}: csb-built unchanged" "${built_before}" "$(cat "${CY_CSB_BUILT}")"
	assert_equal "${kind}: csb_counts" "0 1 1" "$(state_get csb_counts)"
	assert_equal "${kind}: the work directory is kept" "${dir##*/}" "$(work_dirs)"
	assert_contains "${kind}: the warning of the run" "the csb step failed" "$(state_get reason)"
done

# upgradepkg fails.
csb_new
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>%q\nexit 3\n' "${SLACK_UPDATE_FAKE_LOG}" >"${FIXTURE}/upgradepkg"
chmod +x "${FIXTURE}/upgradepkg"
SLACK_UPDATE_UPGRADEPKG="${FIXTURE}/upgradepkg" csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
dir=$(run_dirs)
assert_equal "upgradepkg fails: failed" "failed completed-with-warnings" "$(cs_result)"
assert_equal "upgradepkg fails: muffin failed" \
	"6.8.4-1|6.8.6-1|update|failed|upgradepkg exited with code 3|csb-muffin.log" "$(res muffin)"
assert_equal "upgradepkg fails: called once" 1 "$(wc -l <"${SLACK_UPDATE_FAKE_LOG}")"
assert_equal "upgradepkg fails: the journal line" \
	"upgradepkg --install-new --reinstall ${CY_CSB_WORK}/${dir##*/}/out/muffin-6.8.6-x86_64-1_csb.txz|3|failed|0" \
	"$(journal_pkg muffin)"

# upgradepkg fails for a broken package rebuilt at the same version: its old
# record, already in the database, does not make it done.
csb_new
# shellcheck disable=SC2016 # the text is the fake's
printf '#!/bin/bash\ncase "$3" in\n*/cinnamon-6.8.3-*) printf "%%s\\n" "$*" >>%q; exit 3 ;;\nesac\nexec %q "$@"\n' \
	"${SLACK_UPDATE_FAKE_LOG}" "${tests_dir}/fake-upgradepkg.sh" >"${FIXTURE}/upgradepkg"
chmod +x "${FIXTURE}/upgradepkg"
SLACK_UPDATE_UPGRADEPKG="${FIXTURE}/upgradepkg" csb_run $'y\ny\n' --tmux-socket="${SOCKET}" --csb-broken=cinnamon
assert_equal "broken, upgradepkg fails: incomplete" incomplete "$(state_get result_csb)"
assert_equal "broken, upgradepkg fails: muffin done" "6.8.4-1|6.8.6-1|update|done|-|csb-muffin.log" "$(res muffin)"
assert_equal "broken, upgradepkg fails: cinnamon failed, not done" \
	"6.8.3-1|6.8.3-1|broken|failed|upgradepkg exited with code 3|csb-cinnamon.log" "$(res cinnamon)"
assert_equal "broken, upgradepkg fails: the old record is still there" "cinnamon-6.8.3-x86_64-1_csb" \
	"$(pkgs cinnamon)"
assert_equal "broken, upgradepkg fails: cinnamon-sounds skipped" \
	"-|1.9.2-1|new|skipped|the build of cinnamon failed|-" "$(res cinnamon-sounds)"
assert_equal "broken, upgradepkg fails: upgradepkg called for muffin and cinnamon" 2 \
	"$(wc -l <"${SLACK_UPDATE_FAKE_LOG}")"

# A signal during upgradepkg: the package is judged from the database.
csb_new
printf '#!/bin/bash\n%q "$@"\nrc=$?\n%s\nexit "${rc}"\n' "${tests_dir}/fake-upgradepkg.sh" "$(signal_text)" \
	>"${FIXTURE}/upgradepkg"
chmod +x "${FIXTURE}/upgradepkg"
SLACK_UPDATE_UPGRADEPKG="${FIXTURE}/upgradepkg" csb_run $'y\ny\n' --tmux-socket="${SOCKET}" --csb-broken=cinnamon
assert_equal "signal in upgradepkg: cancelled" "cancelled completed-with-warnings" "$(cs_result)"
assert_equal "signal in upgradepkg: exit 1" 1 "${STATUS}"
assert_equal "signal in upgradepkg: muffin, installed, is done" "6.8.4-1|6.8.6-1|update|done|-|csb-muffin.log" \
	"$(res muffin)"
assert_equal "signal in upgradepkg: cinnamon skipped" "6.8.3-1|6.8.3-1|broken|skipped|stopped by a signal|-" \
	"$(res cinnamon)"
assert_equal "signal in upgradepkg: cinnamon-sounds skipped" "-|1.9.2-1|new|skipped|stopped by a signal|-" \
	"$(res cinnamon-sounds)"
assert_equal "signal in upgradepkg: one upgradepkg call" 1 "$(wc -l <"${SLACK_UPDATE_FAKE_LOG}")"
assert_contains "signal in upgradepkg: the reason" "stopped by a signal during the build of muffin" \
	"$(state_get reason_csb)"
assert_contains "signal in upgradepkg: the warning" "the csb step was cancelled" "$(state_get reason)"
assert_equal "signal in upgradepkg: csb-built has the synced head" "$(git -C "${CSB}" rev-parse HEAD)" \
	"$(head -n 1 "${CY_CSB_BUILT}" | awk '{ print $1 }')"
assert_equal "signal in upgradepkg: the journal line of muffin says done" "0|done|1" \
	"$(journal_pkg muffin | cut -d '|' -f 2-)"

# A signal during the SlackBuild: no upgradepkg, the package is skipped.
csb_new
slackbuild_add muffin "$(signal_text)"
csb_repo_commit "${CSB}" "Signal in muffin"
built_before=$(cat "${CY_CSB_BUILT}")
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
assert_equal "signal in the SlackBuild: cancelled" "cancelled completed-with-warnings" "$(cs_result)"
assert_equal "signal in the SlackBuild: muffin skipped" \
	"6.8.4-1|6.8.6-1|update|skipped|stopped by a signal|csb-muffin.log" "$(res muffin)"
assert_equal "signal in the SlackBuild: cinnamon-sounds skipped" "-|1.9.2-1|new|skipped|stopped by a signal|-" \
	"$(res cinnamon-sounds)"
assert_equal "signal in the SlackBuild: no upgradepkg call" no \
	"$([ -e "${SLACK_UPDATE_FAKE_LOG}" ] && echo yes || echo no)"
assert_equal "signal in the SlackBuild: csb-built unchanged" "${built_before}" "$(cat "${CY_CSB_BUILT}")"
assert_equal "signal in the SlackBuild: the journal line of muffin" "sh ./muffin.SlackBuild|0|cancelled|-" \
	"$(journal_pkg muffin)"
assert_equal "signal in the SlackBuild: csb_counts" "0 0 2" "$(state_get csb_counts)"

# A name of BUILD_ORDER that starts with "-" stays inside paths.
csb_new
printf -- '-dash\n' >>"${CSB}/BUILD_ORDER"
csb_repo_pkg "${CSB}" -dash 1.0 1
csb_repo_commit "${CSB}" "Add -dash"
csb_run $'y\ny\n' --tmux-socket="${SOCKET}"
assert_equal "a name with a dash: done" "done completed" "$(cs_result)"
assert_equal "a name with a dash: built and installed" "-|1.0-1|new|done|-|csb--dash.log" "$(res -dash)"
assert_equal "a name with a dash: in the package database" "-dash-1.0-x86_64-1_csb" "$(pkgs -dash)"

# The forecast _csb packages join the build set of the same run, after the
# answer y, once, and only when the Python version really changes.
# py_lists OLD NEW - python3 OLD.1 is installed, the stock list has it now,
# and the programmed update replaces it by one with python3 NEW.1.
py_lists() {
	local f="${R}/var/lib/slackpkg/pkglist"
	pkg_add "python3-$1.1-x86_64-1" usr/lib64/python3/os.py
	printf 'slackware64 python3 %s.1 x86_64 1 python3-%s.1-x86_64-1 ./slackware64/d txz\n' "$1" "$1" >"${f}"
	printf 'slackware64 python3 %s.1 x86_64 1 python3-%s.1-x86_64-1 ./slackware64/d txz\n' "$2" "$2" \
		>"${FIXTURE}/pkglist.new"
	program update run "{ printf 'Fri Nov 13 20:00:00 UTC 2026\\n%s\\n+----+\\n' '${NEW_ENTRY}'
cat '${CHANGELOG}'; } >'${FIXTURE}/cl.tmp' && mv '${FIXTURE}/cl.tmp' '${CHANGELOG}'
cp '${FIXTURE}/pkglist.new' '${f}'"
}
CIN_LINE='^  cinnamon +6\.8\.3-1 +-> +6\.8\.3-1 +broken$'
csb_new
py_lists 3.12 3.14
csb_run $'y\n' --tmux-socket="${SOCKET}" --python-use=3.12:cinnamon-6.8.3-x86_64-1_csb
assert_equal "forecast: cinnamon is rebuilt as broken" 1 "$(table | grep -cE "${CIN_LINE}")"

csb_new
py_lists 3.12 3.14
csb_run $'y\ny\n' --tmux-socket="${SOCKET}" --python-use=3.12:cinnamon-6.8.3-x86_64-1_csb --csb-broken=cinnamon
# The build set holds each name once whatever RUN_CSB_BROKEN has, so this guards
# what the user sees: one line, as broken, and one build after the second yes.
assert_equal "forecast and --csb-broken: one line" 1 "$(table | grep -cE '^  cinnamon ')"
assert_equal "forecast and --csb-broken: as broken" 1 "$(table | grep -cE "${CIN_LINE}")"
assert_equal "forecast and --csb-broken: one build" "6.8.3-1|6.8.3-1|broken|done|-|csb-cinnamon.log" \
	"$(res cinnamon)"

csb_new
py_lists 3.14 3.14
csb_run $'y\n' --tmux-socket="${SOCKET}" --python-use=3.14:
assert_equal "no forecast, no rebuild" 0 "$(table | grep -cE '^  cinnamon ')"

csb_new
py_lists 3.12 3.14
csb_repo_pkg "${CSB}" cinnamon 6.8.3 2
csb_repo_commit "${CSB}" "Raise cinnamon"
csb_run $'y\n' --tmux-socket="${SOCKET}" --python-use=3.12:cinnamon-6.8.3-x86_64-1_csb
assert_equal "newer in csb wins" 1 "$(table | grep -cE '^  cinnamon +6\.8\.3-1 +-> +6\.8\.3-2 +update$')"

csb_new
py_lists 3.12 3.14
csb_run $'n\n' --tmux-socket="${SOCKET}" --python-use=3.12:cinnamon-6.8.3-x86_64-1_csb
assert_equal "forecast, answer n: no csb step" 0 "$(table | grep -cE '^  cinnamon ')"

finish
