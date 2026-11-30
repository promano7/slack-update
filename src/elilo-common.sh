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

# shellcheck disable=SC2034 # the EL_, EE_ and EC_ variables set here are read
# by slack-update and slack-update-root, which this file is built into.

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

# elilo_conf_read - read the elilo.conf of EL_DIR and set
#   EC_FILE     its path
#   EC_LABEL    the label of each image
#   EC_IMAGE    the kernel of each image
#   EC_INITRD   the initrd of each image, empty when it has none
#   EC_ROOT     the root= that each image gives, empty when none, and with a
#               literal: ELILO gives the kernel that text alone
#   EC_DEFAULT  the index of the image that is booted
# Files are real paths; one that is not a regular file is as it is written.
# Return 1 when the file is not understood, with EC_LINE, the number of a line or
# nothing, and EC_WHY, a short reason; nothing else but EC_FILE is set then.
# Less is accepted than ELILO accepts: what was measured and what is simple.
# What the file holds is data: it is compared as fixed text only.
elilo_conf_read() {
	local line number=0 key value section=global default="" default_line=""
	local global_append="" global_initrd="" last i folded
	local -a appends=() literals=() initrd_lines=() image_lines=()
	local -A seen=() labels=()
	EC_FILE="" EC_LINE="" EC_WHY="" EC_DEFAULT=""
	EC_LABEL=() EC_IMAGE=() EC_INITRD=() EC_ROOT=()

	elilo_conf_load || return 1
	while IFS= read -r line; do
		number=$((number + 1))
		elilo_conf_line "${line}" || elilo_conf_bad "${number}" "${EC_WHY}" || return 1
		key=${EL_KEY} value=${EL_VALUE}
		[ -n "${key}" ] || continue
		last=$((${#EC_IMAGE[@]} - 1))

		if [ "${key}" = image ]; then
			if [ "${last}" -ge 0 ] && [ -z "${EC_LABEL[last]}" ]; then
				elilo_conf_bad "${image_lines[last]}" "this image has no label"
				return 1
			fi
			section=image
			seen=()
			elilo_conf_path "${value}"
			EC_LABEL+=("") EC_INITRD+=("") EC_ROOT+=("")
			EC_IMAGE+=("${EL_TEXT}")
			appends+=("") literals+=("") initrd_lines+=("") image_lines+=("${number}")
			continue
		fi
		if [ -n "${seen[${key}]+x}" ]; then
			elilo_conf_bad "${number}" "'${key}' is repeated"
			return 1
		fi
		seen[${key}]=1

		case "${section} ${key}" in
		"global default") default=${value} default_line=${number} ;;
		"global append") global_append=${number} ;;
		"global initrd")
			elilo_conf_path "${value}"
			global_initrd=${EL_TEXT}
			;;
		"image label")
			elilo_fold "${value}"
			# The k keeps a label such as @ from being a subscript of its own.
			if [ -n "${labels["k${EL_FOLDED}"]+x}" ]; then
				elilo_conf_bad "${number}" "two images have this label"
				return 1
			fi
			labels["k${EL_FOLDED}"]=1
			EC_LABEL[last]=${value}
			[ "${value}" != "${default}" ] || EC_DEFAULT=${last}
			;;
		"image initrd")
			elilo_conf_path "${value}"
			EC_INITRD[last]=${EL_TEXT}
			initrd_lines[last]=${number}
			;;
		"image append") appends[last]=${value} ;;
		"image literal") literals[last]=1 ;;
		"image root") EC_ROOT[last]=${value} ;;
		esac
	done <<<"${EL_TEXT}"

	last=$((${#EC_IMAGE[@]} - 1))
	if [ "${last}" -lt 0 ]; then
		elilo_conf_bad "" "it has no image"
	elif [ -z "${EC_LABEL[last]}" ]; then
		elilo_conf_bad "${image_lines[last]}" "this image has no label"
	elif [ -n "${default}" ] && [ -z "${EC_DEFAULT}" ]; then
		elilo_conf_cut "${default}"
		elilo_conf_bad "${default_line}" "no image has exactly the label '${EL_TEXT}'"
	fi || return 1
	EC_DEFAULT=${EC_DEFAULT:-0}

	# What ELILO does in these two was not measured.
	if [ -n "${global_append}" ] && [ -z "${appends[EC_DEFAULT]}" ]; then
		elilo_conf_bad "${global_append}" "the default image has no append of its own"
		return 1
	fi
	if [ -n "${global_initrd}" ] && [ -n "${EC_INITRD[EC_DEFAULT]}" ]; then
		elilo_fold "${global_initrd}"
		folded=${EL_FOLDED}
		elilo_fold "${EC_INITRD[EC_DEFAULT]}"
		if [ "${EL_FOLDED}" != "${folded}" ]; then
			elilo_conf_bad "${initrd_lines[EC_DEFAULT]}" \
				"the initrd of the default image is not the one above the images"
			return 1
		fi
	fi

	for i in "${!EC_IMAGE[@]}"; do
		EC_INITRD[i]=${EC_INITRD[i]:-${global_initrd}}
		if [ -n "${literals[i]}" ]; then
			EC_ROOT[i]=""
		elif elilo_conf_append_root "${appends[i]}"; then
			EC_ROOT[i]=${EL_TEXT}
		fi
	done
}

# elilo_conf_bad LINE WHY - set the outputs of a configuration that is not
# understood because of LINE (empty for the whole file), and return 1.
elilo_conf_bad() {
	EC_LABEL=() EC_IMAGE=() EC_INITRD=() EC_ROOT=()
	EC_DEFAULT="" EC_LINE=$1 EC_WHY=$2
	return 1
}

# elilo_conf_cut TEXT - set EL_TEXT to TEXT, cut when it is long.
elilo_conf_cut() {
	EL_TEXT=$1
	[ "${#1}" -le 20 ] || EL_TEXT=${1:0:20}...
}

# elilo_conf_load - find and read the configuration: set EC_FILE, and EL_TEXT
# to its content with nothing but printable ASCII, tabs, newlines, and \003 for
# a carriage return and \004 for anything else. Return 1 with EC_LINE and EC_WHY
# when it cannot be read, is too long or has a NUL or a byte ff.
elilo_conf_load() {
	local dir text before why
	if [ -z "${EL_DIR}" ]; then
		elilo_conf_bad "" "the ELILO directory is not known"
		return 1
	fi
	dir=${EL_DIR#"${CY_BOOT}/efi"}
	if ! EC_FILE=$(elilo_esp_path "${dir}/elilo.conf"); then
		# Alone it was not measured; next to elilo.conf it is not read (fact 206).
		if EC_FILE=$(elilo_esp_path "${dir}/elilo-x86_64.conf"); then
			elilo_conf_bad "" "there is no elilo.conf next to it"
		else
			EC_FILE=${EL_DIR}/elilo.conf
			elilo_conf_bad "" "there is no elilo.conf"
		fi
		return 1
	fi
	if [ ! -f "${EC_FILE}" ]; then
		elilo_conf_bad "" "it is not a regular file"
		return 1
	fi
	# bash drops a NUL without a word, and treats \001 and \177 as its own. ELILO
	# takes the byte ff for the end of the file, also in a comment.
	if ! text=$(
		set -o pipefail
		head -c 65537 -- "${EC_FILE}" 2>/dev/null |
			LC_ALL=C tr '\000\015\377\001-\010\013\014\016-\037\177-\376' \
				'\002\003\005\004' &&
			printf x
	); then
		elilo_conf_bad "" "it cannot be read"
		return 1
	fi
	text=${text%x}
	if [ "${#text}" -gt 65536 ]; then
		elilo_conf_bad "" "it is longer than 64 kB"
		return 1
	fi
	before=${text%%[$'\002\005']*}
	if [ "${before}" != "${text}" ]; then
		why="a NUL character"
		[ "${text:${#before}:1}" = $'\002' ] ||
			why="the byte ff, which ELILO takes for the end of the file"
		before=${before//[!$'\n']/}
		elilo_conf_bad "$((${#before} + 1))" "${why}"
		return 1
	fi
	EL_TEXT=${text}
}

# elilo_conf_trim TEXT - set EL_TEXT to TEXT without the blanks and tabs around.
elilo_conf_trim() {
	EL_TEXT=${1#"${1%%[! $'\t']*}"}
	EL_TEXT=${EL_TEXT%"${EL_TEXT##*[! $'\t']}"}
}

# elilo_conf_line LINE - set EL_KEY to the option in LINE, empty when it has
# none, and EL_VALUE to its value. Return 1 with EC_WHY when the line is not
# understood. It reads the section of elilo_conf_read.
elilo_conf_line() {
	local body=${1%%#*} quotes
	EL_KEY="" EL_VALUE=""
	case "${body}" in
	*$'\003')
		EC_WHY="a line end of Windows (CRLF)"
		return 1
		;;
	*[$'\003\004']*)
		EC_WHY="a control character, or one that is not ASCII"
		return 1
		;;
	esac
	quotes=${body//[!\"]/}
	if [ $((${#quotes} % 2)) -ne 0 ]; then
		EC_WHY="the double quotes do not end, or have a # in them"
		return 1
	fi
	elilo_conf_trim "${body}"
	body=${EL_TEXT}
	[ -n "${body}" ] || return 0
	elilo_conf_trim "${body%%=*}"
	EL_KEY=${EL_TEXT}
	if [ -z "${EL_KEY}" ]; then
		EC_WHY="there is no option before the ="
		return 1
	fi
	if ! elilo_conf_kind "${section}" "${EL_KEY}"; then
		elilo_conf_cut "${EL_KEY}"
		if elilo_conf_kind global "${EL_KEY}"; then
			EC_WHY="'${EL_TEXT}' is not an option of an image"
		elif elilo_conf_kind image "${EL_KEY}"; then
			EC_WHY="'${EL_TEXT}' is before the first image"
		elif [ "${EL_KEY}" != "${EL_KEY//$'\t'/}" ]; then
			EC_WHY="unknown option, with a tab in it"
		else
			EC_WHY="unknown option '${EL_TEXT}'"
		fi
		return 1
	fi
	if [ "${EL_KIND}" = flag ]; then
		[ "${body}" != "${EL_KEY}" ] || return 0
		EC_WHY="'${EL_KEY}' takes no value"
		return 1
	fi
	if [ "${body}" = "${EL_KEY}" ]; then
		EC_WHY="'${EL_KEY}' has no value"
		return 1
	fi
	elilo_conf_trim "${body#*=}"
	elilo_conf_value "${EL_KIND}" "${EL_TEXT}"
}

# elilo_conf_kind SECTION OPTION - set EL_KIND to what the value of OPTION is in
# SECTION (global or image): flag (it has none), number, level, chooser, name
# (of a file), root, text or words. It is empty, and 1 is returned, for an option
# that is not one of SECTION.
elilo_conf_kind() {
	EL_KIND=""
	case "$1 $2" in
	"global prompt" | "global debug" | "global noedd30" | "global checkalt" | \
		"global read-only" | "image read-only" | "image text-mode") EL_KIND=flag ;;
	"global timeout" | "global delay") EL_KIND=number ;;
	"global verbose") EL_KIND=level ;;
	"global chooser") EL_KIND=chooser ;;
	"global image" | "image image" | "global initrd" | "image initrd" | \
		"global message" | "global f"[123456789] | "global f1"[012]) EL_KIND=name ;;
	"global default" | "image label" | "image description") EL_KIND=text ;;
	"global root" | "image root") EL_KIND=root ;;
	"global append" | "image append" | "image literal") EL_KIND=words ;;
	esac
	[ -n "${EL_KIND}" ]
}

# elilo_conf_value KIND VALUE - set EL_VALUE to VALUE, of the option EL_KEY,
# without its quotes. Return 1 with EC_WHY when it is not a KIND.
elilo_conf_value() {
	local value=$2 max
	case "${value}" in
	\"*)
		value=${value#\"}
		EL_VALUE=${value%%\"*}
		if [ "${EL_VALUE}\"" != "${value}" ]; then
			EC_WHY="text after the double quotes"
			return 1
		fi
		# ELILO has an error for it.
		if [ "${EL_VALUE}" != "${EL_VALUE//$'\t'/}" ]; then
			EC_WHY="a tab in double quotes"
			return 1
		fi
		;;
	*[$' \t"=']*)
		# How ELILO reads a = here was not measured.
		EC_WHY="a value with a blank, a = or a quote has to be in double quotes"
		return 1
		;;
	*) EL_VALUE=${value} ;;
	esac
	if [ -z "${EL_VALUE}" ]; then
		EC_WHY="'${EL_KEY}' has no value"
		return 1
	fi
	case "${EL_VALUE}" in
	*\\*)
		EC_WHY="a backslash in a value"
		return 1
		;;
	*[%\&]*)
		EC_WHY="% or & in a value, which ELILO replaces"
		return 1
		;;
	esac
	# The room that ELILO has, with the end of the text.
	case "$1" in
	name | root) max=255 ;;
	words) max=2047 ;;
	*) max=511 ;;
	esac
	if [ "${#EL_VALUE}" -gt "${max}" ]; then
		EC_WHY="the value of '${EL_KEY}' is longer than ${max} characters"
		return 1
	fi
	EC_WHY=""
	case "$1 ${EL_VALUE}" in
	"number "*[!0123456789]*) EC_WHY="'${EL_KEY}' takes a number" ;;
	"level "[012345]) ;;
	"level "*) EC_WHY="'${EL_KEY}' takes a digit from 0 to 5" ;;
	"chooser simple" | "chooser textmenu") ;;
	"chooser "*) EC_WHY="an unknown chooser" ;;
	"root "*" "*) EC_WHY="a blank in the value of 'root'" ;;
	"name "*:* | "name "*..* | "name "*\;*)
		EC_WHY="a file name with a : or ; or .. in it"
		;;
	"name "*)
		case "/${EL_VALUE#/}/" in
		*//* | */./*) EC_WHY="a file name with a / at its end, or an empty or . part" ;;
		esac
		;;
	esac
	[ -z "${EC_WHY}" ]
}

# elilo_conf_path NAME - set EL_TEXT to the real path of the file NAME of the
# configuration, or to the path as it is written when that is not a regular file.
elilo_conf_path() {
	local name=$1
	case "${name}" in
	/*) ;;
	*) name=${EL_DIR#"${CY_BOOT}/efi"}/${name} ;;
	esac
	EL_TEXT=$(elilo_esp_path "${name}") && [ -f "${EL_TEXT}" ] ||
		EL_TEXT=${CY_BOOT}/efi${name}
}

# elilo_conf_append_root APPEND - set EL_TEXT to the value of the last root= of
# a command line. Return 1 when it has none.
elilo_conf_append_root() {
	local word found=1
	local -a words
	IFS=$' \t' read -r -a words <<<"$1"
	EL_TEXT=""
	for word in "${words[@]}"; do
		case "${word}" in
		root=*) EL_TEXT=${word#root=} found=0 ;;
		esac
	done
	return "${found}"
}
