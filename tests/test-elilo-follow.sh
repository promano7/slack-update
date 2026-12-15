#!/bin/bash
#
# Tests of what the default image of ELILO is and what it follows
# (src/elilo-common.sh), and of the hidden test commands --elilo-image and
# --elilo-begin of the root phase.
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

# fresh - a new fixture, with the cycle configuration read from it.
fresh() {
	elilo_fixture_new
	cycle_config
	ESP="${R}/boot/efi"
	CONF="${ESP}/EFI/Slackware/elilo.conf"
	DB="${R}/var/lib/pkgtools/packages"
}

# conf CONTENT - write elilo.conf.
conf() {
	printf '%s\n' "$1" >"${CONF}"
}

# read_conf - what a caller does before it asks about the default image.
read_conf() {
	elilo_find
	[ "${EL_STATE}" = elilo-efi ] && elilo_conf_read
}

# image NAME EXPECTED - one assertion on the state, the version and the records
# of the default image.
image() {
	read_conf || fail "$1: the configuration" "${EL_STATE} ${EC_WHY:-}"
	elilo_image
	assert_equal "$1" "$2" "${EI_STATE} ${EI_VERSION} ${EI_RECORDS[*]}"
}

# yes_no COMMAND... - print yes when COMMAND succeeds, else no.
yes_no() {
	if "$@" 2>&1; then
		echo yes
	else
		echo no
	fi
}

TAB=$'\t'
GENERIC=kernel-generic-7.3.4-x86_64-1
BACKUP=kernel-backup-7.3.4-x86_64-1
NO_INITRD='image=vmlinuz
label=one
root=/dev/sda2'

# The installed kernels.
fresh
row="${GENERIC}${TAB}7.3.4${TAB}${R}/boot/vmlinuz-7.3.4"
assert_equal "kernels: a record" "${row}" "$(elilo_kernels)"
# As the stock record and that of make-kernel-backup are (fact 195): files and
# directories of one tree, sorted; the links of doinst are not in the list.
pkg_add "${GENERIC}" ./ boot/ boot/System.map-7.3.4 boot/config-7.3.4.x64 \
	boot/vmlinuz-7.3.4 install/ install/doinst.sh lib/ lib/modules/ \
	lib/modules/7.3.4/ lib/modules/7.3.4/kernel/ lib/modules/7.3.4/kernel/a.ko \
	lib/modules/7.3.4/modules.builtin
assert_equal "kernels: a whole record" "${row}" "$(elilo_kernels)"
printf '%s\n' "PACKAGE NAME:     ${BACKUP}" 'PACKAGE DESCRIPTION:' \
	'kernel-backup: kernel-backup (backup of /boot/vmlinuz-7.3.4)' 'FILE LIST:' \
	./ boot/ boot/vmlinuz-7.3.4 lib/ lib/modules/ lib/modules/7.3.4/ \
	lib/modules/7.3.4/build/ lib/modules/7.3.4/kernel/a.ko >"${DB}/${BACKUP}"
assert_equal "kernels: the record of make-kernel-backup" \
	"${BACKUP}${TAB}7.3.4${TAB}${R}/boot/vmlinuz-7.3.4
${row}" "$(elilo_kernels | LC_ALL=C sort)"
pkg_remove "${BACKUP}"
pkg_add kernel-custom-6.1-x86_64-1 boot/vmlinuz-my lib/modules/6.1-my+/
assert_equal "kernels: a file that is not there, another name" \
	"kernel-custom-6.1-x86_64-1${TAB}6.1-my+${TAB}${R}/boot/vmlinuz-my
${row}" "$(elilo_kernels | LC_ALL=C sort)"

# left_out NAME FILE... - a record with FILEs is not listed.
left_out() {
	local name=$1
	shift
	fresh
	pkg_remove "${GENERIC}"
	pkg_add other-1-noarch-1 "$@"
	assert_equal "kernels, left out: ${name}" "" "$(elilo_kernels)"
}
left_out "two kernels" boot/vmlinuz-a boot/vmlinuz-b lib/modules/7.3.4/
left_out "no modules" boot/vmlinuz-7.3.4 boot/System.map-7.3.4
left_out "modules of two versions" boot/vmlinuz-a lib/modules/7.3.4/ lib/modules/7.3.5/
left_out "modules without a kernel" lib/modules/7.3.4/ lib/modules/7.3.4/extra/a.ko
left_out "no directory of the modules" boot/vmlinuz-a lib/modules/ lib/modules/7.3.4/a.ko
left_out "a directory with the name of a kernel" boot/vmlinuz-a/ lib/modules/7.3.4/
left_out "a file in such a directory" boot/vmlinuz-a/b lib/modules/7.3.4/
left_out "a kernel in another directory" usr/boot/vmlinuz-a lib/modules/7.3.4/
left_out "a name with a tab" "boot/vmlinuz-a${TAB}b" lib/modules/7.3.4/
left_out "the version ." boot/vmlinuz-a lib/modules/./
left_out "the version . and another" boot/vmlinuz-a lib/modules/./ lib/modules/7.3.4/
left_out "the version .." boot/vmlinuz-a lib/modules/../
left_out "a version with a tab" boot/vmlinuz-a "lib/modules/7.3${TAB}4/"
fresh
printf '%s\n' 'PACKAGE NAME:  x' boot/vmlinuz-7.3.4 lib/modules/7.3.4/ 'FILE LIST:' usr/ \
	>"${DB}/${GENERIC}"
assert_equal "kernels, left out: lines before the file list" "" "$(elilo_kernels)"
fresh
rm -r "${DB:?}"
assert_equal "kernels: no package database" "" "$(elilo_kernels 2>&1)"

# Complete.
fresh
image "complete, with an initrd" "complete 7.3.4 ${GENERIC}"
conf "${NO_INITRD}"
rm "${R:?}/boot/initrd-7.3.4.img"
image "complete, without an initrd" "complete 7.3.4 ${GENERIC}"
fresh
conf "initrd=initrd.gz
${NO_INITRD}"
image "complete, with a global initrd" "complete 7.3.4 ${GENERIC}"
fresh
conf 'default=two
image=other
label=one
image=vmlinuz
label=two
initrd=initrd.gz'
image "complete, the second image" "complete 7.3.4 ${GENERIC}"
fresh
pkg_add "${BACKUP}" boot/vmlinuz-7.3.4 lib/modules/7.3.4/
image "complete, two records of one version" "complete 7.3.4 ${BACKUP} ${GENERIC}"
fresh
pkg_add kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-7.3.6 lib/modules/7.3.6/
printf 'kernel 7.3.6\n' >"${R}/boot/vmlinuz-7.3.6"
printf 'initrd 7.3.6\n' >"${R}/boot/initrd-7.3.6.img"
mkdir "${R}/lib/modules/7.3.6"
image "complete, another version installed besides" "complete 7.3.4 ${GENERIC}"
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.6'
image "the kernel of one version, the initrd of another" \
	"other  kernel-generic-7.3.6-x86_64-1"
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.6'
image "complete, the other version" "complete 7.3.6 kernel-generic-7.3.6-x86_64-1"

# Two versions with the same kernel.
fresh
pkg_add kernel-twin-7.3.5-x86_64-1 boot/vmlinuz-7.3.5 lib/modules/7.3.5/
cp "${R}/boot/vmlinuz-7.3.4" "${R}/boot/vmlinuz-7.3.5"
cp "${R}/boot/initrd-7.3.4.img" "${R}/boot/initrd-7.3.5.img"
image "two versions, one without modules" \
	"complete 7.3.4 ${GENERIC} kernel-twin-7.3.5-x86_64-1"
mkdir "${R}/lib/modules/7.3.5"
image "two versions, both complete" "other  ${GENERIC} kernel-twin-7.3.5-x86_64-1"
printf 'initrd 7.3.5\n' >"${R}/boot/initrd-7.3.5.img"
image "two versions, one with another initrd" \
	"complete 7.3.4 ${GENERIC} kernel-twin-7.3.5-x86_64-1"
rmdir "${R}/lib/modules/7.3.4"
image "two versions, none complete" "other  ${GENERIC} kernel-twin-7.3.5-x86_64-1"

# Other.
fresh
pkg_remove "${GENERIC}"
image "a kernel of no record" "other  "
fresh
esp_file EFI/Slackware/vmlinuz 'kernel of mine'
image "another kernel" "other  "
fresh
rmdir "${R}/lib/modules/7.3.4"
image "no modules" "other  ${GENERIC}"
fresh
rm "${R:?}/boot/initrd-7.3.4.img"
image "no initrd of the version" "other  ${GENERIC}"
fresh
esp_file EFI/Slackware/initrd.gz 'initrd of mine'
image "another initrd" "other  ${GENERIC}"
fresh
rm "${ESP:?}/EFI/Slackware/vmlinuz"
image "the kernel is missing" "other  "
fresh
rm "${ESP:?}/EFI/Slackware/initrd.gz"
image "the initrd is missing" "other  ${GENERIC}"
fresh
rm "${ESP:?}/EFI/Slackware/vmlinuz" "${R:?}/boot/vmlinuz-7.3.4"
image "neither kernel is there" "other  "
fresh
rm "${ESP:?}/EFI/Slackware/vmlinuz"
mkfifo "${ESP}/EFI/Slackware/vmlinuz"
image "the kernel is not a regular file" "other  "
fresh
: >"${ESP}/EFI/Slackware/vmlinuz"
: >"${R}/boot/vmlinuz-7.3.4"
image "both kernels are empty" "other  "
fresh
: >"${ESP}/EFI/Slackware/initrd.gz"
: >"${R}/boot/initrd-7.3.4.img"
image "both initrds are empty" "other  ${GENERIC}"

# A file that is the one of the EFI partition itself says nothing about it.
fresh
ln -sf efi/EFI/Slackware/vmlinuz "${R}/boot/vmlinuz-7.3.4"
image "the installed kernel is a link to the image" "other  "
fresh
ln -sf efi/EFI/Slackware/initrd.gz "${R}/boot/initrd-7.3.4.img"
image "the initrd of the version is a link to that of the image" "other  ${GENERIC}"
fresh
mv "${R}/boot/vmlinuz-7.3.4" "${R}/boot/kernel"
ln -s kernel "${R}/boot/vmlinuz-7.3.4"
image "the installed kernel is a link to another file" "complete 7.3.4 ${GENERIC}"

# The root file system.

# ours NAME EXPECTED VALUE
ours() {
	assert_equal "root, $1" "$2" "$(yes_no elilo_root_ours "$3")"
}

# mounts LINE... - the mount table.
mounts() {
	printf '%s\n' "$@" >"${R}/proc/self/mountinfo"
}

fresh
: >"${R}/dev/sdb1"
: >"${R}/dev/root"
: >"${R}/dev/dm-0"
mkdir "${R}/dev/mapper" "${R}/dev/disk/by-path"
ln -s ../dm-0 "${R}/dev/mapper/x"
ln -s ../../sda2 "${R}/dev/disk/by-path/pci-0-part2"
ln -s ../../sdb1 "${R}/dev/disk/by-label/other"
ln -s ../../sda2 "${R}/dev/disk/by-label/a\\x20b\\x2fc"
ln -s ../../sda2 "${R}/dev/disk/by-label/d\\x5cx20e"
ln -s ../../sda2 "${R}/dev/disk/by-label/f\\x22g"
ln -s sda2 "${R}/dev/it's"
upper=$(printf '%s' "${FS_UUID_ROOT}" | tr a-f A-F)
upper_part=$(printf '%s' "${EFI_GUID_ROOT}" | tr a-f A-F)
ours "the device" yes /dev/sda2
ours "a link to it" yes /dev/disk/by-path/pci-0-part2
ours "UUID" yes "UUID=${FS_UUID_ROOT}"
ours "UUID in upper case" yes "UUID=${upper}"
ours "PARTUUID" yes "PARTUUID=${EFI_GUID_ROOT}"
ours "PARTUUID in upper case" yes "PARTUUID=${upper_part}"
ours "LABEL" yes LABEL=slackware
ours "LABEL with escapes" yes "LABEL=a b/c"
ours "LABEL with an escape in it" yes 'LABEL=d\x20e'
ours "LABEL as udev writes it" no 'LABEL=a\x20b\x2fc'
ours "LABEL in upper case" no LABEL=SLACKWARE
ours "another device" no /dev/sdb1
ours "a device that is not there" no /dev/sdz9
ours "UUID of another file system" no UUID=4A2C-9F0E
ours "an unknown UUID" no UUID=00000000-0000-0000-0000-000000000000
ours "a UUID as PARTUUID" no "PARTUUID=${FS_UUID_ROOT}"
ours "PARTUUID of another partition" no "PARTUUID=${EFI_GUID}"
ours "PARTUUID and an offset" no "PARTUUID=${EFI_GUID_ROOT}/PARTNROFF=1"
ours "another LABEL" no LABEL=other
ours "a glob as LABEL" no 'LABEL=slack*'
ours "a glob as UUID" no 'UUID=*'
ours "a glob as device" no '/dev/sda?'
ours "a number" no 0802
ours "empty" no ""
ours "an empty UUID" no UUID=
ours "an empty LABEL" no LABEL=
ours "the directory" no /dev/
ours "a name with no directory" no sda2
ours "a path with .." no /dev/mapper/../sda2
ours "a path with an empty part" no /dev//sda2
ours "in lower case" no "uuid=${FS_UUID_ROOT}"
ours "PARTLABEL" no PARTLABEL=slackware
ours "double quotes in the value" no '"/dev/sda2"'
ours "double quotes after UUID=" no "UUID=\"${FS_UUID_ROOT}\""
ours "single quotes in the value" no "'/dev/sda2'"
ours "a LABEL that has a quote" no 'LABEL=f"g'
ours "a device that has a quote" no "/dev/it's"
ours "/dev/mapper when / is another" no /dev/mapper/x
rm "${R:?}/dev/root"
ln -s sda2 "${R}/dev/root"
ours "/dev/root" no /dev/root
mounts '30 2 254:0 / / rw - ext4 /dev/mapper/x rw'
ours "/dev/mapper when it is /" yes /dev/mapper/x
ours "what it links to" yes /dev/dm-0
ours "the device when / is of /dev/mapper" no /dev/sda2
mounts '30 2 8:17 / / rw - ext4 /dev/sdb1 rw' '31 30 8:2 / / rw shared:1 - ext4 /dev/sda2 rw'
ours "two lines for /, the last" yes /dev/sda2
ours "two lines for /, the first" no /dev/sdb1
mounts '30 2 8:2 / / rw - ext4 /dev/sda2 rw' '31 30 0:5 / / rw - overlay overlay rw'
ours "an overlay over /" no /dev/sda2
mounts '30 2 8:2 / / rw - ext4 /dev/sda2 rw' '31 30 8:17 / /home rw - ext4 /dev/sdb1 rw'
ours "another file system later" yes /dev/sda2
mounts '30 2 0:5 / / rw - zfs /dev/ rw'
ours "a source that is a directory" no /dev/
mounts '30 2 0:5 / / rw - zfs none rw'
ours "no device for /" no none

# Without an initrd / can be of /dev/root, which names no device.
rootdev='- ext4 /dev/root rw'
mounts "30 2 8:2 / / rw ${rootdev}"
ours "/dev/root in the mount table, no link of its number" no /dev/sda2
mkdir "${R}/dev/block"
ln -s ../sda2 "${R}/dev/block/8:2"
ln -s ../sdb1 "${R}/dev/block/8:17"
ln -s ../sda2 "${R}/dev/block/8:2x"
ln -s ../sda2 "${R}/dev/block/8"
ln -s ../gone "${R}/dev/block/8:99"
ours "/dev/root in the mount table" yes /dev/sda2
ours "/dev/root in the mount table, UUID" yes "UUID=${FS_UUID_ROOT}"
ours "/dev/root in the mount table, another device" no /dev/sdb1
ours "/dev/root in both" no /dev/root
for number in 8:2x 8 : 8: :2 8:2:2 '8:*' ../sda2 8:99; do
	mounts "30 2 ${number} / / rw ${rootdev}"
	ours "/dev/root in the mount table, the number ${number}" no /dev/sda2
done
mounts "30 2 8:17 / / rw ${rootdev}" "31 30 8:2 / / rw ${rootdev}"
ours "two lines for /dev/root, the last" yes /dev/sda2
ours "two lines for /dev/root, the first" no /dev/sdb1
mounts '30 2 8:2 / / rw - ext4 /dev/sda2 rw' "31 30 8:17 / / rw ${rootdev}"
ours "a device and then /dev/root" no /dev/sda2
mounts "30 2 8:2 / / rw ${rootdev}" '31 30 8:17 / / rw - ext4 /dev/sdb1 rw'
ours "/dev/root and then a device" no /dev/sda2
mounts "30 2 8:2 / / rw ${rootdev}" '31 30 0:5 / / rw - overlay overlay rw'
ours "/dev/root and then an overlay" no /dev/sda2
mounts '30 2 8:17 / / rw - ext4 /dev/sda2 rw'
ours "the number only counts for /dev/root" yes /dev/sda2

# A part of a file system, such as a subvolume.
mounts '30 2 8:2 /@ / rw - btrfs /dev/sda2 rw'
ours "a subvolume" no /dev/sda2
mounts '30 2 8:2 / / rw - btrfs /dev/sda2 rw' '31 30 8:2 /@ / rw - btrfs /dev/sda2 rw'
ours "a subvolume over the whole" no /dev/sda2
mounts '30 2 8:2 /@ / rw - btrfs /dev/sda2 rw' '31 30 8:2 / / rw - btrfs /dev/sda2 rw'
ours "the whole over a subvolume" yes /dev/sda2
mounts "30 2 8:2 /@ / rw ${rootdev}"
ours "a subvolume of /dev/root" no /dev/sda2
mounts '30 2 8:2 / / rw - ext4 /dev/\163da2 rw'
ours "an escape in the mount table" yes /dev/sda2
mounts '30 2 8:2 / / rw shared:1 master:2 - ext4 /dev/sda2 rw'
ours "optional fields" yes /dev/sda2
mounts '30 2 8:2 / / rw'
ours "a line that is cut short" no /dev/sda2
mounts '30 2 8:2 / /home rw - ext4 /dev/sda2 rw'
ours "no line for /" no /dev/sda2
rm "${R:?}/proc/self/mountinfo"
ours "no mount table" no /dev/sda2
fresh
ln -s ../../sda1 "${R}/dev/disk/by-uuid/${upper}"
ours "two UUIDs that differ in the letters" no "UUID=${FS_UUID_ROOT}"
fresh
rm -r "${R:?}/dev/disk"
ours "no directory of UUIDs" no "UUID=${FS_UUID_ROOT}"

# Quoted, as elilo.conf has it.
for value in /dev/sda2 "UUID=${FS_UUID_ROOT}" "UUID=${upper}" \
	"PARTUUID=${EFI_GUID_ROOT}" LABEL=slackware; do
	for line in "root=\"${value}\"" "append=\"vga=normal root=${value} ro\""; do
		fresh
		conf "image=vmlinuz
label=one
${line}"
		read_conf
		ours "in elilo.conf: ${line}" yes "${EC_ROOT[EC_DEFAULT]}"
	done
done

# The booted image.

# booted NAME EXPECTED CMDLINE
booted() {
	printf '%s\n' "$3" >"${R}/proc/cmdline"
	assert_equal "booted, $1" "$2" "$(yes_no elilo_booted)"
}

fresh
read_conf
assert_equal "booted, the fixture" yes "$(yes_no elilo_booted)"
booted "fact 200" yes 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz  root=/dev/sda2 vga=normal ro ro'
booted "fact 204" yes 'BOOT_IMAGE=dev000:/EFI/Slackware/vmlinuz root=/dev/sda2  sutest=v2first ro'
booted "other letters" yes 'BOOT_IMAGE=dev000:\efi\SLACKWARE\VmLinuz ro'
booted "both separators" yes 'BOOT_IMAGE=dev000:/EFI\Slackware/vmlinuz ro'
booted "another device" yes 'BOOT_IMAGE=dev12:\EFI\Slackware\vmlinuz ro'
booted "nothing after it" yes 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz'
booted "not the first word" yes 'ro BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz'
booted "a second one is another" yes \
	'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz BOOT_IMAGE=dev000:\EFI\Slackware\other'
booted "another name" no 'BOOT_IMAGE=dev000:\EFI\Slackware\other ro'
booted "a longer name" no 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz2 ro'
booted "another directory" no 'BOOT_IMAGE=dev000:\EFI\other\vmlinuz ro'
booted "no directory" no 'BOOT_IMAGE=dev000:vmlinuz ro'
booted "GRUB" no 'BOOT_IMAGE=/boot/vmlinuz-generic root=/dev/sda2 ro'
booted "no BOOT_IMAGE" no 'root=/dev/sda2 ro'
booted "an empty one" no 'BOOT_IMAGE= ro'
booted "no dev" no 'BOOT_IMAGE=\EFI\Slackware\vmlinuz ro'
booted "another kind of device" no 'BOOT_IMAGE=hd0:\EFI\Slackware\vmlinuz ro'
booted "no digits" no 'BOOT_IMAGE=dev:\EFI\Slackware\vmlinuz ro'
booted "letters in the digits" no 'BOOT_IMAGE=dev0a:\EFI\Slackware\vmlinuz ro'
booted "text before dev" no 'BOOT_IMAGE=xdev000:\EFI\Slackware\vmlinuz ro'
booted "only the second one" no \
	'BOOT_IMAGE=/boot/vmlinuz-generic BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz'
booted "only inside a word" no 'xBOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz ro'
booted "in other letters" no 'boot_image=dev000:\EFI\Slackware\vmlinuz ro'
booted "a glob in the name" no 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinu? ro'
mkdir "${FIXTURE}/glob"
: >"${FIXTURE}/glob/BOOT_IMAGE=dev000:\\EFI\\Slackware\\vmlinuz"
printf 'BOOT_IMAGE=*\n' >"${R}/proc/cmdline"
assert_equal "booted, a glob that files match" no \
	"$(cd "${FIXTURE}/glob" && yes_no elilo_booted)"
printf '%s' 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz' >"${R}/proc/cmdline"
assert_equal "booted, no newline at the end" yes "$(yes_no elilo_booted)"
: >"${R}/proc/cmdline"
assert_equal "booted, an empty command line" no "$(yes_no elilo_booted)"
rm "${R:?}/proc/cmdline"
assert_equal "booted, no command line" no "$(yes_no elilo_booted)"
fresh
rm "${ESP:?}/EFI/Slackware/vmlinuz"
read_conf
booted "an image that is not there" yes 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz ro'
fresh
conf 'image=/kernels/mine
label=one'
esp_file KERNELS/Mine x
read_conf
booted "an absolute name" yes 'BOOT_IMAGE=dev000:/kernels/mine ro'
booted "the same name in the ELILO directory" no 'BOOT_IMAGE=dev000:\EFI\Slackware\mine ro'

# The sums.

# sum TEXT - the SHA-256 of TEXT and a newline.
sum() {
	printf '%s\n' "$1" | sha256sum | cut -d ' ' -f 1
}

# sums NAME STATUS EXPECTED
sums() {
	local got status
	read_conf
	got=$(elilo_sums 2>&1)
	status=$?
	assert_equal "sums, $1" "$2 $3" "${status} ${got}"
}

fresh
sums "the two files" 0 "$(sum 'kernel 7.3.4'):$(sum 'initrd 7.3.4')"
rm "${ESP:?}/EFI/Slackware/initrd.gz"
sums "no initrd where one is named" 1 ""
conf "${NO_INITRD}"
sums "an image without an initrd" 0 "$(sum 'kernel 7.3.4'):-"
rm "${ESP:?}/EFI/Slackware/vmlinuz"
sums "no kernel" 1 ""
mkdir "${ESP}/EFI/Slackware/vmlinuz"
sums "a directory" 1 ""
rmdir "${ESP}/EFI/Slackware/vmlinuz"
mkfifo "${ESP}/EFI/Slackware/vmlinuz"
sums "not a regular file" 1 ""
fresh
conf 'image="-my kernel"
label=one'
esp_file 'EFI/Slackware/-my kernel' x
sums "a name with a dash and a blank" 0 "$(sum x):-"
if [ "${EUID}" -ne 0 ]; then
	fresh
	chmod 000 "${ESP}/EFI/Slackware/initrd.gz"
	sums "a file that cannot be read" 1 ""
else
	printf '# skipped: root can read every file\n'
fi

# What is followed.

SUM_K=$(sum 'kernel 7.3.4')
SUM_I=$(sum 'initrd 7.3.4')
SUMS=${SUM_K}:${SUM_I}
FILES=/EFI/Slackware/vmlinuz:/EFI/Slackware/initrd.gz
FILES_NO_INITRD=/EFI/Slackware/vmlinuz:-

# fresh_follow [PACKAGE SUMS [FILES]] - a new fixture with kernel-generic in the
# stock list, and what run-state has.
fresh_follow() {
	fresh
	STATE="${R}/var/lib/slack-update/run-state"
	printf '%s\n' "slackware64 kernel-generic 7.3.6 x86_64 1 kernel-generic-7.3.6-x86_64-1 ./slackware64/a txz" \
		>"${CY_STOCK_LIST}"
	cycle_state_clear
	RS_ELILO_PACKAGE=${1:-} RS_ELILO_SUMS=${2:-} RS_ELILO_FILES=""
	[ "$#" -eq 0 ] || RS_ELILO_FILES=${3:-${FILES}}
}

# follow NAME PACKAGE [SUMS [FILES]] - one assertion on what is followed; its
# reason, when it is none, is in EF_WHY.
follow() {
	read_conf || fail "follow, $1: the configuration" "${EL_STATE} ${EC_WHY:-}"
	EF_PACKAGE=stale EF_SUMS=stale EF_FILES=stale EF_WHY=stale
	elilo_follow
	assert_equal "follow, $1" "$2|${3:-}|${2:+${4:-${FILES}}}" \
		"${EF_PACKAGE}|${EF_SUMS}|${EF_FILES}"
	if [ -n "$2" ] && [ -n "${EF_WHY}" ]; then
		fail "follow, $1: no reason" "${EF_WHY}"
	fi
}

# new_kernel - kernel-generic was upgraded, and nothing was copied.
new_kernel() {
	pkg_remove "${GENERIC}"
	pkg_add kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-7.3.6 lib/modules/7.3.6/
	rm -r "${R:?}/lib/modules/7.3.4" "${R:?}/boot/vmlinuz-7.3.4" "${R:?}/boot/initrd-7.3.4.img"
	mkdir "${R}/lib/modules/7.3.6"
	printf 'kernel 7.3.6\n' >"${R}/boot/vmlinuz-7.3.6"
	printf 'initrd 7.3.6\n' >"${R}/boot/initrd-7.3.6.img"
}

# other_booted - ELILO booted another image.
other_booted() {
	printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\other root=/dev/sda2' >"${R}/proc/cmdline"
}

# Complete.
fresh_follow
follow "complete, one record" kernel-generic "${SUMS}"
fresh_follow
conf "${NO_INITRD}"
follow "complete, no initrd" kernel-generic "${SUM_K}:-" "${FILES_NO_INITRD}"
fresh_follow
conf 'image=/VMLINUZ
label=one
root=/dev/sda2'
esp_file Vmlinuz 'kernel 7.3.4'
printf 'BOOT_IMAGE=dev000:\\VMLINUZ root=/dev/sda2\n' >"${R}/proc/cmdline"
follow "complete, a file in the root of the partition" kernel-generic "${SUM_K}:-" "/Vmlinuz:-"
fresh_follow
: >"${CY_STOCK_LIST}"
follow "complete, one record that is not stock" kernel-generic "${SUMS}"
fresh_follow
pkg_remove "${GENERIC}"
pkg_add kernel-mine-7.3.4-x86_64-1_mine boot/vmlinuz-7.3.4 lib/modules/7.3.4/
follow "complete, one record with a tag" kernel-mine "${SUMS}"
fresh_follow
pkg_add "${BACKUP}" boot/vmlinuz-7.3.4 lib/modules/7.3.4/
follow "complete, a backup of the stock kernel" kernel-generic "${SUMS}"
: >"${CY_STOCK_LIST}"
follow "complete, two records that are not stock" ""
assert_contains "follow, the reason of that" "several packages have that kernel" "${EF_WHY}"
rm "${CY_STOCK_LIST:?}"
follow "complete, two records and no stock list" ""
fresh_follow
printf '%s\n' "slackware64 kernel-backup 7.3.4 x86_64 1 ${BACKUP} ./slackware64/a txz" \
	>>"${CY_STOCK_LIST}"
pkg_add "${BACKUP}" boot/vmlinuz-7.3.4 lib/modules/7.3.4/
follow "complete, two stock records" ""
fresh_follow
printf '%s\n' "myrepo kernel-backup 7.3.4 x86_64 1 ${BACKUP} ./myrepo/a txz" \
	"slackware64 kernel-backup 7.3.4" \
	"slackware64 kernel-backup 7.3.4 x86_64 1_tag ${BACKUP}_tag ./slackware64/a txz" \
	>>"${CY_STOCK_LIST}"
pkg_add "${BACKUP}" boot/vmlinuz-7.3.4 lib/modules/7.3.4/
follow "complete, a record on no stock line (D28)" kernel-generic "${SUMS}"
fresh_follow
printf '%s\n' "testing kernel-testing 7.3.4 x86_64 1 kernel-testing-7.3.4-x86_64-1 ./testing txz" \
	>>"${CY_STOCK_LIST}"
pkg_remove "${GENERIC}"
pkg_add "${GENERIC}_mine" boot/vmlinuz-7.3.4 lib/modules/7.3.4/
pkg_add kernel-testing-7.3.4-x86_64-1 boot/vmlinuz-7.3.4 lib/modules/7.3.4/
follow "complete, the stock name with a tag is not stock" kernel-testing "${SUMS}"
# A record whose kernel is the same one, but of a version with no modules.
fresh_follow
: >"${CY_STOCK_LIST}"
pkg_add kernel-other-7.3.9-x86_64-1 boot/vmlinuz-other lib/modules/7.3.9/
cp "${R}/boot/vmlinuz-7.3.4" "${R}/boot/vmlinuz-other"
follow "complete, a record of another version" kernel-generic "${SUMS}"
fresh_follow
pkg_remove "${GENERIC}"
pkg_add 'kernel generic-7.3.4-x86_64-1' boot/vmlinuz-7.3.4 lib/modules/7.3.4/
follow "complete, the name of a package with a blank" ""
assert_contains "follow, the reason of that name" "name" "${EF_WHY}"

# The root.
fresh_follow kernel-generic "${SUMS}"
conf 'image=vmlinuz
label=one
initrd=initrd.gz'
follow "no root" ""
assert_contains "follow, the reason of no root" "gives no root=" "${EF_WHY}"
conf 'image=vmlinuz
label=one
root=/dev/sda1
initrd=initrd.gz'
follow "the root of another system" ""
assert_contains "follow, the reason of that root" "not the root of this system" "${EF_WHY}"

# The image that ELILO booted.
fresh_follow
other_booted
follow "another image booted, run-state without the keys" ""
assert_contains "follow, the reason of that image" "not booted from the default entry" "${EF_WHY}"
assert_equal "follow, the reason of that image: what was found" \
	"the default entry of ${CONF} boots ${ESP}/EFI/Slackware/vmlinuz and ${ESP}/EFI/Slackware/initrd.gz, the same as ${R}/boot/vmlinuz-7.3.4 and ${R}/boot/initrd-7.3.4.img of the installed kernel 7.3.4 with its modules, but this system was not booted from the default entry" \
	"${EF_WHY}"
RS_ELILO_PACKAGE=kernel-custom RS_ELILO_SUMS=${SUMS} RS_ELILO_FILES=${FILES}
follow "another image booted, another package in run-state" ""
RS_ELILO_PACKAGE=kernel-generic RS_ELILO_SUMS="${SUM_I}:${SUM_K}"
follow "another image booted, the package of run-state; fresh sums" kernel-generic "${SUMS}"
fresh_follow kernel-custom "${SUM_I}:-"
follow "the image that is booted, another package in run-state" kernel-generic "${SUMS}"

# Not complete.
fresh_follow
new_kernel
follow "not complete, run-state without the keys" ""
RS_ELILO_PACKAGE=kernel-generic RS_ELILO_FILES=${FILES}
follow "not complete, run-state without the sums" ""
RS_ELILO_PACKAGE="" RS_ELILO_SUMS=${SUMS}
follow "not complete, run-state without the package" ""
RS_ELILO_PACKAGE=kernel-generic RS_ELILO_FILES=""
follow "not complete, run-state without the files" ""
fresh_follow kernel-generic "${SUMS}"
new_kernel
follow "not complete, the sums of run-state" kernel-generic "${SUMS}"
other_booted
follow "not complete, the sums of run-state, another image booted" kernel-generic "${SUMS}"
RS_ELILO_FILES=/efi/SLACKWARE/vmlinuz:/EFI/Slackware/INITRD.GZ
follow "not complete, the files of run-state in another case" kernel-generic "${SUMS}"
RS_ELILO_FILES=${FILES}
esp_file EFI/Slackware/initrd.gz 'mine'
follow "not complete, another initrd" ""
assert_equal "follow, the reason of that" \
	"it is not the kernel of an installed package with its modules and initrd" "${EF_WHY}"
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.6'
follow "not complete, the new initrd and the old kernel" kernel-generic \
	"${SUM_K}:$(sum 'initrd 7.3.6')"
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.4'
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.6'
follow "not complete, the old initrd and the new kernel" kernel-generic \
	"$(sum 'kernel 7.3.6'):${SUM_I}"
esp_file EFI/Slackware/vmlinuz 'mine'
follow "not complete, another kernel" ""
rm "${ESP:?}/EFI/Slackware/vmlinuz"
follow "not complete, no kernel" ""
fresh_follow kernel-generic "${SUMS}"
new_kernel
esp_file EFI/Slackware/initrd.gz 'kernel 7.3.4'
esp_file EFI/Slackware/vmlinuz 'initrd 7.3.4'
follow "not complete, the two files changed over" ""
fresh_follow kernel-generic "${SUMS}"
pkg_remove "${GENERIC}"
follow "not complete, the package is not installed" kernel-generic "${SUMS}"
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.6'
follow "not complete, not installed, another initrd" ""
fresh_follow kernel-generic "${SUMS}"
new_kernel
pkg_add kernel-generic-7.3.7-x86_64-1 boot/vmlinuz-7.3.7 lib/modules/7.3.7/
follow "not complete, two records of the package" kernel-generic "${SUMS}"
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.6'
follow "not complete, two records, the new initrd" ""
fresh_follow kernel-generic "${SUM_K}:-" "${FILES_NO_INITRD}"
conf "${NO_INITRD}"
new_kernel
follow "not complete, no initrd, the sums of run-state" kernel-generic "${SUM_K}:-" \
	"${FILES_NO_INITRD}"
conf 'image=vmlinuz
label=one
root=/dev/sda2
initrd=initrd.gz'
follow "not complete, an initrd that run-state did not have" ""
fresh_follow kernel-generic "${SUMS}"
conf "${NO_INITRD}"
new_kernel
follow "not complete, no initrd any more" ""
fresh_follow kernel-generic "${SUMS}"
new_kernel
conf 'image=vmlinuz
label=one
root=/dev/sda1
initrd=initrd.gz'
follow "not complete, the root of another system" ""
assert_contains "follow, another root comes first" "not the root of this system" "${EF_WHY}"
# All its files are those of the package, but the modules are not there.
fresh_follow kernel-generic "${SUMS}"
new_kernel
rm -r "${R:?}/lib/modules/7.3.6"
esp_file EFI/Slackware/vmlinuz 'kernel 7.3.6'
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.6'
follow "the new files without modules" kernel-generic \
	"$(sum 'kernel 7.3.6'):$(sum 'initrd 7.3.6')"

# two_complete - the image is the kernel of two versions, complete in both.
two_complete() {
	pkg_add kernel-twin-7.3.4a-x86_64-1 boot/vmlinuz-7.3.4a lib/modules/7.3.4a/
	cp "${R}/boot/vmlinuz-7.3.4" "${R}/boot/vmlinuz-7.3.4a"
	cp "${R}/boot/initrd-7.3.4.img" "${R}/boot/initrd-7.3.4a.img"
	mkdir "${R}/lib/modules/7.3.4a"
}
fresh_follow
two_complete
follow "two versions, run-state without the keys" ""
fresh_follow kernel-generic "${SUMS}"
two_complete
follow "two versions, the sums of run-state" kernel-generic "${SUMS}"
assert_equal "follow, the state of that" other "${EI_STATE}"
RS_ELILO_SUMS=${SUM_I}:${SUM_K}
follow "two versions, the content of the package" kernel-generic "${SUMS}"
RS_ELILO_PACKAGE=kernel-custom
follow "two versions, another package in run-state" ""

# The package of run-state stays after an upgrade that was not copied, also when
# a backup has the old kernel (make-kernel-backup) and the image is complete.

# backup_kept - kernel-generic was upgraded, and a backup of 7.3.4 is left.
backup_kept() {
	new_kernel
	pkg_add "${BACKUP}" boot/vmlinuz-7.3.4 lib/modules/7.3.4/
	mkdir "${R}/lib/modules/7.3.4"
	printf 'kernel 7.3.4\n' >"${R}/boot/vmlinuz-7.3.4"
	printf 'initrd 7.3.4\n' >"${R}/boot/initrd-7.3.4.img"
}
fresh_follow kernel-generic "${SUMS}"
backup_kept
follow "a backup of the old kernel" kernel-generic "${SUMS}"
assert_equal "follow, the state of the backup" "complete ${BACKUP}" "${EI_STATE} ${EI_RECORDS[*]}"
other_booted
follow "a backup of the old kernel, another image booted" kernel-generic "${SUMS}"
fresh_follow kernel-generic "${SUMS}"
backup_kept
sed -i 's|/dev/sda2|/dev/sda1|' "${CONF}"
follow "a backup of the old kernel, another root" ""
fresh_follow kernel-generic "${SUMS}"
backup_kept
pkg_remove kernel-generic-7.3.6-x86_64-1
follow "a backup, the package of run-state is not installed" kernel-backup "${SUMS}"
fresh_follow kernel-generic "${SUM_K}:${SUM_K}"
backup_kept
follow "a backup, another file than in run-state" kernel-backup "${SUMS}"
fresh_follow
backup_kept
follow "a backup, run-state without the keys" kernel-backup "${SUMS}"
fresh_follow kernel-generic "${SUMS}"
backup_kept
pkg_add kernel-generic-7.3.7-x86_64-1 boot/vmlinuz-7.3.7 lib/modules/7.3.7/
follow "a backup, two records of the package of run-state" kernel-generic "${SUMS}"

# Run-state is about the files of the default image, not about what is in them.

# old_image - the default is another image, with a copy of the files.
old_image() {
	conf 'default=old
image=vmlinuz
label=new
initrd=initrd.gz
root=/dev/sda2
image=vmlinuz.old
label=old
initrd=initrd.old
root=/dev/sda2'
	cp "${ESP}/EFI/Slackware/vmlinuz" "${ESP}/EFI/Slackware/vmlinuz.old"
	cp "${ESP}/EFI/Slackware/initrd.gz" "${ESP}/EFI/Slackware/initrd.old"
}
FILES_OLD=/EFI/Slackware/vmlinuz.old:/EFI/Slackware/initrd.old
fresh_follow kernel-generic "${SUMS}"
new_kernel
old_image
follow "other files with the sums of run-state" ""
fresh_follow kernel-generic "${SUMS}"
old_image
follow "other files, complete, not booted" ""
assert_contains "follow, the reason of other files" "not booted from the default entry" "${EF_WHY}"
printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz.old root=/dev/sda2' >"${R}/proc/cmdline"
follow "other files, complete, booted" kernel-generic "${SUMS}" "${FILES_OLD}"
# The kernel is the same file, and the initrd is another one.
fresh_follow kernel-generic "${SUMS}"
new_kernel
sed -i 's/initrd\.gz/initrd.old/' "${CONF}"
cp "${ESP}/EFI/Slackware/initrd.gz" "${ESP}/EFI/Slackware/initrd.old"
follow "another initrd with the sum of run-state" ""

# With a version in the names the copy is by hand, under new names, and elilo.conf
# is edited (D41): the names that the advice gave are followed before a restart.

FILES_V=/EFI/Slackware/vmlinuz-7.3.4:/EFI/Slackware/initrd-7.3.4.img
FILES_NEW=/EFI/Slackware/vmlinuz-7.3.6:/EFI/Slackware/initrd-7.3.6.img
SUMS_NEW=$(sum 'kernel 7.3.6'):$(sum 'initrd 7.3.6')

# renamed_entry KERNEL INITRD - kernel-generic was upgraded to 7.3.6 after a run
# that followed vmlinuz-7.3.4 and initrd-7.3.4.img, booted from them; the new files
# are copied under the new names, and the default entry names KERNEL and INITRD.
renamed_entry() {
	fresh_follow kernel-generic "${SUMS}" "${FILES_V}"
	esp_file EFI/Slackware/vmlinuz-7.3.4 'kernel 7.3.4'
	esp_file EFI/Slackware/initrd-7.3.4.img 'initrd 7.3.4'
	new_kernel
	esp_file EFI/Slackware/vmlinuz-7.3.6 'kernel 7.3.6'
	esp_file EFI/Slackware/initrd-7.3.6.img 'initrd 7.3.6'
	printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz-7.3.4 root=/dev/sda2' \
		>"${R}/proc/cmdline"
	conf "image=$1
label=one
initrd=$2
root=/dev/sda2"
}

renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
follow "renamed, the copy and the edit" kernel-generic "${SUMS_NEW}" "${FILES_NEW}"
renamed_entry vmlinuz-7.3.6 initrd-7.3.4.img
follow "renamed, only the image= line" kernel-generic "$(sum 'kernel 7.3.6'):${SUM_I}" \
	/EFI/Slackware/vmlinuz-7.3.6:/EFI/Slackware/initrd-7.3.4.img
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
esp_file EFI/Slackware/vmlinuz-7.3.6 'mine'
follow "renamed, a new name with other content" kernel-generic \
	"$(sum 'mine'):$(sum 'initrd 7.3.6')" "${FILES_NEW}"
renamed_entry VMLINUZ-7.3.6 initrd-7.3.6.img
# The names of the files are those of the partition, in their case.
follow "renamed, in another case" kernel-generic "${SUMS_NEW}" "${FILES_NEW}"
# The edit before the copy (D43): the new names are followed before their files
# are there, without sums, so that the run after the copy still knows the package.
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
rm "${ESP:?}/EFI/Slackware/vmlinuz-7.3.6"
follow "renamed, the new kernel is not there" kernel-generic "" "${FILES_NEW}"
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
rm "${ESP:?}/EFI/Slackware/initrd-7.3.6.img"
follow "renamed, the new initrd is not there" kernel-generic "" "${FILES_NEW}"
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
rm "${ESP:?}/EFI/Slackware/vmlinuz-7.3.6" "${ESP:?}/EFI/Slackware/initrd-7.3.6.img"
follow "renamed, neither new file is there" kernel-generic "" "${FILES_NEW}"
# Then the copy, and the next run before a restart: the package of run-state.
RS_ELILO_PACKAGE=${EF_PACKAGE} RS_ELILO_SUMS=${EF_SUMS} RS_ELILO_FILES=${EF_FILES}
esp_file EFI/Slackware/vmlinuz-7.3.6 'kernel 7.3.6'
esp_file EFI/Slackware/initrd-7.3.6.img 'initrd 7.3.6'
follow "renamed, the copy after the edit" kernel-generic "${SUMS_NEW}" "${FILES_NEW}"
# The copy makes only the new names: an old one that is gone is not to come.
renamed_entry vmlinuz-7.3.6 initrd-7.3.4.img
rm "${ESP:?}/EFI/Slackware/vmlinuz-7.3.6" "${ESP:?}/EFI/Slackware/initrd-7.3.4.img"
follow "renamed, an old name that is not there" ""
assert_contains "follow, the reason of an old name that is not there" \
	"cannot be read" "${EF_WHY}"
# A file that is there and cannot be read, or a link that leads nowhere, is not one
# that the copy will make.
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
rm "${ESP:?}/EFI/Slackware/vmlinuz-7.3.6"
ln -s nowhere "${ESP}/EFI/Slackware/vmlinuz-7.3.6"
follow "renamed, a link that leads nowhere" ""
assert_contains "follow, the reason of a link that leads nowhere" \
	"cannot be read" "${EF_WHY}"
if [ "$(id -u)" -ne 0 ]; then
	renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
	chmod 000 "${ESP}/EFI/Slackware/vmlinuz-7.3.6"
	follow "renamed, a new kernel that cannot be read" ""
	assert_contains "follow, the reason of a new kernel that cannot be read" \
		"cannot be read" "${EF_WHY}"
	chmod 644 "${ESP}/EFI/Slackware/vmlinuz-7.3.6"
fi
renamed_entry /vmlinuz-7.3.6 initrd-7.3.6.img
esp_file vmlinuz-7.3.6 'kernel 7.3.6'
follow "renamed, another directory" ""
assert_contains "follow, the reason of another directory" \
	"not booted from the default entry" "${EF_WHY}"
renamed_entry vmlinuz-7.3.6-mine initrd-7.3.6.img
esp_file EFI/Slackware/vmlinuz-7.3.6-mine 'kernel 7.3.6'
follow "renamed, a name of one's own" ""
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
RS_ELILO_FILES=${FILES}
follow "renamed, old names without a version" ""
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
RS_ELILO_PACKAGE=kernel-custom
follow "renamed, another package in run-state" ""
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
pkg_remove kernel-generic-7.3.6-x86_64-1
follow "renamed, the package is not installed" ""
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
esp_file EFI/Slackware/vmlinuz-7.3.6 'mine'
pkg_add kernel-generic-7.3.7-x86_64-1 boot/vmlinuz-7.3.7 lib/modules/7.3.7/
follow "renamed, two records of the package" ""
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
RS_ELILO_FILES=/EFI/Slackware/vmlinuz-7.3.4:-
follow "renamed, an initrd that run-state did not have" ""
renamed_entry vmlinuz-7.3.6 initrd-7.3.6.img
sed -i 's|/dev/sda2|/dev/sda1|' "${CONF}"
follow "renamed, the root of another system" ""

# The installed record of a package.
target() {
	local got=none
	if elilo_target "$2"; then
		got="${ET_RECORD} ${ET_VERSION} ${ET_KERNEL}"
	else
		got="none${ET_RECORD}${ET_VERSION}${ET_KERNEL}"
	fi
	assert_equal "target, $1" "$3" "${got}"
}
fresh
target "the record" kernel-generic "${GENERIC} 7.3.4 ${R}/boot/vmlinuz-7.3.4"
target "a package that is not installed" kernel none
target "no package" "" none
pkg_add kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-7.3.6 lib/modules/7.3.6/
target "two records" kernel-generic none

# The copy: what can be told before a run.

# copy NAME WHY - one assertion: the copy can be made (WHY is empty) or not.
copy() {
	local got
	read_conf || fail "copy, $1: the configuration" "${EL_STATE} ${EC_WHY:-}"
	EF_WHY=stale
	if elilo_copy_possible; then got="yes${EF_WHY}"; else got=${EF_WHY}; fi
	if [ -z "$2" ]; then
		assert_equal "copy, $1" yes "${got}"
	else
		assert_contains "copy, $1" "$2" "${got}"
	fi
}

RO="/boot/efi is mounted read-only"
VERSION="has a version in its name"
fresh
copy "the machine of eliloconfig" ""
esp_mount ro,relatime
copy "mounted read-only" "${RO}"
esp_mount rw,relatime vfat /dev/sda1 ro,errors=remount-ro
copy "read-only after an error" "${RO}"
esp_mount rw,relatime vfat /dev/sda1 rw,errors=remount-ro
copy "what to do after an error" ""
printf '50 49 8:1 / /boot/efi ro - vfat /dev/sda1 rw\n' >>"${R}/proc/self/mountinfo"
copy "the last mount counts" "${RO}"
esp_mount relatime vfat /dev/sda1 fmask=0022
copy "neither rw nor ro" "it is not known whether /boot/efi can be written"

fresh
conf 'image=vmlinuz-7.3.4
label=one
initrd=initrd.gz'
esp_file EFI/Slackware/vmlinuz-7.3.4 'kernel 7.3.4'
copy "a version in the name of the kernel" "vmlinuz-7.3.4 ${VERSION}"
# Not there: the version is the reason, as a copy goes to the new name.
rm "${ESP:?}/EFI/Slackware/vmlinuz-7.3.4"
copy "a version in the name of a kernel that is not there" "vmlinuz-7.3.4 ${VERSION}"
conf 'image=vmlinuz
label=one
initrd=/kernels/7.3/initrd.gz'
esp_file kernels/7.3/initrd.gz 'initrd 7.3.4'
copy "a version in a directory of the initrd" "initrd.gz ${VERSION}"
conf 'image=vmlinuz.6
label=one
initrd=initrd7.gz'
esp_file EFI/Slackware/vmlinuz.6 'kernel 7.3.4'
esp_file EFI/Slackware/initrd7.gz 'initrd 7.3.4'
copy "a digit and a dot are no version" ""
fresh
mv "${ESP}/EFI/Slackware" "${ESP}/EFI/Slackware-15.0"
efi_entry 0004 1 "${EFI_GUID}" '\EFI\Slackware-15.0\elilo.efi'
copy "a version in the ELILO directory" ""

# A file that is not there is said so, not that it is not a file of the partition.
NOT_THERE="is not there yet: slack-update only replaces files that are there"
fresh
rm "${ESP:?}/EFI/Slackware/initrd.gz"
copy "no initrd" "initrd.gz ${NOT_THERE}"
assert_equal "copy, no initrd: no file of the EFI partition" 0 \
	"$(grep -c 'not a file of the EFI partition' <<<"${EF_WHY}")"
ln -s nowhere "${ESP}/EFI/Slackware/initrd.gz"
copy "an initrd that is a link that leads nowhere" "initrd.gz is not a file of the EFI partition"
fresh
rm "${ESP:?}/EFI/Slackware/initrd.gz"
ln -s "${R}/boot/initrd-7.3.4.img" "${ESP}/EFI/Slackware/initrd.gz"
copy "an initrd that is a link" "initrd.gz is not a file of the EFI partition"
fresh
rm "${ESP:?}/EFI/Slackware/vmlinuz"
mkdir "${ESP}/EFI/Slackware/vmlinuz"
copy "a kernel that is a directory" "vmlinuz is not a file of the EFI partition"
fresh
stat() {
	case "$*" in
	*vmlinuz) echo 1 ;;
	*) echo 2 ;;
	esac
}
copy "a kernel on another device" "vmlinuz is not a file of the EFI partition"
stat() {
	return 1
}
copy "a device that is not known" "vmlinuz is not a file of the EFI partition"
unset -f stat

# other_image TEXT - a second image.
other_image() {
	conf "image=vmlinuz
label=one
initrd=initrd.gz
image=$1"
}
OTHER="another entry of elilo.conf has one of its files with another one"
fresh
other_image 'mine
label=two
initrd=mine.gz'
copy "another image with files of its own" ""
other_image 'VMLINUZ
label=two
initrd=/efi/slackware/INITRD.GZ'
copy "another image with the same pair" ""
other_image 'vmlinuz
label=two
initrd=mine.gz'
copy "another image with the same kernel" "${OTHER}"
other_image 'vmlinuz
label=two'
copy "another image with the same kernel and no initrd" "${OTHER}"
other_image 'mine
label=two
initrd=initrd.gz'
copy "another image with the same initrd" "${OTHER}"
other_image 'initrd.gz
label=two'
copy "another image with the initrd as its kernel" "${OTHER}"
conf 'image=vmlinuz
label=one
image=mine
label=two'
copy "images without an initrd" ""
conf 'default=two
image=vmlinuz
label=one
image=mine
label=two
image=vmlinuz
label=three
initrd=initrd.gz'
esp_file EFI/Slackware/mine 'kernel 7.3.4'
copy "two other images with one file" ""

# The keys of run-state at the beginning of a run.

# state_get KEY - the value of KEY in run-state.
state_get() {
	sed -n "s/^$1=//p" "${STATE}"
}

# begin NAME BOOTLOADER PACKAGE SUMS - begin a run, and assert the four keys.
# OWED is why the kernel check of the run is owed, from the line "owed: WHY" of the
# test command, empty when it is not owed.
begin() {
	run_root --elilo-begin
	OWED=$(sed -n 's/^owed: //p' <<<"${OUT}")
	OUT=$(grep -v '^owed: ' <<<"${OUT}")
	assert_equal "begin, $1: status" 0 "${STATUS}${OUT}${ERR}"
	assert_equal "begin, $1" "$2|$3|$4|${3:+${FILES}}" \
		"$(state_get bootloader)|$(state_get elilo_package)|$(state_get elilo_sums)|$(state_get elilo_files)"
}

# refused NAME WORDS - a run does not begin, and the keys stay.
refused() {
	run_root --elilo-begin
	assert_equal "begin, $1: status" 1 "${STATUS}"
	assert_contains "begin, $1: the message" "now: $2)" "${ERR}"
	assert_equal "begin, $1" "elilo-efi|kernel-generic|${SUMS}|${FILES}" \
		"$(state_get bootloader)|$(state_get elilo_package)|$(state_get elilo_sums)|$(state_get elilo_files)"
}

# The run-state of a run of 0.1.0.
STATE_010="format=1
state=completed
step=csb
started=1764500000
ended=1764500100
journal=/var/log/slack-update/run-x/journal
last_release_installed=current
last_release_mirror=current
result_kernel=none
modules_kernels=7.3.4
modules_packages=foo"
fresh_follow
begin "no run-state" elilo-efi kernel-generic "${SUMS}"
fresh_follow
printf '%s\n' "${STATE_010}" >"${STATE}"
begin "a run-state of 0.1.0" elilo-efi kernel-generic "${SUMS}"
assert_equal "begin: the run is in progress" "in-progress prepare current 7.3.4" \
	"$(state_get state) $(state_get step) $(state_get last_release_installed) $(state_get modules_kernels)"
begin "a second run" elilo-efi kernel-generic "${SUMS}"
new_kernel
other_booted
begin "a run after one that did not copy" elilo-efi kernel-generic "${SUMS}"
esp_file EFI/Slackware/vmlinuz 'mine'
begin "a file that the user replaced" elilo-efi "" ""
# A copy that failed between the two renames, and then a newer kernel.
fresh_follow
begin "before a half copy" elilo-efi kernel-generic "${SUMS}"
new_kernel
esp_file EFI/Slackware/initrd.gz 'initrd 7.3.6'
HALF=${SUM_K}:$(sum 'initrd 7.3.6')
begin "a half copy" elilo-efi kernel-generic "${HALF}"
pkg_remove kernel-generic-7.3.6-x86_64-1
pkg_add kernel-generic-7.3.7-x86_64-1 boot/vmlinuz-7.3.7 lib/modules/7.3.7/
rm "${R:?}/boot/initrd-7.3.6.img" "${R:?}/boot/vmlinuz-7.3.6"
mkdir "${R}/lib/modules/7.3.7"
printf 'kernel 7.3.7\n' >"${R}/boot/vmlinuz-7.3.7"
printf 'initrd 7.3.7\n' >"${R}/boot/initrd-7.3.7.img"
begin "a half copy, and a newer kernel" elilo-efi kernel-generic "${HALF}"
begin "a half copy, and the run after that" elilo-efi kernel-generic "${HALF}"
# The backup of make-kernel-backup, after a no.
fresh_follow
begin "before a backup" elilo-efi kernel-generic "${SUMS}"
backup_kept
begin "a backup, after a no" elilo-efi kernel-generic "${SUMS}"
begin "a backup, a second run" elilo-efi kernel-generic "${SUMS}"
fresh_follow
printf '%s\n' "${STATE_010}" "bootloader=elilo-efi" "elilo_package=kernel-generic" \
	"elilo_sums=${SUMS}" "elilo_files=${FILES}" >"${STATE}"
conf 'surprise'
begin "elilo.conf is not understood" elilo-efi "" ""
# A signal while the reads of the beginning run: what run-state has stays, as a
# read that was cut short would say that nothing is followed. The fake command
# signals the whole group of the root phase (setsid makes it one), as Ctrl+C does.
# sig_begin NAME COMMAND [SKIP] - the fake signals from its call number SKIP + 1 on,
# so that a call of the test command itself, before the trap, is not hit. A case
# proves something only when the fake was called after SKIP and the root phase was
# not ended by the signal (130), so both are asserted.
sig_begin() {
	local calls
	mkdir -p "${FIXTURE}/bin"
	rm -f "${FIXTURE}/calls"
	printf '#!/bin/bash\necho x >>"%s/calls"\n[ "$(wc -l <"%s/calls")" -le %s ] || kill -INT 0\nexec %s "$@"\n' \
		"${FIXTURE}" "${FIXTURE}" "${3:-0}" "$(command -v "$2")" >"${FIXTURE}/bin/$2"
	chmod 755 "${FIXTURE}/bin/$2"
	OUT=$(PATH="${FIXTURE}/bin:${PATH}" setsid -w "${SLACK_UPDATE_ROOT_PHASE_BUILT}" --elilo-begin 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
	calls=0
	[ ! -e "${FIXTURE}/calls" ] || calls=$(wc -l <"${FIXTURE}/calls")
	rm -f "${FIXTURE}/bin/$2"
	assert_equal "a signal at $1: the signal was sent" yes "$([ "${calls}" -gt "${3:-0}" ] && echo yes)"
	assert_equal "a signal at $1: after the trap" yes "$([ "${STATUS}" -ne 130 ] && echo yes)"
	assert_equal "a signal at $1: the keys" "kernel-generic|${SUMS}|${FILES}" \
		"$(state_get elilo_package)|$(state_get elilo_sums)|$(state_get elilo_files)"
	assert_equal "a signal at $1: the run goes on" "in-progress prepare" "$(state_get state) $(state_get step)"
	assert_equal "a signal at $1: no false word about the boot loader" 0 "$(grep -c 'changed while the run began' <<<"${ERR}")"
}
for command in sha256sum grep cmp head tr; do
	fresh_follow
	begin "before a signal at ${command}" elilo-efi kernel-generic "${SUMS}"
	sig_begin "${command}" "${command}"
done
# A signal while the boot loader is found again, at the start of root_elilo_begin:
# the first calls of od and readlink come before the trap (the gate, and the test
# command that reads the boot loader), so they are passed over. stat is run by its
# full path, which the fake cannot take.
for case in "od 3" "readlink 2" "readlink 3"; do
	command=${case% *} skip=${case#* }
	fresh_follow
	begin "before a signal at ${command} ${skip}" elilo-efi kernel-generic "${SUMS}"
	sig_begin "${command}, call $((skip + 1))" "${command}" "${skip}"
done
# A signal while elilo_outdated compares: a cut cmp of the initrd of the backup would
# say that what ELILO boots is old. What was read after a signal is not trusted, so
# the check is not owed for it (the next run decides again). Without the signal it
# is not owed either.
fresh_follow
begin "before a backup and a signal" elilo-efi kernel-generic "${SUMS}"
backup_kept
begin "a backup, before a signal" elilo-efi kernel-generic "${SUMS}"
assert_equal "a backup, before a signal: not owed" "" "${OWED}"
sig_begin "cmp, call 5, with a backup" cmp 4
assert_equal "a signal at cmp, call 5, with a backup: not owed" 0 "$(grep -c '^owed: ' <<<"${OUT}")"
fresh_follow
printf '%s\n' "${STATE_010}" "bootloader=elilo-efi" "elilo_package=kernel-generic" \
	"elilo_sums=${SUMS}" "elilo_files=${FILES}" >"${STATE}"
efi_var BootNext 0300
refused "unknown" "none that is known"
printf '%s\n' "${STATE_010}" "bootloader=elilo-efi" "elilo_package=kernel-generic" \
	"elilo_sums=${SUMS}" "elilo_files=${FILES}" >"${STATE}"
: >"${R}/etc/lilo.conf"
refused "several" "more than one"
# GRUB, after ELILO was removed.
fresh_follow
printf '%s\n' "${STATE_010}" "bootloader=elilo-efi" "elilo_package=kernel-generic" \
	"elilo_sums=${SUMS}" "elilo_files=${FILES}" >"${STATE}"
rm -r "${ESP:?}/EFI/Slackware"
begin "GRUB" grub-efi "" ""
# A whole run, until slackpkg is started.
cycle_fixture_new
STATE="${R}/var/lib/slack-update/run-state"
run_root run </dev/null
assert_equal "a run on GRUB" "grub-efi|||" \
	"$(state_get bootloader)|$(state_get elilo_package)|$(state_get elilo_sums)|$(state_get elilo_files)"
# The values of a run that stops before they are known are those of the run
# before.
fresh_follow
printf '%s\n' "${STATE_010}" "bootloader=elilo-efi" "elilo_package=kernel-generic" \
	"elilo_sums=${SUMS}" "elilo_files=${FILES}" >"${STATE}"
rm -r "${ESP:?}/EFI/Slackware"
chmod 777 "${R}/var/log/slack-update"
run_root run </dev/null
chmod 755 "${R}/var/log/slack-update"
assert_equal "a run that stops at its journal" "failed|elilo-efi|kernel-generic|${SUMS}|${FILES}" \
	"$(state_get state)|$(state_get bootloader)|$(state_get elilo_package)|$(state_get elilo_sums)|$(state_get elilo_files)"

# What run-state holds is data.

# read_back NAME PACKAGE SUMS EXPECTED
read_back() {
	printf '%s\n' "${STATE_010}" "elilo_package=$2" "elilo_sums=$3" >"${STATE}"
	cycle_state_read
	assert_equal "read back, $1" "completed|$4" "${RS_STATE}|${RS_ELILO_PACKAGE}|${RS_ELILO_SUMS}"
}
fresh_follow
read_back "both" kernel-generic "${SUMS}" "kernel-generic|${SUMS}"
read_back "no initrd" kernel-generic_x+1.2 "${SUM_K}:-" "kernel-generic_x+1.2|${SUM_K}:-"
read_back "upper case" kernel-generic "${SUM_K^^}:-" "kernel-generic|"
read_back "no kernel" kernel-generic "-:${SUM_I}" "kernel-generic|"
read_back "one sum" kernel-generic "${SUM_K}" "kernel-generic|"
read_back "more than two" kernel-generic "${SUMS}:-" "kernel-generic|"
read_back "a short one" kernel-generic "${SUM_K%?}:-" "kernel-generic|"
read_back "a blank after it" kernel-generic "${SUM_K}:- " "kernel-generic|"
read_back "a path" ../kernel-generic "${SUMS}" "|${SUMS}"
read_back "a dash first" -kernel "${SUMS}" "|${SUMS}"
read_back "a blank" "kernel generic" "${SUMS}" "|${SUMS}"
read_back "a command" '$(touch x)' '$(touch x)' "|"
read_back "empty" "" "" "|"
# Not a letter of a package name, whatever the order of the locale.
read_back "an accent" kernél "${SUMS}" "|${SUMS}"

# files_back NAME FILES EXPECTED
files_back() {
	printf '%s\n' "${STATE_010}" "elilo_files=$2" >"${STATE}"
	cycle_state_read
	assert_equal "files read back, $1" "completed|$3" "${RS_STATE}|${RS_ELILO_FILES}"
}
files_back "both" "${FILES}" "${FILES}"
files_back "no initrd" "/my kernel:-" "/my kernel:-"
files_back "no kernel" "-:/initrd" ""
files_back "one file" "/vmlinuz" ""
files_back "three" "/vmlinuz:/initrd:/more" ""
files_back "not from the root" "vmlinuz:initrd" ""
files_back "an empty name" "/:/" ""
files_back "an empty part" "//vmlinuz:-" ""
files_back "a slash at the end" "/vmlinuz/:-" ""
files_back "a part .." "/../vmlinuz:-" ""
files_back "a backslash" '/a\vmlinuz:-' ""
files_back "a tab" "/a${TAB}b:-" ""
files_back "not ASCII" "/kernél:-" ""

# boot_back NAME VALUE EXPECTED
boot_back() {
	printf '%s\n' "${STATE_010}" "bootloader=$2" >"${STATE}"
	cycle_state_read
	assert_equal "boot loader read back, $1" "completed|$3" "${RS_STATE}|${RS_BOOTLOADER}"
}
boot_back "GRUB" grub-efi grub-efi
boot_back "ELILO" elilo-efi elilo-efi
boot_back "unknown" unknown ""
boot_back "more" "elilo-efi " ""

# The hidden command.
fresh
run_root --elilo-image
assert_equal "command: status" 0 "${STATUS}"
assert_equal "command: no error" "" "${ERR}"
assert_equal "command: output" "EL_STATE=elilo-efi
EC_FILE=${CONF}
EC_IMAGE=${ESP}/EFI/Slackware/vmlinuz
EC_INITRD=${ESP}/EFI/Slackware/initrd.gz
EC_ROOT=/dev/sda2
EI_STATE=complete
EI_VERSION=7.3.4
EI_RECORDS=${GENERIC}
root_ours=yes
booted=yes
sums=$(sum 'kernel 7.3.4'):$(sum 'initrd 7.3.4')
kernel=${GENERIC}${TAB}7.3.4${TAB}${R}/boot/vmlinuz-7.3.4" "${OUT}"
esp_file EFI/Slackware/vmlinuz 'kernel of mine'
rm "${ESP:?}/EFI/Slackware/initrd.gz" "${R:?}/proc/cmdline"
run_root --elilo-image
assert_contains "command: another kernel" "EI_STATE=other
EI_VERSION=
EI_RECORDS=
root_ours=yes
booted=no
sums=
" "${OUT}"
conf 'image=vmlinuz
label=one
surprise'
run_root --elilo-image
assert_equal "command: not understood" "EL_STATE=elilo-efi
EC_FILE=${CONF}
EC_LINE=3
EC_WHY=unknown option 'surprise'" "${OUT}"
fresh
rm "${CONF:?}"
run_root --elilo-image
assert_equal "command: no ELILO" "EL_STATE=absent" "${OUT}"
# Root would come to the check of the test mode itself, on this machine.
if [ "${EUID}" -ne 0 ]; then
	OUT=$(env -u SLACK_UPDATE_TEST_MODE "${SLACK_UPDATE_ROOT_PHASE_BUILT}" --elilo-image 2>&1)
	assert_equal "command: needs root outside of test mode" 3 "$?"
	assert_contains "command: the text of that" "needs root" "${OUT}"
else
	printf '# skipped: root is not refused for not being root\n'
fi

finish
