# Fixture helpers for the tests of ELILO. Sourced after lib.sh and
# cycle-fixture.sh; check-root.sh, which has a root of its own, after lib.sh.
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

# The GUIDs of the test machine: its EFI partition (sda1) and its root
# partition (sda2).
EFI_GUID=596dedcb-f329-453b-840d-52aaae3466a2
EFI_GUID_ROOT=d9bfcdc1-dfa5-4e8b-904c-098a69c0428c
EFI_VENDOR=8be4df61-93ca-11d2-aa0d-00e098032b8c
# The file system of the root partition.
FS_UUID_ROOT=6f3c0f6e-27d5-4b7c-9d2b-5e0a7c1d9b84
EFIVARS=""

# elilo_fixture_new - a cycle_fixture_new whose machine boots ELILO as the
# measured one after eliloconfig (facts 199 and 200): GRUB is left on the disk
# and its entry is the next one. The files of the EFI partition are copies of
# those of /boot.
elilo_fixture_new() {
	cycle_fixture_new
	printf 'kernel 7.3.4\n' >"${R}/boot/vmlinuz-7.3.4"
	printf 'initrd 7.3.4\n' >"${R}/boot/initrd-7.3.4.img"
	elilo_fixture_machine
	esp_file EFI/Slackware/vmlinuz 'kernel 7.3.4'
	esp_file EFI/Slackware/initrd.gz 'initrd 7.3.4'
}

# elilo_fixture_machine - make the fake root R boot ELILO: the EFI variables, the
# mount table, the devices, the command line of the kernel, elilo.efi and
# elilo.conf. The kernel and the initrd are those of the caller. Like every
# function below that writes, it stops when R is empty: this file is also used as
# root (check-root.sh), where an empty R would be the real system.
elilo_fixture_machine() {
	EFIVARS="${R:?}/sys/firmware/efi/efivars"
	mkdir -p "${EFIVARS}" "${R}/proc/self" "${R}/dev/disk/by-partuuid" \
		"${R}/dev/disk/by-uuid" "${R}/dev/disk/by-label"
	: >"${R}/dev/sda1"
	: >"${R}/dev/sda2"
	ln -s ../../sda1 "${R}/dev/disk/by-partuuid/${EFI_GUID}"
	ln -s ../../sda2 "${R}/dev/disk/by-partuuid/${EFI_GUID_ROOT}"
	ln -s ../../sda1 "${R}/dev/disk/by-uuid/4A2C-9F0E"
	ln -s ../../sda2 "${R}/dev/disk/by-uuid/${FS_UUID_ROOT}"
	ln -s ../../sda2 "${R}/dev/disk/by-label/slackware"
	printf '%s\n' 'BOOT_IMAGE=dev000:\EFI\Slackware\vmlinuz  root=/dev/sda2 vga=normal ro ro' \
		>"${R}/proc/cmdline"
	esp_mount rw,relatime
	esp_file EFI/Slackware/elilo.efi 'elilo'
	elilo_conf_stock
	efi_entry 0000 1 "" ""
	efi_entry 0003 1 "${EFI_GUID}" '\EFI\GRUB\grubx64.efi'
	efi_entry 0004 1 "${EFI_GUID}" '\EFI\Slackware\elilo.efi'
	efi_var BootCurrent 0400
	efi_order 0004 0003 0000
}

# elilo_conf_stock - the elilo.conf that eliloconfig writes (fact 199).
elilo_conf_stock() {
	esp_file EFI/Slackware/elilo.conf 'chooser=simple
delay=1
timeout=1
#
image=vmlinuz
        label=vmlinuz
        initrd=initrd.gz
        read-only
        append="root=/dev/sda2 vga=normal ro"'
}

# esp_file PATH CONTENT - write a file of the EFI partition, with a newline
# after CONTENT.
esp_file() {
	mkdir -p "$(dirname "${R:?}/boot/efi/$1")"
	printf '%s\n' "$2" >"${R:?}/boot/efi/$1"
}

# esp_mount OPTIONS [TYPE [SOURCE [SUPER]]] - the mount table, with the EFI
# partition mounted with OPTIONS (vfat and /dev/sda1 unless they are given, and
# the options SUPER of its file system).
esp_mount() {
	{
		printf '30 2 8:2 / / rw,relatime - ext4 /dev/sda2 rw\n'
		printf '49 30 8:1 / /boot/efi %s - %s %s %s\n' \
			"$1" "${2:-vfat}" "${3:-/dev/sda1}" "${4:-rw,fmask=0022}"
	} >"${R:?}/proc/self/mountinfo"
}

# efi_var NAME HEX - write an EFI variable: its four bytes of attributes, then
# the bytes HEX, which can have blanks.
efi_var() {
	local hex=07000000${2//[[:space:]]/} bytes="" i
	for ((i = 0; i < ${#hex}; i += 2)); do
		bytes+="\\x${hex:i:2}"
	done
	printf '%b' "${bytes}" >"${EFIVARS:?}/$1-${EFI_VENDOR}"
}

# efi_le VALUE BYTES - VALUE in hexadecimal, little-endian, in BYTES bytes.
efi_le() {
	local value=$1 count=$2
	while [ "${count}" -gt 0 ]; do
		printf '%02x' $((value & 255))
		value=$((value >> 8))
		count=$((count - 1))
	done
}

# efi_text TEXT - TEXT (ASCII) in UTF-16 with its end, in hexadecimal.
efi_text() {
	printf '%s' "$1" | LC_ALL=C od -An -v -tx1 | tr -d ' \n' | sed 's/../&00/g'
	printf '0000'
}

# efi_partition GUID [TYPE] - the node of a partition; TYPE 02 is GPT.
efi_partition() {
	local g=${1//-/}
	printf '04012a0001000000%s%s%s%s%s%s%s%s%s%s%s02%s' \
		0008000000000000 0000200000000000 \
		"${g:6:2}" "${g:4:2}" "${g:2:2}" "${g:0:2}" \
		"${g:10:2}" "${g:8:2}" "${g:14:2}" "${g:12:2}" "${g:16}" "${2:-02}"
}

# efi_file FILE - the node of a file.
efi_file() {
	local text
	text=$(efi_text "$1")
	printf '0404%s%s' "$(efi_le $((${#text} / 2 + 4)) 2)" "${text}"
}

# efi_option ACTIVE NODES [DATA] - the bytes of an entry whose device path has
# NODES (the end is added), with the optional data DATA, all in hexadecimal.
efi_option() {
	local nodes=${2}7fff0400
	printf '%s%s%s%s%s' "$(efi_le "$1" 4)" "$(efi_le $((${#nodes} / 2)) 2)" \
		"$(efi_text 'An entry')" "${nodes}" "${3:-}"
}

# efi_entry NUMBER ACTIVE GUID FILE [DATA] - write the entry Boot<NUMBER>. An
# empty GUID leaves the partition out and an empty FILE the file, as in the
# entry of a drive. DATA is the optional data, in hexadecimal.
efi_entry() {
	local nodes=""
	[ -z "$3" ] || nodes=$(efi_partition "$3")
	[ -z "$4" ] || nodes+=$(efi_file "$4")
	[ -n "${nodes}" ] || nodes=02010c00d041030a00000000010106000101
	efi_var "Boot$1" "$(efi_option "$2" "${nodes}" "${5:-}")"
}

# efi_order NUMBER... - write BootOrder.
efi_order() {
	local hex="" number
	for number in "$@"; do
		hex+=$(efi_le "$((16#${number}))" 2)
	done
	efi_var BootOrder "${hex}"
}
