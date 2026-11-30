#!/bin/bash
#
# Tests of what the default image of ELILO is (src/elilo-common.sh), and of the
# hidden test command --elilo-image of the root phase.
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
