#!/bin/bash
#
# Tests of the pre-flight checks, through the hidden test commands
# --preflight and --ask of the root phase.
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
# shellcheck source=src/cycle-common.sh
. "${tests_dir}/../src/cycle-common.sh"
# shellcheck source=src/elilo-common.sh
. "${tests_dir}/../src/elilo-common.sh"

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

# The tests set the session variables themselves.

TAB=$'\t'
holder=""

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
trap release_lock EXIT

# pf MODE - run the pre-flight in the root phase; sets OUT and STATUS.
pf() {
	run_root --preflight "$1"
}

# has LEVEL CODE - succeed when OUT has a finding of that level and code.
has() {
	case "${TAB}${OUT}" in
	*"${TAB}$1${TAB}$2${TAB}"* | *"
$1${TAB}$2${TAB}"*) return 0 ;;
	esac
	case "${OUT}" in
	"$1${TAB}$2${TAB}"*) return 0 ;;
	esac
	return 1
}

# expect NAME LEVEL CODE - assert the finding is there.
expect() {
	if has "$2" "$3"; then pass "$1"; else fail "$1" "no $2 $3 in '${OUT}'"; fi
}

# expect_none NAME CODE - assert no finding with that code.
expect_none() {
	local line found=""
	while IFS= read -r line; do
		case "${line}" in
		*"${TAB}$2${TAB}"*) found=${line} ;;
		esac
	done <<<"${OUT}"
	if [ -z "${found}" ]; then pass "$1"; else fail "$1" "unexpected '${found}'"; fi
}

# finding CODE - print the message of the finding.
finding() {
	local line
	while IFS= read -r line; do
		case "${line}" in
		*"${TAB}$1${TAB}"*) printf '%s\n' "${line#*"${TAB}$1${TAB}"}" ;;
		esac
	done <<<"${OUT}"
}

# A block code: a changed fixture gives "block CODE" and a non-zero status.
expect_block() {
	expect "$1" block "$2"
	if [ "${STATUS}" -ne 0 ]; then pass "$1 returns non-zero"; else fail "$1 returns non-zero" "status ${STATUS}"; fi
}

# A warn code: "warn CODE" and status 0.
expect_warn() {
	expect "$1" warn "$2"
	assert_equal "$1 returns 0" 0 "${STATUS}"
}

# --- the baseline: the fake root passes every check ---
cycle_fixture_new
pf root
assert_equal "root mode: nothing found" "" "${OUT}"
assert_equal "root mode: returns 0" 0 "${STATUS}"
pf user
assert_equal "user mode: nothing found" "" "${OUT}"
assert_equal "user mode: returns 0" 0 "${STATUS}"

# --- root-user ---
# The root phase refuses to run with SLACK_UPDATE_* set as root, so these
# call the function in this shell.
cycle_config
OUT=$(SLACK_UPDATE_EUID=0 cycle_preflight user)
STATUS=$?
expect_block "effective user 0 in user mode" root-user
OUT=$(SLACK_UPDATE_EUID=0 cycle_preflight root)
expect_none "effective user 0 in root mode has no root-user" root-user
OUT=$(SLACK_UPDATE_EUID=1000 cycle_preflight user)
expect_none "ordinary effective user has no root-user" root-user

# --- gate ---
cycle_fixture_new
printf 'VERSION_ID=15.0\nVERSION_CODENAME=stable\n' >"${R}/etc/os-release"
pf root
expect_block "gate: installed release is not current" gate
cycle_fixture_new
: >"${R}/etc/lilo.conf"
pf root
expect_block "gate: a second bootloader" gate

# --- run-lock ---
cycle_fixture_new
hold_lock
pf user
expect_block "user mode: run lock held" run-lock
pf root
expect_none "root mode does not test the run lock" run-lock
release_lock

# --- slackpkg-lock ---
cycle_fixture_new
: >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.99999"
pf root
expect_block "slackpkg lock, process not running" slackpkg-lock
pf user
expect_block "slackpkg lock in user mode" slackpkg-lock

# --- mirror-count ---
cycle_fixture_new
: >"${R}/etc/slackpkg/mirrors"
pf root
expect_block "no mirror" mirror-count
cycle_fixture_new
printf 'https://a.example/slackware64-current/\nhttps://b.example/slackware64-current/\n' \
	>"${R}/etc/slackpkg/mirrors"
pf root
expect_block "two mirrors" mirror-count

# --- release-mismatch ---
cycle_fixture_new
printf 'https://a.example/slackware64-16.0/\n' >"${R}/etc/slackpkg/mirrors"
pf root
expect_block "mirror 16.0, installed current" release-mismatch
cycle_fixture_new
pf root
expect_none "agreeing releases have no mismatch" release-mismatch
expect_none "one mirror has no mirror-count" mirror-count

# --- release-changed ---
cycle_fixture_new
printf 'format=1\nstate=completed\nlast_release_installed=16.0\nlast_release_mirror=16.0\n' \
	>"${R}/var/lib/slack-update/run-state"
pf root
expect_warn "releases changed since the last completed run" release-changed
assert_contains "the message shows the old and new installed release" \
	"installed 16.0 -> current" "$(finding release-changed)"
printf 'format=1\nstate=completed\nlast_release_installed=current\nlast_release_mirror=current\n' \
	>"${R}/var/lib/slack-update/run-state"
pf root
expect_none "same releases as the last run" release-changed
printf 'format=1\nstate=completed\n' >"${R}/var/lib/slack-update/run-state"
pf root
expect_none "no recorded releases, no warning" release-changed
cycle_fixture_new
printf 'format=1\nstate=completed\nlast_release_installed=16.0\nlast_release_mirror=16.0\n' \
	>"${R}/var/lib/slack-update/run-state"
printf 'https://a.example/slackware64-16.0/\n' >"${R}/etc/slackpkg/mirrors"
pf root
expect_none "releases that disagree give no release-changed" release-changed

# --- conf-outdated ---
cycle_fixture_new
sed -i 's/^# v16.0$/# v15.0/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "version comment older than slackpkg" conf-outdated
cycle_fixture_new
printf 'SLACKCFVERSION=15.0\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "SLACKCFVERSION older than slackpkg" conf-outdated
cycle_fixture_new
printf 'SLACKCFVERSION=16.0\n' >>"${R}/etc/slackpkg/slackpkg.conf"
sed -i 's/^# v16.0$/# v15.0/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "SLACKCFVERSION wins over the comment" conf-outdated
cycle_fixture_new
sed -i 's/^# v16.0$/# v16/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "a shorter version is a prefix" conf-outdated
cycle_fixture_new
sed -i '/^# v16.0$/d' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "no SLACKCFVERSION and no version comment" conf-outdated
assert_contains "the message says the version is not found" "no version" "$(finding conf-outdated)"
cycle_fixture_new
printf 'SLACKCFVERSION=\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "an empty SLACKCFVERSION falls back to the comment" conf-outdated

# --- batch ---
cycle_fixture_new
sed -i 's/^BATCH=off$/BATCH=on/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "BATCH=on" batch
cycle_fixture_new
sed -i 's/^DEFAULT_ANSWER=n$/DEFAULT_ANSWER=y/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "DEFAULT_ANSWER=y" batch
cycle_fixture_new
printf 'BATCH="on"\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "a quoted last assignment wins" batch
printf 'BATCH=off\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "a later assignment wins" batch

# slackpkg sources the file: comments and "export" are understood.
cycle_fixture_new
sed -i 's/^BATCH=off$/BATCH=on # unattended/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "BATCH=on with a comment" batch
cycle_fixture_new
sed -i 's/^DEFAULT_ANSWER=n$/DEFAULT_ANSWER="y" # c/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "DEFAULT_ANSWER quoted with a comment" batch
cycle_fixture_new
sed -i 's/^BATCH=off$/export BATCH=on/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_block "export BATCH=on" batch
cycle_fixture_new
sed -i 's/^CHECKGPG=on$/export CHECKGPG=off  # c/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_warn "export CHECKGPG=off with a comment" checkgpg-off
cycle_fixture_new
sed -i 's/^BATCH=off$/BATCH="off" # c/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "a quoted off with a comment is fine" batch

# Any other form that assigns a key fails closed.
conf_form() {
	cycle_fixture_new
	printf '%s\n' "$1" >>"${R}/etc/slackpkg/slackpkg.conf"
	pf root
}
conf_form 'BATCH=$(echo on)'
expect_block "BATCH=\$(echo on) is unreadable" batch
assert_contains "the block names the key" BATCH "$(finding batch)"
conf_form 'BATCH+=on'
expect_block "BATCH+=on is unreadable" batch
conf_form 'BATCH=on&'
expect_block "BATCH=on& is unreadable" batch
conf_form 'BATCH=(on)'
expect_block "BATCH=(on) is unreadable" batch
cycle_fixture_new
printf 'MYBATCH=on\nFOO=x\n' >>"${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_none "MYBATCH=on is not BATCH" batch
conf_form 'X=1; BATCH=on'
expect_block "X=1; BATCH=on is unreadable" batch
conf_form 'BATCH=o"n"'
expect_block "BATCH=o\"n\" is unreadable" batch
conf_form 'DEFAULT_ANSWER=$A'
expect_block "DEFAULT_ANSWER=\$A is unreadable" batch
assert_contains "the block names DEFAULT_ANSWER" DEFAULT_ANSWER "$(finding batch)"
conf_form 'CHECKGPG=$(echo off)'
expect_warn "CHECKGPG=\$(...) is unreadable" checkgpg-off
conf_form 'TEMP=$HOME/tmp'
expect_block "TEMP=\$HOME/tmp is unreadable" space-block
assert_contains "the block names TEMP" TEMP "$(finding space-block)"
conf_form 'SLACKCFVERSION=$X'
expect_block "SLACKCFVERSION=\$X is unreadable" conf-outdated

# --- space ---
cycle_fixture_new
FAKE_DF_FREE=5242879 pf root
expect_block "5242879 KiB free" space-block
expect_none "a block has no warn" space-warn
FAKE_DF_FREE=5242880 pf root
expect_warn "5242880 KiB free" space-warn
expect_none "5242880 has no block" space-block
FAKE_DF_FREE=10485759 pf root
expect_warn "10485759 KiB free" space-warn
FAKE_DF_FREE=10485760 pf root
expect_none "10485760 KiB free: no warn" space-warn
expect_none "10485760 KiB free: no block" space-block
# TEMP that does not exist yet: the nearest existing parent is checked.
sed -i 's|^TEMP=.*|TEMP=/var/no/such/dir|' "${R}/etc/slackpkg/slackpkg.conf"
FAKE_DF_FREE=5242879 pf root
expect_block "missing TEMP uses its parent" space-block

# --- blacklist-gap ---
cycle_fixture_new
pkg_add foo-1.0-x86_64-1_xyz usr/bin/foo
pf root
expect_warn "tagged package with no blacklist line" blacklist-gap
assert_contains "the message names the package" "foo-1.0-x86_64-1_xyz" \
	"$(finding blacklist-gap)"
printf '[0-9]+_xyz\n' >>"${R}/etc/slackpkg/blacklist"
pf root
expect_none "a blacklist line covers it" blacklist-gap
cycle_fixture_new
printf '# [0-9]+_xyz\n' >>"${R}/etc/slackpkg/blacklist"
pkg_add foo-1.0-x86_64-1_xyz usr/bin/foo
pf root
expect_warn "a comment line does not cover it" blacklist-gap
cycle_fixture_new
pkg_add foo-1.0-x86_64-1 usr/bin/foo
pf root
expect_none "a stock package needs no blacklist line" blacklist-gap

# --- reboot-pending ---
cycle_fixture_new
FAKE_UNAME_R=6.18.45 pf root
expect_warn "running kernel differs from the installed one" reboot-pending
FAKE_UNAME_R=7.3.4 pf root
expect_none "running kernel is the installed one" reboot-pending

# --- run-interrupted ---
cycle_fixture_new
printf 'format=1\nstate=in-progress\nstep=upgrade_all\n' >"${R}/var/lib/slack-update/run-state"
pf user
expect_warn "user mode: in progress with no lock held" run-interrupted
assert_contains "the message names the step" "upgrade_all" "$(finding run-interrupted)"
pf root
expect_warn "root mode: in progress is interrupted" run-interrupted
hold_lock
pf user
expect_none "user mode: a run in progress is not interrupted" run-interrupted
release_lock
printf 'format=1\nstate=completed\n' >"${R}/var/lib/slack-update/run-state"
pf root
expect_none "a completed run is not interrupted" run-interrupted

# --- kernel-owed ---

# owed_state LINE... - run-state of format 1 with the lines.
owed_state() {
	printf '%s\n' format=1 "$@" >"${R}/var/lib/slack-update/run-state"
}

# owed_pf NAME WHY - the finding in both modes, with WHY; none for an empty WHY.
# It never is a question, and nothing is blocked by it.
owed_pf() {
	local mode
	for mode in user root; do
		pf "${mode}"
		if [ -z "$2" ]; then
			expect_none "kernel-owed, ${mode}: $1" kernel-owed
		else
			expect "kernel-owed, ${mode}: $1" info kernel-owed
			assert_equal "kernel-owed, ${mode}, the message: $1" \
				"do not restart the machine before this run has checked the kernel and the boot loader again: $2. If you are asked about a pending reboot, answer yes to go on" \
				"$(finding kernel-owed)"
			assert_equal "kernel-owed, ${mode}, once: $1" 1 "$(grep -c 'kernel-owed' <<<"${OUT}")"
			assert_equal "kernel-owed, ${mode}, no block: $1" 0 "${STATUS}"
		fi
		assert_equal "kernel-owed, ${mode}, no error: $1" "" "${ERR}"
	done
}
OWED_FAILED="the kernel and bootloader check of the previous run failed"
OWED_GRUB="update-grub was declined in the previous run"
OWED_ELILO="the copy to the EFI partition was declined in the previous run"
OWED_STOPPED="the previous run did not finish"
OWED_EARLY="the previous run stopped before it checked the kernel"
cycle_fixture_new
owed_pf "no run-state" ""
for result in "" ok fixed none unchecked; do
	owed_state state=completed ${result:+"result_kernel=${result}"} reason_kernel=why
	owed_pf "a kernel check '${result}'" ""
done
owed_state state=failed step=update reason=x
owed_pf "a run that failed before, and owes nothing" ""
owed_state state=failed step=kernel bootloader=grub-efi result_kernel=failed \
	'reason_kernel=/boot/initrd-7.4.0.img does not exist (version 7.4.0)'
owed_pf "failed" "${OWED_FAILED} (that run said: /boot/initrd-7.4.0.img does not exist (version 7.4.0))"
owed_state state=failed step=kernel result_kernel=failed
owed_pf "failed, no reason" "${OWED_FAILED}"
owed_state state=failed step=kernel bootloader=grub-efi result_kernel=declined \
	'reason_kernel=update-grub was declined; /boot/grub/grub.cfg has no linux line for 7.4.0'
owed_pf "declined" "${OWED_GRUB} (that run said: /boot/grub/grub.cfg has no linux line for 7.4.0)"
owed_state state=failed step=kernel bootloader=elilo-efi result_kernel=declined \
	'reason_kernel=the copy to the EFI partition was declined; a is not a copy of b'
owed_pf "declined, ELILO" "${OWED_ELILO} (that run said: a is not a copy of b)"
# The run that owed it stopped before its check.
owed_state state=cancelled step=update result_kernel=failed \
	"reason_kernel=${OWED_GRUB}; the kernel has not been checked again yet"
owed_pf "owed since the run before" "${OWED_EARLY} (that run said: ${OWED_GRUB})"
owed_state state=failed step=update result_kernel=failed \
	"reason_kernel=$(printf '%0200d' 0); the kernel has not been checked again yet"
owed_pf "owed since the run before, a long reason" "${OWED_EARLY}"
owed_state state=failed step=update result_kernel=failed \
	"reason_kernel=$(printf 'a\033b'); the kernel has not been checked again yet"
owed_pf "owed since the run before, a reason with an escape" "${OWED_EARLY}"
owed_state state=in-progress step=upgrade_all
owed_pf "in progress" "${OWED_STOPPED}"
owed_state state=in-progress step=sbo result_kernel=ok 'reason_kernel=the new kernel is in grub.cfg'
owed_pf "in progress after a good check" "${OWED_STOPPED}"
owed_state state=in-progress step=sbo result_kernel=declined 'reason_kernel=update-grub was declined; x'
owed_pf "in progress after a no" "${OWED_STOPPED} (that run said: update-grub was declined; x)"
owed_state state=in-progress step=update result_kernel=failed \
	"reason_kernel=${OWED_FAILED}; the kernel has not been checked again yet"
owed_pf "in progress, owed since the run before" "${OWED_STOPPED}"
owed_state state=in-progress step=update result_kernel=failed \
	"reason_kernel=${OWED_STOPPED}; the kernel has not been checked again yet"
owed_pf "two runs that stopped" "${OWED_STOPPED}"
hold_lock
pf user
expect_none "kernel-owed: a run in progress has not stopped" kernel-owed
release_lock
# A reason that is long, or has a control character, is left out.
owed_state state=failed step=kernel result_kernel=failed "reason_kernel=$(printf '%0200d' 0)"
owed_pf "a long reason" "${OWED_FAILED}"
owed_state state=failed step=kernel result_kernel=failed "reason_kernel=$(printf 'a\tb')"
owed_pf "a reason with a tab" "${OWED_FAILED}"
owed_state state=failed step=kernel result_kernel=failed "reason_kernel=$(printf 'a\033[2Jb')"
owed_pf "a reason with an escape" "${OWED_FAILED}"
owed_state state=failed state=failed result_kernel=failed
owed_pf "a damaged run-state" ""
# Before the question about the pending reboot.
owed_state state=failed step=kernel result_kernel=failed
for mode in user root; do
	FAKE_UNAME_R=6.18.45 pf "${mode}"
	assert_equal "kernel-owed, ${mode}: before the pending reboot" "kernel-owed reboot-pending " \
		"$(printf '%s\n' "${OUT}" | cut -f2 | grep -E '^(kernel-owed|reboot-pending)$' | tr '\n' ' ')"
done

# --- checkgpg-off ---
cycle_fixture_new
sed -i 's/^CHECKGPG=on$/CHECKGPG=off/' "${R}/etc/slackpkg/slackpkg.conf"
pf root
expect_warn "CHECKGPG=off" checkgpg-off

# --- info ---
cycle_fixture_new
DISPLAY=:0 pf user
expect "graphical session in user mode" info graphical
assert_equal "an info leaves 0" 0 "${STATUS}"
WAYLAND_DISPLAY=wayland-0 pf user
expect "wayland session in user mode" info graphical
DISPLAY=:0 pf root
expect_none "graphical is user mode only" graphical

mkdir -p "${R}/sys/class/power_supply/AC" "${R}/sys/class/power_supply/BAT0"
printf 'Mains\n' >"${R}/sys/class/power_supply/AC/type"
printf '0\n' >"${R}/sys/class/power_supply/AC/online"
printf 'Battery\n' >"${R}/sys/class/power_supply/BAT0/type"
pf root
expect "no AC power" info battery
printf '1\n' >"${R}/sys/class/power_supply/AC/online"
pf root
expect_none "AC power online" battery

mkdir -p "${R}/etc/rc.d"
: >"${R}/etc/rc.d/rc.foo.new"
pf root
expect "a .new file left in /etc" info dotnew

# --- ELILO ---
# Only information, without a question, whatever the gate says.
CONF=""

# elilo_new - a fixture that boots ELILO.
elilo_new() {
	elilo_fixture_new
	CONF="${R}/boot/efi/EFI/Slackware/elilo.conf"
	printf '%s\n' "slackware64 kernel-generic 7.3.6 x86_64 1 kernel-generic-7.3.6-x86_64-1 ./slackware64/a txz" \
		>"${R}/var/lib/slackpkg/pkglist"
}

# elilo_findings - the codes about ELILO in OUT, on one line.
elilo_findings() {
	printf '%s\n' "${OUT}" | cut -f1,2 | grep 'elilo' | tr '\t\n' '  '
}

# elilo_pf NAME CODES MESSAGE - the codes in both modes, and a text of the
# message in root mode. CODES is empty for none.
elilo_pf() {
	local expected="${2:+info $2 }"
	pf user
	assert_equal "ELILO, user mode: $1" "${expected}" "$(elilo_findings)"
	pf root
	assert_equal "ELILO: $1" "${expected}" "$(elilo_findings)"
	[ -z "$2" ] || assert_equal "ELILO, the message: $1" "$3" "$(finding "$2")"
	assert_equal "ELILO, no error: $1" "" "${ERR}"
}

# elilo_state PACKAGE SUMS - what run-state has.
elilo_state() {
	printf '%s\n' format=1 state=completed "elilo_package=$1" "elilo_sums=$2" \
		elilo_files=/EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz \
		>"${R}/var/lib/slack-update/run-state"
}

elilo_manual() {
	printf 'slack-update does not copy the kernel that ELILO boots (%s); after a kernel change the copy is yours' "$1"
}
# The found point: only the restart is left, and that is what the Note says.
elilo_restart='slack-update does not offer to copy the kernel that ELILO boots, as this system was not started from the default entry of ELILO: after a kernel change the copy is yours, at least until you restart the machine from that entry'
UNKNOWN='what ELILO boots is not the kernel of an installed package with its modules and initrd; a restart does not change that'

elilo_new
elilo_pf "a package is followed" ""
cycle_fixture_new
elilo_pf "GRUB" ""
mkdir -p "${R}/boot/efi/EFI/Slackware"
printf 'surprise\n' >"${R}/boot/efi/EFI/Slackware/elilo.conf"
elilo_pf "several" ""

elilo_new
printf '%s\n' 'image=vmlinuz' 'label=one' 'surprise' >"${CONF}"
elilo_pf "elilo.conf, a line" elilo-conf \
	"${CONF} line 3 is not understood (unknown option 'surprise'); after a kernel change, the copy to the EFI partition is yours"
: >"${CONF}"
elilo_pf "elilo.conf, the whole file" elilo-conf \
	"${CONF} is not understood (it has no image); after a kernel change, the copy to the EFI partition is yours"
mv "${CONF}" "${CONF%/*}/elilo-x86_64.conf"
elilo_pf "elilo-x86_64.conf alone, not understood" elilo-conf \
	"${CONF%/*}/elilo-x86_64.conf is not understood (it has no image); after a kernel change, the copy to the EFI partition is yours"

# ELILO boots with it alone (fact 220), and the points name it.
elilo_new
mv "${CONF}" "${CONF%/*}/elilo-x86_64.conf"
elilo_pf "elilo-x86_64.conf alone (fact 220)" ""
printf '%s\n' 'image=vmlinuz' 'label=one' 'initrd=initrd.gz' >"${CONF%/*}/elilo-x86_64.conf"
elilo_pf "elilo-x86_64.conf alone, no root" elilo-manual \
	"$(elilo_manual 'its entry in elilo-x86_64.conf gives no root=')"
# The FAT partition does not care for the letters: the reason says the name as it is.
mv "${CONF%/*}/elilo-x86_64.conf" "${CONF%/*}/ELILO-x86_64.conf"
elilo_pf "ELILO-x86_64.conf alone, no root" elilo-manual \
	"$(elilo_manual 'its entry in ELILO-x86_64.conf gives no root=')"

elilo_new
printf '%s\n' 'image=vmlinuz' 'label=one' 'initrd=initrd.gz' >"${CONF}"
elilo_pf "no root" elilo-manual \
	"$(elilo_manual 'its entry in elilo.conf gives no root=')"
esp_file EFI/Slackware/vmlinuz mine
elilo_pf "no root, and not complete" elilo-unknown "${UNKNOWN}"
elilo_new
sed -i 's|/dev/sda2|/dev/sda1|' "${CONF}"
elilo_pf "another root" elilo-manual \
	"$(elilo_manual 'the root= of its entry in elilo.conf is not the root of this system')"
elilo_new
pkg_add kernel-backup-7.3.4-x86_64-1 boot/vmlinuz-7.3.4 lib/modules/7.3.4/
elilo_pf "a backup of the stock kernel" ""
: >"${R}/var/lib/slackpkg/pkglist"
elilo_pf "several packages" elilo-manual "$(elilo_manual 'several packages have that kernel')"
elilo_new
printf 'BOOT_IMAGE=dev000:\\other root=/dev/sda2\n' >"${R}/proc/cmdline"
elilo_pf "another image booted" elilo-manual \
	"${elilo_restart}"
elilo_state kernel-generic "$(printf '%064d' 0):-"
elilo_pf "another image booted, the package of run-state" ""
# Without an initrd, and with a blank in a path, which gives the short point.
elilo_new
printf 'BOOT_IMAGE=dev000:\\other root=/dev/sda2\n' >"${R}/proc/cmdline"
sed -i '/initrd=/d' "${CONF}"
elilo_pf "another image booted, no initrd" elilo-manual \
	"${elilo_restart}"
elilo_new
printf 'BOOT_IMAGE=dev000:\\other root=/dev/sda2\n' >"${R}/proc/cmdline"
mv "${R}/boot/efi/EFI/Slackware" "${R}/boot/efi/EFI/Sla ck"
efi_entry 0004 1 "${EFI_GUID}" '\EFI\Sla ck\elilo.efi'
elilo_pf "another image booted, a blank in a directory" elilo-manual \
	"${elilo_restart}"

elilo_new
esp_file EFI/Slackware/initrd.gz mine
elilo_pf "another initrd" elilo-unknown "${UNKNOWN}"
elilo_state kernel-generic \
	"$(sha256sum <"${R}/boot/efi/EFI/Slackware/vmlinuz" | cut -c 1-64):$(sha256sum <"${R}/boot/efi/EFI/Slackware/initrd.gz" | cut -c 1-64)"
elilo_pf "another initrd, the sums of run-state" ""
printf 'damaged\n' >"${R}/var/lib/slack-update/run-state"
elilo_pf "another initrd, a damaged run-state" elilo-unknown "${UNKNOWN}"

# A package is followed, and the copy could not be made.
elilo_new
esp_mount ro
elilo_pf "mounted read-only" elilo-manual "$(elilo_manual '/boot/efi is mounted read-only')"
elilo_new
esp_file EFI/Slackware/vmlinuz-7.3.4 'kernel 7.3.4'
sed -i 's|^image=vmlinuz|&-7.3.4|' "${CONF}"
printf 'BOOT_IMAGE=dev000:\\EFI\\Slackware\\vmlinuz-7.3.4 root=/dev/sda2\n' >"${R}/proc/cmdline"
elilo_pf "a version in the name" elilo-manual \
	"$(elilo_manual 'vmlinuz-7.3.4 has a version in its name')"
elilo_new
printf '%s\n' 'image=vmlinuz' 'label=two' >>"${CONF}"
elilo_pf "another image" elilo-manual \
	"$(elilo_manual 'another entry of elilo.conf has one of its files with another one')"

# A kernel that was upgraded outside of a run.

# elilo_hand - a fixture whose entry follows kernel-generic, which is 7.3.7 now;
# the EFI partition and the running kernel are still those of 7.3.4.
elilo_hand() {
	elilo_new
	elilo_state kernel-generic \
		"$(sha256sum <"${R}/boot/efi/EFI/Slackware/vmlinuz" | cut -c 1-64):$(sha256sum <"${R}/boot/efi/EFI/Slackware/initrd.gz" | cut -c 1-64)"
	pkg_remove kernel-generic-7.3.4-x86_64-1
	rm -rf "${R:?}/lib/modules/7.3.4" "${R:?}/boot/vmlinuz-7.3.4" "${R:?}/boot/initrd-7.3.4.img"
	pkg_add kernel-generic-7.3.7-x86_64-1 boot/vmlinuz-7.3.7 lib/modules/7.3.7/
	mkdir -p "${R}/lib/modules/7.3.7"
	printf 'kernel 7.3.7\n' >"${R}/boot/vmlinuz-7.3.7"
	printf 'initrd 7.3.7\n' >"${R}/boot/initrd-7.3.7.img"
}

# elilo_backup - the package that make-kernel-backup makes of the kernel 7.3.4.
elilo_backup() {
	pkg_add kernel-backup-7.3.4-x86_64-1 boot/vmlinuz-7.3.4 lib/modules/7.3.4/
	mkdir -p "${R}/lib/modules/7.3.4"
	printf 'kernel 7.3.4\n' >"${R}/boot/vmlinuz-7.3.4"
	printf 'initrd 7.3.4\n' >"${R}/boot/initrd-7.3.4.img"
}
OLD='do not restart the machine yet: ELILO does not boot the installed kernel of the package kernel-generic, and the modules of the kernel that it boots may be gone, so the machine may not start; this run checks it, and offers to copy the installed kernel to the EFI partition when that can be done. If you are asked about a pending reboot, answer yes to go on'
elilo_hand
elilo_pf "upgraded outside of a run" elilo-old "${OLD}"
for mode in user root; do
	pf "${mode}"
	assert_equal "ELILO, upgraded outside of a run: before the pending reboot, ${mode}" \
		"elilo-old reboot-pending " \
		"$(printf '%s\n' "${OUT}" | cut -f2 | grep -E '^(elilo-old|reboot-pending)$' | tr '\n' ' ')"
done
sed -i 's/^state=.*/state=failed/; $aresult_kernel=declined' "${R}/var/lib/slack-update/run-state"
elilo_pf "upgraded outside of a run, and a no" elilo-old "${OLD}"
expect_none "ELILO, upgraded outside of a run, and a no: elilo-old says it" kernel-owed
printf 'surprise\n' >>"${CONF}"
for mode in user root; do
	pf "${mode}"
	assert_equal "ELILO, a no, and elilo.conf is not understood, ${mode}: both" \
		"info elilo-conf info kernel-owed " \
		"$(printf '%s\n' "${OUT}" | cut -f1,2 | grep -e elilo -e kernel-owed | tr '\t\n' '  ')"
done
elilo_conf_stock
esp_mount ro
pf root
assert_equal "ELILO, upgraded outside of a run, and no copy: both" \
	"info elilo-old info elilo-manual " "$(elilo_findings)"
elilo_hand
elilo_backup
elilo_pf "upgraded outside of a run, a backup" ""
rmdir "${R:?}/lib/modules/7.3.4"
elilo_pf "upgraded outside of a run, a backup without modules" elilo-old "${OLD}"
elilo_hand
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.7'
elilo_pf "upgraded outside of a run, the kernel was copied" ""
# The files are right and the check is still owed: after a Ctrl+C in the check
# after the renames (what 0.1.0 and the run of 2026-12-01 wrote), and after a no
# and a copy by hand.
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.7'
for owed in "failed|the kernel check did not finish|the kernel and bootloader check of the previous run failed (that run said: the kernel check did not finish)" \
	"declined|the copy to the EFI partition was declined; a is not a copy of b|the copy to the EFI partition was declined in the previous run (that run said: a is not a copy of b)"; do
	elilo_state kernel-generic "$(printf '%064d' 0):$(printf '%064d' 0)"
	sed -i "s/^state=.*/state=failed/; \$abootloader=elilo-efi\nresult_kernel=${owed%%|*}\nreason_kernel=$(cut -d '|' -f 2 <<<"${owed}")" \
		"${R}/var/lib/slack-update/run-state"
	for mode in user root; do
		pf "${mode}"
		assert_equal "ELILO, ${owed%%|*}, the files copied since, ${mode}: kernel-owed first" \
			"kernel-owed reboot-pending " \
			"$(printf '%s\n' "${OUT}" | cut -f2 | grep -E '^(elilo.*|kernel-owed|reboot-pending)$' | tr '\n' ' ')"
		assert_equal "ELILO, ${owed%%|*}, the files copied since, ${mode}: the message" \
			"do not restart the machine before this run has checked the kernel and the boot loader again: ${owed##*|}. If you are asked about a pending reboot, answer yes to go on" \
			"$(finding kernel-owed)"
	done
done
# A kernel was upgraded outside of a run, the next run was killed at the question or
# stopped before its check, and the files were copied by hand: what that run found
# is not said as if it were so now.
for state in in-progress cancelled; do
	why="the previous run did not finish"
	[ "${state}" = in-progress ] ||
		why="the previous run stopped before it checked the kernel (that run said: what ELILO boots is not the installed kernel of the package kernel-generic)"
	elilo_state kernel-generic "$(printf '%064d' 0):$(printf '%064d' 0)"
	sed -i "s/^state=.*/state=${state}/; \$abootloader=elilo-efi\nresult_kernel=failed\nreason_kernel=what ELILO boots is not the installed kernel of the package kernel-generic; the kernel has not been checked again yet" \
		"${R}/var/lib/slack-update/run-state"
	for mode in user root; do
		pf "${mode}"
		assert_equal "ELILO, ${state}, outdated then and copied since, ${mode}" \
			"do not restart the machine before this run has checked the kernel and the boot loader again: ${why}. If you are asked about a pending reboot, answer yes to go on" \
			"$(finding kernel-owed)"
	done
done
elilo_new
printf 'made again\n' >"${R}/boot/initrd-7.3.4.img"
elilo_state kernel-generic \
	"$(sha256sum <"${R}/boot/efi/EFI/Slackware/vmlinuz" | cut -c 1-64):$(sha256sum <"${R}/boot/efi/EFI/Slackware/initrd.gz" | cut -c 1-64)"
elilo_pf "only the initrd was made again" ""
elilo_hand
pkg_add kernel-generic-7.3.8-x86_64-1 boot/vmlinuz-7.3.8 lib/modules/7.3.8/
elilo_pf "upgraded outside of a run, several records" ""
elilo_hand
pkg_remove kernel-generic-7.3.7-x86_64-1
elilo_pf "upgraded outside of a run, no record" ""
elilo_hand
rm "${R:?}/boot/vmlinuz-7.3.7"
elilo_pf "upgraded outside of a run, no kernel in /boot" ""
elilo_hand
rm "${R:?}/var/lib/slack-update/run-state"
elilo_pf "upgraded outside of a run, nothing is followed" elilo-unknown "${UNKNOWN}"
elilo_hand
rm -r "${R:?}/sys/firmware/efi/efivars" "${R:?}/boot/efi/EFI/Slackware"
elilo_pf "upgraded outside of a run, GRUB" ""

# What a normal user cannot read is left to the root phase.
if [ "${EUID}" -ne 0 ]; then
	# unread NAME FILE CODE - user mode says nothing when FILE cannot be read,
	# and CODE when it can.
	unread() {
		local mode
		pf user
		assert_equal "ELILO, can be read: $1" "${3:+info $3 }" "$(elilo_findings)"
		mode=$(stat -c %a "$2")
		chmod 000 "$2"
		pf user
		chmod "${mode}" "$2"
		assert_equal "ELILO, cannot be read: $1" "" "$(elilo_findings)"
		assert_equal "ELILO, cannot be read, no error: $1" "" "${ERR}"
	}
	elilo_new
	printf 'surprise\n' >"${CONF}"
	unread "elilo.conf" "${CONF}" elilo-conf
	chmod 000 "${CONF}"
	pf root
	assert_equal "ELILO, elilo.conf that root mode cannot read" "info elilo-conf " "$(elilo_findings)"
	elilo_new
	esp_file EFI/Slackware/initrd.gz mine
	elilo_state kernel-generic "-"
	for file in boot/efi/EFI/Slackware/vmlinuz boot/efi/EFI/Slackware/initrd.gz \
		boot/vmlinuz-7.3.4 boot/initrd-7.3.4.img lib/modules proc/cmdline \
		proc/self/mountinfo var/lib/slackpkg/pkglist var/lib/slackpkg \
		var/lib/pkgtools/packages var/lib/slack-update/run-state var/lib/slack-update \
		var/lib/pkgtools/packages/kernel-generic-7.3.4-x86_64-1; do
		unread "${file}" "${R}/${file}" elilo-unknown
	done
	elilo_hand
	elilo_backup
	rmdir "${R:?}/lib/modules/7.3.4"
	for file in boot/efi/EFI/Slackware/vmlinuz boot/vmlinuz-7.3.7 boot/vmlinuz-7.3.4 \
		boot/efi lib/modules var/lib/slack-update/run-state var/lib/slack-update; do
		unread "old kernel, ${file}" "${R}/${file}" elilo-old
	done
else
	printf '# skipped: root can read every file\n'
fi

# --- the order of the table ---
cycle_fixture_new
: >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.1"
sed -i 's/^CHECKGPG=on$/CHECKGPG=off/' "${R}/etc/slackpkg/slackpkg.conf"
mkdir -p "${R}/etc/rc.d"
: >"${R}/etc/rc.d/rc.foo.new"
pf root
order=$(printf '%s\n' "${OUT}" | cut -f2 | tr '\n' ' ')
assert_equal "findings come in the order of the table" \
	"slackpkg-lock checkgpg-off dotnew " "${order}"
elilo_new
: >"${SLACK_UPDATE_LOCK_DIR}/slackpkg.1"
printf 'surprise\n' >"${CONF}"
pf root
order=$(printf '%s\n' "${OUT}" | cut -f2 | tr '\n' ' ')
assert_equal "that of ELILO comes after the gate" "elilo-conf slackpkg-lock " \
	"${order#gate }"

# --- cycle_ask ---
run_root --ask "Go on?" </dev/null
assert_equal "end of input is no" 1 "${STATUS}"
assert_contains "the prompt is printed" "Go on? [y/N] " "${OUT}"
run_root --ask "Go on?" <<<"y"
assert_equal "y is yes" 0 "${STATUS}"
run_root --ask "Go on?" <<<"Y"
assert_equal "Y is yes" 0 "${STATUS}"
run_root --ask "Go on?" <<<"yes"
assert_equal "yes is no" 1 "${STATUS}"
run_root --ask "Go on?" <<<""
assert_equal "an empty line is no" 1 "${STATUS}"
run_root --ask "Go on?" <<<"n"
assert_equal "n is no" 1 "${STATUS}"

# --- cycle_conf_get ---
cycle_config
printf 'A=1\nA="two"\n  B=%s\n#C=no\nC=3\n' "'x y'" >"${R}/etc/slackpkg/slackpkg.conf"
assert_equal "the last assignment wins, quotes removed" two "$(cycle_conf_get A)"
assert_equal "single quotes are removed" "x y" "$(cycle_conf_get B)"
assert_equal "a comment is not an assignment" 3 "$(cycle_conf_get C)"
assert_equal "a missing key is empty" "" "$(cycle_conf_get D)"
printf 'E=$(x)\n' >>"${R}/etc/slackpkg/slackpkg.conf"
cycle_conf_get E >/dev/null
assert_equal "an unreadable form returns 1" 1 "$?"

# --- every warning can be passed with --accepted ---
# The front end passes each confirmed warning to the root phase by code; a
# code missing from ROOT_WARN_CODES of the root phase would be a usage
# error (exit 64) after the password.
src_dir="${tests_dir}/../src"
codes=$(sed -n 's/^readonly ROOT_WARN_CODES="\(.*\)"$/\1/p' "${src_dir}/slack-update-root.in")
assert_equal "ROOT_WARN_CODES is found in the root phase" yes "$([ -n "${codes}" ] && echo yes)"
emitted=$(grep -o 'cycle_pf_emit warn [a-z-]*' "${src_dir}/cycle-common.sh" | sed 's/^cycle_pf_emit warn //' | sort -u)
assert_equal "warnings of the pre-flight are found" yes "$([ -n "${emitted}" ] && echo yes)"
for code in ${emitted}; do
	assert_equal "the warning ${code} is in ROOT_WARN_CODES" yes \
		"$(case " ${codes} " in *" ${code} "*) echo yes ;; esac)"
done

finish
