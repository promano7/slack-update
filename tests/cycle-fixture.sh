# Fixture helpers for the tests of the slackpkg cycle. Sourced after lib.sh.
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

CYCLE_FIXTURE_TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tests/update-fixture.sh
. "${CYCLE_FIXTURE_TESTS_DIR}/update-fixture.sh"

R=""

# cycle_fixture_new - a new fixture with a fake root R that passes every
# check of the cycle, and every command of the cycle pointed at the fakes.
cycle_fixture_new() {
	update_fixture_new
	R="${FIXTURE}/root"
	local etc="${R}/etc" boot="${R}/boot"
	mkdir -p "${etc}/slackpkg" "${boot}/grub" "${boot}/efi/EFI/GRUB" \
		"${R}/usr/libexec/slackpkg/functions.d" "${R}/lib/modules/7.3.4" \
		"${R}/var/lib/pkgtools/packages" "${R}/var/lib/slackpkg" \
		"${R}/var/lib/slack-update" "${R}/var/log/slack-update"
	printf 'VERSION_ID=16.0\nVERSION_CODENAME=current\n' >"${etc}/os-release"
	printf 'https://mirrors.slackware.com/slackware/slackware64-current/\n' \
		>"${etc}/slackpkg/mirrors"
	printf '# v16.0\nBATCH=off\nDEFAULT_ANSWER=n\nCHECKGPG=on\nTEMP=/var/cache/packages\n' \
		>"${etc}/slackpkg/slackpkg.conf"
	printf '[0-9]+_SBo\n[0-9]+_csb\n[0-9]+_wsr\n' >"${etc}/slackpkg/blacklist"
	: >"${boot}/grub/grub.cfg"
	: >"${boot}/efi/EFI/GRUB/grubx64.efi"
	: >"${R}/usr/libexec/slackpkg/functions.d/dialog-functions.sh"
	: >"${R}/usr/libexec/slackpkg/functions.d/post-functions.sh"
	: >"${boot}/vmlinuz-7.3.4"
	: >"${boot}/initrd-7.3.4.img"
	: >"${R}/var/lib/slackpkg/pkglist"
	: >"${R}/var/lib/slackpkg/ChangeLog.txt"
	pkg_add slackpkg-16.0.1-noarch-1 \
		usr/libexec/slackpkg/functions.d/dialog-functions.sh \
		usr/libexec/slackpkg/functions.d/post-functions.sh
	pkg_add kernel-generic-7.3.4-x86_64-1 boot/vmlinuz-7.3.4 lib/modules/7.3.4/

	export SLACK_UPDATE_TEST_MODE=1
	export SLACK_UPDATE_ROOT="${R}"
	export SLACK_UPDATE_SLACKPKG="${CYCLE_FIXTURE_TESTS_DIR}/fake-slackpkg.sh"
	export SLACK_UPDATE_SU="${CYCLE_FIXTURE_TESTS_DIR}/fake-su.sh"
	export SLACK_UPDATE_SUDO="${CYCLE_FIXTURE_TESTS_DIR}/fake-sudo.sh"
	export SLACK_UPDATE_TMUX="${CYCLE_FIXTURE_TESTS_DIR}/fake-tmux.sh"
	export SLACK_UPDATE_UPDATE_GRUB="${CYCLE_FIXTURE_TESTS_DIR}/fake-update-grub.sh"
	export SLACK_UPDATE_DF="${CYCLE_FIXTURE_TESTS_DIR}/fake-df.sh"
	export SLACK_UPDATE_UNAME="${CYCLE_FIXTURE_TESTS_DIR}/fake-uname.sh"
	export SLACK_UPDATE_SCRIPT="${CYCLE_FIXTURE_TESTS_DIR}/fake-script.sh"
	mkdir -p "${FIXTURE}/lock"
	export SLACK_UPDATE_LOCK_DIR="${FIXTURE}/lock"
	export SLACK_UPDATE_ROOT_PHASE="${SLACK_UPDATE_ROOT_PHASE_BUILT:-}"
	export FAKE_SU_LOG="${FIXTURE}/su.log"
	export FAKE_SUDO_LOG="${FIXTURE}/sudo.log"
	export FAKE_TMUX_LOG="${FIXTURE}/tmux.log"
	export FAKE_TMUX_HAS_SESSION="${FIXTURE}/tmux.has-session"
	export FAKE_UPDATE_GRUB_LOG="${FIXTURE}/update-grub.log"
	export FAKE_DF_FREE=36700160
	export FAKE_UNAME_R=7.3.4
}

# pkg_add RECORD [FILE...] - install a package record that lists FILEs
# (relative to the root; a trailing slash marks a directory).
pkg_add() {
	local record=$1 file
	shift
	{
		printf 'PACKAGE NAME:  %s\n' "${record}"
		printf 'FILE LIST:\n'
		for file in "$@"; do
			printf '%s\n' "${file}"
		done
	} >"${R}/var/lib/pkgtools/packages/${record}"
}

# pkg_remove RECORD - remove a package record.
pkg_remove() {
	rm -f "${R}/var/lib/pkgtools/packages/$1"
}

# changelog_removed ENTRY - add a "Removed." line for ENTRY to the ChangeLog.
changelog_removed() {
	printf '%s:  Removed.\n' "$1" >>"${R}/var/lib/slackpkg/ChangeLog.txt"
}

# run_cycle CMD ARGS... - run the front end; sets OUT, ERR and STATUS.
run_cycle() {
	OUT=$("${SLACK_UPDATE}" "$@" 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
}

# run_root ARGS... - run the root phase directly; sets OUT, ERR and STATUS.
# shellcheck disable=SC2034 # OUT, STATUS and ERR are read by the tests that source this
run_root() {
	OUT=$("${SLACK_UPDATE_ROOT_PHASE_BUILT}" "$@" 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
}
