# slack-update - shared code of ELILO on EFI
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

# This file is not run on its own. The build inserts it into slack-update and
# into slack-update-root at their elilo-common marker line, after
# cycle-common.sh, whose cycle_grub_files it uses and whose cycle_bootloader
# uses elilo_find.

# shellcheck disable=SC2034 # the EL_ and EE_ variables set here are read by
# slack-update and slack-update-root, which this file is built into.

# The vendor of the variables that the EFI specification defines.
EL_VENDOR=8be4df61-93ca-11d2-aa0d-00e098032b8c

# What the EFI variables and the EFI partition hold is data: it is compared as
# fixed text only.

# elilo_fold TEXT - set EL_FOLDED to TEXT with A to Z in lower case. ${TEXT,,}
# follows the locale (the Turkish one has another i), and changing LC_ALL here
# makes bash warn when that of the user is not installed.
elilo_fold() {
	local upper=ABCDEFGHIJKLMNOPQRSTUVWXYZ lower=abcdefghijklmnopqrstuvwxyz i
	EL_FOLDED=$1
	for ((i = 0; i < 26; i++)); do
		EL_FOLDED=${EL_FOLDED//"${upper:i:1}"/"${lower:i:1}"}
	done
}

# elilo_esp_path NAME - print the real path of the file or directory NAME of
# the EFI partition; its components are separated by / and compared without
# regard to case. Return 1, printing nothing, when there is none.
elilo_esp_path() {
	local path=${CY_BOOT}/efi rest=$1/ component folded entry found any=0
	while [ -n "${rest}" ]; do
		component=${rest%%/*}
		rest=${rest#*/}
		case "${component}" in
		"") continue ;;
		. | ..) return 1 ;;
		esac
		elilo_fold "${component}"
		folded=${EL_FOLDED}
		found=""
		for entry in "${path}"/* "${path}"/.*; do
			if [ "${entry##*/}" = "${component}" ]; then
				found=${entry}
				break
			elif [ -z "${found}" ] && [ "${entry##*/}" != . ] && [ "${entry##*/}" != .. ]; then
				elilo_fold "${entry##*/}"
				[ "${EL_FOLDED}" != "${folded}" ] || found=${entry}
			fi
		done
		# A directory with nothing in it gives the pattern itself.
		[ -n "${found}" ] && [ -e "${found}" ] || return 1
		path=${found}
		any=1
	done
	[ "${any}" -eq 1 ] || return 1
	printf '%s\n' "${path}"
}

# elilo_has_conf DIR - succeed when DIR has a configuration of ELILO.
elilo_has_conf() {
	local entry
	for entry in "$1"/*; do
		elilo_fold "${entry##*/}"
		case "${EL_FOLDED}" in
		elilo.conf | elilo-x86_64.conf) [ ! -e "${entry}" ] || return 0 ;;
		esac
	done
	return 1
}

# elilo_vars_any - succeed when there are EFI variables, or they cannot be
# listed.
elilo_vars_any() {
	local file
	[ -d "${CY_EFIVARS}" ] || return 1
	[ -r "${CY_EFIVARS}" ] || return 0
	for file in "${CY_EFIVARS}"/*; do
		[ ! -e "${file}" ] || return 0
	done
	return 1
}

# elilo_var_file NAME - print the path of the EFI variable NAME.
elilo_var_file() {
	printf '%s\n' "${CY_EFIVARS}/$1-${EL_VENDOR}"
}

# elilo_var NAME - set EL_HEX to the bytes of the EFI variable NAME, in
# hexadecimal, without the four bytes of attributes that efivarfs puts first.
# Return 1 when it cannot be read.
elilo_var() {
	EL_HEX=$(od -An -v -tx1 -- "$(elilo_var_file "$1")" 2>/dev/null) || return 1
	EL_HEX=${EL_HEX//[[:space:]]/}
	[ "${#EL_HEX}" -ge 8 ] || return 1
	EL_HEX=${EL_HEX:8}
}

# elilo_numbers NAME - set the array EL_NUMBERS to the numbers of entries in
# the EFI variable NAME, each as in the name of its variable (0004). Return 1
# when it cannot be read or holds anything else.
elilo_numbers() {
	local i
	EL_NUMBERS=()
	elilo_var "$1" || return 1
	[ -n "${EL_HEX}" ] && [ $((${#EL_HEX} % 4)) -eq 0 ] || return 1
	EL_HEX=${EL_HEX^^}
	for ((i = 0; i < ${#EL_HEX}; i += 4)); do
		EL_NUMBERS+=("${EL_HEX:i+2:2}${EL_HEX:i:2}")
	done
}

# elilo_entry_parse HEX - read the bytes of an entry (Boot0004 and so on, in
# hexadecimal, without the attributes of the variable) and set
#   EE_ACTIVE  1 when the entry is active, else 0
#   EE_GUID    the GUID of its GPT partition, in lower case; empty when none
#   EE_FILE    its file, with / for \; empty when none, when the path has more
#              than one, or with a character that is not ASCII
#   EE_ODD     1 when it has a file and EE_FILE is empty for one of these reasons
#   EE_DATA    1 when it has optional data, else 0
#   EE_PLAIN   1 when its path is a GPT partition and one file, nothing else
# Return 1 when the bytes are cut short or wrong; they are then empty or 0.
# Numbers are little-endian. Only the first path of the list is read: it is
# the one that is booted.
elilo_entry_parse() {
	local hex=${1//[[:space:]]/} size pos end node length kind g
	local guid="" file="" odd=0 shape=""
	EE_ACTIVE=0 EE_GUID="" EE_FILE="" EE_ODD=0 EE_DATA=0 EE_PLAIN=0
	hex=${hex,,}
	case "${hex}" in
	*[!0123456789abcdef]*) return 1 ;;
	esac
	[ $((${#hex} % 2)) -eq 0 ] || return 1
	size=$((${#hex} / 2))

	# The attributes (4 bytes), the length of the paths (2) and the name.
	[ "${size}" -ge 6 ] || return 1
	length=$((16#${hex:10:2}${hex:8:2}))
	pos=6
	while :; do
		[ $((pos + 2)) -le "${size}" ] || return 1
		pos=$((pos + 2))
		[ "${hex:pos*2-4:4}" != 0000 ] || break
	done
	end=$((pos + length))
	[ "${end}" -le "${size}" ] || return 1

	# The nodes: a type, a subtype, the length of the node (2) and its data.
	while :; do
		[ $((pos + 4)) -le "${end}" ] || return 1
		length=$((16#${hex:pos*2+6:2}${hex:pos*2+4:2}))
		[ "${length}" -ge 4 ] && [ $((pos + length)) -le "${end}" ] || return 1
		node=${hex:pos*2:length*2}
		pos=$((pos + length))
		kind=${node:0:4}
		case "${kind}" in
		7fff) break ;;
		0401)
			[ "${length}" -ge 42 ] || return 1
			if [ "${node:82:2}" = 02 ]; then
				g=${node:48:32}
				guid=${g:6:2}${g:4:2}${g:2:2}${g:0:2}-${g:10:2}${g:8:2}
				guid+=-${g:14:2}${g:12:2}-${g:16:4}-${g:20}
				shape+=G
			else
				shape+=-
			fi
			;;
		0404)
			elilo_entry_file "${node:8}" || return 1
			file=${EL_TEXT}
			odd=${EL_ODD}
			shape+=F
			;;
		*) shape+=- ;;
		esac
	done

	[ $((16#${hex:0:2} & 1)) -eq 0 ] || EE_ACTIVE=1
	EE_GUID=${guid}
	case "${shape}" in
	*F*F*) EE_ODD=1 ;;
	*) EE_FILE=${file} EE_ODD=${odd} ;;
	esac
	[ "${shape}" != GF ] || EE_PLAIN=1
	[ "${end}" -eq "${size}" ] || EE_DATA=1
}

# elilo_entry_file HEX - set EL_TEXT to the name in the UTF-16 text HEX, with /
# for \, or to nothing, with EL_ODD 1 instead of 0, when it has a character
# above 7e. Return 1 when the text has no end.
elilo_entry_file() {
	local i unit char
	EL_TEXT="" EL_ODD=0
	for ((i = 0; i + 4 <= ${#1}; i += 4)); do
		unit=${1:i:4}
		if [ "${unit}" = 0000 ]; then
			[ "${EL_ODD}" -eq 0 ] || EL_TEXT=""
			return 0
		elif [ "${unit:2}" != 00 ] || [ $((16#${unit:0:2})) -gt 126 ]; then
			EL_ODD=1
		elif [ "${unit}" = 5c00 ]; then
			EL_TEXT+=/
		else
			printf -v char '%b' "\\x${unit:0:2}"
			EL_TEXT+=${char}
		fi
	done
	return 1
}

# elilo_entry NUMBER - read the entry NUMBER into the EE_ variables. Return 1
# when it is missing or cannot be parsed.
elilo_entry() {
	EE_ACTIVE=0 EE_GUID="" EE_FILE="" EE_ODD=0 EE_DATA=0 EE_PLAIN=0
	elilo_var "Boot$1" && elilo_entry_parse "${EL_HEX}"
}

# elilo_called FILE PREFIX - succeed when the name of FILE, without its
# directory, is PREFIX*.efi.
elilo_called() {
	elilo_fold "${1##*/}"
	case "${EL_FOLDED}" in
	"$2"*.efi) return 0 ;;
	esac
	return 1
}

# elilo_unescape TEXT - set EL_TEXT to TEXT of the mount table, where a blank,
# a tab, a newline, a # and a \ are written as \ and three octal digits.
elilo_unescape() {
	local rest=$1 char re='^([^\]*)\\([0-7][0-7][0-7])(.*)$'
	EL_TEXT=""
	while [[ ${rest} =~ ${re} ]]; do
		rest=${BASH_REMATCH[3]}
		EL_TEXT+=${BASH_REMATCH[1]}
		printf -v char '%b' "\\0${BASH_REMATCH[2]}"
		EL_TEXT+=${char}
	done
	EL_TEXT+=${rest}
}

# elilo_partition_mounted GUID - succeed when the GPT partition GUID is the one
# mounted on /boot/efi, as vfat. The last line of the mount table that names
# /boot/efi counts: it is the mount that is seen, unless a later one on /boot or
# / hides it. The line must be of the whole partition (its root is /), else the
# files are not at the paths of the entry.
elilo_partition_mounted() {
	local link=${CY_DISK}/by-partuuid/$1 source="" type="" i device
	local -a fields
	[ -n "$1" ] && [ -r "${CY_MOUNTINFO}" ] && [ -e "${link}" ] || return 1
	while read -r -a fields; do
		[ "${#fields[@]}" -ge 5 ] || continue
		elilo_unescape "${fields[4]}"
		case "${EL_TEXT}" in
		/ | /boot | /boot/efi) source="" type="" ;;
		esac
		[ "${EL_TEXT}" = /boot/efi ] && [ "${fields[3]}" = / ] || continue
		# After the options come optional fields, and a - that ends them.
		for ((i = 6; i + 2 < ${#fields[@]}; i++)); do
			if [ "${fields[i]}" = - ]; then
				type=${fields[i + 1]}
				elilo_unescape "${fields[i + 2]}"
				source=${EL_TEXT}
				break
			fi
		done
	done <"${CY_MOUNTINFO}"
	[ "${type}" = vfat ] || return 1
	case "${source}" in
	/*) ;;
	*) return 1 ;;
	esac
	device=$(readlink -f -- "${link}") || return 1
	[ -n "${device}" ] && [ "${device}" = "$(readlink -f -- "${CY_ROOT}${source}")" ]
}

# elilo_ours - succeed when the entry in the EE_ variables starts an ELILO of
# the EFI partition that this program knows (D36), and set EL_OURS to the real
# path of its file.
elilo_ours() {
	local efi dir
	EL_OURS=""
	[ "${EE_PLAIN}" -eq 1 ] && [ "${EE_DATA}" -eq 0 ] || return 1
	elilo_called "${EE_FILE}" elilo || return 1
	[ "${EL_FOLDED}" != elilo-ia32.efi ] || return 1
	elilo_partition_mounted "${EE_GUID}" || return 1
	efi=$(elilo_esp_path EFI) || return 1
	EL_OURS=$(elilo_esp_path "${EE_FILE}") || return 1
	[ -f "${EL_OURS}" ] || return 1
	dir=${EL_OURS%/*}
	[ "${dir%/*}" = "${efi}" ] || return 1
	elilo_fold "${dir##*/}"
	[ "${EL_FOLDED}" != boot ] && elilo_has_conf "${dir}"
}

# elilo_before CURRENT GUID FILE - judge the entries of BootOrder, in
# EL_NUMBERS, before the entry CURRENT, which starts FILE (a real path) of the
# partition GUID. Set EL_STATE to several when an active one starts another
# ELILO or a GRUB, else to unknown when one cannot be read or an active one has
# a file that is not known, else to elilo-efi. A number with no variable is
# passed over, as the firmware does.
elilo_before() {
	local number same
	EL_STATE=elilo-efi
	for number in "${EL_NUMBERS[@]}"; do
		[ "${number}" != "$1" ] || return 0
		[ -e "$(elilo_var_file "Boot${number}")" ] || continue
		if ! elilo_entry "${number}"; then
			EL_STATE=unknown
			continue
		fi
		[ "${EE_ACTIVE}" -eq 1 ] || continue
		[ "${EE_ODD}" -eq 0 ] || EL_STATE=unknown
		elilo_called "${EE_FILE}" elilo || elilo_called "${EE_FILE}" grub || continue
		if [ "${EE_GUID}" = "$2" ] && same=$(elilo_esp_path "${EE_FILE}") &&
			[ "${same}" = "$3" ]; then
			continue
		fi
		EL_STATE=several
		return 0
	done
}

# elilo_find - find out whether ELILO is the boot loader that is used (D36).
# Set EL_STATE to absent (no ELILO configuration on the EFI partition; no EFI
# variable is read then), elilo-efi, several or unknown, and EL_DIR to the
# directory of the booted elilo.efi, only with elilo-efi. Files do not tell
# which boot loader is used (fact 31): the EFI variables do.
elilo_find() {
	local efi dir found=0 current number listed=0
	EL_STATE=absent EL_DIR=""
	efi=$(elilo_esp_path EFI) || return 0
	for dir in "${efi}" "${efi}"/*; do
		if [ -d "${dir}" ] && elilo_has_conf "${dir}"; then
			found=1
			break
		fi
	done
	[ "${found}" -eq 1 ] || return 0

	if [ -e "${CY_ETC}/lilo.conf" ]; then
		EL_STATE=several
		return 0
	fi
	EL_STATE=unknown
	if ! elilo_vars_any; then
		! cycle_grub_files || EL_STATE=several
		return 0
	fi
	elilo_numbers BootCurrent && [ "${#EL_NUMBERS[@]}" -eq 1 ] || return 0
	current=${EL_NUMBERS[0]}
	elilo_entry "${current}" || return 0

	# Passing, so before the answers that last.
	if [ -e "$(elilo_var_file BootNext)" ]; then
		elilo_numbers BootNext && [ "${EL_NUMBERS[*]}" = "${current}" ] || return 0
	fi
	elilo_numbers BootOrder || return 0
	for number in "${EL_NUMBERS[@]}"; do
		[ "${number}" != "${current}" ] || listed=1
	done
	[ "${listed}" -eq 1 ] || return 0

	if elilo_ours; then
		elilo_before "${current}" "${EE_GUID}" "${EL_OURS}"
		[ "${EL_STATE}" != elilo-efi ] || EL_DIR=${EL_OURS%/*}
	elif elilo_called "${EE_FILE}" grub; then
		# Also an ELILO that failed: the next entry is booted (fact 203).
		EL_STATE=several
	fi
	return 0
}
