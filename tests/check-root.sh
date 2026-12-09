#!/bin/bash
#
# check-root.sh - the cycle test with the real slackpkg (make check-root)
#
# Runs a test copy of the root phase, as root, against a separate root
# directory and a file:// mirror of dummy packages, with the real slackpkg and
# the real script. Everything is built in one directory made with mktemp -d
# and removed at the end. The real system is only read, except for
# /var/lib/slack-update/run.lock, which this test holds for its whole
# duration so that a "slack-update watch" skips its checks: the slackpkg lock
# in /var/lock is shared with the real system (fact 25d).
#
# Two more runs, in the same separate root, check the step csb: one started
# with --graphical, which must never sync the csb checkout, and one from a
# fake text console with two _csb packages, a local csb repository, fake
# SlackBuilds and the fake upgradepkg of tests/. The step runs as root there:
# the checkout is root-owned, the work directory mode 700, and nothing is
# written to the real /var/lib/slack-update/csb or /tmp/csb. The test copy of
# the root phase reads no SLACK_UPDATE_* variable as root, so the csb URL,
# upgradepkg, tmux and pgrep of the fixture are filled into the defaults of
# the copy (cr_build_copy).
#
# The last two runs check ELILO (D37 to D39), in the same separate root with
# fake EFI variables, a fake mount table and fake devices: a kernel change with a
# no to the copy, and the next run with a yes. The kernel and the initrd are small
# text files, and the EFI partition is a directory of the separate root. Every path
# of the scenario is below it: cr_check_copy for the test copy, cr_inside and the
# fixture of tests/ for what this script writes.
#
# Besides the whole cycles it checks that the normal build refuses to run
# as root (the front end) and refuses test mode as root (the root phase), and
# that the test copy, started directly, refuses each case of the gate.
#
# Run by hand: "make" as your user, then "sudo make check-root".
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
umask 022
export LC_ALL=C
PATH=/usr/sbin:/sbin:/usr/bin:/bin
export PATH
# The private tmux server must not take this for a nested session.
unset TMUX TMUX_PANE

CR_REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=tests/lib.sh
. "${CR_REPO}/tests/lib.sh"
# shellcheck source=tests/csb-fixture.sh
. "${CR_REPO}/tests/csb-fixture.sh"
# shellcheck source=tests/elilo-fixture.sh
. "${CR_REPO}/tests/elilo-fixture.sh"

# The values make fills in; the Makefile passes them.
CR_VERSION=${CHECK_ROOT_VERSION:-}
CR_LIBEXECDIR=${CHECK_ROOT_LIBEXECDIR:-}

CR_TEMPLATE=/tmp/slack-update-check-root.XXXXXXXXXX
CR_LOG_TEMPLATE=/tmp/slack-update-check-root-log.XXXXXXXXXX
CR_STATE_DIR=/var/lib/slack-update
CR_TMUX_NAME=slack-update-check-root
# Seconds to wait for each prompt, and for the end of a run.
CR_TIMEOUT=180
# The warnings of the pre-flight that the separate root raises on purpose or
# that depend on the machine; they are confirmed as the front end would.
CR_ACCEPTED=checkgpg-off,reboot-pending,space-warn,blacklist-gap
# The real paths whose listing must not change. /var/log/pkgtools holds
# removed_packages and removed_scripts, which /var/lib/pkgtools only links to;
# /var/cache/packages is the real TEMP of slackpkg; /var/lib/slack-update
# holds the real csb checkout, work directory and csb-built, and /tmp/csb is
# where build-cinnamon.sh builds.
CR_WATCHED=(/var/lib/pkgtools /var/log/pkgtools /var/lib/slackpkg /etc/slackpkg /boot
	/var/cache/packages /var/lib/slack-update /var/log/slack-update /tmp/csb)
# And the EFI variables of the boot entries, when there are any. The others are left
# out: some change by themselves.
CR_EFIVARS=/sys/firmware/efi/efivars

# Set by cr_setup_dir and the fixture.
CR_DIR=""
CR_SEP=""
CR_MIRROR=""
CR_COPY=""
CR_GRUB=""
CR_GRUB_MARK=""
CR_SP_VERSION=""
CR_TMUX=()
CR_SESSIONS=()
# The csb fixture: the repository, and the fake tmux and upgradepkg that the
# test copy runs; and what cr_start_run adds after "run".
CR_CSB=""
CR_FAKE_TMUX=""
CR_FAKE_UPGRADEPKG=""
CR_RUN_ARGS=()
CR_CODE=""
# The directory of ELILO on the EFI partition of the separate root.
CR_ESP=""
declare -A CR_SEEN=()

# The fixture: the kernel versions of the fake kernel package.
CR_KVER_OLD=0.0.1-check-root
CR_KVER_NEW=0.0.2-check-root
# That of the ELILO runs.
CR_KVER_NEXT=0.0.3-check-root

# cr_refuse MESSAGE - refuse to start.
cr_refuse() {
	printf 'check-root: %s\n' "$1" >&2
	exit 2
}

# --- what must hold before anything is written ---

cr_require_root() {
	[ "${EUID}" -eq 0 ] ||
		cr_refuse "this test needs root: run make as your user, then sudo make check-root"
}

# cr_require_build - the normal build must exist and be current, because a
# make run as root must not write in the repository.
cr_require_build() {
	local built=${CR_REPO}/build/slack-update-root source
	[ -n "${CR_VERSION}" ] && [ -n "${CR_LIBEXECDIR}" ] ||
		cr_refuse "run it through the Makefile: sudo make check-root"
	[ -f "${built}" ] ||
		cr_refuse "${built} is missing: run make as your user first"
	for source in src/slack-update-root.in src/cycle-common.sh src/elilo-common.sh \
		src/sbo-common.sh src/csb-common.sh Makefile; do
		if [ "${CR_REPO}/${source}" -nt "${built}" ]; then
			cr_refuse "${built} is older than ${source}: run make as your user first"
		fi
	done
}

cr_require_no_slackpkg_lock() {
	local file
	for file in /var/lock/slackpkg.*; do
		if [ -e "${file}" ] || [ -L "${file}" ]; then
			cr_refuse "${file} exists: slackpkg is running. Wait until it ends, or stop slack-update watch, and try again"
		fi
	done
}

# cr_require_plain_slackpkg - the real slackpkg sources, as root, every *.sh of
# its functions.d; the gate of the test copy sees only the separate root, so
# refuse here unless the real one holds just the two stock files (fact 74).
cr_require_plain_slackpkg() {
	local file
	for file in /usr/libexec/slackpkg/functions.d/*.sh; do
		[ -e "${file}" ] || continue
		case "${file##*/}" in
		dialog-functions.sh | post-functions.sh) ;;
		*) cr_refuse "${file} is not a file of stock slackpkg; this test runs only with plain slackpkg" ;;
		esac
	done
}

# cr_require_gpg_key - slackpkg update downloads and imports the Slackware key
# into root's keyring when it is missing there, even with CHECKGPG=off. Read
# the keyring as slackpkg does (same gpg, same HOME) and refuse without it.
cr_require_gpg_key() {
	local gpg="" name key="Slackware Linux Project <security@slackware.com>"
	for name in gpg1 gpg2 gpg; do
		if command -v "${name}" >/dev/null 2>&1; then
			gpg=${name}
			break
		fi
	done
	if [ -z "${gpg}" ] || [ ! -d /root/.gnupg ] ||
		! HOME=/root "${gpg}" --list-keys 2>/dev/null | grep -qF -- "${key}"; then
		cr_refuse "root's keyring has no key of ${key}; slackpkg update would download it. Run slackpkg update gpg as root once, then try again"
	fi
}

# cr_owned_ok PATH - root-owned, not a symbolic link, not writable by group
# or others; what the root phase requires of its state directory.
cr_owned_ok() {
	local mode
	[ -e "$1" ] && [ ! -L "$1" ] && [ -O "$1" ] || return 1
	mode=$(stat -c '%a' -- "$1") || return 1
	case "${mode: -2}" in
	*[2367]*) return 1 ;;
	esac
}

# cr_take_run_lock - take the real run lock on descriptor 8 for the whole
# test, creating it as the installed program would.
cr_take_run_lock() {
	local file=${CR_STATE_DIR}/run.lock
	[ -e "${CR_STATE_DIR}" ] || mkdir -p -m 0755 -- "${CR_STATE_DIR}" ||
		cr_refuse "${CR_STATE_DIR} could not be created"
	cr_owned_ok "${CR_STATE_DIR}" ||
		cr_refuse "${CR_STATE_DIR} is not owned by root or can be written by others"
	[ -e "${file}" ] || : >>"${file}" || cr_refuse "${file} could not be created"
	cr_owned_ok "${file}" ||
		cr_refuse "${file} is not owned by root or can be written by others"
	exec 8>>"${file}" || cr_refuse "${file} could not be opened"
	flock -n -x 8 ||
		cr_refuse "a run of slack-update or an update check holds ${file}; try again in a minute"
}

# --- the test directory ---

cr_setup_dir() {
	CR_DIR=$(mktemp -d "${CR_TEMPLATE}") || cr_refuse "no test directory could be created"
	chmod 0700 "${CR_DIR}" || cr_refuse "${CR_DIR} could not be made private"
	trap cr_cleanup EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	trap 'exit 129' HUP
	CR_SEP=${CR_DIR}/root
	CR_MIRROR=${CR_DIR}/mirror/slackware64-current
	CR_COPY=${CR_DIR}/bin/slack-update-root
	CR_GRUB=${CR_DIR}/bin/update-grub
	CR_GRUB_MARK=${CR_DIR}/update-grub-ran
	CR_CSB=${CR_DIR}/csb-repo
	CR_FAKE_TMUX=${CR_DIR}/bin/tmux
	CR_FAKE_UPGRADEPKG=${CR_DIR}/bin/upgradepkg
	CR_TMUX=(env "TMUX_TMPDIR=${CR_DIR}" /usr/bin/tmux -L "${CR_TMUX_NAME}" -f /dev/null)
	mkdir -p "${CR_DIR}/bin" "${CR_DIR}/build" "${CR_DIR}/pkgtools-lock" "${CR_DIR}/out" \
		"${CR_DIR}/snapshot"
}

# cr_keep_log - copy what explains a failure to a log file outside the test
# directory, which is removed, and print its path.
# shellcheck disable=SC2329 # called by cr_cleanup, the EXIT trap
cr_keep_log() {
	local log file
	log=$(mktemp "${CR_LOG_TEMPLATE}") || return 0
	chmod 0644 "${log}"
	{
		for file in "${CR_DIR}"/out/*; do
			[ -f "${file}" ] || continue
			printf '===== %s\n' "${file##*/}"
			cat -- "${file}"
		done
		for file in "${CR_SEP}"/var/lib/slack-update/run-state \
			"${CR_SEP}"/var/log/slack-update/run-*/*; do
			[ -f "${file}" ] || continue
			printf '===== %s\n' "${file#"${CR_SEP}"}"
			cat -- "${file}"
		done
	} >"${log}" 2>&1
	printf 'check-root: the log of this test is %s\n' "${log}"
}

# cr_stop_runs - end every run still going. Ctrl+C makes slackpkg clean up
# (it removes its lock in /var/lock) and exit, and marks the run cancelled in
# the root phase; q leaves less, and n answers a question of the root phase,
# whose read a signal does not end, with no.
cr_stop_runs() {
	local name i
	for name in "${CR_SESSIONS[@]}"; do
		for i in 1 2 3; do
			[ ! -e "${CR_DIR}/out/exit-${name}" ] || break
			"${CR_TMUX[@]}" send-keys -t "${name}" C-c 2>/dev/null || break
			sleep 1
			"${CR_TMUX[@]}" send-keys -t "${name}" q Enter 2>/dev/null || break
			"${CR_TMUX[@]}" send-keys -t "${name}" n Enter 2>/dev/null || break
			cr_wait_exit "${name}" 10 >/dev/null && break
		done
	done
}

# cr_dir_used - succeed when a process other than this shell has CR_DIR in its
# arguments or as (or under) its working directory.
# shellcheck disable=SC2329 # called by cr_cleanup, the EXIT trap
cr_dir_used() {
	local proc cwd
	local -a args
	for proc in /proc/[0-9]*; do
		[ "${proc##*/}" != "$$" ] || continue
		args=()
		# A process can end between the glob and the open; say nothing then.
		{ mapfile -d '' args <"${proc}/cmdline"; } 2>/dev/null || continue
		case " ${args[*]} " in
		*"${CR_DIR}"*) return 0 ;;
		esac
		cwd=$(readlink -- "${proc}/cwd" 2>/dev/null) || continue
		case "${cwd}" in
		"${CR_DIR}" | "${CR_DIR}"/*) return 0 ;;
		esac
	done
	return 1
}

# cr_wait_unused - wait up to 10 s until no process uses CR_DIR.
# shellcheck disable=SC2329 # called by cr_cleanup, the EXIT trap
cr_wait_unused() {
	local i
	for i in 1 2 3 4 5 6 7 8 9 10; do
		cr_dir_used || return 0
		sleep 1
	done
	! cr_dir_used
}

# shellcheck disable=SC2329 # the EXIT trap
cr_cleanup() {
	local status=$?
	local file used=0
	trap - EXIT INT TERM HUP
	if [ -n "${CR_DIR}" ] && [ -d "${CR_DIR}" ]; then
		cr_stop_runs
		"${CR_TMUX[@]}" kill-server >/dev/null 2>&1
		cd / || true
		for file in /var/lock/slackpkg.*; do
			[ -e "${file}" ] || [ -L "${file}" ] || continue
			printf 'check-root: %s is left; remove it when no slackpkg is running\n' "${file}"
			status=1
		done
		cr_wait_unused || used=1
		[ "${used}" -eq 0 ] || status=1
		[ "${status}" -eq 0 ] || cr_keep_log
		if [ "${used}" -eq 1 ]; then
			printf 'check-root: processes still use %s; it is kept\n' "${CR_DIR}"
		else
			case "${CR_DIR}" in
			"${CR_TEMPLATE%.*}".*) rm -rf -- "${CR_DIR}" ;;
			esac
		fi
	fi
	exit "${status}"
}

# --- the snapshot of the real system ---

# cr_snapshot FILE - list every watched real path and variable: name, type, size,
# mtime, mode and owner. Nothing is opened but directories.
cr_snapshot() {
	local path
	for path in "${CR_WATCHED[@]}"; do
		[ -e "${path}" ] || continue
		find "${path}" -printf '%p\t%y\t%s\t%T@\t%m\t%U\n' 2>&1
	done | sort >"$1"
	[ -d "${CR_EFIVARS}" ] || return 0
	find "${CR_EFIVARS}" -mindepth 1 -maxdepth 1 -name "Boot*-${EFI_VENDOR}" \
		-printf '%p\t%y\t%s\t%T@\t%m\t%U\n' 2>&1 | sort >>"$1"
}

# --- the fixture ---

# cr_pkg_dir NAME VERSION BUILD - create and print the staging directory of a
# package, with its slack-desc and one data file.
cr_pkg_dir() {
	local dir=${CR_DIR}/pkgwork/$1-$2-noarch-$3
	mkdir -p "${dir}/install" "${dir}/usr/share/slack-update-test"
	printf '%s %s\n' "$1" "$2" >"${dir}/usr/share/slack-update-test/$1"
	printf '%s: %s (slack-update test package)\n' "$1" "$1" >"${dir}/install/slack-desc"
	printf '%s\n' "${dir}"
}

# cr_pkg_make NAME VERSION BUILD - make the package of its staging directory
# into pkgs/.
cr_pkg_make() {
	local full=$1-$2-noarch-$3
	(cd "${CR_DIR}/pkgwork/${full}" &&
		makepkg -l n -c n "${CR_DIR}/pkgs/${full}.txz") >>"${CR_DIR}/out/fixture.log" 2>&1
}

# cr_pkg NAME VERSION BUILD - a package with only its data file.
cr_pkg() {
	cr_pkg_dir "$@" >/dev/null && cr_pkg_make "$@"
}

# cr_kernel_pkg VERSION KVER - the fake kernel package: a kernel image, an
# initrd and a module directory, as root_kernel_check reads them.
cr_kernel_pkg() {
	local dir
	dir=$(cr_pkg_dir su-test-kernel "$1" 1) || return 1
	mkdir -p "${dir}/boot" "${dir}/lib/modules/$2/kernel"
	printf 'kernel %s\n' "$2" >"${dir}/boot/vmlinuz-$2"
	printf 'initrd %s\n' "$2" >"${dir}/boot/initrd-$2.img"
	printf 'module %s\n' "$2" >"${dir}/lib/modules/$2/kernel/check-root.ko"
	cr_pkg_make su-test-kernel "$1" 1
}

# cr_blacklist FILE [WITH_CSB] - the blacklist of the separate root; without
# a second argument the line [0-9]+_csb is left out (the blacklist.new).
cr_blacklist() {
	{
		printf '# Blacklist of the separate root of make check-root.\n'
		printf '[0-9]+_SBo\n'
		[ "$#" -lt 2 ] || printf '[0-9]+_csb\n'
	} >"$1"
}

# cr_slackpkg_pkg VERSION [NEW] - a package named slackpkg, so that
# upgrade-all upgrades it first and exits 50. With NEW it ships the
# blacklist.new that lacks one line, as the real slackpkg package ships its
# .new files.
cr_slackpkg_pkg() {
	local dir
	dir=$(cr_pkg_dir slackpkg "$1" 1) || return 1
	if [ "$#" -ge 2 ]; then
		mkdir -p "${dir}/etc/slackpkg"
		cr_blacklist "${dir}/etc/slackpkg/blacklist.new"
	fi
	cr_pkg_make slackpkg "$1" 1
}

# cr_mirror_indexes - the files slackpkg update needs (fact 25c).
cr_mirror_indexes() {
	local pkg name
	{
		for pkg in "${CR_MIRROR}"/slackware64/a/*.txz; do
			printf '++========================================\n||\n'
			printf '||   Package:  ./a/%s\n' "${pkg##*/}"
			printf '||\n++========================================\n'
			tar tvf "${pkg}"
			echo
		done
	} | bzip2 >"${CR_MIRROR}/slackware64/MANIFEST.bz2" || return 1
	{
		for pkg in "${CR_MIRROR}"/slackware64/a/*.txz; do
			name=${pkg##*/}
			name=${name%.txz}
			printf 'PACKAGE NAME:  %s.txz\n' "${name}"
			printf 'PACKAGE LOCATION:  ./slackware64/a\n'
			printf 'PACKAGE SIZE (compressed):  1 K\n'
			printf 'PACKAGE SIZE (uncompressed):  1 K\n'
			printf 'PACKAGE DESCRIPTION:\n'
			printf '%s: %s (slack-update test package)\n\n' "${name%-*-*-*}" "${name%-*-*-*}"
		done
	} >"${CR_MIRROR}/slackware64/PACKAGES.TXT" || return 1
	(
		cd "${CR_MIRROR}" || exit 1
		# shellcheck disable=SC2094 # find skips FILELIST.TXT, the file written
		{
			date
			echo
			find . -type f ! -name FILELIST.TXT ! -name 'CHECKSUMS*' \
				-printf '%M %n %u %g %s %TY-%Tm-%Td %TH:%TM %p\n' | sort -k8
		} >FILELIST.TXT || exit 1
		find . -type f ! -name 'CHECKSUMS*' -print0 | sort -z | xargs -0 md5sum >CHECKSUMS.md5 || exit 1
		# slackpkg tells a new state of the mirror by this file.
		printf -- '-----BEGIN PGP SIGNATURE-----\nfixture, not a real signature: %s\n-----END PGP SIGNATURE-----\n' \
			"$(md5sum <CHECKSUMS.md5)" >CHECKSUMS.md5.asc
	)
}

# cr_mirror - the file:// mirror: alpha 2.0 (an upgrade), beta (marked
# "Added."), the kernel 2.0, and slackpkg of a higher version. gamma is
# marked "Removed." and is not in it; delta, tagged, is not in it either.
cr_mirror() {
	local v=${CR_SP_VERSION} name
	mkdir -p "${CR_MIRROR}/slackware64/a" || return 1
	for name in slackpkg-${v}.1 su-test-alpha-2.0 su-test-beta-1.0 su-test-kernel-2.0; do
		cp "${CR_DIR}/pkgs/${name}-noarch-1.txz" "${CR_MIRROR}/slackware64/a/" || return 1
	done
	cat >"${CR_MIRROR}/ChangeLog.txt" <<EOF || return 1
Sat Nov 14 12:00:00 UTC 2026
a/slackpkg-${v}.1-noarch-1.txz:  Upgraded.
a/su-test-alpha-2.0-noarch-1.txz:  Upgraded.
a/su-test-beta-1.0-noarch-1.txz:  Added.
a/su-test-gamma-1.0-noarch-1.txz:  Removed.
a/su-test-kernel-2.0-noarch-1.txz:  Upgraded.
+--------------------------+
EOF
	cr_mirror_indexes
}

# cr_slackpkg_conf - the slackpkg.conf of the separate root: plain prompts
# (DIALOG=off, BATCH=off), no signature check, no spinner. It is written
# whole rather than copied, so that no setting of the real one, such as
# KEEP_N_LAST_PKG_METADATA (which acts on the real /var/lib/pkgtools), can
# reach the test.
cr_slackpkg_conf() {
	cat >"$1" <<EOF
# slackpkg.conf of the separate root of make check-root.
SLACKCFVERSION=${CR_SP_VERSION}
TEMP=/var/cache/packages
WORKDIR=/var/lib/slackpkg
DOWNLOADER=wget
DELALL=on
CHECKMD5=on
CHECKGPG=off
CHECKSIZE=off
PRIORITY=( patches %PKGMAIN extra pasture testing )
POSTINST=on
ONLY_NEW_DOTNEW=off
ORIG_BACKUPS=on
ONOFF=on
DOWNLOAD_ALL=on
DIALOG=off
BATCH=off
DEFAULT_ANSWER=n
USE_INCLUDES=on
SPINNING=off
EOF
}

# cr_separate_root - the root slackpkg and the root phase work in: its own
# slackpkg configuration, an os-release of -current, GRUB on EFI with a stale
# grub.cfg, and alpha 1.0, gamma, delta (tag _sut), the kernel 1.0 and slackpkg
# installed.
cr_separate_root() {
	local etc=${CR_SEP}/etc pkg
	mkdir -p "${etc}/slackpkg" "${CR_SEP}/var/lib/slackpkg" "${CR_SEP}/var/cache/packages" \
		"${CR_SEP}/var/run" "${CR_SEP}/tmp" "${CR_SEP}/boot/grub" \
		"${CR_SEP}/boot/efi/EFI/GRUB" || return 1
	cr_slackpkg_conf "${etc}/slackpkg/slackpkg.conf" || return 1
	cr_blacklist "${etc}/slackpkg/blacklist" with-csb || return 1
	printf 'file://%s/\n' "${CR_MIRROR}" >"${etc}/slackpkg/mirrors" || return 1
	printf 'NAME=Slackware\nVERSION_ID=16.0\nVERSION_CODENAME=current\n' >"${etc}/os-release" || return 1
	: >"${CR_SEP}/var/lib/slackpkg/current" || return 1
	: >"${CR_SEP}/boot/efi/EFI/GRUB/grubx64.efi" || return 1
	printf 'menuentry "check-root" {\n\tlinux /vmlinuz-%s ro\n}\n' "${CR_KVER_OLD}" \
		>"${CR_SEP}/boot/grub/grub.cfg" || return 1
	for pkg in su-test-alpha-1.0-noarch-1 su-test-gamma-1.0-noarch-1 \
		su-test-delta-1.0-noarch-1_sut su-test-kernel-1.0-noarch-1 \
		"slackpkg-${CR_SP_VERSION}-noarch-1"; do
		INSTLOCKDIR=${CR_DIR}/pkgtools-lock installpkg --root "${CR_SEP}" \
			"${CR_DIR}/pkgs/${pkg}.txz" >>"${CR_DIR}/out/fixture.log" 2>&1 || return 1
	done
}

# cr_fixture - every package, the mirror and the separate root.
cr_fixture() {
	local v
	v=$(sed -n 's/^VERSION=\([0-9][0-9.]*\)$/\1/p' /usr/sbin/slackpkg)
	[ -n "${v}" ] || return 1
	CR_SP_VERSION=${v}
	mkdir -p "${CR_DIR}/pkgwork" "${CR_DIR}/pkgs" || return 1
	cr_pkg su-test-alpha 1.0 1 && cr_pkg su-test-alpha 2.0 1 &&
		cr_pkg su-test-beta 1.0 1 && cr_pkg su-test-gamma 1.0 1 &&
		cr_pkg su-test-delta 1.0 1_sut &&
		cr_kernel_pkg 1.0 "${CR_KVER_OLD}" && cr_kernel_pkg 2.0 "${CR_KVER_NEW}" &&
		cr_slackpkg_pkg "${v}" && cr_slackpkg_pkg "${v}.1" new &&
		cr_mirror && cr_separate_root
}

# --- the test copy of the root phase ---

# cr_fake_update_grub - the update-grub of the test copy: after a second, so
# that grub.cfg is newer than the kernel record, it writes the grub.cfg of
# the separate root with a linux line per kernel image there, and leaves a
# marker.
cr_fake_update_grub() {
	{
		printf '#!/bin/bash\n'
		printf '# The update-grub of the test copy of make check-root.\n'
		printf 'boot=%q\n' "${CR_SEP}/boot"
		printf 'mark=%q\n' "${CR_GRUB_MARK}"
		cat <<'EOF'
sleep 1
for kernel in "${boot}"/vmlinuz-*; do
	[ -e "${kernel}" ] || continue
	printf 'menuentry "%s" {\n\tlinux /%s ro\n}\n' "${kernel##*/}" "${kernel##*/}"
done >"${boot}/grub/grub.cfg.tmp" || exit 1
mv -f "${boot}/grub/grub.cfg.tmp" "${boot}/grub/grub.cfg" || exit 1
echo "update-grub (check-root): wrote ${boot}/grub/grub.cfg"
: >"${mark}"
EOF
	} >"${CR_GRUB}" && chmod 0755 "${CR_GRUB}"
}

# cr_fake_tools - the tmux and the upgradepkg of the test copy: wrappers of the
# fakes of tests/ that carry their own settings, because the root phase
# clears its environment when it starts. The tmux lists one client, on the
# text console /dev/tty2; upgradepkg logs its calls in out/upgradepkg.log.
cr_fake_tools() {
	{
		printf '#!/bin/bash\n'
		printf 'export FAKE_TMUX_CLIENTS=/dev/tty2\n'
		printf 'exec %q "$@"\n' "${CR_REPO}/tests/fake-tmux.sh"
	} >"${CR_FAKE_TMUX}" || return 1
	{
		printf '#!/bin/bash\n'
		printf 'export SLACK_UPDATE_FAKE_LOG=%q\n' "${CR_DIR}/out/upgradepkg.log"
		printf 'exec %q "$@"\n' "${CR_REPO}/tests/fake-upgradepkg.sh"
	} >"${CR_FAKE_UPGRADEPKG}" || return 1
	chmod 0755 "${CR_FAKE_TMUX}" "${CR_FAKE_UPGRADEPKG}"
}

# cr_build_copy - build the root phase as the Makefile does, from src/, with
# the separate root and the fake update-grub filled in as the build-time
# constants of cycle-common.sh. As root the copy reads no SLACK_UPDATE_*
# override, so the csb repository, upgradepkg, tmux and pgrep of the fixture
# replace the defaults of those four in the copy: the repository is the local
# one of cr_csb_fixture, upgradepkg and tmux are the wrappers of cr_fake_tools,
# and pgrep is false (no desktop runs). Fail unless each was filled in exactly
# once.
cr_build_copy() {
	local common=${CR_DIR}/build/cycle-common.sh
	sed -e "s|^CY_BUILT_TEST_ROOT=\"\"\$|CY_BUILT_TEST_ROOT=\"${CR_SEP}\"|" \
		-e "s|^CY_BUILT_UPDATE_GRUB=\"\"\$|CY_BUILT_UPDATE_GRUB=\"${CR_GRUB}\"|" \
		-e "s|^\([[:space:]]*\)CY_CSB_URL=https://github.com/CinnamonSlackBuilds/csb\$|\1CY_CSB_URL=file://${CR_CSB}|" \
		-e "s|^\([[:space:]]*\)CY_UPGRADEPKG=/sbin/upgradepkg\$|\1CY_UPGRADEPKG=${CR_FAKE_UPGRADEPKG}|" \
		-e "s|^\([[:space:]]*\)CY_TMUX=/usr/bin/tmux\$|\1CY_TMUX=${CR_FAKE_TMUX}|" \
		-e "s|^\([[:space:]]*\)CY_PGREP=/usr/bin/pgrep\$|\1CY_PGREP=/bin/false|" \
		"${CR_REPO}/src/cycle-common.sh" >"${common}" || return 1
	[ "$(grep -cxF "CY_BUILT_TEST_ROOT=\"${CR_SEP}\"" "${common}")" = 1 ] || return 1
	[ "$(grep -cxF "CY_BUILT_UPDATE_GRUB=\"${CR_GRUB}\"" "${common}")" = 1 ] || return 1
	[ "$(grep -cE "^[[:space:]]*CY_CSB_URL=file://${CR_CSB}\$" "${common}")" = 1 ] || return 1
	[ "$(grep -cE "^[[:space:]]*CY_UPGRADEPKG=${CR_FAKE_UPGRADEPKG}\$" "${common}")" = 1 ] || return 1
	[ "$(grep -cE "^[[:space:]]*CY_TMUX=${CR_FAKE_TMUX}\$" "${common}")" = 1 ] || return 1
	[ "$(grep -cE "^[[:space:]]*CY_PGREP=/bin/false\$" "${common}")" = 1 ] || return 1
	sed -e "s|@VERSION@|${CR_VERSION}|g" -e "s|@LIBEXECDIR@|${CR_LIBEXECDIR}|g" \
		-e "/^# @CYCLE_COMMON@\$/{r ${common}" -e 'd;}' \
		-e "/^# @ELILO_COMMON@\$/{r ${CR_REPO}/src/elilo-common.sh" -e 'd;}' \
		-e "/^# @SBO_COMMON@\$/{r ${CR_REPO}/src/sbo-common.sh" -e 'd;}' \
		-e "/^# @CSB_COMMON@\$/{r ${CR_REPO}/src/csb-common.sh" -e 'd;}' \
		"${CR_REPO}/src/slack-update-root.in" >"${CR_COPY}" || return 1
	chmod 0755 "${CR_COPY}"
}

# cr_copy_words - set CR_WORDS to the command that starts the test copy: a
# clean environment, so that no SLACK_UPDATE_* variable reaches it. The
# caller adds TERM and the arguments.
cr_copy_words() {
	CR_WORDS=(/usr/bin/env -i PATH=/usr/sbin:/sbin:/usr/bin:/bin HOME=/root)
}

# cr_check_copy - the test copy must resolve every system path into the
# separate root (the slackpkg lock in /var/lock is shared by design), those of
# ELILO included, and use the fake update-grub. Nothing runs unless it does.
cr_check_copy() {
	local config name value
	cr_copy_words
	config=$("${CR_WORDS[@]}" TERM=dumb "${CR_COPY}" --print-config 2>&1)
	printf '%s\n' "${config}" >"${CR_DIR}/out/print-config"
	for name in CY_ROOT CY_ETC CY_PKG_DB CY_SLACKPKG_LIB CY_STATE_DIR CY_LOG_DIR \
		CY_BOOT CY_MODULES CY_FUNCTIONS_D CY_EFIVARS CY_MOUNTINFO CY_DISK \
		CY_CMDLINE; do
		value=$(printf '%s\n' "${config}" | sed -n "s/^${name}=//p")
		case "${value}" in
		"${CR_SEP}" | "${CR_SEP}"/*) ;;
		*) return 1 ;;
		esac
	done
	[ "$(printf '%s\n' "${config}" | sed -n 's/^CY_UPDATE_GRUB=//p')" = "${CR_GRUB}" ] &&
		[ "$(printf '%s\n' "${config}" | sed -n 's/^CY_CSB_URL=//p')" = "file://${CR_CSB}" ] &&
		[ "$(printf '%s\n' "${config}" | sed -n 's/^CY_UPGRADEPKG=//p')" = "${CR_FAKE_UPGRADEPKG}" ] &&
		[ "$(printf '%s\n' "${config}" | sed -n 's/^CY_TMUX=//p')" = "${CR_FAKE_TMUX}" ]
}

# --- driving a run in the private tmux server ---

# cr_start_run NAME - start the test copy in a new session NAME, in a pane
# script that records its exit code and keeps the pane open. The words of
# CR_RUN_ARGS go after "run".
# shellcheck disable=SC2128,SC2178,SC2179 # args is a local string here; shellcheck does not
# follow function scope and takes it for an array of the same name elsewhere.
cr_start_run() {
	local name=$1 script=${CR_DIR}/bin/pane-$1 command args="" word
	cr_copy_words
	printf -v command '%q ' "${CR_WORDS[@]}"
	for word in "${CR_RUN_ARGS[@]}"; do
		printf -v word ' %q' "${word}"
		args+=${word}
	done
	# shellcheck disable=SC2016 # ${TERM} and ${code} expand in the pane script.
	{
		printf '#!/bin/bash\n'
		printf '%s TERM="${TERM:-vt100}" %q run %q%s\n' "${command}" "${CR_COPY}" \
			"--accepted=${CR_ACCEPTED}" "${args}"
		printf 'code=$?\n'
		printf 'printf "%%s\\n" "${code}" >%q && mv -f %q %q\n' \
			"${CR_DIR}/out/exit-${name}.tmp" "${CR_DIR}/out/exit-${name}.tmp" \
			"${CR_DIR}/out/exit-${name}"
		printf 'printf "\\ncheck-root: the root phase exited with code %%s\\n" "${code}"\n'
		printf 'exec sleep 3600\n'
	} >"${script}" && chmod 0755 "${script}" || return 1
	CR_SESSIONS+=("${name}")
	"${CR_TMUX[@]}" set-option -g history-limit 50000 \; \
		new-session -d -s "${name}" -x 200 -y 50 -c "${CR_DIR}" "${script}" 8>&-
}

# cr_capture NAME [all] - print the visible screen of the pane, or with all
# its whole history.
cr_capture() {
	if [ "${2:-}" = all ]; then
		"${CR_TMUX[@]}" capture-pane -p -J -S - -t "$1" 2>/dev/null
	else
		"${CR_TMUX[@]}" capture-pane -p -J -t "$1" 2>/dev/null
	fi
}

# cr_save_pane NAME - keep the whole pane in out/ for the log.
cr_save_pane() {
	cr_capture "$1" all >"${CR_DIR}/out/pane-$1"
}

# cr_show_pane NAME - print the last lines of the pane under a failed check.
cr_show_pane() {
	cr_capture "$1" all | grep -v '^[[:space:]]*$' | tail -n 40 | sed 's/^/    | /'
}

# cr_wait_exit NAME [SECONDS] - wait for the end of the run in NAME and print
# its exit code.
cr_wait_exit() {
	local file=${CR_DIR}/out/exit-$1 limit=$((${2:-${CR_TIMEOUT}} * 2)) i=0
	while [ ! -e "${file}" ]; do
		i=$((i + 1))
		[ "${i}" -le "${limit}" ] || return 1
		sleep 0.5
	done
	cat -- "${file}"
}

# cr_wait_text NAME TEXT [screen] - wait until TEXT is shown once more than it
# was answered: in the whole history, or with screen only on the visible
# screen (for less, which draws on the alternate screen). Return 1 when it
# does not come in time or the run ends first.
cr_wait_text() {
	local name=$1 text=$2 where=all key="$1|$2" seen count i=0
	local limit=$((CR_TIMEOUT * 2))
	[ "${3:-}" != screen ] || where=screen
	seen=${CR_SEEN[${key}]:-0}
	while :; do
		count=$(cr_capture "${name}" "${where}" | grep -cF -- "${text}")
		[ "${count}" -le "${seen}" ] || return 0
		[ ! -e "${CR_DIR}/out/exit-${name}" ] || return 1
		i=$((i + 1))
		[ "${i}" -le "${limit}" ] || return 1
		sleep 0.5
	done
}

# cr_answer NAME CHECK TEXT KEYS - wait for the prompt TEXT and type KEYS and
# Enter; KEYS q alone is typed without Enter (to leave less). One check.
cr_answer() {
	local name=$1 check=$2 text=$3 keys=$4 where=all key="$1|$3"
	[ "${keys}" != q ] || where=screen
	if ! cr_wait_text "${name}" "${text}" "${where}"; then
		fail "${check}" "the prompt '${text}' did not come within ${CR_TIMEOUT} s; the pane ends:"
		cr_show_pane "${name}"
		return 1
	fi
	CR_SEEN[${key}]=$((${CR_SEEN[${key}]:-0} + 1))
	sleep 0.3
	if [ "${keys}" = q ]; then
		"${CR_TMUX[@]}" send-keys -t "${name}" q
	else
		"${CR_TMUX[@]}" send-keys -t "${name}" -l "${keys}" &&
			"${CR_TMUX[@]}" send-keys -t "${name}" Enter
	fi
	pass "${check}"
}

# cr_finish_run NAME - wait for the end of the run (stopping it when it does
# not end), keep its pane and set CR_CODE to its exit code.
cr_finish_run() {
	local name=$1
	if ! CR_CODE=$(cr_wait_exit "${name}"); then
		fail "${name}: the run ends" "it did not end within ${CR_TIMEOUT} s; the pane ends:"
		cr_show_pane "${name}"
		cr_stop_runs
		CR_CODE=$(cat -- "${CR_DIR}/out/exit-${name}" 2>/dev/null)
	fi
	cr_save_pane "${name}"
	CR_CODE=${CR_CODE:-none}
}

# --- reading the results ---

# cr_state KEY - a value of the run-state of the separate root.
cr_state() {
	sed -n "s/^$1=//p" "${CR_SEP}/var/lib/slack-update/run-state" 2>/dev/null
}

# cr_packages - the package records of the separate root, on one line.
cr_packages() {
	local record list=""
	for record in "${CR_SEP}"/var/lib/pkgtools/packages/*; do
		[ -e "${record}" ] && list+="${list:+ }${record##*/}"
	done
	printf '%s\n' "${list}"
}

# cr_journal_step STEP - EXIT:RESULT of each journal line of STEP, on one line.
cr_journal_step() {
	local journal
	journal=$(cr_state journal)
	[ -f "${journal}" ] || return 0
	awk -F'\t' -v step="$1" '$2 == step { printf "%s%s:%s", sep, $4, $6; sep = " " }
		END { print "" }' "${journal}"
}

cr_no_slackpkg_lock() {
	local file left=""
	for file in /var/lock/slackpkg.*; do
		[ -e "${file}" ] || [ -L "${file}" ] || continue
		left+="${left:+ }${file}"
	done
	assert_equal "$1: no slackpkg lock is left in /var/lock" "" "${left}"
}

# --- the runs ---

# cr_run_first - the whole cycle: update, the ChangeLog, install-new,
# upgrade-all with exit 50 and the .new prompt, the lost blacklist line, the
# guard skipping clean-system for the tagged package, the kernel check with
# update-grub.
cr_run_first() {
	local n=run-1 v=${CR_SP_VERSION} dir
	if ! cr_start_run "${n}"; then
		fail "${n}: the run starts in tmux" "tmux new-session failed"
		return 0
	fi
	cr_answer "${n}" "${n}: the new ChangeLog entries are shown in less" "(END)" q &&
		cr_answer "${n}" "${n}: the root phase asks to continue after the ChangeLog" \
			"Continue with the upgrade? [y/n]" y &&
		cr_answer "${n}" "${n}: install-new asks about the new package" \
			"Do you wish to install selected packages (Y/n)?" y &&
		cr_answer "${n}" "${n}: upgrade-all asks (before slackpkg upgrades itself)" \
			"Do you wish to upgrade selected packages (Y/n)?" y &&
		cr_answer "${n}" "${n}: upgrade-all asks again after exit 50" \
			"Do you wish to upgrade selected packages (Y/n)?" y &&
		cr_answer "${n}" "${n}: slackpkg asks about the .new file; overwrite" \
			"What do you want (K/O/R/P)?" O &&
		cr_answer "${n}" "${n}: the kernel check offers update-grub" \
			"Run update-grub now? [y/N]" y ||
		cr_stop_runs
	cr_finish_run "${n}"
	assert_equal "${n}: exit 1 (completed with warnings)" 1 "${CR_CODE}"
	assert_equal "${n}: run-state" completed-with-warnings "$(cr_state state)"
	assert_equal "${n}: Flatpak is skipped in a separate root" skipped "$(cr_state result_flatpak_system)"
	assert_equal "${n}: SBo is skipped in a separate root" skipped "$(cr_state result_sbo)"
	assert_equal "${n}: no kernel-module package in a separate root: no record" "" \
		"$(cr_state modules_kernels)$(cr_state modules_packages)"
	assert_equal "${n}: update" done "$(cr_state result_update)"
	assert_equal "${n}: install-new" done "$(cr_state result_install_new)"
	assert_equal "${n}: upgrade-all ran twice, exit 50 then done" "50:self-upgrade 0:done" \
		"$(cr_journal_step upgrade-all)"
	assert_equal "${n}: upgrade-all" done "$(cr_state result_upgrade_all)"
	assert_equal "${n}: the packages after the run" \
		"slackpkg-${v}.1-noarch-1 su-test-alpha-2.0-noarch-1 su-test-beta-1.0-noarch-1 su-test-delta-1.0-noarch-1_sut su-test-gamma-1.0-noarch-1 su-test-kernel-2.0-noarch-1" \
		"$(cr_packages)"
	dir=$(cr_state journal)
	dir=${dir%/journal}
	assert_equal "${n}: the lost blacklist line is recorded" '[0-9]+_csb' \
		"$([ -n "${dir}" ] && cat -- "${dir}/blacklist-lost" 2>/dev/null)"
	assert_equal "${n}: run-state counts one lost blacklist line" 1 "$(cr_state blacklist_lost)"
	assert_contains "${n}: the lost blacklist line is shown" 'slack-update:   [0-9]+_csb' \
		"$(cat -- "${CR_DIR}/out/pane-${n}")"
	assert_contains "${n}: the summary names the lost line" '1 blacklist line(s) lost' \
		"$(cr_state reason)"
	assert_equal "${n}: no .new file is left" 0 "$(cr_state dotnew)"
	assert_equal "${n}: the guard skipped clean-system" skipped "$(cr_state result_clean_system)"
	assert_equal "${n}: the guard names the tagged package, and only it" \
		'skipped by its guard; not known to be former stock: su-test-delta-1.0-noarch-1_sut' \
		"$(cr_state reason_clean_system)"
	assert_contains "${n}: the guard shows the blacklist line of the tag" \
		'(the blacklist line that covers it: [0-9]+_sut)' "$(cat -- "${CR_DIR}/out/pane-${n}")"
	assert_equal "${n}: the fake update-grub ran" yes \
		"$([ -e "${CR_GRUB_MARK}" ] && echo yes || echo no)"
	assert_equal "${n}: the kernel check" fixed "$(cr_state result_kernel)"
	assert_equal "${n}: a restart is needed" 1 "$(cr_state restart_needed)"
	cr_no_slackpkg_lock "${n}"
}

# cr_run_second - after the tagged package is removed, the guard lets
# clean-system run, and it removes only the former stock package.
cr_run_second() {
	local n=run-2 v=${CR_SP_VERSION}
	if ! INSTLOCKDIR=${CR_DIR}/pkgtools-lock ROOT=${CR_SEP} \
		removepkg su-test-delta-1.0-noarch-1_sut >>"${CR_DIR}/out/fixture.log" 2>&1; then
		fail "${n}: the tagged package is removed before the run" "removepkg failed"
		return 0
	fi
	if ! cr_start_run "${n}"; then
		fail "${n}: the run starts in tmux" "tmux new-session failed"
		return 0
	fi
	cr_answer "${n}" "${n}: slackpkg update finds no change and asks; no" \
		"Do you really want to download all other files (y/N)?" n &&
		cr_answer "${n}" "${n}: the root phase asks to continue" \
			"Continue with the upgrade? [y/n]" y &&
		cr_answer "${n}" "${n}: clean-system asks to remove the former stock package" \
			"Do you wish to remove selected packages (Y/n)?" y ||
		cr_stop_runs
	cr_finish_run "${n}"
	assert_equal "${n}: exit 0 (completed)" 0 "${CR_CODE}"
	assert_equal "${n}: run-state" completed "$(cr_state state)"
	assert_equal "${n}: update" done "$(cr_state result_update)"
	assert_equal "${n}: install-new" nothing "$(cr_state result_install_new)"
	assert_equal "${n}: upgrade-all" nothing "$(cr_state result_upgrade_all)"
	assert_equal "${n}: clean-system" done "$(cr_state result_clean_system)"
	assert_equal "${n}: only the former stock package was removed" \
		"slackpkg-${v}.1-noarch-1 su-test-alpha-2.0-noarch-1 su-test-beta-1.0-noarch-1 su-test-kernel-2.0-noarch-1" \
		"$(cr_packages)"
	assert_equal "${n}: the kernel check" none "$(cr_state result_kernel)"
	cr_no_slackpkg_lock "${n}"
}

# --- the csb runs ---

# cr_csb_fixture - the csb repository (cinnamon-desktop and muffin, 6.8.0 and
# 6.8.6; the SlackBuild of muffin fails) and the two _csb packages, both
# 6.7.0, installed in the separate root. Succeed when all is made.
cr_csb_fixture() {
	local name
	{
		csb_repo_new "${CR_CSB}" master cinnamon-desktop muffin &&
			csb_repo_pkg "${CR_CSB}" cinnamon-desktop 6.8.0 1 &&
			csb_repo_pkg "${CR_CSB}" muffin 6.8.6 1 fail &&
			csb_repo_commit "${CR_CSB}" "check-root"
	} >>"${CR_DIR}/out/fixture.log" 2>&1 || return 1
	cr_pkg cinnamon-desktop 6.7.0 1_csb && cr_pkg muffin 6.7.0 1_csb || return 1
	for name in cinnamon-desktop muffin; do
		INSTLOCKDIR=${CR_DIR}/pkgtools-lock installpkg --root "${CR_SEP}" \
			"${CR_DIR}/pkgs/${name}-6.7.0-noarch-1_csb.txz" >>"${CR_DIR}/out/fixture.log" 2>&1 || return 1
	done
}

# cr_csb_packages - the _csb packages of the separate root, on one line.
cr_csb_packages() {
	cr_packages | tr ' ' '\n' | grep '_csb$' | tr '\n' ' ' | sed 's/ $//'
}

# cr_csb_run NAME ARGS... - a run like the second one (no change at the
# mirror, so the same two questions), without clean-system, with the socket of
# a tmux server that has one client, on the text console /dev/tty2 (the fake
# tmux of cr_fake_tools; the socket is never opened). The arguments go after
# run. The two questions before the step csb are answered; the question of
# the step is not.
cr_csb_run() {
	local n=$1
	shift
	CR_RUN_ARGS=(--no-clean-system "--tmux-socket=${CR_DIR}/tmux.socket" "$@")
	if ! cr_start_run "${n}"; then
		fail "${n}: the run starts in tmux" "tmux new-session failed"
		return 1
	fi
	cr_answer "${n}" "${n}: slackpkg update finds no change and asks; no" \
		"Do you really want to download all other files (y/N)?" n &&
		cr_answer "${n}" "${n}: the root phase asks to continue" \
			"Continue with the upgrade? [y/n]" y
}

# cr_csb_graphical - a run with --graphical: the step csb is skipped before
# anything is synced.
cr_csb_graphical() {
	local n=run-3
	cr_csb_run "${n}" --graphical || cr_stop_runs
	cr_finish_run "${n}"
	assert_equal "${n}: exit 0 (completed)" 0 "${CR_CODE}"
	assert_equal "${n}: run-state" completed "$(cr_state state)"
	assert_equal "${n}: csb is skipped" skipped "$(cr_state result_csb)"
	assert_equal "${n}: csb is skipped for the graphical session" graphical "$(cr_state csb_skip)"
	assert_contains "${n}: the reason says text console" "text console (tty)" "$(cr_state reason_csb)"
	assert_equal "${n}: csb was never synced: no checkout" no \
		"$([ -e "${CR_SEP}/var/lib/slack-update/csb" ] && echo yes || echo no)"
	assert_equal "${n}: csb was never synced: no work directory" no \
		"$([ -e "${CR_SEP}/var/lib/slack-update/csb-work" ] && echo yes || echo no)"
	assert_equal "${n}: csb-built is not written" no \
		"$([ -e "${CR_SEP}/var/lib/slack-update/csb-built" ] && echo yes || echo no)"
	assert_equal "${n}: no upgradepkg call" no \
		"$([ -e "${CR_DIR}/out/upgradepkg.log" ] && echo yes || echo no)"
	assert_equal "${n}: the _csb packages are as they were" \
		"cinnamon-desktop-6.7.0-noarch-1_csb muffin-6.7.0-noarch-1_csb" "$(cr_csb_packages)"
	assert_contains "${n}: the summary shows the skipped row" "skipped (" \
		"$(grep -E '^  csb ' "${CR_DIR}/out/pane-${n}")"
	cr_no_slackpkg_lock "${n}"
}

# cr_csb_build - a run from a text console: the step syncs root's checkout,
# shows the two packages, asks, builds cinnamon-desktop, installs it with the
# fake upgradepkg, and fails at muffin.
cr_csb_build() {
	local n=run-4 state=${CR_SEP}/var/lib/slack-update work calls bad head
	cr_csb_run "${n}" &&
		cr_answer "${n}" "${n}: the step csb asks to build the two packages" \
			"Build and install these packages? [y/n]" y ||
		cr_stop_runs
	cr_finish_run "${n}"
	assert_equal "${n}: exit 1 (completed with warnings)" 1 "${CR_CODE}"
	assert_equal "${n}: run-state" completed-with-warnings "$(cr_state state)"
	assert_equal "${n}: csb is incomplete" incomplete "$(cr_state result_csb)"
	assert_equal "${n}: one package done, one failed, none skipped" "1 1 0" "$(cr_state csb_counts)"
	assert_contains "${n}: the reason names the work directory that is kept" \
		"is kept until the next csb step" "$(cr_state reason_csb)"
	assert_equal "${n}: only cinnamon-desktop was installed, by the fake upgradepkg" \
		"cinnamon-desktop-6.8.0-x86_64-1_csb muffin-6.7.0-noarch-1_csb" "$(cr_csb_packages)"
	assert_equal "${n}: upgradepkg was called once" 1 \
		"$(grep -c . "${CR_DIR}/out/upgradepkg.log" 2>/dev/null)"
	assert_contains "${n}: upgradepkg installed the package of the work directory" \
		"--install-new --reinstall ${state}/csb-work/" "$(cat "${CR_DIR}/out/upgradepkg.log" 2>/dev/null)"

	assert_equal "${n}: the checkout is under the separate root" yes \
		"$([ -d "${state}/csb/.git" ] && echo yes || echo no)"
	bad=$(find "${state}/csb" ! -user root 2>/dev/null | head -n 3 | tr '\n' ' ')
	assert_equal "${n}: the checkout is owned by root throughout" "" "${bad}"
	head=$(git -C "${CR_CSB}" rev-parse HEAD 2>/dev/null)
	assert_equal "${n}: the checkout is at the head of the csb repository" "${head}" \
		"$(git -C "${state}/csb" rev-parse HEAD 2>/dev/null)"
	assert_equal "${n}: csb-built records that head" "${head}" \
		"$(sed -n '1s/ .*//p' "${state}/csb-built" 2>/dev/null)"
	# shellcheck disable=SC2012 # the names are the tool's own and have no blanks
	work=$(ls -d "${state}"/csb-work/run-* 2>/dev/null | head -n 1)
	# shellcheck disable=SC2010 # the names are the tool's own and have no blanks
	assert_equal "${n}: the work directory is kept, one" 1 \
		"$(ls -d "${state}"/csb-work/run-* 2>/dev/null | grep -c .)"
	assert_equal "${n}: the work directory is mode 700, owned by root" "700 root" \
		"$([ -n "${work}" ] && stat -c '%a %U' "${work}")"
	calls=$([ -n "${work}" ] && cat -- "${work}/calls" 2>/dev/null)
	assert_contains "${n}: the SlackBuild of cinnamon-desktop ran in its directory of the checkout" \
		"PWD=${state}/csb/cinnamon-desktop" "${calls}"
	assert_contains "${n}: the SlackBuilds built in the work directory, not in /tmp/csb" \
		"TMP=${work}/tmp" "${calls}"
	assert_contains "${n}: the SlackBuilds wrote their packages in the work directory" \
		"OUTPUT=${work}/out" "${calls}"
	assert_equal "${n}: both SlackBuilds ran, in BUILD_ORDER order" "cinnamon-desktop muffin" \
		"$(printf '%s\n' "${calls}" | sed -n 's/^PRGNAM=//p' | tr '\n' ' ' | sed 's/ $//')"
	assert_contains "${n}: the summary shows the incomplete row" "incomplete (" \
		"$(grep -E '^  csb ' "${CR_DIR}/out/pane-${n}")"
	cr_no_slackpkg_lock "${n}"
}

# --- the ELILO runs ---

# cr_inside PATH - succeed when PATH, with its links followed, is below the
# separate root.
cr_inside() {
	local root path
	root=$(readlink -e -- "${CR_SEP:?}") && path=$(readlink -m -- "$1") &&
		[ "${root}" = "$(readlink -e -- "${CR_DIR:?}")/root" ] || return 1
	case "${path}" in
	"${root}"/?*) return 0 ;;
	esac
	return 1
}

# cr_elilo_fixture - make the separate root boot ELILO, with the installed kernel
# on its EFI partition, and put the next kernel at the mirror. Nothing is written in
# the separate root unless the paths of the test copy are below it (cr_check_copy),
# every directory that is written there is below it with its links followed, and it
# has no dev and no proc yet, so that the files and links made in them are new.
cr_elilo_fixture() {
	# Read by the functions of elilo-fixture.sh.
	local R=${CR_SEP:?} EFIVARS="" path
	cr_check_copy || return 1
	for path in dev proc; do
		[ ! -e "${R}/${path}" ] && [ ! -L "${R}/${path}" ] || return 1
	done
	for path in boot/efi/EFI/Slackware sys/firmware/efi/efivars proc proc/self \
		dev/disk/by-partuuid dev/disk/by-uuid dev/disk/by-label; do
		cr_inside "${R}/${path}" || return 1
	done
	elilo_fixture_machine || return 1
	CR_ESP=${R}/boot/efi/EFI/Slackware
	# Its status is that of its last command alone.
	[ -s "${CR_ESP}/elilo.conf" ] &&
		[ -s "${R}/sys/firmware/efi/efivars/BootOrder-${EFI_VENDOR}" ] || return 1
	cp "${R}/boot/vmlinuz-${CR_KVER_NEW}" "${CR_ESP}/vmlinuz" &&
		cp "${R}/boot/initrd-${CR_KVER_NEW}.img" "${CR_ESP}/initrd.gz" &&
		cp "${CR_ESP}/elilo.conf" "${CR_DIR}/elilo.conf.saved" || return 1
	rm -f "${CR_GRUB_MARK}"

	cr_kernel_pkg 3.0 "${CR_KVER_NEXT}" &&
		rm -f "${CR_MIRROR}/slackware64/a/su-test-kernel-2.0-noarch-1.txz" &&
		cp "${CR_DIR}/pkgs/su-test-kernel-3.0-noarch-1.txz" "${CR_MIRROR}/slackware64/a/" &&
		mv "${CR_MIRROR}/ChangeLog.txt" "${CR_DIR}/ChangeLog.old" || return 1
	{
		printf 'Mon Nov 30 12:00:00 UTC 2026\n'
		printf 'a/su-test-kernel-3.0-noarch-1.txz:  Upgraded.\n'
		printf '+--------------------------+\n'
		cat "${CR_DIR}/ChangeLog.old"
	} >"${CR_MIRROR}/ChangeLog.txt" || return 1
	cr_mirror_indexes
}

# cr_esp_is NAME VERSION - the EFI partition of the separate root has the kernel
# and the initrd of VERSION, as the package has them, and else what it had.
cr_esp_is() {
	assert_equal "$1: the kernel on the EFI partition" "kernel $2" "$(cat "${CR_ESP}/vmlinuz" 2>/dev/null)"
	assert_equal "$1: the initrd on the EFI partition" "initrd $2" "$(cat "${CR_ESP}/initrd.gz" 2>/dev/null)"
	assert_equal "$1: the names in the directory of ELILO" "elilo.conf elilo.efi initrd.gz vmlinuz " \
		"$(find "${CR_ESP}" -mindepth 1 -printf '%f\n' 2>/dev/null | sort | tr '\n' ' ')"
	assert_equal "$1: elilo.conf is as it was" "" \
		"$(diff "${CR_DIR}/elilo.conf.saved" "${CR_ESP}/elilo.conf" 2>&1)"
	assert_equal "$1: update-grub was not run" no \
		"$([ -e "${CR_GRUB_MARK}" ] && echo yes || echo no)"
}

# cr_elilo_no - a run that upgrades the kernel: the copy to the EFI partition is
# offered, and a no leaves it as it was and fails the run. It is started as from a
# graphical session, so that the step csb is skipped, and without clean-system.
cr_elilo_no() {
	local n=run-5
	CR_CODE=""
	CR_RUN_ARGS=(--no-clean-system --graphical)
	if ! cr_start_run "${n}"; then
		fail "${n}: the run starts in tmux" "tmux new-session failed"
		return 0
	fi
	cr_answer "${n}" "${n}: the new ChangeLog entries are shown in less" "(END)" q &&
		cr_answer "${n}" "${n}: the root phase asks to continue after the ChangeLog" \
			"Continue with the upgrade? [y/n]" y &&
		cr_answer "${n}" "${n}: upgrade-all asks" \
			"Do you wish to upgrade selected packages (Y/n)?" y &&
		cr_answer "${n}" "${n}: the kernel check offers the copy; no" \
			"Copy these files to the EFI partition now? [y/N]" n ||
		cr_stop_runs
	cr_finish_run "${n}"
	assert_equal "${n}: exit 2 (failed)" 2 "${CR_CODE}"
	assert_equal "${n}: run-state" "failed kernel" "$(cr_state state) $(cr_state step)"
	assert_equal "${n}: the kernel check" declined "$(cr_state result_kernel)"
	assert_equal "${n}: upgrade-all" done "$(cr_state result_upgrade_all)"
	assert_equal "${n}: the boot loader and the package that it follows" \
		"elilo-efi su-test-kernel" "$(cr_state bootloader) $(cr_state elilo_package)"
	assert_contains "${n}: the question names the files of the separate root" \
		"${CR_SEP}/boot/vmlinuz-${CR_KVER_NEXT}" "$(cat -- "${CR_DIR}/out/pane-${n}")"
	assert_contains "${n}: the command to do it by hand" \
		"cp ${CR_SEP}/boot/vmlinuz-${CR_KVER_NEXT} ${CR_ESP}/vmlinuz" \
		"$(cat -- "${CR_DIR}/out/pane-${n}")"
	cr_esp_is "${n}" "${CR_KVER_NEW}"
	cr_no_slackpkg_lock "${n}"
}

# cr_elilo_yes - the next run, with no kernel change: it offers the copy again,
# and a yes copies the kernel and the initrd.
cr_elilo_yes() {
	local n=run-6
	if ! cr_start_run "${n}"; then
		fail "${n}: the run starts in tmux" "tmux new-session failed"
		return 0
	fi
	cr_answer "${n}" "${n}: slackpkg update finds no change and asks; no" \
		"Do you really want to download all other files (y/N)?" n &&
		cr_answer "${n}" "${n}: the root phase asks to continue" \
			"Continue with the upgrade? [y/n]" y &&
		cr_answer "${n}" "${n}: the kernel check offers the copy again; yes" \
			"Copy these files to the EFI partition now? [y/N]" y ||
		cr_stop_runs
	cr_finish_run "${n}"
	assert_equal "${n}: exit 1 (completed with warnings)" 1 "${CR_CODE}"
	assert_equal "${n}: run-state" completed-with-warnings "$(cr_state state)"
	assert_equal "${n}: upgrade-all" nothing "$(cr_state result_upgrade_all)"
	assert_equal "${n}: the kernel check" fixed "$(cr_state result_kernel)"
	assert_equal "${n}: a restart is needed" 1 "$(cr_state restart_needed)"
	cr_esp_is "${n}" "${CR_KVER_NEXT}"
	cr_no_slackpkg_lock "${n}"
}

# cr_check_installed_refusal - the normal build, run as root with test mode
# and an override asked for in the environment, refuses with exit 3.
# --print-config is used so that nothing would happen even if it did not.
cr_check_installed_refusal() {
	local out status
	out=$(/usr/bin/env -i PATH=/usr/sbin:/sbin:/usr/bin:/bin HOME=/root TERM=dumb \
		SLACK_UPDATE_TEST_MODE=1 SLACK_UPDATE_SLACKPKG=/bin/false \
		"${CR_REPO}/build/slack-update-root" --print-config 2>&1)
	status=$?
	assert_equal "the normal build, as root, refuses test mode from the environment: exit 3" \
		3 "${status}"
	assert_contains "the normal build names the variable it refuses" \
		'refusing to run as root with SLACK_UPDATE_' "${out}"
}

# cr_check_root_refusal - the normal build of the front end, run as root,
# refuses with exit 3 before it looks at anything else: this test holds the
# run lock, and the refusal must not be the one for a run in progress
# (exit criterion 1). Standard input is empty, so that nothing could be
# answered even if it went on.
cr_check_root_refusal() {
	local out status
	out=$(/usr/bin/env -i PATH=/usr/sbin:/sbin:/usr/bin:/bin HOME=/root TERM=dumb \
		"${CR_REPO}/build/slack-update" upgrade 2>&1 </dev/null)
	status=$?
	assert_equal "the front end run as root: exit 3" 3 "${status}"
	assert_contains "the front end run as root: the reason" \
		'must be run as a normal user, not as root' "${out}"
	assert_equal "the front end run as root: refused before the run lock is looked at" \
		0 "$(printf '%s\n' "${out}" | grep -c 'in progress')"
}

# cr_gate_refused NAME REASON - the test copy of the root phase, started
# directly as root with "run" in the separate root as the caller changed it,
# refuses with exit 3, names REASON and starts no run (exit criterion 2).
# The run-state of the run before must still be there. timeout ends it if the
# gate let it go on; standard input is empty, so it could answer nothing.
cr_gate_refused() {
	local name="gate, $1" out status
	cr_copy_words
	out=$(timeout "${CR_TIMEOUT}" "${CR_WORDS[@]}" TERM=dumb "${CR_COPY}" run \
		"--accepted=${CR_ACCEPTED}" 2>&1 </dev/null)
	status=$?
	printf '%s\n' "${out}" >"${CR_DIR}/out/gate-${1// /-}"
	assert_equal "${name}: the root phase exits 3" 3 "${status}"
	assert_contains "${name}: the reason is printed" "$2" "${out}"
	assert_contains "${name}: the run was not started" 'the run was not started' "${out}"
	assert_equal "${name}: run-state is that of the run before" completed "$(cr_state state)"
}

# cr_check_gate - each case of the gate, one at a time, in the separate root
# left by the second run; each change is undone before the next.
cr_check_gate() {
	local etc=${CR_SEP}/etc fd=${CR_SEP}/usr/libexec/slackpkg/functions.d made_fd=0
	cp -p "${etc}/os-release" "${CR_DIR}/os-release.saved" &&
		cp -p "${etc}/slackpkg/mirrors" "${CR_DIR}/mirrors.saved" || {
		fail "gate: the files of the separate root are saved" "cp failed"
		return
	}

	printf 'NAME=Slackware\nVERSION_ID=16.0\n' >"${etc}/os-release"
	cr_gate_refused "an unknown release" "installed release is unknown"
	cp -p "${CR_DIR}/os-release.saved" "${etc}/os-release"

	printf 'file://%s/slackware64-15.0/\n' "${CR_DIR}/mirror" >"${etc}/slackpkg/mirrors"
	cr_gate_refused "a mirror of another release" "mirror release is 15.0"
	cp -p "${CR_DIR}/mirrors.saved" "${etc}/slackpkg/mirrors"

	: >"${etc}/lilo.conf"
	cr_gate_refused "a lilo configuration" "bootloader is several"
	rm -f "${etc}/lilo.conf"

	: >"${CR_SEP}/boot/efi/EFI/GRUB/elilo.conf"
	cr_gate_refused "an ELILO configuration without EFI variables" \
		"bootloader is several; only grub-efi and elilo-efi are supported"
	rm -f "${CR_SEP}/boot/efi/EFI/GRUB/elilo.conf"

	[ -d "${fd}" ] || { mkdir -p "${fd}" && made_fd=1; }
	: >"${fd}/slackpkgplus.sh"
	cr_gate_refused "a slackpkg+ file" "slackpkg variant is slackpkg+"
	rm -f "${fd}/slackpkgplus.sh"
	[ "${made_fd}" -eq 0 ] || rmdir "${fd}"
}

# cr_compare_snapshots - the real paths are as they were.
cr_compare_snapshots() {
	local diff paths
	paths=$(printf '%s, ' "${CR_WATCHED[@]}")
	paths+="the EFI boot variables"
	cr_snapshot "${CR_DIR}/snapshot/after"
	diff=$(diff "${CR_DIR}/snapshot/before" "${CR_DIR}/snapshot/after")
	if [ -z "${diff}" ]; then
		pass "the real ${paths} are unchanged"
	else
		fail "the real ${paths} are unchanged" "differences (< before, > after):"
		printf '%s\n' "${diff}" >"${CR_DIR}/out/snapshot-diff"
		head -n 40 "${CR_DIR}/out/snapshot-diff" | sed 's/^/    | /'
	fi
}

main() {
	cr_require_root
	cr_require_build
	cr_require_plain_slackpkg
	cr_require_gpg_key
	# The run lock first: once it is held, no new check of a watch starts.
	cr_take_run_lock
	cr_require_no_slackpkg_lock
	cr_setup_dir
	# No relative path of any tool can then land in the repository.
	cd "${CR_DIR}" || exit 2
	printf '# check-root in %s\n' "${CR_DIR}"
	cr_snapshot "${CR_DIR}/snapshot/before"

	cr_check_installed_refusal
	cr_check_root_refusal

	if ! cr_fixture; then
		fail "the fixture is built" "see fixture.log in the log"
	elif ! cr_fake_update_grub || ! cr_fake_tools || ! cr_build_copy; then
		fail "the test copy of the root phase is built" "sed or chmod failed in ${CR_DIR}"
	elif ! cr_check_copy; then
		fail "the test copy resolves its paths into the separate root" \
			"nothing was run; its --print-config gave: $(tr '\n' ' ' <"${CR_DIR}/out/print-config")"
	else
		pass "the fixture and the test copy are built"
		cr_run_first
		if [ "${CR_CODE}" = 1 ]; then
			cr_run_second
			cr_check_gate
			if cr_csb_fixture; then
				cr_csb_graphical
				cr_csb_build
			else
				fail "the csb fixture is built" "see fixture.log in the log"
			fi
			if cr_elilo_fixture; then
				cr_elilo_no
				if [ "${CR_CODE}:$(cr_state result_kernel)" = 2:declined ]; then
					cr_elilo_yes
				else
					fail "run-6: the second ELILO run" "not started, because run-5 did not end as expected"
				fi
			else
				fail "the ELILO fixture is built" "see fixture.log in the log"
			fi
		else
			fail "run-2: the second run" "not started, because run-1 did not end as expected"
		fi
	fi

	cr_compare_snapshots
	finish
}

main "$@"; exit $?
