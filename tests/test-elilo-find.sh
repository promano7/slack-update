#!/bin/bash
#
# Tests of which boot loader is used when there is an ELILO configuration on the
# EFI partition (src/elilo-common.sh).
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

ELILO='\EFI\Slackware\elilo.efi'
GRUB='\EFI\GRUB\grubx64.efi'

# fresh - a new fixture, with the cycle configuration read from it.
fresh() {
	elilo_fixture_new
	cycle_config
}

# loader NAME EXPECTED - one assertion on cycle_bootloader.
loader() {
	assert_equal "$1" "$2" "$(cycle_bootloader)"
}

# entry_first NUMBER - put the entry NUMBER before that of ELILO.
entry_first() {
	efi_order "$1" 0004 0003
}

# esp_rename FROM TO - rename a file of the EFI partition.
esp_rename() {
	mkdir -p "$(dirname "${R}/boot/efi/$2")"
	mv "${R}/boot/efi/$1" "${R}/boot/efi/$2"
}

# The bytes of the test machine (facts 196 and 199), as od printed them: the
# first four of each are the attributes of the variable.
REAL0000='07 00 00 00 09 01 00 00 2c 00 55 00 69 00 41 00
 70 00 70 00 00 00 04 07 14 00 c9 bd b8 7c eb f8
 34 4f aa ea 3e e4 af 65 16 a1 04 06 14 00 21 aa
 2c 46 14 76 03 45 83 6e 8a b6 f4 66 23 31 7f ff
 04 00'
REAL0001='07 00 00 00 01 00 00 00 1e 00 55 00 45 00 46 00
 49 00 20 00 56 00 42 00 4f 00 58 00 20 00 43 00
 44 00 2d 00 52 00 4f 00 4d 00 20 00 56 00 42 00
 30 00 2d 00 30 00 31 00 66 00 30 00 30 00 33 00
 66 00 36 00 20 00 00 00 02 01 0c 00 d0 41 03 0a
 00 00 00 00 01 01 06 00 01 01 03 01 08 00 00 00
 00 00 7f ff 04 00 4e ac 08 81 11 9f 59 4d 85 0e
 e2 1a 52 2c 59 b2'
REAL0002='07 00 00 00 01 00 00 00 20 00 55 00 45 00 46 00
 49 00 20 00 56 00 42 00 4f 00 58 00 20 00 48 00
 41 00 52 00 44 00 44 00 49 00 53 00 4b 00 20 00
 56 00 42 00 35 00 65 00 62 00 65 00 37 00 32 00
 63 00 33 00 2d 00 62 00 64 00 32 00 32 00 64 00
 37 00 66 00 64 00 20 00 00 00 02 01 0c 00 d0 41
 03 0a 00 00 00 00 01 01 06 00 00 0d 03 12 0a 00
 00 00 ff ff 00 00 7f ff 04 00 4e ac 08 81 11 9f
 59 4d 85 0e e2 1a 52 2c 59 b2'
REAL0003='07 00 00 00 01 00 00 00 5e 00 47 00 52 00 55 00
 42 00 00 00 04 01 2a 00 01 00 00 00 00 08 00 00
 00 00 00 00 00 00 20 00 00 00 00 00 cb ed 6d 59
 29 f3 3b 45 84 0d 52 aa ae 34 66 a2 02 02 04 04
 30 00 5c 00 45 00 46 00 49 00 5c 00 47 00 52 00
 55 00 42 00 5c 00 67 00 72 00 75 00 62 00 78 00
 36 00 34 00 2e 00 65 00 66 00 69 00 00 00 7f ff
 04 00'
REAL0004='07 00 00 00 01 00 00 00 64 00 53 00 6c 00 61 00
 63 00 6b 00 77 00 61 00 72 00 65 00 00 00 04 01
 2a 00 01 00 00 00 00 08 00 00 00 00 00 00 00 00
 20 00 00 00 00 00 cb ed 6d 59 29 f3 3b 45 84 0d
 52 aa ae 34 66 a2 02 02 04 04 36 00 5c 00 45 00
 46 00 49 00 5c 00 53 00 6c 00 61 00 63 00 6b 00
 77 00 61 00 72 00 65 00 5c 00 65 00 6c 00 69 00
 6c 00 6f 00 2e 00 65 00 66 00 69 00 00 00 7f ff
 04 00'

# vars_remove - remove every variable.
vars_remove() {
	rm -f "${EFIVARS:?}"/*
}

# real_vars - the variables of the test machine, without BootOrder.
real_vars() {
	vars_remove
	efi_var BootCurrent '04 00'
	efi_var Boot0000 "${REAL0000:12}"
	efi_var Boot0001 "${REAL0001:12}"
	efi_var Boot0002 "${REAL0002:12}"
	efi_var Boot0004 "${REAL0004:12}"
}

# grub_remove - remove the files of GRUB on the EFI partition.
grub_remove() {
	rm "${R:?}/boot/efi/EFI/GRUB/grubx64.efi"
	rmdir "${R:?}/boot/efi/EFI/GRUB"
}

# entry_parse NAME EXPECTED HEX - one assertion on elilo_entry_parse: its
# status and its outputs, a comma between them.
entry_parse() {
	elilo_entry_parse "$3"
	assert_equal "$1" "$2" "$?,${EE_ACTIVE},${EE_GUID},${EE_FILE},${EE_DATA}"
}

# The bytes of the entries.
entry_parse "Boot0000: a firmware application" "0,1,,,0" "${REAL0000:12}"
entry_parse "Boot0001: a CD, with optional data" "0,1,,,1" "${REAL0001:12}"
entry_parse "Boot0002: a disk, with optional data" "0,1,,,1" "${REAL0002:12}"
entry_parse "Boot0003: GRUB" "0,1,${EFI_GUID},/EFI/GRUB/grubx64.efi,0" "${REAL0003:12}"
entry_parse "Boot0004: ELILO" "0,1,${EFI_GUID},/EFI/Slackware/elilo.efi,0" "${REAL0004:12}"
gpt=$(efi_partition "${EFI_GUID}")
file=$(efi_file "${ELILO}")
option=$(efi_option 1 "${gpt}${file}")
entry_parse "upper-case digits" "0,1,${EFI_GUID},/EFI/Slackware/elilo.efi,0" "${option^^}"
entry_parse "an inactive entry" "0,0,${EFI_GUID},/EFI/Slackware/elilo.efi,0" \
	"$(efi_option 8 "${gpt}${file}")"
entry_parse "optional data of one byte" "0,1,${EFI_GUID},/EFI/Slackware/elilo.efi,1" "${option}00"
entry_parse "a partition of an MBR has no GUID" "0,1,,/EFI/Slackware/elilo.efi,0" \
	"$(efi_option 1 "$(efi_partition "${EFI_GUID}" 01)${file}")"
entry_parse "two file nodes are no file" "0,1,${EFI_GUID},,0" \
	"$(efi_option 1 "${gpt}$(efi_file '\EFI\Slackware')$(efi_file '\elilo.efi')")"
entry_parse "a character above 7e is no file" "0,1,${EFI_GUID},,0" \
	"$(efi_option 1 "${gpt}040410005c006500f1006f006e000000")"
entry_parse "a character of two bytes is no file" "0,1,${EFI_GUID},,0" \
	"$(efi_option 1 "${gpt}040410005c00650065016f006e000000")"
entry_parse "glob characters, a percent sign and a newline are data" \
	"0,1,,/*[a]?%s\$(id)"$'\n'"x\`,0" "$(efi_option 1 "$(efi_file '\*[a]?%s$(id)'$'\n''x`')")"
# Every shorter piece of the entry, up to the end of its path, is cut short.
whole=0
for ((i = 0; i < ${#option}; i++)); do
	if elilo_entry_parse "${option:0:i}" || [ -n "${EE_GUID}${EE_FILE}" ]; then
		whole=$((whole + 1))
	fi
done
assert_equal "no piece of an entry is taken for an entry" 0 "${whole}"
entry_parse "bytes that are not hexadecimal" "1,0,,,0" "${option}zz"
entry_parse "a node of no length" "1,0,,,0" "$(efi_option 1 "04010000${file}")"
entry_parse "a node longer than the path" "1,0,,,0" "$(efi_option 1 "0404ff0041000000")"
entry_parse "a partition node that is too short" "1,0,,,0" "$(efi_option 1 "04010800aabbccdd${file}")"
entry_parse "a file name without its end" "1,0,,,0" "$(efi_option 1 "${gpt}040406004100")"
entry_parse "a path without its end" "1,0,,,0" "010000002a0041000000${gpt}"

# The machine of the fixture.
fresh
loader "ELILO booted, GRUB left on the disk" elilo-efi
elilo_find
assert_equal "state of the booted ELILO" elilo-efi "${EL_STATE}"
assert_equal "directory of the booted ELILO" "${R}/boot/efi/EFI/Slackware" "${EL_DIR}"
grub_remove
rm "${R:?}/boot/grub/grub.cfg"
loader "ELILO booted, no GRUB" elilo-efi
fresh
esp_rename EFI/Slackware/elilo.conf EFI/Slackware/elilo-x86_64.conf
loader "elilo-x86_64.conf alone" elilo-efi
rm "${R:?}/boot/efi/EFI/Slackware/elilo-x86_64.conf"
elilo_find
assert_equal "a second call starts again: state" absent "${EL_STATE}"
assert_equal "a second call starts again: directory" "" "${EL_DIR}"
loader "no ELILO configuration: GRUB" grub-efi
vars_remove
elilo_find
assert_equal "no configuration and no variables" absent "${EL_STATE}"

# The real bytes.
fresh
real_vars
efi_var Boot0003 "${REAL0003:12}"
efi_var BootOrder '04 00 03 00 00 00 01 00 02 00'
loader "the bytes after the first boot of ELILO" elilo-efi
fresh
real_vars
grub_remove
efi_var BootOrder '04 00 00 00 01 00 02 00'
loader "the bytes without GRUB" elilo-efi

# Upper and lower case.
fresh
esp_rename EFI/Slackware/elilo.efi EFI/Slackware/ELILO.EFI
esp_rename EFI/Slackware/elilo.conf EFI/Slackware/ELILO.CONF
efi_entry 0004 1 "${EFI_GUID}" '\efi\slackware\elilo.efi'
loader "upper case on the disk, lower case in the entry" elilo-efi
elilo_find
assert_equal "the directory as it is on the disk" "${R}/boot/efi/EFI/Slackware" "${EL_DIR}"
if grep -qix 'tr_TR.utf-\?8' <<<"$(locale -a 2>/dev/null)"; then
	# shellcheck disable=SC2030 # the locale is set in the subshell only, on purpose
	assert_equal "the same with the letters of Turkish" elilo-efi \
		"$(export LC_ALL=tr_TR.UTF-8 && cycle_bootloader)"
else
	printf '# skipped: no Turkish locale for the case of the letters\n'
fi
# shellcheck disable=SC2031 # the locale is set in the subshell only, on purpose
assert_equal "a locale that is not installed gives no warning" elilo-efi \
	"$({ export LC_ALL=xx_XX.UTF-8; } 2>/dev/null && cycle_bootloader 2>&1)"
fresh
mv "${R}/boot/efi/EFI" "${R}/boot/efi/efi"
loader "the directory EFI in lower case" elilo-efi

# The paths of the EFI partition.
fresh
esp_file 'EFI/Two words/[a]*' x
assert_equal "a path with other letters" "${R}/boot/efi/EFI/Slackware/vmlinuz" \
	"$(elilo_esp_path /efi/SLACKWARE/VMLINUZ)"
assert_equal "a path without its first slash" "${R}/boot/efi/EFI/Slackware/vmlinuz" \
	"$(elilo_esp_path EFI//Slackware/vmlinuz)"
assert_equal "glob characters and a blank in a path" "${R}/boot/efi/EFI/Two words/[a]*" \
	"$(elilo_esp_path '/EFI/two WORDS/[A]*')"
for name in '/EFI/*/vmlinuz' /EFI/Slackware/nothere /EFI/../EFI/Slackware/vmlinuz \
	/EFI/./Slackware/vmlinuz /EFI/Slackware/vmlinuz/x '' /; do
	path=$(elilo_esp_path "${name}")
	assert_equal "no path for '${name}'" 1, "$?,${path}"
done
esp_file EFI/slackware/vmlinuz x
assert_equal "the exact name first" "${R}/boot/efi/EFI/slackware/vmlinuz" \
	"$(elilo_esp_path EFI/slackware/vmlinuz)"

# Entries before that of ELILO.
fresh
efi_entry 0001 1 "" ""
efi_entry 0002 1 "${EFI_GUID}" '\EFI\Microsoft\Boot\bootmgfw.efi' 57494e
efi_order 0001 0002 0004
loader "a CD and a Windows before it" elilo-efi
fresh
efi_entry 0003 0 "${EFI_GUID}" "${GRUB}"
entry_first 0003
loader "an inactive GRUB before it" elilo-efi
fresh
entry_first 0003
loader "an active GRUB before it" several
fresh
efi_entry 0005 1 "${EFI_GUID}" '\EFI\Other\ELILO-x86_64.EFI'
entry_first 0005
loader "another ELILO before it" several
fresh
efi_entry 0005 1 "${EFI_GUID_ROOT}" "${ELILO}"
entry_first 0005
loader "an ELILO of another partition before it" several
fresh
efi_entry 0005 1 "${EFI_GUID}" "${GRUB}" 6100
entry_first 0005
loader "a GRUB with optional data before it" several
fresh
efi_entry 0005 1 "${EFI_GUID}" '\efi\SLACKWARE\elilo.EFI'
entry_first 0005
loader "another entry of the same file before it" elilo-efi
fresh
efi_entry 0005 1 "${EFI_GUID}" '\EFI\a*%s'$'\n''\[x].efi'
entry_first 0005
loader "an entry of odd characters before it" elilo-efi
fresh
efi_order 0005 0004
loader "a number before it with no entry" elilo-efi
efi_order 0005 0003 0004
loader "the same, and a GRUB" several
fresh
: >"${EFIVARS}/Boot0005-${EFI_VENDOR}"
efi_order 0005 0004
loader "an empty entry before it" unknown
efi_entry 0005 1 "" ""
if [ "${EUID}" -ne 0 ]; then
	chmod 000 "${EFIVARS}/Boot0005-${EFI_VENDOR}"
	loader "an entry before it that the user cannot read" unknown
else
	printf '# skipped: root can read every entry\n'
fi
# A file that the parser does not represent: GRUB in a directory whose name has
# a character above 7e, and in two file nodes.
odd_file=$(efi_text '\EFI\n\grubx64.efi')
odd_file=0404$(efi_le $((${#odd_file} / 2 + 4)) 2)${odd_file/6e00/d100}
two_files=$(efi_file '\EFI\GRUB')$(efi_file grubx64.efi)
for nodes in "a character above 7e:${odd_file}" "two file nodes:${two_files}"; do
	fresh
	efi_order 0005 0004
	efi_var Boot0005 "$(efi_option 1 "${gpt}${nodes#*:}")"
	loader "an active entry with ${nodes%%:*} before it" unknown
	efi_var Boot0005 "$(efi_option 0 "${gpt}${nodes#*:}")"
	loader "an inactive entry with ${nodes%%:*} before it" elilo-efi
	efi_var Boot0005 "$(efi_option 1 "${gpt}${nodes#*:}")"
	efi_order 0005 0003 0004
	loader "an active entry with ${nodes%%:*}, and a GRUB" several
done
fresh
efi_var Boot0005 "${option:0:60}"
efi_order 0005 0004
loader "an entry before it that is cut short" unknown
efi_order 0005 0003 0004
loader "an entry that is cut short, and a GRUB" several
efi_order 0004 0005
loader "an entry after it that is cut short" elilo-efi

# BootCurrent is something else.
fresh
efi_var BootCurrent 0300
loader "GRUB was booted" several
efi_order 0003 0004
loader "GRUB was booted, and is the first" several
fresh
efi_entry 0005 1 "${EFI_GUID_ROOT}" '\EFI\BOOT\BOOTX64.EFI'
efi_var BootCurrent 0500
efi_order 0004 0003 0005
loader "a rescue system was booted once" unknown
efi_order 0005 0004 0003
loader "another system is the first one" unknown

# /etc/lilo.conf.
fresh
: >"${R}/etc/lilo.conf"
loader "lilo.conf next to ELILO" several
grub_remove
loader "lilo.conf next to ELILO, no GRUB" several

# No variables.
fresh
vars_remove
loader "no variables, and the files of GRUB" several
rmdir "${EFIVARS:?}"
loader "no directory of variables, and the files of GRUB" several
rm "${R:?}/boot/grub/grub.cfg"
loader "no variables, and no grub.cfg" unknown

# Passing.
fresh
efi_var BootNext 0300
loader "BootNext is another entry" unknown
efi_var BootNext 0400
loader "BootNext is the same entry" elilo-efi
efi_var BootNext 04
loader "BootNext of one byte" unknown
efi_var BootCurrent 0300
efi_var BootNext 0400
loader "GRUB was booted, and BootNext is ELILO" unknown
fresh
efi_order 0003 0000
loader "BootCurrent is not in BootOrder" unknown
efi_var BootCurrent 0300
efi_order 0004 0000
loader "GRUB was booted, and is not in BootOrder" unknown
fresh
entry_first 0003
efi_var BootNext 0300
loader "BootNext before an active GRUB" unknown

# The booted entry is not ours.
fresh
efi_entry 0004 1 "${EFI_GUID}" "${ELILO}" 6100
loader "optional data" unknown
fresh
esp_file EFI/Slackware/elilo-ia32.efi x
efi_entry 0004 1 "${EFI_GUID}" '\EFI\Slackware\elilo-ia32.efi'
loader "elilo-ia32.efi" unknown
fresh
esp_file EFI/BOOT/elilo.efi x
esp_file EFI/BOOT/elilo.conf x
efi_entry 0004 1 "${EFI_GUID}" '\EFI\BOOT\elilo.efi'
loader "EFI/BOOT/elilo.efi" unknown
fresh
esp_file EFI/elilo.efi x
esp_file EFI/elilo.conf x
efi_entry 0004 1 "${EFI_GUID}" '\EFI\elilo.efi'
loader "EFI/elilo.efi" unknown
fresh
esp_file EFI/Slackware/sub/elilo.efi x
esp_file EFI/Slackware/sub/elilo.conf x
efi_entry 0004 1 "${EFI_GUID}" '\EFI\Slackware\sub\elilo.efi'
loader "a directory two levels below EFI" unknown
fresh
rm "${R:?}/boot/efi/EFI/Slackware/elilo.efi"
loader "the file is missing" unknown
fresh
esp_file EFI/Other/elilo.efi x
efi_entry 0004 1 "${EFI_GUID}" '\EFI\Other\elilo.efi'
loader "its directory has no configuration" unknown
fresh
efi_entry 0004 1 "${EFI_GUID_ROOT}" "${ELILO}"
loader "the partition of another GUID" unknown
fresh
rm "${R:?}/dev/disk/by-partuuid/${EFI_GUID}"
loader "no link of the GUID" unknown
fresh
efi_entry 0004 1 "" "${ELILO}"
loader "no partition in the entry" unknown
fresh
efi_var Boot0004 "$(efi_option 1 "02010c00d041030a00000000${gpt}${file}")"
loader "more than a partition and a file in the entry" unknown
fresh
efi_var Boot0004 "$(efi_option 1 "${gpt}${file}$(efi_file '\x')")"
loader "two file nodes in the entry" unknown

# The EFI partition.
fresh
printf '30 2 8:2 / / rw,relatime - ext4 /dev/sda2 rw\n' >"${R}/proc/self/mountinfo"
loader "/boot/efi is not mounted" unknown
rm "${R:?}/proc/self/mountinfo"
loader "no mount table" unknown
esp_mount rw ext4
loader "/boot/efi is ext4" unknown
esp_mount rw vfat /dev/sda2
loader "another partition is mounted" unknown
esp_mount rw vfat none
loader "the source is no path" unknown
esp_mount 'rw shared:3 master:1'
loader "optional fields in the mount table" elilo-efi
esp_mount ro
loader "a read-only EFI partition" elilo-efi
mount_lines() {
	printf '%s\n' "$@" >"${R}/proc/self/mountinfo"
}
mount_lines '49 30 8:1 / /boot/efi rw - vfat /dev/sda1 rw' '50 49 8:3 / /boot/efi rw - ext4 /dev/sda3 rw'
loader "something else mounted over it" unknown
mount_lines '49 30 8:3 / /boot/efi rw - ext4 /dev/sda3 rw' '50 49 8:1 / /boot/efi rw - vfat /dev/sda1 rw'
loader "mounted over something else" elilo-efi
mount_lines '49 30 8:1 /sub /boot/efi rw - vfat /dev/sda1 rw'
loader "a directory of the partition is mounted" unknown
mv "${R}/dev/sda1" "${R}/dev/a b"
ln -sfn '../../a b' "${R}/dev/disk/by-partuuid/${EFI_GUID}"
mount_lines '49 30 8:1 / /boot\057efi rw - vfat /dev/a\040b rw'
loader "octal escapes in the mount table" elilo-efi

efi_mount='49 30 8:1 / /boot/efi rw - vfat /dev/sda1 rw'
fresh
for over in /boot /; do
	mount_lines "${efi_mount}" "50 30 8:3 / ${over} rw - ext4 /dev/sda3 rw"
	loader "a filesystem mounted later over ${over}" unknown
	mount_lines "${efi_mount}" "50 30 8:3 / ${over} rw - ext4 /dev/sda3 rw" "${efi_mount}"
	loader "the same, and /boot/efi mounted again" elilo-efi
	mount_lines "50 30 8:3 / ${over} rw - ext4 /dev/sda3 rw" "${efi_mount}"
	loader "a filesystem mounted earlier on ${over}" elilo-efi
done
mount_lines "${efi_mount}" '50 30 8:3 / /boot/efi2 rw - ext4 /dev/sda3 rw' \
	'51 30 8:4 / /bo rw - ext4 /dev/sda4 rw'
loader "filesystems mounted later elsewhere" elilo-efi
if [ "${EUID}" -ne 0 ]; then
	fresh
	chmod 000 "${R}/boot/efi"
	loader "a /boot/efi that the user cannot read" unknown
	fresh
	chmod 000 "${EFIVARS}"
	loader "a directory of variables that the user cannot list" unknown
else
	printf '# skipped: root can read every directory\n'
fi

# Variables that cannot be parsed.
fresh
efi_var BootCurrent 04
loader "BootCurrent of one byte" unknown
fresh
rm "${EFIVARS:?}/BootCurrent-${EFI_VENDOR}"
loader "no BootCurrent" unknown
fresh
printf 'ab' >"${EFIVARS}/BootCurrent-${EFI_VENDOR}"
loader "a variable shorter than its attributes" unknown
fresh
efi_var BootOrder 040003
loader "BootOrder of three bytes" unknown
efi_var BootOrder ""
loader "an empty BootOrder" unknown
fresh
rm "${EFIVARS:?}/BootOrder-${EFI_VENDOR}"
loader "no BootOrder" unknown
fresh
rm "${EFIVARS:?}/Boot0004-${EFI_VENDOR}"
loader "no booted entry" unknown
# The attributes and the length of the path are 6 bytes, the name 18, the
# partition 42 with its GUID at 24.
for cut in name:10 GUID:56 path:90; do
	fresh
	efi_var Boot0004 "${option:0:${cut#*:}*2}"
	loader "the entry cut inside its ${cut%:*}" unknown
done

# No ELILO configuration.
fresh
rm "${R:?}/boot/efi/EFI/Slackware/elilo.conf"
efi_var BootCurrent 04
efi_var BootOrder 04
efi_var Boot0004 0100
loader "no ELILO configuration, variables that cannot be parsed" grub-efi
assert_equal "no variable is read then" "grub-efi" \
	"$(elilo_var() { printf 'read: %s\n' "$1"; } && cycle_bootloader)"
: >"${R}/etc/lilo.conf"
loader "the same with lilo.conf" several

finish
