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

# shellcheck disable=SC2034 # the EL_, EE_, EC_, EI_, ET_ and EF_ variables set
# here are read by slack-update and slack-update-root, which this file is built into.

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

# elilo_mount_source FIELD... - set EL_TEXT to the source, EL_TYPE to the type and
# EL_SUPER to the options of the file system in the fields of a line of the mount
# table; they are empty when it has none.
elilo_mount_source() {
	EL_TEXT="" EL_TYPE="" EL_SUPER=""
	# After the options, the sixth, come optional fields, and a - that ends them.
	shift 6 || return 0
	while [ "$#" -ge 3 ]; do
		if [ "$1" = - ]; then
			EL_TYPE=$2 EL_SUPER=${4:-}
			elilo_unescape "$3"
			return 0
		fi
		shift
	done
}

# elilo_esp_mount - set EL_TEXT to the source, EL_TYPE to the type and EL_OPTIONS
# to the options, of the mount and of its file system, of what is mounted on
# /boot/efi; they are empty when nothing is. The last line of the mount table that
# names it counts: it is the mount that is seen, unless a later one on /boot or /
# hides it. The line must be of the whole partition (its root is /), else the
# files are not at the paths of the entry.
elilo_esp_mount() {
	local source="" type="" options=""
	local -a fields
	EL_TEXT="" EL_TYPE="" EL_OPTIONS=""
	[ -r "${CY_MOUNTINFO}" ] || return 0
	while read -r -a fields; do
		[ "${#fields[@]}" -ge 5 ] || continue
		elilo_unescape "${fields[4]}"
		case "${EL_TEXT}" in
		/ | /boot | /boot/efi) source="" type="" options="" ;;
		esac
		[ "${EL_TEXT}" = /boot/efi ] && [ "${fields[3]}" = / ] || continue
		elilo_mount_source "${fields[@]}"
		source=${EL_TEXT} type=${EL_TYPE} options=${fields[5]:-},${EL_SUPER}
	done <"${CY_MOUNTINFO}"
	EL_TEXT=${source} EL_TYPE=${type} EL_OPTIONS=${options}
}

# elilo_partition_mounted GUID - succeed when the GPT partition GUID is the one
# mounted on /boot/efi, as vfat.
elilo_partition_mounted() {
	local link=${CY_DISK}/by-partuuid/$1 device
	[ -n "$1" ] && [ -e "${link}" ] || return 1
	elilo_esp_mount
	[ "${EL_TYPE}" = vfat ] || return 1
	case "${EL_TEXT}" in
	/*) ;;
	*) return 1 ;;
	esac
	device=$(readlink -f -- "${link}") || return 1
	[ -n "${device}" ] && [ "${device}" = "$(readlink -f -- "${CY_ROOT}${EL_TEXT}")" ]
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

# elilo_conf_read - read the elilo.conf of EL_DIR, else its elilo-x86_64.conf,
# and set
#   EC_FILE     its path
#   EC_NAME     its base name, as the points name it
#   EC_LABEL    the label of each image
#   EC_IMAGE    the kernel of each image
#   EC_INITRD   the initrd of each image, empty when it has none
#   EC_ROOT     the root= that each image gives, empty when none, and with a
#               literal: ELILO gives the kernel that text alone
#   EC_DEFAULT  the index of the image that is booted
# Files are real paths; one that is not a regular file is as it is written.
# Return 1 when the file is not understood, with EC_LINE, the number of a line or
# nothing, and EC_WHY, a short reason; nothing else but EC_FILE and EC_NAME is set
# then.
# Less is accepted than ELILO accepts: what was measured and what is simple.
# What the file holds is data: it is compared as fixed text only.
elilo_conf_read() {
	local line number=0 key value section=global default="" default_line=""
	local global_append="" global_initrd="" last i
	local -a appends=() literals=() image_lines=()
	local -A seen=() labels=()
	EC_FILE="" EC_NAME="" EC_LINE="" EC_WHY="" EC_DEFAULT=""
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
			appends+=("") literals+=("") image_lines+=("${number}")
			continue
		fi
		if [ -n "${seen[${key}]+x}" ]; then
			elilo_conf_bad "${number}" "'${key}' is repeated"
			return 1
		fi
		seen[${key}]=1

		case "${section} ${key}" in
		"global default") default=${value} default_line=${number} ;;
		"global append") global_append=${value} ;;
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

	# An image without an append or initrd of its own has the global one (facts
	# 223 and 201); its own one wins (facts 205 and 224).
	for i in "${!EC_IMAGE[@]}"; do
		EC_INITRD[i]=${EC_INITRD[i]:-${global_initrd}}
		if [ -n "${literals[i]}" ]; then
			EC_ROOT[i]=""
		elif elilo_conf_append_root "${appends[i]:-${global_append}}"; then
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

# elilo_conf_cut TEXT - set EL_TEXT to TEXT of the file for a reason: cut when it
# is long, and without a ;, which separates reasons.
elilo_conf_cut() {
	EL_TEXT=${1//;/"?"}
	[ "${#1}" -le 20 ] || EL_TEXT=${EL_TEXT:0:20}...
}

# elilo_conf_load - find and read the configuration: set EC_FILE, EC_NAME, and EL_TEXT
# to its content with nothing but printable ASCII, tabs, newlines, and \003 for
# a carriage return and \004 for anything else; without the carriage returns of a
# file that has them at the end of every line. Return 1 with EC_LINE and EC_WHY
# when it cannot be read, is too long or has a NUL or a byte ff.
elilo_conf_load() {
	local dir text before why
	if [ -z "${EL_DIR}" ]; then
		elilo_conf_bad "" "the ELILO directory is not known"
		return 1
	fi
	dir=${EL_DIR#"${CY_BOOT}/efi"}
	# ELILO boots with an elilo-x86_64.conf alone (fact 220); next to elilo.conf it
	# is not read (fact 206).
	EC_FILE=$(elilo_esp_path "${dir}/elilo.conf") ||
		EC_FILE=$(elilo_esp_path "${dir}/elilo-x86_64.conf") ||
		EC_FILE=""
	if [ -z "${EC_FILE}" ]; then
		EC_FILE=${EL_DIR}/elilo.conf EC_NAME=elilo.conf
		elilo_conf_bad "" "there is no elilo.conf"
		return 1
	fi
	EC_NAME=${EC_FILE##*/}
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
	# ELILO boots with the line ends of Windows on every line (fact 225); a file
	# with them on some lines only was not measured, and stays not understood.
	before=${text//$'\003\n'/}
	if [ "${before}" = "${before//$'\n'/}" ] && [ "${text}" != "${text//$'\n'/}" ]; then
		text=${text//$'\003\n'/$'\n'}
		text=${text%$'\003'}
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
		EC_WHY="line ends of Windows (CRLF) on some lines only"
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
		EC_WHY="a file name with a colon, a semicolon or .. in it"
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

# elilo_kernels - print the installed records that can be followed, one line
# each: RECORD, VERSION and FILE, separated by tabs. Its file list has exactly
# one file boot/vmlinuz*, which is FILE (a real path, there or not), and exactly
# one directory lib/modules/VERSION/. root_kernel_records of the root phase prints
# every record with a kernel.
elilo_kernels() {
	local record line in_list kernels versions kernel version
	while IFS= read -r record; do
		in_list=0 kernels=0 versions=0 kernel="" version=""
		while IFS= read -r line || [ -n "${line}" ]; do
			if [ "${in_list}" -eq 0 ]; then
				[ "${line}" != "FILE LIST:" ] || in_list=1
				continue
			fi
			case "${line}" in
			boot/vmlinuz*/*) ;;
			boot/vmlinuz*)
				kernel=${line}
				kernels=$((kernels + 1))
				;;
			lib/modules/?*/?*) ;;
			lib/modules/?*/)
				version=${line#lib/modules/}
				version=${version%/}
				versions=$((versions + 1))
				;;
			esac
		done <"${record}"
		[ "${kernels}" -eq 1 ] && [ "${versions}" -eq 1 ] || continue
		case "${version}" in
		. | ..) continue ;;
		esac
		# They could not be told from the next field or line.
		case "${record##*/}${version}${kernel}" in
		*[$'\t\n']*) continue ;;
		esac
		printf '%s\t%s\t%s\n' "${record##*/}" "${version}" "${CY_ROOT}/${kernel}"
	done < <(
		# No signal may end grep, as a list that is cut short is a wrong one (see
		# root_kernel_records of the root phase, which has both traps for a reason).
		trap '' INT TERM HUP
		(
			trap '' INT TERM HUP
			LC_ALL=C exec grep -l -E '^boot/vmlinuz' "${CY_PKG_DB}"/* 2>/dev/null
		)
	)
	return 0
}

# The functions below are about the default image: elilo_find has to give
# elilo-efi and elilo_conf_read to succeed before, in the same shell. Those that
# set variables are called directly, not in a command substitution.

# elilo_same FILE FILE - succeed when both are regular files with one content,
# not empty, and not one file: a link in /boot to the EFI partition shows no
# copy.
elilo_same() {
	[ -f "$1" ] && [ -f "$2" ] && [ -s "$1" ] && ! [ "$1" -ef "$2" ] && cmp -s -- "$1" "$2"
}

# elilo_image - find out which installed kernel the default image is, and set
#   EI_STATE    complete when its kernel is that of an installed record, whose
#               modules are there, and its initrd is the one of that version or
#               it names none; else other
#   EI_VERSION  the version of that record, only with complete
#   EI_KERNEL   its kernel (a real path), only with complete
#   EI_RECORDS  the records whose kernel has its content, also with other; with
#               complete some can be of another version, so a caller that
#               chooses one takes those of EI_VERSION only
#   EI_VERSIONS the version of each of them
# Two versions that are both complete cannot be told apart: that is other.
elilo_image() {
	local image=${EC_IMAGE[EC_DEFAULT]} initrd=${EC_INITRD[EC_DEFAULT]}
	local record version file several=0
	EI_STATE=other EI_VERSION="" EI_KERNEL="" EI_RECORDS=() EI_VERSIONS=()
	while IFS=$'\t' read -r record version file; do
		elilo_same "${image}" "${file}" || continue
		EI_RECORDS+=("${record}")
		EI_VERSIONS+=("${version}")
		[ -d "${CY_MODULES}/${version}" ] || continue
		[ -z "${initrd}" ] ||
			elilo_same "${initrd}" "${CY_BOOT}/initrd-${version}.img" || continue
		[ "${EI_VERSION:-${version}}" = "${version}" ] || several=1
		EI_VERSION=${version} EI_KERNEL=${file}
	done < <(elilo_kernels)
	if [ "${several}" -eq 1 ]; then
		EI_VERSION="" EI_KERNEL=""
	elif [ -n "${EI_VERSION}" ]; then
		EI_STATE=complete
	fi
}

# elilo_device FILE - set EL_DEVICE to the real path of the device FILE. Return
# 1 when it is not there, not below /dev, or /dev/root, which names no device.
elilo_device() {
	EL_DEVICE=""
	case "$1/" in
	/dev/root/ | *//* | */./* | */../*) return 1 ;;
	/dev/?*) ;;
	*) return 1 ;;
	esac
	[ -e "${CY_ROOT}$1" ] && EL_DEVICE=$(readlink -f -- "${CY_ROOT}$1") &&
		[ -n "${EL_DEVICE}" ]
}

# elilo_root_device - set EL_DEVICE to the real path of the device mounted on /.
# The last line of the mount table that names it counts. Return 1 when there is
# none, as with an overlay, or when that line is of a part of the file system
# (its root is not /, as with a subvolume).
elilo_root_device() {
	local source="" re='^[0123456789]+:[0123456789]+$'
	local -a fields
	EL_DEVICE=""
	[ -r "${CY_MOUNTINFO}" ] || return 1
	while read -r -a fields; do
		[ "${#fields[@]}" -ge 5 ] && [ "${fields[4]}" = / ] || continue
		source=""
		[ "${fields[3]}" = / ] || continue
		elilo_mount_source "${fields[@]}"
		source=${EL_TEXT}
		# The kernel says so when no initrd mounted it: the number tells.
		if [ "${source}" = /dev/root ]; then
			source=""
			[[ ! ${fields[2]} =~ ${re} ]] || source=/dev/block/${fields[2]}
		fi
	done <"${CY_MOUNTINFO}"
	elilo_device "${source}"
}

# elilo_udev_name NAME - set EL_TEXT to NAME of a link in /dev/disk, where udev
# writes some characters as \x and two hexadecimal digits.
elilo_udev_name() {
	local rest=$1 char
	local re='^([^\]*)\\x([0123456789abcdef][0123456789abcdef])(.*)$'
	EL_TEXT=""
	while [[ ${rest} =~ ${re} ]]; do
		rest=${BASH_REMATCH[3]}
		EL_TEXT+=${BASH_REMATCH[1]}
		printf -v char '%b' "\\x${BASH_REMATCH[2]}"
		EL_TEXT+=${char}
	done
	EL_TEXT+=${rest}
}

# elilo_root_ours VALUE - succeed when VALUE, of a root=, is the device mounted
# on /. Letters of a UUID count in either case; when two links then have its
# name, both have to be ours.
elilo_root_ours() {
	local dir name=$1 root link device found=1
	case "${name}" in
	*[\"\']*) return 1 ;;
	esac
	elilo_root_device || return 1
	root=${EL_DEVICE}
	case "${name}" in
	/*)
		elilo_device "${name}" && [ "${EL_DEVICE}" = "${root}" ]
		return
		;;
	UUID=?*) dir=by-uuid ;;
	PARTUUID=?*) dir=by-partuuid ;;
	LABEL=?*) dir=by-label ;;
	*) return 1 ;;
	esac
	name=${name#*=}
	if [ "${dir}" != by-label ]; then
		elilo_fold "${name}"
		name=${EL_FOLDED}
	fi
	for link in "${CY_DISK}/${dir}"/*; do
		elilo_udev_name "${link##*/}"
		if [ "${dir}" != by-label ]; then
			elilo_fold "${EL_TEXT}"
			EL_TEXT=${EL_FOLDED}
		fi
		[ "${EL_TEXT}" = "${name}" ] || continue
		device=$(readlink -f -- "${link}") && [ "${device}" = "${root}" ] || return 1
		found=0
	done
	return "${found}"
}

# elilo_sum FILE - set EL_SUM to the SHA-256 of FILE. Return 1 when it is not a
# regular file or cannot be read.
elilo_sum() {
	EL_SUM=""
	[ -f "$1" ] || return 1
	# From standard input, so that no name is in the output.
	EL_SUM=$(sha256sum 2>/dev/null <"$1") || return 1
	EL_SUM=${EL_SUM%% *}
	[ "${#EL_SUM}" -eq 64 ]
}

# elilo_sums - print SHA256:SHA256 of the default image and its initrd, - for no
# initrd. Return 1, printing nothing, when one cannot be read.
elilo_sums() {
	local kernel initrd=-
	elilo_sum "${EC_IMAGE[EC_DEFAULT]}" || return 1
	kernel=${EL_SUM}
	if [ -n "${EC_INITRD[EC_DEFAULT]}" ]; then
		elilo_sum "${EC_INITRD[EC_DEFAULT]}" || return 1
		initrd=${EL_SUM}
	fi
	printf '%s:%s\n' "${kernel}" "${initrd}"
}

# elilo_booted - succeed when the running system was booted by ELILO from the
# default image: the first BOOT_IMAGE of its command line is dev, digits, : and
# the name from the root of the EFI partition (facts 200 and 204).
elilo_booted() {
	local word name="" re='^BOOT_IMAGE=dev[0123456789]+:(.*)$'
	local -a words=()
	[ -r "${CY_CMDLINE}" ] || return 1
	# It returns 1 at the end of the file, with the words.
	IFS=$' \t\n' read -r -d '' -a words <"${CY_CMDLINE}"
	for word in "${words[@]}"; do
		[ "${word}" != "${word#BOOT_IMAGE=}" ] || continue
		[[ ${word} =~ ${re} ]] || return 1
		name=${BASH_REMATCH[1]}
		break
	done
	[ -n "${name}" ] || return 1
	elilo_fold "${name//\\//}"
	name=${EL_FOLDED}
	elilo_fold "${EC_IMAGE[EC_DEFAULT]#"${CY_BOOT}/efi"}"
	[ "${EL_FOLDED}" = "${name}" ]
}

# elilo_stock RECORD - succeed when RECORD is stock: its name and its tag are on
# one stock line of the package list (D28).
elilo_stock() {
	[ -f "${CY_STOCK_LIST}" ] && [ -r "${CY_STOCK_LIST}" ] || return 1
	cycle_pkg_split "$1"
	EL_PK_NAME=${PK_NAME} EL_PK_TAG=${PK_TAG} awk -v first="${CY_STOCK_FIRST}" '
		BEGIN { name = ENVIRON["EL_PK_NAME"] ""; wanted = ENVIRON["EL_PK_TAG"] "" }
		$1 ~ first && NF >= 5 && $2 "" == name {
			tag = $5
			sub(/^[0-9]+/, "", tag)
			if (tag == wanted) { found = 1; exit }
		}
		END { exit !found }' "${CY_STOCK_LIST}"
}

# elilo_target PACKAGE - set ET_RECORD, ET_VERSION and ET_KERNEL to the installed
# record of the package called PACKAGE, its version and its kernel (a real path,
# there or not). With them empty, return 1 when there is none and 2 when there is
# more than one.
elilo_target() {
	local record version file
	ET_RECORD="" ET_VERSION="" ET_KERNEL=""
	[ -n "$1" ] || return 1
	while IFS=$'\t' read -r record version file; do
		cycle_pkg_split "${record}"
		[ "${PK_NAME}" = "$1" ] || continue
		if [ -n "${ET_RECORD}" ]; then
			ET_RECORD="" ET_VERSION="" ET_KERNEL=""
			return 2
		fi
		ET_RECORD=${record} ET_VERSION=${version} ET_KERNEL=${file}
	done < <(elilo_kernels)
	[ -n "${ET_RECORD}" ]
}

# elilo_files - set EL_TEXT to the names of the default image and of its initrd,
# from the root of the EFI partition and separated by : (- for no initrd). Return
# 1 when they could not be read back from run-state.
elilo_files() {
	local initrd=${EC_INITRD[EC_DEFAULT]}
	EL_TEXT=${EC_IMAGE[EC_DEFAULT]#"${CY_BOOT}/efi"}:
	if [ -n "${initrd}" ]; then
		EL_TEXT+=${initrd#"${CY_BOOT}/efi"}
	else
		EL_TEXT+=-
	fi
	cycle_elilo_files_ok "${EL_TEXT}"
}

# elilo_follow - decide which package the default image follows, from its files
# and from RS_ELILO_PACKAGE, RS_ELILO_SUMS and RS_ELILO_FILES of run-state, which
# count only when the files are still the ones of the default image, or the new
# names that the advice gave for them (elilo_renamed). It calls elilo_image, and
# sets
#   EF_PACKAGE  the name of the package, empty when it follows none
#   EF_SUMS     the sums of its files, as elilo_sums prints them
#   EF_FILES    their names, as elilo_files gives them
#   EF_WHY      why it follows none
elilo_follow() {
	local root=${EC_ROOT[EC_DEFAULT]} files sums known="" known_sums="" found package=""
	local renamed=0
	EF_PACKAGE="" EF_SUMS="" EF_FILES="" EF_WHY=""
	elilo_image
	if [ -z "${root}" ]; then
		EF_WHY="its entry in ${EC_NAME} gives no root="
		return 0
	elif ! elilo_root_ours "${root}"; then
		EF_WHY="the root= of its entry in ${EC_NAME} is not the root of this system"
		return 0
	elif ! elilo_files; then
		EF_WHY="the names of its files have a character that is not known"
		return 0
	fi
	files=${EL_TEXT}
	# No signal may end the reads: without sums nothing is followed.
	sums=$(
		trap '' INT TERM HUP
		elilo_sums
	) || sums=""

	elilo_fold "${RS_ELILO_FILES}"
	found=${EL_FOLDED}
	elilo_fold "${files}"
	if [ "${EL_FOLDED}" = "${found}" ]; then
		known=${RS_ELILO_PACKAGE} known_sums=${RS_ELILO_SUMS}
	elif elilo_renamed "${RS_ELILO_PACKAGE}" "${files}"; then
		known=${RS_ELILO_PACKAGE} renamed=1
	fi
	elilo_target "${known}"
	found=$?

	# The copy and the edit that the advice gave, before the restart that would
	# show them booted (D41): the check says whether they are right.
	if [ "${renamed}" -eq 1 ]; then
		package=${known}
	# First, as make-kernel-backup gives the old kernel to another package: the
	# image then is complete, and still the one of the package before.
	elif [ -n "${known}" ] && [ "${found}" -ne 1 ] && [ -n "${sums}" ] &&
		[ "${sums}" = "${known_sums}" ]; then
		package=${known}
	elif [ "${EI_STATE}" = complete ]; then
		elilo_candidate "${known}" || return 0
		package=${EL_TEXT}
	elif elilo_known "${known}" "${known_sums}" "${sums}"; then
		package=${known}
	else
		EF_WHY="it is not the kernel of an installed package with its modules and initrd"
		return 0
	fi
	if [ -z "${sums}" ]; then
		# The edit made before the copy (D43): the new names are followed before
		# their files are there, without sums, so that the run after the copy
		# still knows the package; the check of this run says what is missing.
		if [ "${renamed}" -eq 1 ] && elilo_to_copy "${files}"; then
			EF_PACKAGE=${package} EF_FILES=${files}
			return 0
		fi
		EF_WHY="its files cannot be read"
		return 0
	fi
	EF_PACKAGE=${package} EF_SUMS=${sums} EF_FILES=${files}
}

# elilo_to_copy FILES - after elilo_renamed with FILES: succeed when at least one
# of them is not there, each of those has a new name and not its old one of
# RS_ELILO_FILES, as only the copy of the advice makes them, and each of the
# others is a regular file that can be read. A link is there, even when it leads
# nowhere.
elilo_to_copy() {
	local which name old absent=0
	for which in image initrd; do
		if [ "${which}" = image ]; then
			name=${1%%:*} old=${RS_ELILO_FILES%%:*}
		else
			name=${1#*:} old=${RS_ELILO_FILES#*:}
		fi
		[ "${name}" != - ] || continue
		if [ ! -e "${CY_BOOT}/efi${name}" ] && [ ! -L "${CY_BOOT}/efi${name}" ]; then
			elilo_fold "${name}"
			name=${EL_FOLDED}
			elilo_fold "${old}"
			[ "${name}" != "${EL_FOLDED}" ] || return 1
			absent=1
		elif [ ! -f "${CY_BOOT}/efi${name}" ] || [ ! -r "${CY_BOOT}/efi${name}" ]; then
			return 1
		fi
	done
	[ "${absent}" -eq 1 ]
}

# elilo_renamed PACKAGE FILES - succeed when FILES, the names of the files of the
# default image as elilo_files gives them, are not those of RS_ELILO_FILES but each
# is either its old name or the new one that the advice gives when a name has a
# version (elilo_advice_text): in the directory of the old file, the base name of
# the kernel of the one installed record of PACKAGE, or initrd-VERSION.img. At least
# one old name has a version, and the entry has an initrd when the old one had.
# Names are compared without regard to case, as ELILO reads them.
elilo_renamed() {
	local old_image=${RS_ELILO_FILES%%:*} old_initrd=${RS_ELILO_FILES#*:}
	local image=${2%%:*} initrd=${2#*:} which name old new
	[ -n "$1" ] && [ -n "${RS_ELILO_FILES}" ] && elilo_target "$1" || return 1
	[ "${old_initrd}" = - ] && [ "${initrd}" = - ] ||
		{ [ "${old_initrd}" != - ] && [ "${initrd}" != - ]; } || return 1
	elilo_has_version "${CY_BOOT}/efi${old_image}" ||
		{ [ "${old_initrd}" != - ] && elilo_has_version "${CY_BOOT}/efi${old_initrd}"; } ||
		return 1
	for which in image initrd; do
		if [ "${which}" = image ]; then
			name=${image} old=${old_image} new=${old_image%/*}/${ET_KERNEL##*/}
		else
			[ "${old_initrd}" != - ] || continue
			name=${initrd} old=${old_initrd} new=${old_initrd%/*}/initrd-${ET_VERSION}.img
		fi
		elilo_fold "${name}"
		name=${EL_FOLDED}
		elilo_fold "${old}"
		[ "${name}" != "${EL_FOLDED}" ] || continue
		elilo_fold "${new}"
		[ "${name}" = "${EL_FOLDED}" ] || return 1
	done
}

# elilo_has_version FILE - succeed when FILE, of the EFI partition, has a version
# (digits, a dot, digits) in its name from the ELILO directory, which stays, or
# else from the root of the partition.
elilo_has_version() {
	local name version='[0123456789]\.[0123456789]'
	case "$1" in
	"${EL_DIR}"/*) name=${1#"${EL_DIR}/"} ;;
	*) name=${1#"${CY_BOOT}/efi/"} ;;
	esac
	[[ ${name} =~ ${version} ]]
}

# elilo_candidate KNOWN - set EL_TEXT to the name of the package that a complete
# image follows; KNOWN is the one of run-state, or empty. Return 1 with EF_WHY
# when there is none.
elilo_candidate() {
	local i
	local -a candidates=() stock=()
	for i in "${!EI_RECORDS[@]}"; do
		[ "${EI_VERSIONS[i]}" = "${EI_VERSION}" ] || continue
		candidates+=("${EI_RECORDS[i]}")
		! elilo_stock "${EI_RECORDS[i]}" || stock+=("${EI_RECORDS[i]}")
	done
	[ "${#candidates[@]}" -eq 1 ] || candidates=("${stock[@]}")
	if [ "${#candidates[@]}" -ne 1 ]; then
		EF_WHY="several packages have that kernel"
		return 1
	fi
	cycle_pkg_split "${candidates[0]}"
	EL_TEXT=${PK_NAME}
	if ! [[ ${EL_TEXT} =~ ${CY_PACKAGE_RE} ]]; then
		# It could not be read back from run-state.
		EF_WHY="the name of its package has a character that is not known"
		return 1
	elif [ "${EL_TEXT}" != "$1" ] && ! elilo_booted; then
		elilo_quote "${EC_FILE}"
		elilo_not_booted "${EL_QUOTED}"
		EF_WHY=${EL_TEXT}
		return 1
	fi
}

# elilo_not_booted CONF - after elilo_image with EI_STATE complete, when this
# system was not booted from the default entry: set EL_TEXT to that point, for
# CONF, elilo.conf as the point names it. It says what was found too: the files of
# the entry, quoted, and that they are those of the installed kernel EI_VERSION,
# with its modules, so that the advice can name them. Only words without a blank
# can be cut out of it again, so a word with one, or a version that is not plain,
# gives the short point that runs before had, which the advice still knows.
elilo_not_booted() {
	local conf=$1 initrd=${EC_INITRD[EC_DEFAULT]} image kernel found="" boot="" word
	EL_TEXT="this system was not booted from the default entry of ${conf}"
	[ -n "${EI_KERNEL}" ] && [[ ${EI_VERSION} =~ ^[[:alnum:]._+~-]+$ ]] || return 0
	elilo_quote "${EC_IMAGE[EC_DEFAULT]}"
	image=${EL_QUOTED}
	elilo_quote "${EI_KERNEL}"
	kernel=${EL_QUOTED}
	if [ -n "${initrd}" ]; then
		elilo_quote "${initrd}"
		found=${EL_QUOTED}
		elilo_quote "${CY_BOOT}/initrd-${EI_VERSION}.img"
		boot=${EL_QUOTED}
	fi
	for word in "${conf}" "${image}" "${kernel}" "${found}" "${boot}"; do
		[[ ${word} != *" "* ]] || return 0
	done
	if [ -n "${initrd}" ]; then
		EL_TEXT="the default entry of ${conf} boots ${image} and ${found}, the same as ${kernel} and ${boot}"
	else
		EL_TEXT="the default entry of ${conf} boots ${image} without an initrd, the same as ${kernel}"
	fi
	EL_TEXT+=" of the installed kernel ${EI_VERSION} with its modules, but this system was not booted from the default entry"
}

# elilo_known PACKAGE SUMS PRESENT - succeed when each file of the default image,
# whose sums are PRESENT, has its sum in SUMS of run-state or is that of the
# installed record of PACKAGE (a run that did not copy, or that failed between the
# two renames). elilo_target was called for PACKAGE: without a record of it only
# the sums count. During the run root_elilo_unchanged asks the same of one file.
elilo_known() {
	local image=${EC_IMAGE[EC_DEFAULT]} initrd=${EC_INITRD[EC_DEFAULT]}
	[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || return 1
	[ "${3%%:*}" = "${2%%:*}" ] || elilo_same "${image}" "${ET_KERNEL}" || return 1
	[ -z "${initrd}" ] || [ "${3#*:}" = "${2#*:}" ] ||
		{ [ -n "${ET_VERSION}" ] &&
			elilo_same "${initrd}" "${CY_BOOT}/initrd-${ET_VERSION}.img"; }
}

# elilo_outdated - after elilo_follow: succeed when the kernel of the default image
# is neither that of the one installed record of EF_PACKAGE nor complete for another
# record, as after an upgrade outside of a run. The initrd alone does not count. Fail
# also when that is not known.
elilo_outdated() {
	local initrd=${EC_INITRD[EC_DEFAULT]} i
	[ -n "${EF_PACKAGE}" ] && elilo_target "${EF_PACKAGE}" && elilo_readable || return 1
	[ -f "${ET_KERNEL}" ] && [ -s "${ET_KERNEL}" ] || return 1
	# 2 is that they could not be compared.
	cmp -s -- "${EC_IMAGE[EC_DEFAULT]}" "${ET_KERNEL}"
	[ "$?" -eq 1 ] || return 1
	# Not EI_STATE: complete for two versions is good here too.
	for i in "${!EI_RECORDS[@]}"; do
		[ -d "${CY_MODULES}/${EI_VERSIONS[i]}" ] || continue
		[ -z "${initrd}" ] ||
			elilo_same "${initrd}" "${CY_BOOT}/initrd-${EI_VERSIONS[i]}.img" || continue
		return 1
	done
}

# elilo_copy_possible - succeed when the files of the default image are such that
# they could be replaced, whatever is in them: the conditions of the copy (D38)
# that hold or not before a run. Else return 1, with the reason in EF_WHY.
elilo_copy_possible() {
	local image=${EC_IMAGE[EC_DEFAULT]} initrd=${EC_INITRD[EC_DEFAULT]}
	local file name device i
	EF_WHY=""
	elilo_esp_mount
	# The file system is read-only after an error, and the mount is not.
	case ",${EL_OPTIONS}," in
	*,ro,*) EF_WHY="/boot/efi is mounted read-only" ;;
	*,rw,*) ;;
	*) EF_WHY="it is not known whether /boot/efi can be written" ;;
	esac
	[ -z "${EF_WHY}" ] || return 1

	device=$(stat -c %d -- "${CY_BOOT}/efi" 2>/dev/null)
	for file in "${image}" "${initrd}"; do
		[ -n "${file}" ] || continue
		# A file that is not there yet is no link or directory to warn of. With a
		# version in its name the version is the reason: the copy is to a new name.
		if [ ! -e "${file}" ] && [ ! -L "${file}" ] && ! elilo_has_version "${file}"; then
			EF_WHY="${file##*/} is not there yet: slack-update only replaces files that are there"
			return 1
		elif [ -e "${file}" ] || [ -L "${file}" ]; then
			if [ ! -f "${file}" ] || [ -L "${file}" ] || [ -z "${device}" ] ||
				[ "$(stat -c %d -- "${file}" 2>/dev/null)" != "${device}" ]; then
				EF_WHY="${file##*/} is not a file of the EFI partition"
				return 1
			fi
		fi
		# The ELILO directory stays, so a version in its name is no matter.
		if elilo_has_version "${file}"; then
			case "${file}" in
			"${EL_DIR}"/*) name=${file#"${EL_DIR}/"} ;;
			*) name=${file#"${CY_BOOT}/efi/"} ;;
			esac
			EF_WHY="${name} has a version in its name"
			return 1
		fi
	done

	elilo_fold "${image}"
	image=${EL_FOLDED}
	elilo_fold "${initrd}"
	initrd=${EL_FOLDED}
	for i in "${!EC_IMAGE[@]}"; do
		elilo_fold "${EC_IMAGE[i]}"
		file=${EL_FOLDED}
		elilo_fold "${EC_INITRD[i]}"
		[ "${file}" != "${image}" ] || [ "${EL_FOLDED}" != "${initrd}" ] || continue
		# Neither of its files may be one of the two.
		for name in "${file}" "${EL_FOLDED}"; do
			if [ -n "${name}" ] && { [ "${name}" = "${image}" ] || [ "${name}" = "${initrd}" ]; }; then
				EF_WHY="another entry of ${EC_NAME} has one of its files with another one"
				return 1
			fi
		done
	done
}

# elilo_readable - succeed when this user can read what elilo_follow reads; what
# is not there does not count. The files of root may be closed to others, and a
# file that is not seen must not be taken for one that is not there.
elilo_readable() {
	local path version file
	for path in "${CY_STATE_DIR}" "${CY_PKG_DB}" "${CY_SLACKPKG_LIB}" "${CY_MODULES}"; do
		[ ! -d "${path}" ] || { [ -r "${path}" ] && [ -x "${path}" ]; } || return 1
	done
	for path in "${CY_STATE_DIR}/run-state" "${CY_STOCK_LIST}" "${CY_MOUNTINFO}" \
		"${CY_CMDLINE}" "${EC_IMAGE[EC_DEFAULT]}" "${EC_INITRD[EC_DEFAULT]}" \
		"${CY_PKG_DB}"/*; do
		[ ! -e "${path}" ] || [ -r "${path}" ] || return 1
	done
	while IFS=$'\t' read -r path version file; do
		for path in "${file}" "${CY_BOOT}/initrd-${version}.img"; do
			[ ! -e "${path}" ] || [ -r "${path}" ] || return 1
		done
	done < <(elilo_kernels)
}

# elilo_quote TEXT - set EL_QUOTED to TEXT as one word for the shell, which is
# TEXT itself when it is plain. A blank in it has a backslash before it or is
# \x20, so a word between two blanks is never found in it: it can be cut out of a
# point of the check by the words around it. Nor is the "; " between points.
elilo_quote() {
	printf -v EL_QUOTED '%q' "$1"
	case "${EL_QUOTED}" in
	"\$'"*) EL_QUOTED=${EL_QUOTED// /"\x20"} ;;
	esac
}

# elilo_quoted_dir WORD - set EL_QUOTED to the directory of the file WORD, both as
# elilo_quote gives them.
elilo_quoted_dir() {
	EL_QUOTED=${1%/*}
	case "$1" in
	"\$'"*) EL_QUOTED+="'" ;;
	esac
}

# elilo_quoted_base WORD - the same for its name without the directory.
elilo_quoted_base() {
	EL_QUOTED=${1##*/}
	case "$1" in
	"\$'"*) EL_QUOTED="\$'${EL_QUOTED}" ;;
	esac
}

# What the user can do by hand is printed for the screen, or with ADVICE_FILE=1 for
# kernel-by-hand.txt, which can be pasted: there a command is a line of its own, and
# all else is a comment. The functions below decide which is which, not the reader
# of a line. ADVICE_FAILED is 1 after something that could not be written.
ADVICE_FILE=0
ADVICE_FAILED=0

# advice_command TEXT - print a command.
advice_command() {
	if [ "${ADVICE_FILE}" -eq 1 ]; then
		printf '%s\n' "$1" || ADVICE_FAILED=1
	else
		printf '  %s\n' "$1"
	fi
}

# advice_asks TEXT - print a command that asks questions: what is pasted after it would
# be the answers.
advice_asks() {
	[ "${ADVICE_FILE}" -eq 0 ] ||
		advice_text "The next command asks questions. Run it ALONE, and paste what is below it only after it has ended."
	advice_command "$1"
}

# advice_text TEXT - print a line of text.
advice_text() {
	if [ "${ADVICE_FILE}" -eq 1 ]; then
		printf '# %s\n' "${1//[[:cntrl:]]/"?"}" || ADVICE_FAILED=1
	else
		printf '  %s\n' "$1"
	fi
}

# advice_about TEXT - print a line of text about the command before it.
advice_about() {
	if [ "${ADVICE_FILE}" -eq 1 ]; then
		advice_text "$1"
	else
		printf '    %s\n' "$1"
	fi
}

# ADVICE_UPGRADE is the command of the run, "slack-update upgrade" or "slack-update
# upgrade --sudo", when it is known; the root phase does not know it.
ADVICE_UPGRADE=""

# advice_again - set ADVICE_AGAIN to the words that say how to run slack-update upgrade
# again: as the user, which in kernel-by-hand.txt, for a shell of root, is text. And
# ADVICE_CHECK to the sentence that says to do so before the restart: a run after
# failed or declined checks the kernel whatever it upgrades (cycle_kernel_owed).
advice_again() {
	if [ -n "${ADVICE_UPGRADE}" ]; then
		ADVICE_AGAIN="${ADVICE_UPGRADE} again, as yourself and not as root"
	else
		ADVICE_AGAIN="slack-update upgrade again, as yourself and not as root (with --sudo when you use sudo)"
	fi
	ADVICE_CHECK="When you are done, and before you restart the machine, run ${ADVICE_AGAIN}: it checks the kernel again."
}

# The functions that print what to do by hand (elilo_advice, grub_advice) set what is
# said to the user outside of it, as it is not done as root: ADVICE_BEFORE before the
# heading, ADVICE_AFTER after the commands; empty for nothing. ADVICE_KIND is plain
# when ADVICE_AFTER is ADVICE_CHECK, edit when it is about an edit of elilo.conf, said
# when the advice says it otherwise, empty after unchecked; but booted when the files
# of the default entry are those of an installed kernel, and only a restart from it is
# left, and booted-or-copy when the copy of the kernel of Slackware is the other way.
# ADVICE_FOUND is then the version of that kernel. ADVICE_HEADING, when it is not
# empty, takes the place of the heading that the caller gives (advice_block).
ADVICE_BEFORE=""
ADVICE_AFTER=""
ADVICE_KIND=""
ADVICE_FOUND=""
ADVICE_HEADING=""

# advice_line PREFIX TEXT - print a line of text for the user: in the file a comment,
# else with PREFIX before it.
advice_line() {
	if [ "${ADVICE_FILE}" -eq 1 ]; then
		advice_text "$2"
	else
		printf '%s%s\n' "$1" "$2"
	fi
}

# advice_block PREFIX HEADING FUNCTION ARGS... - print what FUNCTION (elilo_advice or
# grub_advice) prints, after ADVICE_BEFORE and HEADING and before ADVICE_AFTER, which
# a first call, that prints nothing, finds out, with ADVICE_HEADING. PREFIX is put
# before the lines of text, HEADING too, as the root phase does on the screen.
advice_block() {
	local prefix=$1 heading=$2
	shift 2
	"$@" >/dev/null
	[ -z "${heading}" ] || [ -z "${ADVICE_HEADING}" ] || heading=${ADVICE_HEADING}
	[ -z "${ADVICE_BEFORE}" ] || advice_line "${prefix}" "${ADVICE_BEFORE}"
	[ -z "${heading}" ] || advice_line "${prefix}" "${heading}"
	"$@"
	[ -z "${ADVICE_AFTER}" ] || advice_line "${prefix}" "${ADVICE_AFTER}"
}

# advice_where FILE - print the line that names kernel-by-hand.txt, FILE. Return 1
# when it is not there or cannot be read.
advice_where() {
	local line words="This text is"
	[ -f "$1" ] && [ -r "$1" ] || return 1
	while IFS= read -r line; do
		case "${line}" in
		"#"*) ;;
		*) words="These commands are" ;;
		esac
	done <"$1"
	printf '%s also in %s\n' "${words}" "$1"
}

# grub_advice POINT... - print what the user can do, as root, about the POINTs of
# the check of GRUB. On the screen the order is that of the summary; in the file it
# is that in which it works: grub.cfg names an initrd only when it is there.
grub_advice() {
	local point initrd=0 modules=0
	for point in "$@"; do
		[[ ${point} != *initrd* ]] || initrd=1
		[[ ${point} != *"is not a directory"* ]] || modules=1
	done
	if [ "${ADVICE_FILE}" -eq 1 ]; then
		[ "${modules}" -eq 0 ] ||
			advice_text "upgradepkg --reinstall with the kernel package brings back its modules"
		if [ "${initrd}" -eq 1 ]; then
			advice_text "geninitrd makes the missing initrd"
			advice_command geninitrd
		fi
		advice_text "update-grub writes grub.cfg again for the installed kernels"
		advice_command update-grub
	else
		printf '  update-grub   writes grub.cfg again for the installed kernels\n'
		[ "${initrd}" -eq 0 ] || printf '  geninitrd     makes the missing initrd\n'
		[ "${modules}" -eq 0 ] ||
			printf '  upgradepkg --reinstall with the kernel package brings back its modules\n'
	fi
	advice_again
	ADVICE_BEFORE="" ADVICE_AFTER=${ADVICE_CHECK} ADVICE_KIND=plain ADVICE_HEADING=""
}

# elilo_advice RESULT POINT... - print what the user can do, as root, about the
# POINTs of the check of ELILO whose result is RESULT (failed, declined or
# unchecked), and set ADVICE_BEFORE, ADVICE_AFTER and ADVICE_KIND (advice_block).
# After failed and declined that is to run slack-update upgrade again; after unchecked
# the next run checks only after a kernel change, so that is not said. The texts are all that the front end has, so the
# points are told by the words that root_elilo_check writes; the paths of those
# that are used here are quoted, and cut out by those words, as they can have
# blanks. A copy is named only where it makes a kernel and an initrd that fit: not
# when the kernel of the package is not there, nor when it is not known.
elilo_advice() {
	ADVICE_BEFORE="" ADVICE_AFTER="" ADVICE_KIND="" ADVICE_FOUND="" ADVICE_HEADING=""
	elilo_advice_text "$@"
	if [ "$1" != unchecked ] && [ -z "${ADVICE_KIND}" ]; then
		advice_again
		ADVICE_AFTER=${ADVICE_CHECK} ADVICE_KIND=plain
	fi
}

# elilo_advice_text RESULT POINT... - what elilo_advice prints. It sets ADVICE_KIND
# and the texts when they are not those of plain.
elilo_advice_text() {
	local result=$1 point word conf="" name package=${RS_ELILO_PACKAGE:-kernel-generic}
	local must=0 system=0 names=0 mount=0 writable=0 gone=0 several=0 reinstall=0
	local copy=1 version=0 space=0 unknown=0 i
	local add="" dir found=0 f_image f_initrd f_kernel f_boot f_version
	local booted='^the default entry of ([^ ]+) boots ([^ ]+)( and ([^ ]+)| without an initrd), the same as ([^ ]+)( and ([^ ]+))? of the installed kernel ([^ ]+) with its modules, but this system was not booted from the default entry$'
	local -a sources=() dests=() links=() initrds=() plain=() notes=() compare=()
	shift
	for point in "$@"; do
		case "${point}" in
		# First, as it has text of the file.
		*" is not understood ("*)
			conf=${point%% is not understood (*}
			conf=${conf%% changed meanwhile: *}
			conf=${conf%% line [0123456789]*} must=1
			;;
		*" changed meanwhile: its default entry names other files")
			conf=${point% changed meanwhile: *} must=1 names=1
			;;
		*" changed meanwhile: its default entry does not start this system any more")
			conf=${point% changed meanwhile: *} must=1 system=1
			;;
		"ELILO is not recognised any more"*) mount=1 must=1 ;;
		"what the default entry of "*)
			conf=${point#what the default entry of }
			conf=${conf% boots is not the kernel of *} must=1
			;;
		"this system was not booted from the default entry of "*)
			conf=${point#this system was not booted from the default entry of } must=1
			;;
		# With what was found (elilo_not_booted), in words without a blank.
		"the default entry of "*", but this system was not booted from the default entry")
			if [[ ${point} =~ ${booted} ]] &&
				{ [ -n "${BASH_REMATCH[4]}" ] || [ -z "${BASH_REMATCH[7]}" ]; } &&
				{ [ -n "${BASH_REMATCH[7]}" ] || [ -z "${BASH_REMATCH[4]}" ]; }; then
				conf=${BASH_REMATCH[1]} f_image=${BASH_REMATCH[2]} f_initrd=${BASH_REMATCH[4]}
				f_kernel=${BASH_REMATCH[5]} f_boot=${BASH_REMATCH[7]} f_version=${BASH_REMATCH[8]}
				found=1
			else
				conf=${point#the default entry of }
				conf=${conf%% boots *} must=1
			fi
			;;
		"the default entry of "*" names no initrd, and there is "*)
			add=${point#* names no initrd, and there is }
			;;
		"the package "*" is not installed any more")
			conf=${point#* whose kernel the default entry of }
			conf=${conf% boots, is not installed any more} must=1 gone=1 copy=0
			;;
		"more than one package called "*) several=1 copy=0 ;;
		"slack-update cannot tell the version of the package "*) reinstall=1 copy=0 ;;
		*" has a version in its name, so "*" must name the new ones"*)
			conf=${point#*" has a version in its name, so "}
			conf=${conf%% must name the new ones*} version=1
			;;
		# The entry names the new files already: a copy without an edit.
		*" has a version in its name") ;;
		*": /boot/efi is mounted read-only"*) writable=1 ;;
		# What could not be removed can follow, in parentheses and quoted.
		*" is not a file of the EFI partition" | *" is not a file of the EFI partition ("*)
			word=${point% is not a file of the EFI partition*}
			plain+=("${word#slack-update does not copy the files: }")
			;;
		# Not there: no link or directory to move away.
		*" is not there yet: slack-update only replaces files that are there" | \
			*" is not there yet: slack-update only replaces files that are there ("*) ;;
		# The name of the file read: elilo.conf or elilo-x86_64.conf.
		*": another entry of "*" has one of its files with another one"*)
			word=${point#*": another entry of "}
			word=${word%%" has one of its files with another one"*}
			notes+=("The other entry of ${word} that names one of these files gets the new one too: look at it first.")
			;;
		*" changed since the beginning of this run")
			word=${point% changed since the beginning of this run}
			notes+=("${word#slack-update does not copy the files: } is not the file that slack-update saw: the command below replaces it, so keep it under another name first when you need it.")
			;;
		*" KiB are needed on /boot/efi and "*) space=1 ;;
		*" are one file")
			links+=("${point%% and *}")
			case "${point%% and *}" in
			*/initrd-*) initrds+=("${point%% and *}") ;;
			*) reinstall=1 copy=0 ;;
			esac
			;;
		*" is not a directory (version "*) reinstall=1 ;;
		*/initrd-*" (version "*)
			word=${point% (version *}
			word=${word% does not exist}
			initrds+=("${word% is empty or not a regular file}")
			;;
		*" (version "*) reinstall=1 copy=0 ;;
		*" is not a copy of "*)
			dests+=("${point%% is not a copy of *}")
			sources+=("${point#* is not a copy of }")
			;;
		*" is not there yet: it must be a copy of "*)
			dests+=("${point%% is not there yet: it must be a copy of *}")
			sources+=("${point#* is not there yet: it must be a copy of }")
			;;
		*) unknown=$((unknown + 1)) ;;
		esac
	done
	# Of other points, such as a check that did not finish, nothing is known.
	[ "${unknown}" -lt "$#" ] || must=1

	# An initrd that has to be made first is in no point about a copy.
	if [ "${#initrds[@]}" -gt 0 ] && [ -n "${RS_ELILO_FILES##*:-}" ]; then
		elilo_quote "${initrds[0]}"
		sources+=("${EL_QUOTED}")
		elilo_quote "${CY_BOOT}/efi${RS_ELILO_FILES#*:}"
		dests+=("${EL_QUOTED}")
	fi

	# What a reader who stops after the commands has to know first. After unchecked
	# it is for the case that comes with the commands.
	if [ "${version}" -eq 1 ] && [ "${copy}" -eq 1 ] && [ "${#sources[@]}" -gt 0 ] &&
		[ "${result}" != unchecked ]; then
		elilo_new_names
		if [ "${EL_KERNEL}" -eq 1 ]; then
			word="the machine would start the old kernel, whose modules are gone"
		else
			word="the machine would start with the old initrd, made for a kernel whose modules are gone"
		fi
		advice_text "Edit ${conf} too, after the commands below: in its default entry, ${EL_EDITS}. Copying alone is not enough: ${word}."
		advice_again
		# The next run follows these names before the restart (elilo_renamed, D41):
		# ok when the copy and the edit are right, failed when a file or a line is
		# not, also when the edit came first and a new file is not there yet (D43),
		# unchecked when the entry names other files.
		ADVICE_AFTER="When you are done, and before you restart the machine, run ${ADVICE_AGAIN}. If it says ok, the copy and the edit are right, and only the restart is left. If it says failed or unchecked, the copy or the edit is missing: run the cmp commands above again, which must print nothing, and check that the ${EL_LINES} of the default entry of ${conf} ${EL_VERB} ${EL_TEXT}."
		ADVICE_KIND=edit
	fi
	# Of a check that did not finish nothing is known: the run is the simple way.
	if [ "${unknown}" -eq "$#" ] && [ "${result}" != unchecked ]; then
		advice_again
		ADVICE_BEFORE="The simplest is to run ${ADVICE_AGAIN}: it checks the kernel again and offers the copy when it can be made."
		ADVICE_KIND=said
	fi
	if [ "${mount}" -eq 1 ]; then
		advice_command 'mount /boot/efi'
		advice_about 'when it is not mounted; "efibootmgr -v" shows the boot entries, where that of ELILO has to be in BootOrder'
	fi
	if [ "${must}" -eq 1 ]; then
		[ "${names}" -eq 0 ] ||
			advice_text 'The next run of slack-update upgrade looks at the new names. Before the restart:'
		# No point names the file read: either name can be it (fact 220).
		advice_text "The default entry of ${conf:-elilo.conf (elilo-x86_64.conf when it is alone)} must name a kernel that is the same as an installed /boot/vmlinuz-VERSION whose /lib/modules/VERSION is there, and its initrd, when it has one, must be the same as /boot/initrd-VERSION.img."
		[ "${system}" -eq 0 ] ||
			advice_text 'And its root= must be the root file system of this system.'
		advice_text 'The command "cmp FILE1 FILE2" prints nothing when two files are the same.'
	fi
	# What was found, what the restart does, and the commands that show it.
	if [ "${found}" -eq 1 ]; then
		if [ -n "${f_initrd}" ]; then
			advice_text "slack-update compared the files of the default entry of ${conf} with the installed kernel ${f_version}: they are the same, and /lib/modules/${f_version} is there."
		else
			advice_text "slack-update compared the kernel of the default entry of ${conf}, which names no initrd, with the installed kernel ${f_version}: it is the same, and /lib/modules/${f_version} is there."
		fi
		advice_text "What slack-update cannot know before a restart is that this entry starts this system: ELILO starts its default entry, and its root= (in its append= line, or on a line of its own) must be the root file system of this system."
		# Then elilo_booted succeeds, so no run makes this point; what a run says
		# then depends on whether its check is owed and on a kernel change.
		word="After a restart from that entry, slack-update sees that this system was booted from it, and its runs do not say unchecked for this again."
		ADVICE_KIND=booted
		# With a copy below, the restart is not the one thing left.
		if [ "${copy}" -eq 1 ] && [ "${#sources[@]}" -gt 0 ]; then
			ADVICE_KIND=booted-or-copy
		else
			word="So restart the machine. ${word}"
		fi
		advice_text "${word}"
		advice_text "To see for yourself that the files are the same:"
		advice_command "cmp ${f_image} ${f_kernel}"
		[ -z "${f_initrd}" ] || advice_command "cmp ${f_initrd} ${f_boot}"
		advice_about "these must print nothing: cmp prints nothing when two files are the same"
		ADVICE_FOUND=${f_version}
		ADVICE_HEADING="What slack-update found about the kernel that ELILO boots:"
	fi
	[ "${writable}" -eq 0 ] || advice_command 'mount -o remount,rw /boot/efi'
	if [ "${space}" -eq 1 ]; then
		advice_command 'df -h /boot/efi'
		advice_about 'shows the free space: make room there first, or the copy ends half way'
	fi
	if [ "${gone}" -eq 1 ]; then
		advice_asks "slackpkg install ${package}"
		advice_about 'installs the package again; so does installpkg with the file of the package'
	fi
	if [ "${several}" -eq 1 ]; then
		advice_command "ls -d ${CY_PKG_DB}/${package}-*"
		advice_about 'shows the packages: remove the one that you do not want, with removepkg and its whole name'
	fi
	for name in "${links[@]}"; do
		advice_text "${name} is a link to the EFI partition, and has to be a file of its own: remove the link first."
	done
	if [ "${reinstall}" -eq 1 ]; then
		advice_asks "slackpkg reinstall ${package}"
		advice_about 'brings back its kernel and its modules; so does upgradepkg --reinstall with the file of the package'
	fi
	for name in "${initrds[@]}"; do
		word=${name##*/initrd-}
		elilo_quote "${name%/*}/vmlinuz-${word%.img}"
		advice_command "geninitrd ${EL_QUOTED}"
		advice_about "makes ${name}"
	done
	if [ "${copy}" -eq 0 ]; then
		if [ "${result}" != unchecked ]; then
			advice_again
			ADVICE_AFTER="Then, before you restart the machine, run ${ADVICE_AGAIN}: it checks the kernel again and offers the copy."
			ADVICE_KIND=said
		fi
		return 0
	fi
	[ "${#sources[@]}" -gt 0 ] || return 0

	if [ "${result}" = unchecked ]; then
		advice_text 'In case it should follow the kernel of Slackware, copy it there:'
		if [ "${version}" -eq 1 ]; then
			elilo_new_names
			advice_text "In that case, edit ${conf} too, after the commands below: in its default entry, ${EL_EDITS}. Copying alone is not enough: ELILO would go on starting what it starts now."
		fi
	fi
	if [ -n "${add}" ]; then
		word=${add#no }
		advice_text "That entry names no initrd, and the kernel of Slackware may need one: without it the machine may not start. In that case copy the initrd too, and add the line initrd=${word##*/} below its image= line in ${conf}."
	fi
	# Right before the commands, as these can be all that is read.
	for name in "${plain[@]}"; do
		advice_text "When ${name} on the EFI partition is a link or a directory, move it away first. cp would write through the link, or into the directory, and cmp would then show no difference with the file behind a link."
	done
	for name in "${notes[@]}"; do
		advice_text "${name}"
	done
	if [ "${result}" = unchecked ] && [ "${version}" -eq 0 ]; then
		advice_text "These commands replace files that can be your own, such as a kernel or an initrd that you put there yourself: keep them under other names first when you need them."
	fi
	for i in "${!sources[@]}"; do
		if [ "${version}" -eq 1 ]; then
			elilo_quoted_dir "${dests[i]}"
			dir=${EL_QUOTED}
			advice_command "cp ${sources[i]} ${dir}/"
			elilo_quoted_base "${sources[i]}"
			compare+=("cmp ${sources[i]} ${dir}/${EL_QUOTED}")
		else
			advice_command "cp ${sources[i]} ${dests[i]}"
			compare+=("cmp ${sources[i]} ${dests[i]}")
		fi
	done
	if [ -n "${add}" ]; then
		if [ "${word}" != "${add}" ]; then
			name=${word##*/initrd-}
			advice_command "geninitrd ${word%/*}/vmlinuz-${name%.img}"
			advice_about "makes ${word}"
		fi
		elilo_quoted_dir "${conf}"
		dir=${EL_QUOTED}
		advice_command "cp ${word} ${dir}/"
		elilo_quoted_base "${word}"
		compare+=("cmp ${word} ${dir}/${EL_QUOTED}")
	fi
	advice_command sync
	for name in "${compare[@]}"; do
		advice_command "${name}"
	done
	advice_text 'cmp prints nothing when the files are the same. When it prints something, do not restart the machine: copy again.'
	if [ "${version}" -eq 1 ]; then
		elilo_new_names
		if [ "${#sources[@]}" -eq 1 ]; then
			advice_text "Then edit ${conf}: its default entry must name the new file, ${EL_TEXT}."
		else
			advice_text "Then edit ${conf}: its default entry must name the new files, ${EL_TEXT}."
		fi
	fi
}

# elilo_new_names - about the files that elilo_advice_text copies under their new names
# (its arrays sources and dests): set EL_TEXT to the new names, joined with "and",
# EL_EDITS to what is replaced in which line of the entry, EL_LINES to those lines and
# EL_VERB to "name" or, for one, "names", and EL_KERNEL to 1 when the kernel is one of
# them. A file whose line names the new one already (D41) is copied, not edited: it is
# left out of EL_EDITS and EL_KERNEL.
elilo_new_names() {
	local i line folded
	EL_TEXT="" EL_EDITS="" EL_LINES="" EL_VERB=names EL_KERNEL=0
	for i in "${!sources[@]}"; do
		line=image=
		case "${sources[i]}" in
		*/initrd-*) line=initrd= ;;
		esac
		EL_TEXT+="${EL_TEXT:+ and }${sources[i]##*/}"
		EL_LINES+="${EL_LINES:+ and }${line}"
		elilo_fold "${dests[i]##*/}"
		folded=${EL_FOLDED}
		elilo_fold "${sources[i]##*/}"
		[ "${folded}" != "${EL_FOLDED}" ] || continue
		[ "${line}" = initrd= ] || EL_KERNEL=1
		EL_EDITS+="${EL_EDITS:+ and }${dests[i]##*/} with ${sources[i]##*/} (${line} line)"
	done
	EL_EDITS="replace ${EL_EDITS}"
	if [ "${#sources[@]}" -eq 1 ]; then
		EL_LINES+=" line"
	else
		EL_LINES+=" lines" EL_VERB=name
	fi
}
