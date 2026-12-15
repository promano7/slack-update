#!/bin/bash
#
# Tests of the check of ELILO after a kernel change (D37), through the hidden
# test command --elilo-check of the root phase, whole runs of the root phase and
# the summary of the front end.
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

# The root phase under test: the copy is a fake one that is counted in
# FAKE_COPY_LOG and runs FAKE_COPY_RUN, and FAKE_PREPARE_RUN is run between the gate
# and what the beginning of a run finds.
programs=$(mktemp -d)
sed -e '/^main "\$@"; exit \$?$/i\
root_elilo_copy() {\
	printf "copy\\n" >>"${FAKE_COPY_LOG}"\
	printf "Copy these files?\\n"\
	eval "${FAKE_COPY_RUN}"\
}\
eval "real_$(declare -f root_run_files)"\
root_run_files() {\
	eval "${FAKE_PREPARE_RUN:-}"\
	real_root_run_files\
}\
' "${SLACK_UPDATE_ROOT_PHASE_BUILT}" >"${programs}/slack-update-root"
chmod 755 "${programs}"/*
REAL_ROOT_PHASE=${SLACK_UPDATE_ROOT_PHASE_BUILT}
SLACK_UPDATE_ROOT_PHASE_BUILT=${programs}/slack-update-root
# In place of the trap of the fixture, with what that one does.
trap 'run_lock_release; fixture_cleanup; rm -rf -- "${programs}"' EXIT

GENERIC=kernel-generic-7.3.4-x86_64-1
GENERIC_NEW=kernel-generic-7.3.7-x86_64-1
BACKUP=kernel-backup-7.3.4-x86_64-1
OTHER=kernel-other-6.1-x86_64-1

# fresh - a new fixture that boots ELILO and follows kernel-generic 7.3.4.
fresh() {
	elilo_fixture_new
	ESP="${R}/boot/efi"
	CONF="${ESP}/EFI/Slackware/elilo.conf"
	IMAGE="${ESP}/EFI/Slackware/vmlinuz"
	INITRD="${ESP}/EFI/Slackware/initrd.gz"
	PKGS="${R}/var/lib/pkgtools/packages"
	STATE="${R}/var/lib/slack-update/run-state"
	printf 'slackware64 kernel-generic 7.3.4 x86_64 1 %s ./slackware64/a txz\n' "${GENERIC}" \
		>"${R}/var/lib/slackpkg/pkglist"
	export FAKE_COPY_LOG="${FIXTURE}/copy.log"
	export FAKE_COPY_RUN="RE_WHY='the copy cannot be made'; return 1"
	export FAKE_PREPARE_RUN=""
}

# begin - what the beginning of a run keeps: the kernel records, and what ELILO
# follows.
begin() {
	run_root --kernel-records
	printf '%s\n' "${OUT}" >"${FIXTURE}/before"
	run_root --elilo-begin
}

# begin_none - the same, of an image that follows none.
begin_none() {
	sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
	begin
}

# upgrade_kernel VER - replace kernel-generic 7.3.4, as upgradepkg and geninitrd
# do; what ELILO boots stays.
upgrade_kernel() {
	pkg_remove "${GENERIC}"
	rm -rf "${R:?}/lib/modules/7.3.4" "${R:?}/boot/vmlinuz-7.3.4" "${R:?}/boot/initrd-7.3.4.img"
	pkg_add "kernel-generic-$1-x86_64-1" "boot/vmlinuz-$1" "lib/modules/$1/"
	mkdir -p "${R}/lib/modules/$1"
	printf 'kernel %s\n' "$1" >"${R}/boot/vmlinuz-$1"
	printf 'initrd %s\n' "$1" >"${R}/boot/initrd-$1.img"
}

# copied VER - the files of VER are on the EFI partition.
copied() {
	esp_file EFI/Slackware/vmlinuz "kernel $1"
	esp_file EFI/Slackware/initrd.gz "initrd $1"
}

# other_kernel - install another kernel package, with its modules and initrd.
other_kernel() {
	pkg_add "${OTHER}" boot/vmlinuz-6.1 lib/modules/6.1/
	mkdir -p "${R}/lib/modules/6.1"
	printf 'kernel 6.1\n' >"${R}/boot/vmlinuz-6.1"
	printf 'initrd 6.1\n' >"${R}/boot/initrd-6.1.img"
}

# backup - make-kernel-backup kept the kernel 7.3.4.
backup() {
	pkg_add "${BACKUP}" boot/vmlinuz-7.3.4 lib/modules/7.3.4/
	mkdir -p "${R}/lib/modules/7.3.4"
	printf 'kernel 7.3.4\n' >"${R}/boot/vmlinuz-7.3.4"
	printf 'initrd 7.3.4\n' >"${R}/boot/initrd-7.3.4.img"
}

other_booted() {
	printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\other root=/dev/sda2' >"${R}/proc/cmdline"
}

# state_get KEY - the value of KEY in run-state.
state_get() {
	sed -n "s/^$1=//p" "${STATE}"
}

# check NAME OFFERED EXPECTED [all] - one assertion on the whole output, and one
# on whether the copy was offered (yes or no).
check() {
	local offered=no
	rm -f "${FAKE_COPY_LOG}"
	run_root --elilo-check "${FIXTURE}/before" ${4:+"$4"} </dev/null
	assert_equal "$1" "$3" "${OUT}"
	assert_equal "$1: status" 0 "${STATUS}"
	[ ! -e "${FAKE_COPY_LOG}" ] || offered=yes
	assert_equal "$1: offered" "$2" "${offered}"
}

OK_NEW="ok
ELILO boots the installed kernel 7.3.7, with its modules and initrd"

assert_equal "the program under test has the fake copy" 1 \
	"$(grep -c 'FAKE_COPY_LOG' "${SLACK_UPDATE_ROOT_PHASE_BUILT}")"

# --- no kernel change ---
fresh
begin
check "no change" no none
assert_equal "no change: no error" "" "${ERR}"
pkg_add kernel-headers-7.3.7-x86-1 usr/include/linux/
check "a change in kernel-headers only" no none
copied 7.3.7
check "no change, whatever ELILO boots" no none

# --- a package is followed ---
fresh
begin
assert_equal "kernel-generic is followed" kernel-generic "$(state_get elilo_package)"
upgrade_kernel 7.3.7
not_copied="failed
${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img
the copy cannot be made"
check "a new kernel that was not copied" yes "${not_copied}"
assert_equal "the question goes to standard error" "Copy these files?" "${ERR}"
check "the same, owed" yes "${not_copied}" all
copied 7.3.7
check "a new kernel that was copied" no "${OK_NEW}"
check "the same, owed" no "${OK_NEW}" all
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.4'
check "only the kernel was copied" yes "failed
${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img
the copy cannot be made"
copied 7.3.7
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.4'
check "only the initrd was copied" yes "failed
${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
the copy cannot be made"
rm "${IMAGE:?}"
check "no kernel on the EFI partition" yes "failed
${IMAGE} is not there yet: it must be a copy of ${R}/boot/vmlinuz-7.3.7
the copy cannot be made"
copied 7.3.7
rm "${INITRD:?}"
check "no initrd on the EFI partition" yes "failed
${INITRD} is not there yet: it must be a copy of ${R}/boot/initrd-7.3.7.img
the copy cannot be made"
copied 7.3.7
other_booted
check "another image was booted: the followed one counts" no "${OK_NEW}"

fresh
begin
other_kernel
check "another package changed" no "ok
ELILO boots the installed kernel 7.3.4, with its modules and initrd"
fresh
begin
check "owed, and nothing changed" no "ok
ELILO boots the installed kernel 7.3.4, with its modules and initrd" all

# An image without an initrd.
fresh
sed -i '/initrd/d' "${CONF}"
begin
upgrade_kernel 7.3.7
rm "${R:?}/boot/initrd-7.3.7.img"
check "no initrd in elilo.conf, not copied" yes "failed
${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
the copy cannot be made"
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.7'
check "no initrd in elilo.conf, copied" no "ok
ELILO boots the installed kernel 7.3.7, with its modules"

# What a copy cannot correct.
fresh
begin
upgrade_kernel 7.3.7
rm "${R:?}/boot/initrd-7.3.7.img"
check "no initrd of the new kernel" no "failed
${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
${R}/boot/initrd-7.3.7.img does not exist (version 7.3.7)"
: >"${R}/boot/initrd-7.3.7.img"
: >"${INITRD}"
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.7'
check "an empty initrd" no "failed
${R}/boot/initrd-7.3.7.img is empty or not a regular file (version 7.3.7)"
rm "${R:?}/boot/initrd-7.3.7.img"
mkdir "${R}/boot/initrd-7.3.7.img"
check "a directory as the initrd" no "failed
${R}/boot/initrd-7.3.7.img is empty or not a regular file (version 7.3.7)"
rmdir "${R:?}/boot/initrd-7.3.7.img"
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.7'
ln -s efi/EFI/Slackware/initrd.gz "${R}/boot/initrd-7.3.7.img"
check "the initrd is a link to the EFI partition" no "failed
${R}/boot/initrd-7.3.7.img and ${INITRD} are one file"
fresh
begin
upgrade_kernel 7.3.7
rmdir "${R:?}/lib/modules/7.3.7"
check "no modules of the new kernel" no "failed
${R}/lib/modules/7.3.7 is not a directory (version 7.3.7)
${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img"
copied 7.3.7
check "no modules of the new kernel, which was copied" no "failed
${R}/lib/modules/7.3.7 is not a directory (version 7.3.7)"
fresh
begin
upgrade_kernel 7.3.7
rm "${R:?}/boot/vmlinuz-7.3.7"
check "no kernel in /boot" no "failed
${R}/boot/vmlinuz-7.3.7 does not exist (version 7.3.7)
${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img"

# The target.

# gone NAME [all] - the package of the target is not installed any more.
gone() {
	check "$1" no "failed
the package kernel-generic, whose kernel the default entry of ${CONF} boots, is not installed any more" "${2:-}"
}
fresh
begin
pkg_remove "${GENERIC}"
gone "the last kernel package was removed"
gone "the same, owed" all
other_kernel
gone "the package was removed and there is another one"
fresh
begin
backup
pkg_remove "${GENERIC}"
gone "the package was removed, and its backup stays"
fresh
begin
upgrade_kernel 7.3.7
pkg_add kernel-generic-7.3.8-x86_64-1 boot/vmlinuz-7.3.8 lib/modules/7.3.8/
copied 7.3.7
check "two records of the package" no "failed
more than one package called kernel-generic is installed"
fresh
begin
pkg_remove "${GENERIC}"
pkg_add "${GENERIC_NEW}" boot/vmlinuz-7.3.7
check "a record without modules" no "failed
slack-update cannot tell the version of the package kernel-generic (${GENERIC_NEW}): reinstall the kernel package of Slackware"
fresh
begin
pkg_add "${GENERIC_NEW}" boot/vmlinuz-7.3.7
check "two records of the package, one without modules" no "failed
more than one package called kernel-generic is installed"

# A backup of the old kernel, with which the image is complete.
fresh
begin
upgrade_kernel 7.3.7
backup
check "a backup of the old kernel, not copied" yes "failed
${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img
the copy cannot be made"
copied 7.3.7
check "a backup of the old kernel, copied" no "${OK_NEW}"
fresh
begin
backup
check "a backup of the kernel that is followed" no "ok
ELILO boots the installed kernel 7.3.4, with its modules and initrd"
# The same file as the kernel of another version.
fresh
begin
upgrade_kernel 7.3.7
copied 7.3.7
pkg_add kernel-twin-7.3.7a-x86_64-1 boot/vmlinuz-7.3.7a lib/modules/7.3.7a/
mkdir "${R}/lib/modules/7.3.7a"
cp "${R}/boot/vmlinuz-7.3.7" "${R}/boot/vmlinuz-7.3.7a"
cp "${R}/boot/initrd-7.3.7.img" "${R}/boot/initrd-7.3.7a.img"
check "the kernel of two versions" no "${OK_NEW}"
# Another kernel of the same version is complete, and not the one that is
# followed.
fresh
begin
upgrade_kernel 7.3.7
copied 7.3.7
pkg_add kernel-mine-7.3.7-x86_64-1_mine boot/vmlinuz-mine lib/modules/7.3.7/
printf 'kernel mine\n' >"${R}/boot/vmlinuz-mine"
esp_file EFI/Slackware/vmlinuz 'kernel mine'
check "another kernel of the version" yes "failed
${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
the copy cannot be made"

# elilo.conf between the beginning and the check.

# changed NAME TEXT - failed with one line, TEXT after the name of the file,
# also when the new kernel was copied; nothing is offered.
changed() {
	check "elilo.conf, $1" no "failed
${CONF} changed meanwhile: $2"
}
fresh
begin
upgrade_kernel 7.3.7
copied 7.3.7
cp "${CONF}" "${FIXTURE}/conf"
printf 'surprise\n' >>"${CONF}"
changed "not understood" "line 10 is not understood (unknown option 'surprise')"
: >"${CONF}"
printf 'a; %s\n' 'b;c' >"${CONF}"
changed "a ; in it" "line 1 is not understood (unknown option 'a? b?c')"
printf 'default="x; y"\nimage=vmlinuz\nlabel=one\n' >"${CONF}"
changed "a ; in a label" "line 1 is not understood (no image has exactly the label 'x? y')"
: >"${CONF}"
changed "empty" "it is not understood (it has no image)"
sed 's/vmlinuz$/kernel/' "${FIXTURE}/conf" >"${CONF}"
esp_file EFI/Slackware/kernel 'kernel 7.3.7'
changed "another image" "its default entry names other files"
sed 's/initrd\.gz/initrd.new/' "${FIXTURE}/conf" >"${CONF}"
esp_file EFI/Slackware/initrd.new 'initrd 7.3.7'
changed "another initrd" "its default entry names other files"
sed '/initrd/d' "${FIXTURE}/conf" >"${CONF}"
changed "no initrd any more" "its default entry names other files"
sed 's|/dev/sda2|/dev/sda1|' "${FIXTURE}/conf" >"${CONF}"
changed "another root" "its default entry does not start this system any more"
sed 's/=vmlinuz$/=VMLINUZ/' "${FIXTURE}/conf" >"${CONF}"
check "elilo.conf, the names in another case" no "${OK_NEW}"
printf 'image=vmlinuz\r\nlabel=x\nroot=/dev/sda2\r\n' >"${CONF}"
changed "CRLF but one line" "line 1 is not understood (line ends of Windows (CRLF) on some lines only)"
cp "${FIXTURE}/conf" "${CONF}"
mv "${CONF}" "${CONF%/*}/elilo-x86_64.conf"
check "renamed to elilo-x86_64.conf, the same entry" no "${OK_NEW}"
printf 'surprise\n' >>"${CONF%/*}/elilo-x86_64.conf"
check "renamed to elilo-x86_64.conf, not understood" no "failed
${CONF%/*}/elilo-x86_64.conf changed meanwhile: line 10 is not understood (unknown option 'surprise')"
fresh
begin
upgrade_kernel 7.3.7
copied 7.3.7
NOT_FOUND="ELILO is not recognised any more as the boot loader of this system (/boot/efi is not mounted, or the boot entries changed)"
printf '30 2 8:2 / / rw,relatime - ext4 /dev/sda2 rw\n' >"${R}/proc/self/mountinfo"
check "/boot/efi is not mounted any more" no "failed
${NOT_FOUND}"
esp_mount rw,relatime
rm "${CONF:?}"
check "no elilo.conf any more" no "failed
${NOT_FOUND}"

# What the copy gives.

# offer NAME RUN EXPECTED - the copy runs RUN.
offer() {
	fresh
	begin
	upgrade_kernel 7.3.7
	FAKE_COPY_RUN=$2
	check "the copy, $1" yes "${3//@R@/"${R}"}"
}
POINTS="@R@/boot/efi/EFI/Slackware/vmlinuz is not a copy of @R@/boot/vmlinuz-7.3.7
@R@/boot/efi/EFI/Slackware/initrd.gz is not a copy of @R@/boot/initrd-7.3.7.img"
COPY_RUN='cp "${ET_KERNEL}" "${EC_IMAGE[EC_DEFAULT]}"; cp "${CY_BOOT}/initrd-${ET_VERSION}.img" "${EC_INITRD[EC_DEFAULT]}"'
offer "copied" "${COPY_RUN}" "fixed
files copied to the EFI partition; ELILO boots the installed kernel 7.3.7, with its modules and initrd"
offer "copied, and not as it should" 'return 0' "failed
${POINTS}"
offer "copied, and no modules" "${COPY_RUN}; rmdir \"\${CY_MODULES}/7.3.7\"" "failed
@R@/lib/modules/7.3.7 is not a directory (version 7.3.7)"
offer "copied, and elilo.conf broken" "${COPY_RUN}; : >\"\${EC_FILE}\"" "failed
@R@/boot/efi/EFI/Slackware/elilo.conf changed meanwhile: it is not understood (it has no image)"
offer "not possible" "RE_WHY='it is read-only'; return 1" "failed
${POINTS}
it is read-only"
offer "not possible, no reason" 'RE_WHY=""; return 1' "failed
${POINTS}"
offer "declined" 'RE_WHY=""; return 2' "declined
${POINTS}"
offer "failed" "RE_WHY='no space'; return 3" "failed
${POINTS}
no space"
offer "failed, with some copied" 'RE_WHY="mv failed"; cp "${CY_BOOT}/initrd-${ET_VERSION}.img" "${EC_INITRD[EC_DEFAULT]}"; return 3' "failed
@R@/boot/efi/EFI/Slackware/vmlinuz is not a copy of @R@/boot/vmlinuz-7.3.7
mv failed"
offer "another status" 'RE_WHY=odd; return 9' "failed
${POINTS}
odd"
offer "a reason of two lines" "RE_WHY=\$'one\\nok\\ttwo\\r'; return 1" "failed
${POINTS}
one?ok?two?"

# The copy that is built in gives no ok by itself.
fresh
begin
upgrade_kernel 7.3.7
OUT=$("${REAL_ROOT_PHASE}" --elilo-check "${FIXTURE}/before" 2>/dev/null </dev/null)
case "${OUT%%$'\n'*}" in
failed | declined) pass "the copy that is built in, no answer" ;;
*) fail "the copy that is built in, no answer" "got '${OUT}'" ;;
esac

# --- the image follows none ---
fresh
begin_none
assert_equal "nothing is followed" "elilo-efi|" "$(state_get bootloader)|$(state_get elilo_package)"
check "none is followed, no change" no none
OK_NONE="ok
ELILO boots the installed kernel 7.3.4 and does not follow a package"
check "none is followed, owed" no "${OK_NONE}" all
other_kernel
check "none is followed, another kernel is new" no "${OK_NONE}"
other_booted
# found POINT_WORDS... - the point of a complete image that this system was not
# booted from, with the words CONF IMAGE INITRD KERNEL BOOT_INITRD VERSION, or
# without the initrd ones.
found() {
	if [ "$#" -eq 6 ]; then
		printf 'the default entry of %s boots %s and %s, the same as %s and %s of the installed kernel %s with its modules, but this system was not booted from the default entry' "$@"
	else
		printf 'the default entry of %s boots %s without an initrd, the same as %s of the installed kernel %s with its modules, but this system was not booted from the default entry' "$@"
	fi
}
check "none is followed, complete, and ELILO booted another one" no "unchecked
$(found "${CONF}" "${IMAGE}" "${INITRD}" "${R}/boot/vmlinuz-7.3.4" "${R}/boot/initrd-7.3.4.img" 7.3.4)"
sed -i '/initrd=/d' "${CONF}"
check "the same, with no initrd" no "unchecked
$(found "${CONF}" "${IMAGE}" "${R}/boot/vmlinuz-7.3.4" 7.3.4)"
# A blank cannot be carried in a word of the point: the point of before.
fresh
mv "${ESP}/EFI/Slackware" "${ESP}/EFI/Sla ck"
efi_entry 0004 1 "${EFI_GUID}" '\EFI\Sla ck\elilo.efi'
begin
other_kernel
check "not booted, a blank in a directory" no "unchecked
this system was not booted from the default entry of ${ESP}/EFI/Sla\\ ck/elilo.conf"
fresh
begin_none
upgrade_kernel 7.3.7
UNKNOWN="unchecked
what the default entry of ${CONF} boots is not the kernel of an installed package with its modules and initrd"
DIFFER_INITRD="${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img"
DIFFER="${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
${DIFFER_INITRD}"
check "none is followed, the kernel is not installed any more" no "${UNKNOWN}
${DIFFER}"
check "the same, owed" no "${UNKNOWN}
${DIFFER}" all
copied 7.3.7
check "none is followed, copied by the user" no "ok
ELILO boots the installed kernel 7.3.7 and does not follow a package"
rmdir "${R:?}/lib/modules/7.3.7"
check "none is followed, no modules" no "${UNKNOWN}"
mkdir "${R}/lib/modules/7.3.7"
esp_file EFI/Slackware/initrd.gz 'microcode and initrd 7.3.7'
check "none is followed, an initrd made by hand" no "${UNKNOWN}
${DIFFER_INITRD}"
pkg_remove "${GENERIC_NEW}"
check "none is followed, no kernel package" no "${UNKNOWN}"
check "the same, owed" no "${UNKNOWN}" all
fresh
begin_none
other_kernel
pkg_add kernel-twin-7.3.4a-x86_64-1 boot/vmlinuz-7.3.4a lib/modules/7.3.4a/
mkdir "${R}/lib/modules/7.3.4a"
cp "${R}/boot/vmlinuz-7.3.4" "${R}/boot/vmlinuz-7.3.4a"
cp "${R}/boot/initrd-7.3.4.img" "${R}/boot/initrd-7.3.4a.img"
check "none is followed, two versions" no "unchecked
what the default entry of ${CONF} boots is not the kernel of an installed package with its modules and initrd"

# elilo.conf that is not understood, from the beginning.
fresh
printf 'surprise\n' >>"${CONF}"
begin
check "not understood, no change" no none
upgrade_kernel 7.3.7
check "not understood" no "unchecked
${CONF} line 10 is not understood (unknown option 'surprise')"
: >"${CONF}"
check "not understood, the whole file" no "unchecked
${CONF} is not understood (it has no image)"
elilo_conf_stock
copied 7.3.7
check "not understood, and corrected meanwhile" no "ok
ELILO boots the installed kernel 7.3.7 and does not follow a package"
esp_mount rw,relatime ext4
check "none is followed, and ELILO is not found" no "unchecked
${NOT_FOUND}"
# run-state without the boot loader is not of a run with ELILO.
fresh
begin
sed -i '/^bootloader=/d' "${STATE}"
upgrade_kernel 7.3.7
copied 7.3.7
check "run-state without the boot loader" no "ok
ELILO boots the installed kernel 7.3.7 and does not follow a package"

# --- text that is not plain ---
fresh
begin
pkg_remove "${GENERIC}"
pkg_add "${GENERIC_NEW}" boot/vmlinuz-7.3.7 $'lib/modules/7.3.7\r/'
check "a carriage return in the version" no "failed
${R}/lib/modules/7.3.7? is not a directory (version 7.3.7?)
${R}/boot/vmlinuz-7.3.7 does not exist (version 7.3.7?)
${R}/boot/initrd-7.3.7?.img does not exist (version 7.3.7?)"
fresh
mv "${ESP}/EFI/Slackware" "${ESP}/EFI/Sla"$'\n'"ok"
efi_entry 0004 1 "${EFI_GUID}" $'\\EFI\\Sla\nok\\elilo.efi'
begin
assert_equal "a newline in a directory: nothing is followed" "elilo-efi|" \
	"$(state_get bootloader)|$(state_get elilo_package)"
other_kernel
Q="\$'${ESP}/EFI/Sla\\nok"
check "a newline in a directory" no "unchecked
$(found "${Q}/elilo.conf'" "${Q}/vmlinuz'" "${Q}/initrd.gz'" "${R}/boot/vmlinuz-7.3.4" "${R}/boot/initrd-7.3.4.img" 7.3.4)"

# --- whole runs ---

# program SUB EXT CONTENT - write a file of the programmed fake slackpkg.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# next_run - program a fake slackpkg in which every step does nothing.
next_run() {
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	rm -rf "${FAKE_SLACKPKG_DIR}"
	mkdir -p "${FAKE_SLACKPKG_DIR}"
	program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
	program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n'
	program clean-system.1 status 20
	rm -f "${FAKE_COPY_LOG}"
}

# new_run - a fresh fixture in which a run ends completed.
new_run() {
	fresh
	printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n' \
		>>"${R}/var/lib/slackpkg/pkglist"
	next_run
}

# run_with ANSWERS ARGS... - run "run ARGS" with ANSWERS on standard input.
run_with() {
	local answers=$1
	shift
	printf '%s' "${answers}" >"${FIXTURE}/answers"
	run_root run "$@" <"${FIXTURE}/answers"
}

# upgrade_script COPIED - the text of a fake step that upgrades the kernel to
# 7.3.7, and with COPIED 1 copies it to the EFI partition.
upgrade_script() {
	printf "R='%s'; IMAGE='%s'; INITRD='%s'; GENERIC='%s'\n" "${R}" "${IMAGE}" "${INITRD}" "${GENERIC}"
	declare -f pkg_add pkg_remove upgrade_kernel esp_file copied
	printf 'upgrade_kernel 7.3.7\n'
	[ "$1" -eq 0 ] || printf 'copied 7.3.7\n'
}

# result - the exit code, the result of the run, its step, that of the check and
# whether a restart is needed.
result() {
	printf '%s %s %s %s %s\n' "${STATUS}" "$(state_get state)" "$(state_get step)" \
		"$(state_get result_kernel)" "$(state_get restart_needed)"
}

new_run
run_with $'y\n'
assert_equal "run, no change" "0 completed  none 0" "$(result)"
assert_equal "run, no change: the reason" "no kernel package changed" "$(state_get reason_kernel)"
assert_equal "run, no change: nothing is owed" 0 "$(printf '%s\n' "${OUT}" | grep -c 'What ELILO boots is checked')"

new_run
program upgrade-all run "$(upgrade_script 1)"
run_with $'y\n'
assert_equal "run, copied: ok, and a restart" "1 completed-with-warnings  ok 1" "$(result)"
assert_equal "run, copied: the reason" \
	"ELILO boots the installed kernel 7.3.7, with its modules and initrd" "$(state_get reason_kernel)"
assert_equal "run, copied: the reason of the run" "a restart is needed for the new kernel" \
	"$(state_get reason)"

new_run
program upgrade-all run "$(upgrade_script 0)"
run_with $'y\n'
assert_equal "run, not copied: failed" "2 failed kernel failed 0" "$(result)"
assert_equal "run, not copied: the reason" \
	"${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7; ${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img; the copy cannot be made" \
	"$(state_get reason_kernel)"
assert_contains "run, not copied: do not restart" "Do not restart" "${ERR}"
assert_contains "run, not copied: the hint names the copy" "  cp ${R}/boot/vmlinuz-7.3.7 ${IMAGE}" "${ERR}"
assert_equal "run, not copied: no word of GRUB" 0 "$(printf '%s\n' "${OUT}${ERR}" | grep -c -i grub)"
for step in sbo flatpak_system csb; do
	assert_equal "run, not copied: ${step}" "the kernel and bootloader check did not pass" \
		"$(state_get "reason_${step}")"
done
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run after a failed one: failed" "2 failed kernel failed 0" "$(result)"
assert_contains "run after a failed one: it is owed" \
	"What ELILO boots is checked, also without a kernel change: the kernel and bootloader check of the previous run failed." "${OUT}"
assert_equal "run after a failed one: offered again" yes "$([ -s "${FAKE_COPY_LOG}" ] && echo yes)"
copied 7.3.7
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run, copied by the user: ok, and a restart" "1 completed-with-warnings  ok 1" "$(result)"
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run after that: not owed" "0 completed  none 0" "$(result)"

new_run
program upgrade-all run "$(upgrade_script 0)
rm '${R}/boot/initrd-7.3.7.img'"
run_with $'y\n'
assert_equal "run, no initrd of the new kernel: failed" "2 failed kernel failed 0" "$(result)"
assert_contains "run, no initrd: the reason names it" "${R}/boot/initrd-7.3.7.img does not exist" \
	"$(state_get reason_kernel)"
assert_contains "run, no initrd: the text names geninitrd" "geninitrd" "${ERR}"
assert_equal "run, no initrd: not offered" no "$([ -e "${FAKE_COPY_LOG}" ] && echo yes || echo no)"

new_run
FAKE_COPY_RUN='return 2'
program upgrade-all run "$(upgrade_script 0)"
run_with $'y\n'
assert_equal "run, declined" "2 failed kernel declined 0" "$(result)"
assert_equal "run, declined: the reason" \
	"the copy to the EFI partition was declined; ${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7; ${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img" \
	"$(state_get reason_kernel)"
assert_contains "run, declined: do not restart" "Do not restart" "${ERR}"
FAKE_COPY_RUN=${COPY_RUN}
next_run
run_with $'y\n' --accepted=reboot-pending
assert_contains "run after a no: it is owed" \
	"What ELILO boots is checked, also without a kernel change: the copy to the EFI partition was declined in the previous run." "${OUT}"
assert_equal "run after a no: fixed, and a restart" "1 completed-with-warnings  fixed 1" "$(result)"
assert_equal "run after a no: the reason" \
	"files copied to the EFI partition; ELILO boots the installed kernel 7.3.7, with its modules and initrd" \
	"$(state_get reason_kernel)"
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run after fixed: not owed" "0 completed  none 0" "$(result)"

# This system was not booted from the default entry, so the beginning of the run
# follows no package (elilo_candidate), and the upgrade copied the new kernel there:
# the point says what was found, in run-state too.
new_run
other_booted
program upgrade-all run "$(upgrade_script 1)"
run_with $'y\n'
assert_equal "run, not booted from the entry: unchecked" "1 completed-with-warnings  unchecked 1" "$(result)"
assert_equal "run, not booted from the entry: nothing is followed" "" "$(state_get elilo_package)"
assert_equal "run, not booted from the entry: the reason" \
	"$(found "${CONF}" "${IMAGE}" "${INITRD}" "${R}/boot/vmlinuz-7.3.7" "${R}/boot/initrd-7.3.7.img" 7.3.7)" \
	"$(state_get reason_kernel)"
assert_equal "run, not booted from the entry: the reason of the run" \
	"slack-update confirms the kernel that ELILO boots only after a restart from its default entry" "$(state_get reason)"
# What the next runs say after a restart from that entry: none without a kernel
# change, as the image is followed from then on, and a check after one.
printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz root=/dev/sda2' >"${R}/proc/cmdline"
export FAKE_UNAME_R=7.3.7
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "after the restart from the entry: none" "0 completed  none 0" "$(result)"
assert_equal "after the restart from the entry: followed" kernel-generic "$(state_get elilo_package)"
next_run
program upgrade-all run "R='${R}'; GENERIC=${GENERIC_NEW}
$(declare -f pkg_add pkg_remove upgrade_kernel)
upgrade_kernel 7.3.8"
run_with $'y\n'
assert_equal "after the restart from the entry, a new kernel: checked" "2 failed kernel failed 0" "$(result)"
assert_contains "after the restart from the entry, a new kernel: the point" \
	"${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.8" "$(state_get reason_kernel)"
export FAKE_UNAME_R=7.3.4

# A run that was killed after its upgrade.
new_run
run_with $'y\n'
upgrade_kernel 7.3.7
sed -i 's/^state=.*/state=in-progress/' "${STATE}"
next_run
run_with $'y\n' --accepted=run-interrupted,reboot-pending
assert_equal "run after a killed one: failed" "2 failed kernel failed 0" "$(result)"
assert_contains "run after a killed one: it is owed" \
	"What ELILO boots is checked, also without a kernel change: the previous run did not finish." "${OUT}"

# --- a kernel that was upgraded outside of a run ---

# outside - a run that follows kernel-generic 7.3.4, and then 7.3.7 by hand.
outside() {
	new_run
	run_with $'y\n'
	assert_equal "outside: the run before" "0 completed  none 0" "$(result)"
	upgrade_kernel 7.3.7
	next_run
}

# not_owed NAME - the next run ends none, and looks at nothing.
not_owed() {
	run_with $'y\n' --accepted=reboot-pending
	assert_equal "outside, $1: not owed" "0 completed  none 0 no" \
		"$(result) $([ -e "${FAKE_COPY_LOG}" ] && echo yes || echo no)"
	assert_equal "outside, $1: no word of it" 0 "$(printf '%s\n' "${OUT}" | grep -c 'What ELILO boots is checked')"
	assert_equal "outside, $1: no note" 0 "$(printf '%s\n' "${OUT}" | grep -c '^Note: do not restart')"
	assert_equal "outside, $1: what is followed" "${2-kernel-generic}" "$(state_get elilo_package)"
}
OUTSIDE="what ELILO boots is not the installed kernel of the package kernel-generic"

outside
FAKE_COPY_RUN=${COPY_RUN}
program upgrade-all run "cp '${STATE}' '${FIXTURE}/state-inside'"
run_with $'y\n' --accepted=reboot-pending
assert_equal "outside: offered, and a yes" "1 completed-with-warnings  fixed 1 yes" \
	"$(result) $([ -s "${FAKE_COPY_LOG}" ] && echo yes)"
assert_contains "outside: the note of the root phase" \
	"Note: do not restart the machine yet: ELILO does not boot the installed kernel" "${OUT}"
assert_contains "outside: the step says why" \
	"What ELILO boots is checked, also without a kernel change: ${OUTSIDE}." "${OUT}"
assert_equal "outside: owed in run-state until the check" "result_kernel=failed
reason_kernel=${OUTSIDE}; the kernel has not been checked again yet" \
	"$(grep -E '^(result|reason)_kernel=' "${FIXTURE}/state-inside" | sort -r)"
next_run
not_owed "the run after fixed"

outside
FAKE_COPY_RUN='return 2'
run_with $'y\n' --accepted=reboot-pending
assert_equal "outside: offered, and a no" "2 failed kernel declined 0" "$(result)"
assert_contains "outside, a no: do not restart" "Do not restart" "${ERR}"
next_run
run_with $'y\n' --accepted=reboot-pending
assert_contains "outside, the run after a no: it is owed" \
	"What ELILO boots is checked, also without a kernel change: the copy to the EFI partition was declined in the previous run." "${OUT}"
assert_equal "outside, the run after a no: asked again" "2 failed kernel declined 0" "$(result)"
assert_equal "outside, the run after a no: the package stays" kernel-generic "$(state_get elilo_package)"

outside
rm "${R:?}/boot/initrd-7.3.7.img"
run_with $'y\n' --accepted=reboot-pending
assert_equal "outside, no new initrd: failed" "2 failed kernel failed 0" "$(result)"
outside
FAKE_COPY_RUN=${COPY_RUN}
program upgrade-all run "$(upgrade_script 0)
pkg_remove '${GENERIC_NEW}'; upgrade_kernel 7.3.8"
run_with $'y\n' --accepted=reboot-pending
assert_equal "outside, and a newer kernel in the run: fixed" \
	"1 completed-with-warnings  fixed 1 kernel 7.3.8" "$(result) $(cat "${IMAGE}")"
new_run
sed -i '/initrd/d' "${CONF}"
run_with $'y\n'
upgrade_kernel 7.3.7
next_run
FAKE_COPY_RUN='cp "${ET_KERNEL}" "${EC_IMAGE[EC_DEFAULT]}"'
run_with $'y\n' --accepted=reboot-pending
assert_equal "outside, an entry without an initrd: fixed" "1 completed-with-warnings  fixed 1" "$(result)"

# What boots, or is not known not to boot, is as before.
outside
backup
not_owed "a backup of the old kernel"
outside
backup
cp -R "${R}/lib/modules/7.3.4" "${R}/lib/modules/7.3.4a"
cp "${R}/boot/vmlinuz-7.3.4" "${R}/boot/vmlinuz-7.3.4a"
cp "${R}/boot/initrd-7.3.4.img" "${R}/boot/initrd-7.3.4a.img"
pkg_add kernel-twin-7.3.4a-x86_64-1 boot/vmlinuz-7.3.4a lib/modules/7.3.4a/
not_owed "two packages of two versions with the old kernel"
outside
backup
rmdir "${R:?}/lib/modules/7.3.4"
run_with $'y\n' --accepted=reboot-pending
assert_equal "outside, a backup without modules: owed" "2 failed kernel failed 0" "$(result)"
outside
copied 7.3.7
not_owed "copied by the user"
new_run
run_with $'y\n'
printf 'made again\n' >"${R}/boot/initrd-7.3.4.img"
next_run
not_owed "only the initrd was made again"
outside
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.7'
not_owed "only the kernel was copied"
outside
esp_file EFI/Slackware/vmlinuz 'mine'
not_owed "a kernel of the user" ""
outside
pkg_add kernel-generic-7.3.8-x86_64-1 boot/vmlinuz-7.3.8 lib/modules/7.3.8/
not_owed "two records of the package"
outside
pkg_remove "${GENERIC_NEW}"
not_owed "the package is not installed any more"
outside
rm "${R:?}/boot/vmlinuz-7.3.7"
not_owed "no kernel in /boot"
outside
ln -sf efi/EFI/Slackware/vmlinuz "${R}/boot/vmlinuz-7.3.7"
not_owed "the kernel in /boot is a link to the EFI partition"
if [ "${EUID}" -ne 0 ]; then
	outside
	chmod 000 "${R}/boot/vmlinuz-7.3.7"
	not_owed "a kernel that cannot be read"
	outside
	backup
	chmod 000 "${R}/boot/initrd-7.3.4.img"
	not_owed "an initrd of a backup that cannot be read"
else
	printf '# skipped: root reads every file\n'
fi
new_run
sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
run_with $'y\n'
upgrade_kernel 7.3.7
next_run
not_owed "none is followed" ""

# --- a check that is owed, and elilo.conf is not understood ---

# not_understood RESULT - a run whose check ended RESULT, and then a line of the
# user in elilo.conf that is not understood.
not_understood() {
	new_run
	[ "$1" = failed ] || FAKE_COPY_RUN='return 2'
	program upgrade-all run "$(upgrade_script 0)"
	run_with $'y\n'
	assert_equal "owed, not understood: the run before" "2 failed kernel $1 0" "$(result)"
	KEYS=$(grep '^elilo_' "${STATE}")
	cp "${CONF}" "${FIXTURE}/conf"
	printf 'surprise\n' >>"${CONF}"
	next_run
}
for before in declined failed; do
	not_understood "${before}"
	run_with $'y\n' --accepted=reboot-pending
	assert_equal "owed (${before}), not understood: failed" "2 failed kernel failed 0" "$(result)"
	assert_equal "owed (${before}), not understood: the reason" \
		"${CONF} line 10 is not understood (unknown option 'surprise')" "$(state_get reason_kernel)"
	assert_equal "owed (${before}), not understood: the keys stay" "${KEYS}" "$(grep '^elilo_' "${STATE}")"
	assert_contains "owed (${before}), not understood: do not restart" "Do not restart" "${ERR}"
	assert_contains "owed (${before}), not understood: what must be true" \
		"The default entry of ${CONF} must name a kernel" "${ERR}"
	assert_equal "owed (${before}), not understood: no command of a copy, not offered" "0 no" \
		"$(printf '%s\n' "${ERR}" | grep -c '^  cp ') $([ -e "${FAKE_COPY_LOG}" ] && echo yes || echo no)"
	next_run
	run_with $'y\n' --accepted=reboot-pending
	assert_equal "owed (${before}), still not understood: failed" "2 failed kernel failed 0" "$(result)"
	assert_equal "owed (${before}), still not understood: the keys stay" "${KEYS}" "$(grep '^elilo_' "${STATE}")"
	cp "${FIXTURE}/conf" "${CONF}"
	next_run
	FAKE_COPY_RUN=${COPY_RUN}
	run_with $'y\n' --accepted=reboot-pending
	assert_equal "owed (${before}), and then put right: offered" \
		"1 completed-with-warnings  fixed 1 yes" "$(result) $([ -s "${FAKE_COPY_LOG}" ] && echo yes)"
done
not_understood declined
program upgrade-all run "cp '${FIXTURE}/conf' '${CONF}'"
FAKE_COPY_RUN=${COPY_RUN}
run_with $'y\n' --accepted=reboot-pending
assert_equal "owed, put right during the run: offered" "1 completed-with-warnings  fixed 1" "$(result)"
# Killed there, and the check is still owed for the same.
not_understood declined
run_with $'y\n' --accepted=reboot-pending
sed -i 's/^state=.*/state=in-progress/' "${STATE}"
next_run
run_with $'y\n' --accepted=run-interrupted,reboot-pending
assert_equal "owed, not understood, after a killed run: failed" "2 failed kernel failed 0" "$(result)"
# Nothing was owed, or nothing followed.
new_run
run_with $'y\n'
printf 'surprise\n' >>"${CONF}"
next_run
not_owed "not understood, and nothing owed" ""
new_run
printf 'surprise\n' >>"${CONF}"
printf 'format=1\nstate=failed\nstep=kernel\nbootloader=elilo-efi\nresult_kernel=failed\n' >"${STATE}"
run_with $'y\n'
assert_equal "owed, not understood, and nothing was followed: a warning" \
	"1 completed-with-warnings  unchecked 0" "$(result)"

# The check itself ends in the middle.
new_run
FAKE_COPY_RUN='exit 0'
program upgrade-all run "$(upgrade_script 0)"
run_with $'y\n'
assert_equal "run, the check did not finish" "failed the kernel check did not finish" \
	"$(state_get result_kernel) $(state_get reason_kernel)"
# elilo.conf and the check of the run.
new_run
program upgrade-all run "$(upgrade_script 1)
printf 'surprise\\n' >>'${CONF}'"
run_with $'y\n'
assert_equal "run, elilo.conf broken meanwhile: failed" "2 failed kernel failed 0" "$(result)"
assert_contains "run, elilo.conf broken meanwhile: the reason" "elilo.conf changed meanwhile" \
	"$(state_get reason_kernel)"

# --- a run whose image follows none ---

WARNING="slack-update does not know the kernel that ELILO boots"
new_run
sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
program upgrade-all run "$(upgrade_script 0)"
run_with $'y\n'
assert_equal "run, unchecked: a warning" "1 completed-with-warnings  unchecked 1" "$(result)"
assert_equal "run, unchecked: the reason of the run, without a restart" \
	"${WARNING}" "$(state_get reason)"
assert_equal "run, unchecked: the reason" \
	"what the default entry of ${CONF} boots is not the kernel of an installed package with its modules and initrd; ${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7; ${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img" \
	"$(state_get reason_kernel)"
assert_contains "run, unchecked: the step" "kernel: unchecked (" "${OUT}"
# The advice about a copy that differs is no failure of the run.
CMP_PRINTS="  cmp prints nothing when the files are the same. When it prints something, do not restart the machine: copy again."
assert_equal "run, unchecked: not a failure" 0 \
	"$(printf '%s\n' "${OUT}${ERR}" | grep -v -F "${CMP_PRINTS}" | grep -c -i -e 'grub' -e 'do not restart' -e 'failed')"
assert_equal "run, unchecked: not offered" no "$([ -e "${FAKE_COPY_LOG}" ] && echo yes || echo no)"
for step in sbo flatpak_system csb; do
	assert_equal "run, unchecked: ${step} is not held back" 0 \
		"$(state_get "reason_${step}" | grep -c 'did not pass')"
	assert_equal "run, unchecked: ${step} was reached" 1 "$(state_get "reason_${step}" | grep -c .)"
done
next_run
run_with $'y\n' --accepted=reboot-pending
assert_equal "run after unchecked: not owed" "0 completed  none 0" "$(result)"

# An earlier step that failed has its reason alone.
new_run
sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
program upgrade-all run "$(upgrade_script 0)"
program upgrade-all status 7
run_with $'y\n'
assert_equal "run, unchecked after a failed step" "2 failed upgrade-all unchecked 1" "$(result)"
assert_equal "run, unchecked after a failed step: the reason" 0 \
	"$(state_get reason | grep -c kernel)"

# Unchecked, owed, with no change and the running kernel installed.
new_run
esp_file EFI/Slackware/initrd.gz 'mine'
printf 'format=1\nstate=failed\nstep=kernel\nresult_kernel=failed\n' >"${STATE}"
run_with $'y\n'
assert_equal "run, unchecked and owed: no restart" "1 completed-with-warnings  unchecked 0" "$(result)"
assert_equal "run, unchecked and owed: the reason of the run" "${WARNING}" "$(state_get reason)"

new_run
sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
program upgrade-all run "$(declare -f pkg_add other_kernel)
R='${R}'; OTHER='${OTHER}'
other_kernel"
run_with $'y\n'
assert_equal "run, complete and none followed: no restart" "0 completed  ok 0" "$(result)"
assert_equal "run, complete and none followed: the reason" \
	"ELILO boots the installed kernel 7.3.4 and does not follow a package" "$(state_get reason_kernel)"
new_run
sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
program upgrade-all run "$(upgrade_script 1)"
run_with $'y\n'
assert_equal "run, complete and none followed, the running kernel is gone: a restart" \
	"1 completed-with-warnings  ok 1" "$(result)"

# A whole run on GRUB looks at GRUB.
cycle_fixture_new
STATE="${R}/var/lib/slack-update/run-state"
rm -f "${R}/boot/efi/EFI/Slackware/elilo.conf"
for key in bootloader=grub-efi reason=x; do
	# The second is of 0.1.0, which wrote no boot loader.
	printf 'format=1\nstate=failed\nstep=kernel\nresult_kernel=declined\n%s\n' "${key}" >"${STATE}"
	OUT=$("${REAL_ROOT_PHASE}" run 2>&1 </dev/null)
	assert_contains "GRUB: the text of a declined check, ${key}" \
		"Every installed kernel is checked again: update-grub was declined in the previous run." "${OUT}"
done
# Also with what a run with ELILO left in run-state.
printf 'format=1\nstate=completed\nstep=csb\nbootloader=elilo-efi\nresult_kernel=none\nelilo_package=kernel-generic\n' >"${STATE}"
sed -i 's/7\.3\.4/7.3.7/' "${R}/var/lib/pkgtools/packages/${GENERIC}"
OUT=$("${REAL_ROOT_PHASE}" run --accepted=reboot-pending 2>&1 </dev/null)
assert_equal "GRUB, a kernel upgraded outside of a run: as before" "0 none grub-efi|" \
	"$(grep -c 'is checked' <<<"${OUT}") $(state_get result_kernel) $(state_get bootloader)|$(state_get elilo_package)"

# --- the boot loader changes after the gate ---

# keys - the keys of run-state about the boot loader.
keys() {
	printf '%s|%s|%s|%s\n' "$(state_get bootloader)" "$(state_get elilo_package)" \
		"$(state_get elilo_sums)" "$(state_get elilo_files)"
}

# stopped NAME BEFORE NOW - the run with FAKE_PREPARE_RUN stops at prepare, with
# BEFORE and NOW in its reason, and the keys of run-state are as they were.
stopped() {
	local before
	before=$(keys)
	next_run
	run_with $'y\n'
	assert_equal "boot loader, $1: stopped at prepare" "2 failed prepare" \
		"${STATUS} $(state_get state) $(state_get step)"
	assert_equal "boot loader, $1: the reason" \
		"the boot loader changed while the run began (before: $2, now: $3), and nothing was upgraded" \
		"$(state_get reason)"
	assert_contains "boot loader, $1: the message" "(before: $2, now: $3)" "${ERR}"
	assert_equal "boot loader, $1: the keys" "${before}" "$(keys)"
	assert_equal "boot loader, $1: slackpkg was not called" no \
		"$([ -e "${FAKE_SLACKPKG_DIR}/calls.log" ] && echo yes || echo no)"
	assert_equal "boot loader, $1: no check" "" "$(state_get result_kernel)"
	assert_equal "boot loader, $1: no word of grub.cfg" 0 \
		"$(printf '%s\n' "${OUT}${ERR}" | grep -c 'grub\.cfg')"
}

# loader_run - a fresh fixture after a run, with its keys in run-state.
loader_run() {
	new_run
	run_with $'y\n'
	assert_equal "boot loader: the run before" "0 completed  none 0" "$(result)"
}
loader_run
FAKE_PREPARE_RUN="sed -i '/efi/d' '${R}/proc/self/mountinfo'"
stopped "/boot/efi unmounted" ELILO "none that is known"
loader_run
FAKE_PREPARE_RUN="printf 'x' >'${EFIVARS}/BootNext-${EFI_VENDOR}'"
stopped "BootNext" ELILO "none that is known"
loader_run
FAKE_PREPARE_RUN=": >'${R}/etc/lilo.conf'"
stopped "lilo.conf" ELILO "more than one"
assert_contains "boot loader, lilo.conf: the hint names it" \
	"that no /etc/lilo.conf is left" "${ERR}"
loader_run
FAKE_PREPARE_RUN="rm -r '${ESP}/EFI/Slackware'"
stopped "GRUB instead of ELILO" ELILO GRUB
loader_run
mv "${ESP}/EFI/Slackware" "${FIXTURE}/Slackware"
FAKE_PREPARE_RUN="cp -r '${FIXTURE}/Slackware' '${ESP}/EFI/Slackware'"
stopped "ELILO instead of GRUB" GRUB ELILO
loader_run
FAKE_PREPARE_RUN="cycle_bootloader() { echo elilo-efi; }; sed -i '/efi/d' '${R}/proc/self/mountinfo'"
stopped "between its two looks" ELILO "none that is known"
# An owed check stays owed.
loader_run
sed -i '/^result_kernel/d' "${STATE}"
printf 'result_kernel=declined\n' >>"${STATE}"
FAKE_PREPARE_RUN="rm -r '${ESP}/EFI/Slackware'"
next_run
run_with $'y\n'
assert_equal "boot loader, an owed check" "2 failed prepare failed 0" "$(result)"
assert_equal "boot loader, an owed check: its reason" \
	"the copy to the EFI partition was declined in the previous run; the kernel has not been checked again yet" \
	"$(state_get reason_kernel)"
# The check does not take an unknown boot loader for GRUB.
new_run
FAKE_PREPARE_RUN='root_elilo_begin() { :; }'
run_with $'y\n'
assert_equal "no boot loader at the check" "2 failed kernel failed 0" "$(result)"
assert_equal "no boot loader at the check: the reason" "the boot loader of this run is not known" \
	"$(state_get reason_kernel)"
assert_equal "no boot loader at the check: no word of GRUB" 0 \
	"$(printf '%s\n' "${OUT}${ERR}" | grep -c -i grub)"

# --- the summary of the front end ---

# summary_of - run the front end; SUMMARY is its summary.
summary_of() {
	export SLACK_UPDATE_ROOT_PHASE=${SLACK_UPDATE_ROOT_PHASE_BUILT}
	printf 'y\n\n' >"${FIXTURE}/answers"
	run_cycle upgrade <"${FIXTURE}/answers"
	SUMMARY=$(printf '%s\n' "${OUT}" | sed -n '/^==> Summary of the run$/,$p')
}

# new_upgrade - a fixture for the front end.
new_upgrade() {
	new_run
	mkdir -p "${FIXTURE}/ldd" "${R}/var/log/pkgtools/removed_packages"
	export FAKE_LDD_DIR="${FIXTURE}/ldd"
	export SLACK_UPDATE_PKG_DB="${PKGS}"
	export SLACK_UPDATE_STOCK_LIST="${R}/var/lib/slackpkg/pkglist"
	export SLACK_UPDATE_REMOVED_DB="${R}/var/log/pkgtools/removed_packages"
	export SLACK_UPDATE_LDD="${tests_dir}/fake-ldd.sh"
}

new_upgrade
sed -i 's/^\( *append="\).*$/\1ro"/' "${CONF}"
program upgrade-all run "$(upgrade_script 0)"
summary_of
assert_equal "summary, unchecked: exit 1" 1 "${STATUS}"
assert_contains "summary, unchecked: the warning" "${WARNING}" "${SUMMARY}"
assert_equal "summary, unchecked: the step" 1 \
	"$(printf '%s\n' "${SUMMARY}" | grep -c -E '^  kernel +unchecked \(what the default entry')"
assert_contains "summary, unchecked: what is next" \
	"  - before you restart the machine, check what ELILO boots: slack-update does not know it
  - after that check, restart the machine" "${SUMMARY}"
assert_equal "summary, unchecked: no failure, no GRUB" 0 \
	"$(printf '%s\n' "${SUMMARY}" | grep -v -F "${CMP_PRINTS}" | grep -c -i -e grub -e 'do not restart' -e 'to use the new kernel')"

new_upgrade
FAKE_COPY_RUN='return 2'
program upgrade-all run "$(upgrade_script 0)"
summary_of
assert_equal "summary, declined: exit 2" 2 "${STATUS}"
assert_contains "summary, declined: the points" "What is wrong:
  - ${IMAGE} is not a copy of ${R}/boot/vmlinuz-7.3.7
  - ${INITRD} is not a copy of ${R}/boot/initrd-7.3.7.img" "${SUMMARY}"
assert_equal "summary, declined: no GRUB, and no initrd is missing" 0 \
	"$(printf '%s\n' "${SUMMARY}" | grep -c -i -e grub -e geninitrd)"

# A run after it that stops before it knows its boot loader.
next_run
chmod 777 "${R}/var/log/slack-update"
printf 'y\ny\n\n' >"${FIXTURE}/answers"
run_cycle upgrade <"${FIXTURE}/answers"
chmod 755 "${R}/var/log/slack-update"
SUMMARY=$(printf '%s\n' "${OUT}" | sed -n '/^==> Summary of the run$/,$p')
assert_equal "summary, stopped at prepare" "2 failed prepare failed elilo-efi" \
	"${STATUS} $(state_get state) $(state_get step) $(state_get result_kernel) $(state_get bootloader)"
assert_contains "summary, stopped at prepare: do not restart" "Do not restart the machine" "${SUMMARY}"
assert_equal "summary, stopped at prepare: no GRUB" 0 "$(printf '%s\n' "${SUMMARY}" | grep -c -i grub)"

new_upgrade
program upgrade-all run "$(upgrade_script 0)
rm '${R}/boot/initrd-7.3.7.img'; rmdir '${R}/lib/modules/7.3.7'"
summary_of
assert_contains "summary, no initrd: geninitrd" "  geninitrd ${R}/boot/vmlinuz-7.3.7" "${SUMMARY}"
assert_contains "summary, no modules: upgradepkg" "upgradepkg --reinstall" "${SUMMARY}"
assert_equal "summary, no initrd: no GRUB" 0 "$(printf '%s\n' "${SUMMARY}" | grep -c -i grub)"

# Root would come to the check of the test mode itself, on this machine.
if [ "${EUID}" -ne 0 ]; then
	OUT=$(env -u SLACK_UPDATE_TEST_MODE "${REAL_ROOT_PHASE}" --elilo-check "${FIXTURE}/before" 2>&1)
	assert_equal "command: needs root outside of test mode" 3 "$?"
else
	printf '# skipped: root is not refused for not being root\n'
fi
run_root --elilo-check
assert_equal "command: no file" 64 "${STATUS}"

finish
