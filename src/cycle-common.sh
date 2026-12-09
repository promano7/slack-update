# slack-update - shared code of the slackpkg cycle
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
# into slack-update-root at their cycle-common marker line.

# shellcheck disable=SC2034 # the CY_ and PK_ variables set here are read
# by slack-update and slack-update-root, which this file is built into.

# Build-time constants. Only "make check-root" fills them, to build a root
# phase whose paths all lie under a separate test root.
CY_BUILT_TEST_ROOT=""
CY_BUILT_UPDATE_GRUB=""

# The first field of a stock line of pkglist (D28), an extended regular
# expression: the directories of a Slackware mirror. A repository of slackpkg+,
# or any other first field, is not stock, whatever the variant is now, as
# pkglist is rewritten only by "slackpkg update".
CY_STOCK_FIRST='^(slackware|slackware64|extra|pasture|patches|testing)$'

cycle_common_loaded() {
	return 0
}

# cycle_config - resolve every external command and path of the cycle into
# the CY_* variables. The SLACK_UPDATE_* overrides are read only in test mode
# (SLACK_UPDATE_TEST_MODE=1), and never when the real user is root.
cycle_config() {
	CY_TEST=0
	if [ "${SLACK_UPDATE_TEST_MODE:-}" = 1 ] && [ "${EUID}" -ne 0 ]; then
		CY_TEST=1
	fi

	CY_ROOT=${CY_BUILT_TEST_ROOT}
	CY_SLACKPKG=/usr/sbin/slackpkg
	CY_SU=/bin/su
	CY_SUDO=/usr/bin/sudo
	CY_TMUX=/usr/bin/tmux
	CY_UPDATE_GRUB=${CY_BUILT_UPDATE_GRUB:-/usr/sbin/update-grub}
	CY_DF=/bin/df
	CY_UNAME=/bin/uname
	CY_SCRIPT=/usr/bin/script
	CY_FLOCK=/usr/bin/flock
	CY_FLATPAK=/usr/bin/flatpak
	CY_FLATPAK_TIMEOUT=120
	CY_SBOPKG=/usr/sbin/sbopkg
	CY_SBO_TIMEOUT=120
	CY_SBO_DEADLINE=300
	CY_CSB_URL=https://github.com/CinnamonSlackBuilds/csb
	CY_CSB_TIMEOUT=60
	CY_CSB_DEADLINE=120
	CY_UPGRADEPKG=/sbin/upgradepkg
	CY_PGREP=/usr/bin/pgrep
	CY_LOCK_DIR=/var/lock
	if [ -n "${CYCLE_ROOT_PHASE+x}" ]; then
		CY_ROOT_PHASE=${CYCLE_ROOT_PHASE}
	fi

	if [ "${CY_TEST}" -eq 1 ]; then
		CY_ROOT=${SLACK_UPDATE_ROOT:-${CY_ROOT}}
		CY_SLACKPKG=${SLACK_UPDATE_SLACKPKG:-${CY_SLACKPKG}}
		CY_SU=${SLACK_UPDATE_SU:-${CY_SU}}
		CY_SUDO=${SLACK_UPDATE_SUDO:-${CY_SUDO}}
		CY_TMUX=${SLACK_UPDATE_TMUX:-${CY_TMUX}}
		CY_UPDATE_GRUB=${SLACK_UPDATE_UPDATE_GRUB:-${CY_UPDATE_GRUB}}
		CY_DF=${SLACK_UPDATE_DF:-${CY_DF}}
		CY_UNAME=${SLACK_UPDATE_UNAME:-${CY_UNAME}}
		CY_SCRIPT=${SLACK_UPDATE_SCRIPT:-${CY_SCRIPT}}
		CY_FLATPAK=${SLACK_UPDATE_FLATPAK:-${CY_FLATPAK}}
		CY_FLATPAK_TIMEOUT=${SLACK_UPDATE_FLATPAK_TIMEOUT:-${CY_FLATPAK_TIMEOUT}}
		CY_SBOPKG=${SLACK_UPDATE_SBOPKG:-${CY_SBOPKG}}
		CY_SBO_TIMEOUT=${SLACK_UPDATE_SBO_TIMEOUT:-${CY_SBO_TIMEOUT}}
		CY_SBO_DEADLINE=${SLACK_UPDATE_SBO_DEADLINE:-${CY_SBO_DEADLINE}}
		CY_CSB_URL=${SLACK_UPDATE_CSB_URL:-${CY_CSB_URL}}
		CY_CSB_TIMEOUT=${SLACK_UPDATE_CSB_TIMEOUT:-${CY_CSB_TIMEOUT}}
		CY_CSB_DEADLINE=${SLACK_UPDATE_CSB_DEADLINE:-${CY_CSB_DEADLINE}}
		CY_UPGRADEPKG=${SLACK_UPDATE_UPGRADEPKG:-${CY_UPGRADEPKG}}
		CY_PGREP=${SLACK_UPDATE_PGREP:-${CY_PGREP}}
		CY_LOCK_DIR=${SLACK_UPDATE_LOCK_DIR:-${CY_LOCK_DIR}}
		if [ -n "${CY_ROOT_PHASE+x}" ]; then
			CY_ROOT_PHASE=${SLACK_UPDATE_ROOT_PHASE:-${CY_ROOT_PHASE}}
		fi
	fi

	# A prefix of "/" is the empty prefix.
	while [ "${CY_ROOT%/}" != "${CY_ROOT}" ]; do
		CY_ROOT=${CY_ROOT%/}
	done
	CY_ETC=${CY_ROOT}/etc
	CY_SBO_ETC=${CY_ETC}/sbopkg
	CY_PKG_DB=${CY_ROOT}/var/lib/pkgtools/packages
	CY_SLACKPKG_LIB=${CY_ROOT}/var/lib/slackpkg
	CY_STATE_DIR=${CY_ROOT}/var/lib/slack-update
	CY_CSB_DIR=${CY_STATE_DIR}/csb
	CY_CSB_WORK=${CY_STATE_DIR}/csb-work
	CY_CSB_BUILT=${CY_STATE_DIR}/csb-built
	CY_STOCK_LIST=${CY_SLACKPKG_LIB}/pkglist
	CY_REMOVED_DB=${CY_ROOT}/var/log/pkgtools/removed_packages
	CY_LOG_DIR=${CY_ROOT}/var/log/slack-update
	CY_BOOT=${CY_ROOT}/boot
	CY_MODULES=${CY_ROOT}/lib/modules
	CY_FUNCTIONS_D=${CY_ROOT}/usr/libexec/slackpkg/functions.d
	CY_EFIVARS=${CY_ROOT}/sys/firmware/efi/efivars
	CY_MOUNTINFO=${CY_ROOT}/proc/self/mountinfo
	CY_DISK=${CY_ROOT}/dev/disk
	CY_CMDLINE=${CY_ROOT}/proc/cmdline
}

# cycle_print_config - print the resolved configuration, one NAME=value line
# each. Behind the hidden command --print-config, for the tests.
cycle_print_config() {
	local name
	for name in CY_TEST CY_ROOT CY_SLACKPKG CY_SU CY_SUDO CY_TMUX CY_UPDATE_GRUB \
		CY_DF CY_UNAME CY_SCRIPT CY_FLOCK CY_FLATPAK CY_SBOPKG CY_LOCK_DIR CY_ETC \
		CY_SBO_ETC CY_PKG_DB CY_CSB_URL CY_UPGRADEPKG CY_PGREP CY_CSB_DIR CY_CSB_WORK \
		CY_CSB_BUILT CY_STOCK_LIST CY_REMOVED_DB \
		CY_SLACKPKG_LIB CY_STATE_DIR CY_LOG_DIR CY_BOOT CY_MODULES \
		CY_FUNCTIONS_D CY_EFIVARS CY_MOUNTINFO CY_DISK CY_CMDLINE; do
		printf '%s=%s\n' "${name}" "${!name}"
	done
	if [ -n "${CY_ROOT_PHASE+x}" ]; then
		printf 'CY_ROOT_PHASE=%s\n' "${CY_ROOT_PHASE}"
	fi
}

# cycle_euid - the effective user id; SLACK_UPDATE_EUID stands in for it in
# test mode only.
cycle_euid() {
	if [ "${CY_TEST}" -eq 1 ] && [ -n "${SLACK_UPDATE_EUID+x}" ]; then
		printf '%s\n' "${SLACK_UPDATE_EUID}"
	else
		printf '%s\n' "${EUID}"
	fi
}

# cycle_env_refusal - print the reason and return 1 when the effective user
# is root and a SLACK_UPDATE_* variable is set, or when the root phase runs
# without root and outside test mode. Return 0 otherwise.
cycle_env_refusal() {
	local euid name
	euid=$(cycle_euid)
	if [ "${euid}" = 0 ]; then
		# Builtins only: this runs as root before the environment is cleaned.
		name=""
		while IFS= read -r name; do
			break
		done < <(compgen -v SLACK_UPDATE_)
		if [ -n "${name}" ]; then
			printf 'slack-update: refusing to run as root with %s set in the environment\n' \
				"${name}"
			return 1
		fi
	elif [ "${CY_TEST}" -eq 0 ] && [ "${PROGRAM_NAME}" = "slack-update-root" ]; then
		printf 'slack-update: %s needs root\n' "${PROGRAM_NAME}"
		return 1
	fi
	return 0
}

# cycle_term_value VALUE - print VALUE when it can be a terminal type (letters,
# digits and . _ + -), else vt100.
cycle_term_value() {
	case "$1" in
	"" | *[!A-Za-z0-9._+-]*) printf 'vt100\n' ;;
	*) printf '%s\n' "$1" ;;
	esac
}

# cycle_clean_env_ok - succeed when the exported variables are exactly PATH,
# LC_ALL, HOME and TERM with the values of the clean environment, ignoring
# the ones bash creates itself.
cycle_clean_env_ok() {
	local name value have_path=0 have_lc=0 have_home=0 have_term=0
	while IFS= read -r name; do
		value=${!name}
		case "${name}" in
		PWD | OLDPWD | SHLVL | _) ;;
		PATH)
			[ "${value}" = "/usr/sbin:/sbin:/usr/bin:/bin" ] || return 1
			have_path=1
			;;
		LC_ALL)
			[ "${value}" = "C" ] || return 1
			have_lc=1
			;;
		HOME)
			[ "${value}" = "/root" ] || return 1
			have_home=1
			;;
		TERM)
			[ "$(cycle_term_value "${value}")" = "${value}" ] || return 1
			have_term=1
			;;
		*) return 1 ;;
		esac
	done < <(compgen -e)
	# An exported function is part of the caller's environment too.
	while IFS= read -r name; do
		return 1
	done < <(declare -Fx)
	[ $((have_path + have_lc + have_home + have_term)) -eq 4 ]
}

# cycle_pkg_split RECORD - split a package record name into PK_NAME,
# PK_VERSION, PK_ARCH, PK_BUILD and PK_TAG by taking the last three "-"
# fields from the right. PK_TAG is the part of the build field after its
# leading digits (empty for a stock package).
cycle_pkg_split() {
	local rest=$1
	PK_BUILD=${rest##*-}
	rest=${rest%-*}
	PK_ARCH=${rest##*-}
	rest=${rest%-*}
	PK_VERSION=${rest##*-}
	PK_NAME=${rest%-*}
	PK_TAG=${PK_BUILD#"${PK_BUILD%%[!0-9]*}"}
}

# cycle_installed_release - print the installed release from os-release:
# "current" for VERSION_CODENAME=current, the VERSION_ID for
# VERSION_CODENAME=stable, nothing otherwise. The file is read, not sourced.
cycle_installed_release() {
	local line key value codename="" version_id=""
	[ -r "${CY_ETC}/os-release" ] || return 0
	while IFS= read -r line || [ -n "${line}" ]; do
		key=${line%%=*}
		value=${line#*=}
		value=${value#\"}
		value=${value%\"}
		case "${key}" in
		VERSION_CODENAME) codename=${value} ;;
		VERSION_ID) version_id=${value} ;;
		esac
	done <"${CY_ETC}/os-release"
	case "${codename}" in
	current) printf 'current\n' ;;
	stable) [ -z "${version_id}" ] || printf '%s\n' "${version_id}" ;;
	esac
}

# cycle_mirror_lines - print the mirror lines of slackpkg, read as
# /usr/sbin/slackpkg reads them: leading and trailing blanks removed, lines
# with a blank inside dropped, only known URI schemes kept, and the line
# ended by exactly one slash.
cycle_mirror_lines() {
	local line
	[ -r "${CY_ETC}/slackpkg/mirrors" ] || return 0
	while IFS= read -r line || [ -n "${line}" ]; do
		line=${line#"${line%%[![:space:]]*}"}
		line=${line%"${line##*[![:space:]]}"}
		# As slackpkg does: a line with a blank inside is dropped (so a
		# trailing comment drops the whole line), and only a line that
		# starts with a known scheme counts.
		case "${line}" in
		*[[:blank:]]*) ;;
		file://* | cdrom://* | local://* | http://* | https://* | ftp://* | ftps://*)
			# Trailing slashes become exactly one.
			while [ "${line%/}" != "${line}" ]; do
				line=${line%/}
			done
			printf '%s/\n' "${line}"
			;;
		esac
	done <"${CY_ETC}/slackpkg/mirrors"
}

# cycle_mirror_release URL - the release slackpkg reads from a mirror URL
# (fact 61): the text after the last "-", without its final character.
cycle_mirror_release() {
	local tail=${1##*-}
	printf '%s\n' "${tail%?}"
}

# cycle_grub_files - succeed when the files of GRUB on EFI are there.
cycle_grub_files() {
	local file
	[ -e "${CY_BOOT}/grub/grub.cfg" ] || return 1
	for file in "${CY_BOOT}"/efi/EFI/*/grubx64.efi; do
		[ ! -e "${file}" ] || return 0
	done
	return 1
}

# cycle_bootloader - print grub-efi, elilo-efi, several (more than one boot
# loader that may be the one used) or unknown. With an ELILO configuration on
# the EFI partition elilo_find decides (D36).
# shellcheck disable=SC2153 # EL_STATE is set by the elilo_ functions of elilo-common.sh
cycle_bootloader() {
	elilo_find
	if [ "${EL_STATE}" != absent ]; then
		printf '%s\n' "${EL_STATE}"
	elif ! cycle_grub_files; then
		printf 'unknown\n'
	elif [ -e "${CY_ETC}/lilo.conf" ]; then
		printf 'several\n'
	else
		printf 'grub-efi\n'
	fi
}

# cycle_variant - print plain when the *.sh files of slackpkg's functions.d
# are exactly those the installed slackpkg package lists, slackpkg+ when
# slackpkgplus.sh is there, else unknown:<first unexpected file name>.
cycle_variant() {
	local record listed="" line in_list=0 file name
	[ -e "${CY_FUNCTIONS_D}/slackpkgplus.sh" ] && {
		printf 'slackpkg+\n'
		return 0
	}
	for record in "${CY_PKG_DB}"/slackpkg-*; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		[ "${PK_NAME}" = slackpkg ] || continue
		in_list=0
		while IFS= read -r line || [ -n "${line}" ]; do
			if [ "${in_list}" -eq 1 ]; then
				case "${line}" in
				usr/libexec/slackpkg/functions.d/*.sh)
					listed="${listed}
${line##*/}"
					;;
				esac
			elif [ "${line}" = "FILE LIST:" ]; then
				in_list=1
			fi
		done <"${record}"
	done
	for file in "${CY_FUNCTIONS_D}"/*.sh; do
		[ -e "${file}" ] || continue
		name=${file##*/}
		case "${listed}" in
		*"
${name}"*) ;;
		*)
			printf 'unknown:%s\n' "${name}"
			return 0
			;;
		esac
	done
	printf 'plain\n'
}

# cycle_gate [BOOTLOADER] - compare the machine with the support table (release
# current, bootloader grub-efi or elilo-efi, variant plain). Print one line per
# mismatch, naming the value found. Return 0 when the row matches. BOOTLOADER is
# what cycle_bootloader printed, for a caller that has to know what was accepted.
cycle_gate() {
	local ok=0 installed mirror_release bootloader variant count=0 url="" line

	installed=$(cycle_installed_release)
	if [ -z "${installed}" ]; then
		printf 'installed release is unknown (/etc/os-release); only current is supported\n'
		ok=1
	elif [ "${installed}" != current ]; then
		printf 'installed release is %s; only current is supported\n' "${installed}"
		ok=1
	fi

	while IFS= read -r line; do
		count=$((count + 1))
		url=${line}
	done < <(cycle_mirror_lines)
	if [ "${count}" -ne 1 ]; then
		printf 'mirror release could not be read (%s usable mirror lines); only current is supported\n' \
			"${count}"
		ok=1
	else
		mirror_release=$(cycle_mirror_release "${url}")
		if [ "${mirror_release}" != current ]; then
			printf 'mirror release is %s; only current is supported\n' "${mirror_release}"
			ok=1
		fi
	fi

	bootloader=${1:-}
	[ -n "${bootloader}" ] || bootloader=$(cycle_bootloader)
	case "${bootloader}" in
	grub-efi | elilo-efi) ;;
	*)
		printf 'bootloader is %s; only grub-efi and elilo-efi are supported\n' "${bootloader}"
		ok=1
		;;
	esac

	variant=$(cycle_variant)
	if [ "${variant}" != plain ]; then
		printf 'slackpkg variant is %s; only plain is supported\n' "${variant}"
		ok=1
	fi
	return "${ok}"
}

# cycle_root_owned_ok PATH - succeed when PATH exists, is not a symbolic link,
# is owned by the effective user and is not writable by group or others. In
# the real system that user is root, so the root phase touches only what no
# normal user can change.
cycle_root_owned_ok() {
	local mode
	[ -e "$1" ] && [ ! -L "$1" ] && [ -O "$1" ] || return 1
	mode=$(/usr/bin/stat -c '%a' -- "$1") || return 1
	# The last two octal digits are group and others; bit 2 is write.
	mode=${mode: -2}
	case "${mode}" in
	*[2367]*) return 1 ;;
	esac
	return 0
}

# cycle_mode_set MODE PATH - give PATH the octal MODE (three digits) when it
# has another one, with a message when that fails.
cycle_mode_set() {
	local mode
	mode=$(/usr/bin/stat -c '%a' -- "$2") || return 1
	[ "${mode}" != "$1" ] || return 0
	chmod "$1" -- "$2" && return 0
	printf 'slack-update: the mode of %s could not be set to %s\n' "$2" "$1"
	return 1
}

# cycle_lock_held - succeed when a run holds the run lock: the file exists
# and a shared lock on it cannot be taken without waiting. Called by normal
# users; it only opens the file for reading and never creates anything.
cycle_lock_held() {
	local file=${CY_STATE_DIR}/run.lock
	[ -r "${file}" ] || return 1
	! "${CY_FLOCK}" -n -s 9 9<"${file}"
}

# cycle_lock_take - root phase only. Create the state directory (0755) and
# run.lock (0644) when missing, set them to those modes when they have
# another one, so that every user can read the lock, open the lock on
# descriptor 7 and take it exclusively without waiting. Return 1 with a
# message when another process holds it, or when the directory or the file
# could be written by anyone but the effective user.
#
# Descriptor 7 stays open for the rest of the run, and so does the lock. The
# root phase closes it for the long-running children it starts (script with
# slackpkg, update-grub, less), so that a daemon started by a package script
# cannot keep the run lock after the run; slackpkg's own lock in /var/lock
# still keeps two slackpkg runs apart. The short helpers (cp, find, sed ...)
# inherit it and end before the root phase.
cycle_lock_take() {
	local dir=${CY_STATE_DIR} file=${CY_STATE_DIR}/run.lock
	if [ ! -e "${dir}" ]; then
		mkdir -p -m 0755 -- "${dir}" || return 1
	fi
	if ! cycle_root_owned_ok "${dir}"; then
		printf 'slack-update: %s is not owned by the current user or can be written by others\n' \
			"${dir}"
		return 1
	fi
	cycle_mode_set 755 "${dir}" || return 1
	if [ ! -e "${file}" ]; then
		(umask 022 && : >>"${file}") || return 1
	fi
	if ! cycle_root_owned_ok "${file}"; then
		printf 'slack-update: %s is not owned by the current user or can be written by others\n' \
			"${file}"
		return 1
	fi
	cycle_mode_set 644 "${file}" || return 1
	exec 7>>"${file}" || return 1
	if ! "${CY_FLOCK}" -n -x 7; then
		exec 7>&-
		printf 'slack-update: another run or an update check holds the run lock; try again in a minute\n'
		return 1
	fi
	return 0
}

# Keys of run-state, in the order they are written. The names of the steps
# in result_STEP and reason_STEP are update, install_new, upgrade_all,
# clean_system, kernel, sbo, flatpak_system and csb. sbo_counts is
# DONE,FAILED,SOURCE_MISSING,SKIPPED, the number of SBo packages of each
# result. sbo_skip says why the step sbo was skipped after its heading:
# config (the configuration of sbopkg does not fit) or blocked (every update
# is blocked); it is empty in every other case. csb_counts is "DONE FAILED
# SKIPPED", the number of csb packages of each result. csb_skip is graphical
# when the step csb was skipped because the run is not on a text console
# only, config when csb has no branch for the release, else empty.
# blacklist_lost is the number of blacklist lines lost during the run; the
# lines are in the file blacklist-lost of the run directory.
# upgrade_pending is 1 from the moment a run brings new ChangeLog entries
# until a run has finished upgrade-all: slackpkg check-updates cannot tell,
# because update has already brought the local ChangeLog up to date.
# bootloader is grub-efi or elilo-efi, the boot loader of the run; a run of
# 0.1.0 wrote none, on GRUB. elilo_package is the name of the package that the
# default image of ELILO follows, elilo_sums SHA256:SHA256 of its kernel and its
# initrd, - for no initrd, and elilo_files their names, from the root of the EFI
# partition, in the same form; the three are empty when it follows none. These
# four keys are read as empty when they have another form. Each key KEY is read
# into RS_KEY in upper case.
CY_RS_KEYS="state step started ended journal reason last_release_installed
last_release_mirror result_update reason_update result_install_new
reason_install_new result_upgrade_all reason_upgrade_all result_clean_system
reason_clean_system result_kernel reason_kernel result_sbo reason_sbo
sbo_counts sbo_skip result_flatpak_system reason_flatpak_system result_csb
reason_csb csb_counts csb_skip restart_needed dotnew blacklist_lost
upgrade_pending modules_kernels modules_packages bootloader elilo_package
elilo_sums elilo_files"

# The name of a package, and the values of elilo_sums and elilo_files. They are
# spelled out, as A-Z has other letters in some locales.
CY_ALNUM=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789
CY_PACKAGE_RE="^[${CY_ALNUM}][${CY_ALNUM}._+-]*\$"
CY_SUMS_RE='^[0123456789abcdef]{64}:([0123456789abcdef]{64}|-)$'
# ASCII that can be printed, without / : and \.
CY_FILES_RE="(/[][ !\"#\$%&'()*+,;<=>?@^_\`{|}~.${CY_ALNUM}-]+)+"
CY_FILES_RE="^${CY_FILES_RE}:(${CY_FILES_RE}|-)\$"

# cycle_elilo_files_ok VALUE - succeed when VALUE can be that of elilo_files.
cycle_elilo_files_ok() {
	case "$1" in
	*..*) return 1 ;;
	esac
	[[ $1 =~ ${CY_FILES_RE} ]]
}

# cycle_state_clear - empty every RS_* variable.
cycle_state_clear() {
	local key
	for key in ${CY_RS_KEYS}; do
		printf -v "RS_${key^^}" '%s' ""
	done
}

# cycle_state_read - read $CY_STATE_DIR/run-state line by line into the RS_*
# variables; never source it. RS_STATE is none when there is no file and
# damaged for a file that is unreadable, has a repeated key, a carriage
# return, a line without "=", a missing or different format, or an unknown
# state. Unknown keys are ignored, so a later writer of format 1 may add some.
cycle_state_read() {
	local file=${CY_STATE_DIR}/run-state line key value format="" known
	local -A seen=()
	cycle_state_clear
	if [ ! -e "${file}" ]; then
		RS_STATE=none
		return 0
	fi
	if [ ! -f "${file}" ] || [ ! -r "${file}" ]; then
		cycle_state_clear
		RS_STATE=damaged
		return 0
	fi
	while IFS= read -r line || [ -n "${line}" ]; do
		case "${line}" in
		*$'\r'* | "") cycle_state_clear; RS_STATE=damaged; return 0 ;;
		*=*) ;;
		*) cycle_state_clear; RS_STATE=damaged; return 0 ;;
		esac
		key=${line%%=*}
		value=${line#*=}
		if ! [[ ${key} =~ ^[a-z0-9_]+$ ]]; then
			cycle_state_clear
			RS_STATE=damaged
			return 0
		fi
		if [ -n "${seen[${key}]+x}" ]; then
			cycle_state_clear
			RS_STATE=damaged
			return 0
		fi
		seen[${key}]=1
		if [ "${key}" = format ]; then
			format=${value}
			continue
		fi
		for known in ${CY_RS_KEYS}; do
			if [ "${known}" = "${key}" ]; then
				printf -v "RS_${key^^}" '%s' "${value}"
				break
			fi
		done
	done <"${file}"
	case "${format}:${RS_STATE}" in
	1:in-progress | 1:completed | 1:completed-with-warnings | 1:failed | 1:cancelled) ;;
	*)
		cycle_state_clear
		RS_STATE=damaged
		;;
	esac
	[[ ${RS_ELILO_PACKAGE} =~ ${CY_PACKAGE_RE} ]] || RS_ELILO_PACKAGE=""
	[[ ${RS_ELILO_SUMS} =~ ${CY_SUMS_RE} ]] || RS_ELILO_SUMS=""
	cycle_elilo_files_ok "${RS_ELILO_FILES}" || RS_ELILO_FILES=""
	case "${RS_BOOTLOADER}" in
	grub-efi | elilo-efi) ;;
	*) RS_BOOTLOADER="" ;;
	esac
	return 0
}

# cycle_state_write KEY=VALUE... - merge the arguments into the RS_* values
# read last, and write the whole file: to run-state.tmp.PID, then renamed,
# mode 0644. Root phase only. Return 1 and write nothing for an unknown key,
# a value with a newline or a carriage return, or a state directory that is
# not owned by the effective user or can be written by others. Unless it is for an
# argument, the RS_* values have the arguments after a write that failed too, so that
# a later one has them.
# No signal may lose a result: the file is written by a subshell that ignores them,
# also for its commands, and again when one came just before it did.
cycle_state_write() {
	local arg key known found try rc=1
	for arg in "$@"; do
		key=${arg%%=*}
		case "${arg}" in
		*=*) ;;
		*) return 1 ;;
		esac
		case "${arg#*=}" in
		*$'\n'* | *$'\r'*) return 1 ;;
		esac
		found=0
		for known in ${CY_RS_KEYS}; do
			[ "${known}" = "${key}" ] && found=1
		done
		[ "${found}" -eq 1 ] || return 1
	done
	for arg in "$@"; do
		key=${arg%%=*}
		printf -v "RS_${key^^}" '%s' "${arg#*=}"
	done
	for try in 1 2 3 4 5; do
		# The shell would say that the subshell was ended; what it writes is kept.
		{
			(
				trap '' INT TERM HUP
				cycle_state_file
			) 2>&3 3>&-
		} 3>&2 2>/dev/null
		rc=$?
		[ "${rc}" -gt 128 ] || break
	done
	[ "${rc}" -eq 0 ]
}

# cycle_state_file - write the RS_* values to run-state, for cycle_state_write.
cycle_state_file() {
	local dir=${CY_STATE_DIR} key known tmp
	cycle_root_owned_ok "${dir}" || return 1
	tmp=${dir}/run-state.tmp.$$
	(
		umask 022
		printf 'format=1\n'
		for key in ${CY_RS_KEYS}; do
			known=RS_${key^^}
			[ -z "${!known}" ] || printf '%s=%s\n' "${key}" "${!known}"
		done
	) >"${tmp}" || {
		rm -f -- "${tmp}"
		return 1
	}
	chmod 0644 -- "${tmp}" && mv -fT -- "${tmp}" "${dir}/run-state" || {
		rm -f -- "${tmp}"
		return 1
	}
}

# cycle_run_interrupted - succeed when the last run is "in progress" and no
# process holds the lock: the run stopped without writing its end.
# cycle_state_read must have been called.
cycle_run_interrupted() {
	[ "${RS_STATE}" = in-progress ] && ! cycle_lock_held
}

# cycle_kernel_owed - set CY_KERNEL_OWED from the run-state read last: why the kernel
# check is owed, empty when it is not. It is owed when the previous run did not
# finish (it may have installed a kernel and never checked it) or when its kernel
# check failed or was declined.
cycle_kernel_owed() {
	CY_KERNEL_OWED=""
	if [ "${RS_STATE}" = in-progress ]; then
		CY_KERNEL_OWED="the previous run did not finish"
	elif [ "${RS_RESULT_KERNEL}" = failed ]; then
		CY_KERNEL_OWED="the kernel and bootloader check of the previous run failed"
	elif [ "${RS_RESULT_KERNEL}" = declined ] && [ "${RS_BOOTLOADER}" = elilo-efi ]; then
		CY_KERNEL_OWED="the copy to the EFI partition was declined in the previous run"
	elif [ "${RS_RESULT_KERNEL}" = declined ]; then
		CY_KERNEL_OWED="update-grub was declined in the previous run"
	fi
}

# cycle_conf_get KEY - print the value of KEY in slackpkg.conf, which slackpkg
# sources as shell; this reads it line by line and understands only the plain
# forms [export ]KEY=VALUE, KEY='VALUE' and KEY="VALUE", each followed at most
# by blanks and a # comment. The last assignment wins. A key that is not set
# prints an empty value. Return 1, printing nothing, when a line assigns the
# key in any other form (the caller must fail closed).
cycle_conf_get() {
	local file=${CY_ETC}/slackpkg/slackpkg.conf line value="" key=$1
	local tail='([[:blank:]]+#.*|[[:blank:]]*)$' sq="'" dq='"'
	local head='^(export[[:blank:]]+)?'"${key}"'='
	local re_plain re_single re_double re_assigns="(^|[^A-Za-z0-9_])${key}[+]?="
	re_plain="${head}([A-Za-z0-9_./:@%+,=-]*)${tail}"
	re_single="${head}${sq}([^${sq}]*)${sq}${tail}"
	# shellcheck disable=SC1003 # a backslash inside single quotes, on purpose
	re_double="${head}${dq}([^${dq}"'$`\\'"]*)${dq}${tail}"
	[ -r "${file}" ] || return 0
	while IFS= read -r line || [ -n "${line}" ]; do
		line=${line#"${line%%[![:space:]]*}"}
		case "${line}" in
		"#"*) continue ;;
		esac
		[[ ${line} =~ ${re_assigns} ]] || continue
		if [[ ${line} =~ ${re_plain} ]]; then
			value=${BASH_REMATCH[2]}
		elif [[ ${line} =~ ${re_single} ]]; then
			value=${BASH_REMATCH[2]}
		elif [[ ${line} =~ ${re_double} ]]; then
			value=${BASH_REMATCH[2]}
		else
			return 1
		fi
	done <"${file}"
	printf '%s\n' "${value}"
}

# cycle_free_kib PATH - print the free KiB on the file system of PATH, or
# of its nearest existing parent when PATH does not exist yet. Fail when
# df gives nothing usable.
cycle_free_kib() {
	local path=$1 line free=""
	while [ ! -e "${path}" ] && [ "${path}" != "/" ] && [ -n "${path}" ]; do
		path=${path%/*}
	done
	[ -n "${path}" ] || path=/
	while IFS= read -r line; do
		# The fourth field; read splits it without expanding wildcards.
		read -r _ _ _ free _ <<<"${line}"
	done < <("${CY_DF}" -Pk "${path}" 2>/dev/null)
	case "${free}" in
	"" | *[!0-9]*) return 1 ;;
	esac
	printf '%s\n' "${free}"
}

# cycle_pf_emit LEVEL CODE MESSAGE - print one finding of the pre-flight and
# remember a block. Every CODE of a warn must also be in ROOT_WARN_CODES of
# src/slack-update-root.in (checked by tests/test-cycle-preflight.sh), and
# is written literally after "cycle_pf_emit warn" so that the test finds it.
cycle_pf_emit() {
	printf '%s\t%s\t%s\n' "$1" "$2" "$3"
	[ "$1" != block ] || CY_PF_BLOCKED=1
}

# cycle_pf_space - the space findings: the lower of the free space in TEMP
# and in the root is checked against both thresholds (KiB).
cycle_pf_space() {
	local temp low="" value path
	if ! temp=$(cycle_conf_get TEMP); then
		cycle_pf_emit block space-block \
			"TEMP in slackpkg.conf is set in a form this tool cannot read"
		return 0
	fi
	temp=${temp:-/var/cache/packages}
	for path in "${CY_ROOT}${temp}" "${CY_ROOT}/"; do
		if ! value=$(cycle_free_kib "${path}"); then
			cycle_pf_emit block space-block "free space of ${path} could not be read"
			return 0
		fi
		if [ -z "${low}" ] || [ "${value}" -lt "${low}" ]; then
			low=${value}
		fi
	done
	if [ "${low}" -lt 5242880 ]; then
		cycle_pf_emit block space-block \
			"only ${low} KiB free in the slackpkg TEMP directory or in /; at least 5242880 KiB are needed"
	elif [ "${low}" -lt 10485760 ]; then
		cycle_pf_emit warn space-warn \
			"only ${low} KiB free in the slackpkg TEMP directory or in /; 10485760 KiB or more is advised"
	fi
}

# cycle_pf_blacklist_gap - warn for the tagged packages that no non-comment
# line of the blacklist, used as an extended regular expression, matches.
cycle_pf_blacklist_gap() {
	local file=${CY_ETC}/slackpkg/blacklist line record name gaps="" covered
	local -a patterns=()
	if [ -r "${file}" ]; then
		while IFS= read -r line || [ -n "${line}" ]; do
			line=${line#"${line%%[![:space:]]*}"}
			line=${line%"${line##*[![:space:]]}"}
			case "${line}" in
			"" | "#"*) ;;
			*) patterns+=("${line}") ;;
			esac
		done <"${file}"
	fi
	for record in "${CY_PKG_DB}"/*; do
		[ -f "${record}" ] || continue
		name=${record##*/}
		cycle_pkg_split "${name}"
		[ -n "${PK_TAG}" ] || continue
		covered=0
		for line in "${patterns[@]}"; do
			if [[ ${name} =~ ${line} ]]; then
				covered=1
				break
			fi
		done
		[ "${covered}" -eq 1 ] || gaps="${gaps:+${gaps} }${name}"
	done
	if [ -n "${gaps}" ]; then
		cycle_pf_emit warn blacklist-gap \
			"no line of the blacklist covers: ${gaps}"
	fi
}

# cycle_kernel_scan [RUNNING] - set CY_KERNEL_KNOWN to the versions in the
# lib/modules/VERSION/ entries of the installed packages that ship
# boot/vmlinuz*, space-separated, in the order found. Return 1, with
# CY_KERNEL_KNOWN incomplete, as soon as one of them is RUNNING; RUNNING empty
# never stops the scan.
cycle_kernel_scan() {
	local running=${1:-} file line in_list
	CY_KERNEL_KNOWN=""
	while IFS= read -r file; do
		in_list=0
		while IFS= read -r line || [ -n "${line}" ]; do
			if [ "${in_list}" -eq 0 ]; then
				[ "${line}" = "FILE LIST:" ] && in_list=1
				continue
			fi
			case "${line}" in
			lib/modules/*/)
				line=${line#lib/modules/}
				line=${line%/}
				case "${line}" in */*) continue ;; esac
				CY_KERNEL_KNOWN="${CY_KERNEL_KNOWN:+${CY_KERNEL_KNOWN} }${line}"
				[ -n "${running}" ] && [ "${line}" = "${running}" ] && return 1
				;;
			esac
		done <"${file}"
	done < <(LC_ALL=C grep -l -E '^boot/vmlinuz' "${CY_PKG_DB}"/* 2>/dev/null)
	return 0
}

# cycle_reboot_pending - succeed when a reboot is pending: the running kernel
# is none of the versions in the lib/modules entries of the installed packages
# that ship boot/vmlinuz*, and there is at least one such version. Set
# CY_KERNEL_RUNNING to the running kernel and CY_KERNEL_KNOWN to the versions
# found (complete only when a reboot is pending).
cycle_reboot_pending() {
	CY_KERNEL_RUNNING=$("${CY_UNAME}" -r)
	cycle_kernel_scan "${CY_KERNEL_RUNNING}" || return 1
	[ -n "${CY_KERNEL_KNOWN}" ]
}

# cycle_kernel_versions - print every installed kernel version, one per line,
# sorted, from the packages that ship boot/vmlinuz*; unlike
# cycle_reboot_pending it does not stop at the running kernel. It sets
# CY_KERNEL_KNOWN too, so call it in a command substitution to keep that.
cycle_kernel_versions() {
	cycle_kernel_scan ""
	[ -n "${CY_KERNEL_KNOWN}" ] || return 0
	# shellcheck disable=SC2086 # the list is split into its versions on purpose
	printf '%s\n' ${CY_KERNEL_KNOWN} | LC_ALL=C sort -u
}

# cycle_pf_reboot - warn when a reboot is pending (cycle_reboot_pending).
cycle_pf_reboot() {
	if cycle_reboot_pending; then
		cycle_pf_emit warn reboot-pending \
			"the running kernel is ${CY_KERNEL_RUNNING}; the installed kernel is ${CY_KERNEL_KNOWN}; a reboot is pending"
	fi
}

# cycle_pf_conf_outdated - repeat the test of system_checkup in slackpkg: the
# version of slackpkg.conf (SLACKCFVERSION, else the "# vX" comment) must be
# the leading characters of the installed slackpkg version, and not empty.
cycle_pf_conf_outdated() {
	local cfv installed="" record line
	if ! cfv=$(cycle_conf_get SLACKCFVERSION); then
		cycle_pf_emit block conf-outdated \
			"SLACKCFVERSION in slackpkg.conf is set in a form this tool cannot read"
		return 0
	fi
	if [ -z "${cfv}" ] && [ -r "${CY_ETC}/slackpkg/slackpkg.conf" ]; then
		while IFS= read -r line || [ -n "${line}" ]; do
			if [[ ${line} =~ \#\ v([0-9.]+) ]]; then
				cfv=${BASH_REMATCH[1]}
				break
			fi
		done <"${CY_ETC}/slackpkg/slackpkg.conf"
	fi
	for record in "${CY_PKG_DB}"/slackpkg-*; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		[ "${PK_NAME}" = slackpkg ] && installed=${PK_VERSION}
	done
	if [ -z "${installed}" ]; then
		cycle_pf_emit block conf-outdated "the installed slackpkg package was not found"
	elif [ -z "${cfv}" ]; then
		# system_checkup refuses an empty version too.
		cycle_pf_emit block conf-outdated \
			"slackpkg.conf has no version (no SLACKCFVERSION and no '# vX' line), so slackpkg would refuse it; run 'slackpkg new-config'"
	elif [ "${cfv}" != "${installed:0:${#cfv}}" ]; then
		cycle_pf_emit block conf-outdated \
			"slackpkg.conf is for version '${cfv}' but slackpkg is ${installed}; run 'slackpkg new-config'"
	fi
}

# cycle_pf_power - info when a power supply of type Mains is offline.
cycle_pf_power() {
	local dir type online
	for dir in "${CY_ROOT}"/sys/class/power_supply/*; do
		[ -r "${dir}/type" ] && [ -r "${dir}/online" ] || continue
		IFS= read -r type <"${dir}/type"
		IFS= read -r online <"${dir}/online"
		if [ "${type}" = Mains ] && [ "${online}" = 0 ]; then
			cycle_pf_emit info battery "the machine is not on AC power"
			return 0
		fi
	done
}

# cycle_pf_elilo MODE - info about the kernel that ELILO boots, only when ELILO is
# the boot loader that is used: what slack-update will not do after a kernel
# change, and that a restart now would boot an old kernel. It is info, so it is
# printed before every question, that of the pending reboot among them, and
# CY_PF_OLD is 1 then. In the mode user nothing is said about files that the user
# cannot read; the root phase says it.
# shellcheck disable=SC2153 # EI_STATE is set by the elilo_ functions of elilo-common.sh
cycle_pf_elilo() {
	local mode=$1 why
	elilo_find
	[ "${EL_STATE}" = elilo-efi ] || return 0
	if ! elilo_conf_read; then
		if [ "${mode}" = user ] && [ -e "${EC_FILE}" ] && [ ! -r "${EC_FILE}" ]; then
			return 0
		fi
		cycle_pf_emit info elilo-conf \
			"${EC_FILE}${EC_LINE:+ line ${EC_LINE}} is not understood (${EC_WHY}); after a kernel change, the copy to the EFI partition is yours"
		return 0
	fi
	[ "${mode}" != user ] || elilo_readable || return 0
	elilo_follow
	why=${EF_WHY}
	if [ -n "${EF_PACKAGE}" ]; then
		if elilo_outdated; then
			CY_PF_OLD=1
			cycle_pf_emit info elilo-old \
				"do not restart the machine yet: ELILO does not boot the installed kernel of the package ${EF_PACKAGE}, and the modules of the kernel that it boots may be gone, so the machine may not start; this run checks it, and offers to copy the installed kernel to the EFI partition when that can be done. If you are asked about a pending reboot, answer yes to go on"
		fi
		elilo_copy_possible && return 0
		why=${EF_WHY}
	elif [ "${EI_STATE}" != complete ]; then
		cycle_pf_emit info elilo-unknown \
			"what ELILO boots is not the kernel of an installed package with its modules and initrd; a restart does not change that"
		return 0
	fi
	case "${why}" in
	*"this system was not booted from the default entry"*)
		# Only the restart is left (elilo_not_booted); what follows it is not promised: the
		# names may have a version in them, and then no copy is ever offered.
		cycle_pf_emit info elilo-manual \
			"slack-update does not offer to copy the kernel that ELILO boots, as this system was not started from the default entry of ELILO: after a kernel change the copy is yours, at least until you restart the machine from that entry"
		return 0
		;;
	esac
	cycle_pf_emit info elilo-manual \
		"slack-update does not copy the kernel that ELILO boots (${why}); after a kernel change the copy is yours"
}

# cycle_pf_owed MODE - info when the kernel check is owed (cycle_kernel_owed), with
# the recorded reason when it is short: a restart now may not be a good one, and the
# question about a pending reboot comes before this run looks. In the mode user
# nothing is said while a run holds the lock, as run-state is that of the run.
cycle_pf_owed() {
	local why reason=""
	cycle_kernel_owed
	[ -n "${CY_KERNEL_OWED}" ] || return 0
	[ "$1" = root ] || ! cycle_lock_held || return 0
	why=${CY_KERNEL_OWED}
	case "${RS_RESULT_KERNEL}" in
	failed | declined) reason=${RS_REASON_KERNEL} ;;
	esac
	case "${RS_STATE}:${reason}" in
	in-progress:*"; the kernel has not been checked again yet")
		# It is that of an earlier run, or of what that one began with.
		reason=""
		;;
	in-progress:*) ;;
	*"; the kernel has not been checked again yet")
		why="the previous run stopped before it checked the kernel"
		reason=${reason%; the kernel has not been checked again yet}
		;;
	*)
		reason=${reason#update-grub was declined; }
		reason=${reason#the copy to the EFI partition was declined; }
		;;
	esac
	# It can be put right since, so it is never said as if it were so now.
	if [ -n "${reason}" ] && [ "${#reason}" -le 160 ] && [[ ${reason} != *[[:cntrl:]]* ]]; then
		why+=" (that run said: ${reason})"
	fi
	cycle_pf_emit info kernel-owed \
		"do not restart the machine before this run has checked the kernel and the boot loader again: ${why}. If you are asked about a pending reboot, answer yes to go on"
}

# cycle_preflight MODE [BOOTLOADER] - print one finding per line, "LEVEL<TAB>CODE<TAB>
# MESSAGE", in the order of the table of the design. MODE is "user" (the front
# end; the run lock is tested) or "root" (the root phase, which holds the run
# lock itself and trusts nothing found before). BOOTLOADER is for cycle_gate.
# Return 0 when no finding is a
# block. Reads run-state itself, so the state of the previous run must not
# have been changed yet.
cycle_preflight() {
	local mode=$1 line count=0 url="" installed="" mirror_release="" value
	local news
	CY_PF_BLOCKED=0
	CY_PF_OLD=0
	cycle_state_read

	if [ "${mode}" = user ] && [ "$(cycle_euid)" = 0 ]; then
		cycle_pf_emit block root-user \
			"slack-update must be run as a normal user, not as root"
	fi
	while IFS= read -r line; do
		cycle_pf_emit block gate "${line}"
	done < <(cycle_gate "${2:-}")
	cycle_pf_elilo "${mode}"
	# elilo-old says it, and more.
	[ "${CY_PF_OLD}" -eq 1 ] || cycle_pf_owed "${mode}"
	if [ "${mode}" = user ] && cycle_lock_held; then
		cycle_pf_emit block run-lock "another run of slack-update is in progress"
	fi
	for line in "${CY_LOCK_DIR}"/slackpkg.*; do
		if [ -e "${line}" ] || [ -L "${line}" ]; then
			cycle_pf_emit block slackpkg-lock \
				"a slackpkg lock exists (${line}); slackpkg would do nothing"
			break
		fi
	done

	while IFS= read -r line; do
		count=$((count + 1))
		url=${line}
	done < <(cycle_mirror_lines)
	installed=$(cycle_installed_release)
	if [ "${count}" -ne 1 ]; then
		cycle_pf_emit block mirror-count \
			"${count} usable mirror lines in /etc/slackpkg/mirrors; exactly one is needed"
	else
		mirror_release=$(cycle_mirror_release "${url}")
		if [ -n "${installed}" ] && [ "${installed}" != "${mirror_release}" ]; then
			cycle_pf_emit block release-mismatch \
				"the mirror release is ${mirror_release} but the installed release is ${installed}"
		elif [ -n "${installed}" ]; then
			if { [ -n "${RS_LAST_RELEASE_INSTALLED}" ] && [ "${RS_LAST_RELEASE_INSTALLED}" != "${installed}" ]; } ||
				{ [ -n "${RS_LAST_RELEASE_MIRROR}" ] && [ "${RS_LAST_RELEASE_MIRROR}" != "${mirror_release}" ]; }; then
				cycle_pf_emit warn release-changed \
					"the releases changed since the last completed run: installed ${RS_LAST_RELEASE_INSTALLED:-?} -> ${installed}, mirror ${RS_LAST_RELEASE_MIRROR:-?} -> ${mirror_release}"
			fi
		fi
	fi

	cycle_pf_conf_outdated

	if ! value=$(cycle_conf_get BATCH); then
		cycle_pf_emit block batch "BATCH in slackpkg.conf is set in a form this tool cannot read"
	elif [ "${value}" = on ] || [ "${value}" = ON ]; then
		cycle_pf_emit block batch "BATCH=${value} in slackpkg.conf: slackpkg would answer its own prompts"
	fi
	if ! value=$(cycle_conf_get DEFAULT_ANSWER); then
		cycle_pf_emit block batch "DEFAULT_ANSWER in slackpkg.conf is set in a form this tool cannot read"
	elif [ "${value}" = y ]; then
		cycle_pf_emit block batch "DEFAULT_ANSWER=y in slackpkg.conf: slackpkg would answer its own prompts"
	fi

	cycle_pf_space
	cycle_pf_blacklist_gap
	cycle_pf_reboot

	if [ "${RS_STATE}" = in-progress ] && { [ "${mode}" = root ] || ! cycle_lock_held; }; then
		cycle_pf_emit warn run-interrupted \
			"the previous run did not finish; it stopped at step ${RS_STEP:-unknown}; the next run checks the kernel and bootloader again"
	fi

	if ! value=$(cycle_conf_get CHECKGPG); then
		cycle_pf_emit warn checkgpg-off \
			"CHECKGPG in slackpkg.conf is set in a form this tool cannot read; signatures may not be checked"
	elif [ "${value}" = off ]; then
		cycle_pf_emit warn checkgpg-off "CHECKGPG=off: package signatures are not checked"
	fi

	if [ "${mode}" = user ] && { [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; }; then
		cycle_pf_emit info graphical "this is a graphical session"
	fi
	cycle_pf_power
	news=$(find "${CY_ETC}" -name '*.new' 2>/dev/null | head -n 1)
	[ -z "${news}" ] || cycle_pf_emit info dotnew "files named *.new are left in /etc (first: ${news})"

	[ "${CY_PF_BLOCKED}" -eq 0 ]
}

# cycle_ask QUESTION - print "QUESTION [y/N] " and read one line from the
# standard input. Succeed only for "y" or "Y"; end of input is "no".
cycle_ask() {
	local answer
	printf '%s [y/N] ' "$1"
	IFS= read -r answer || return 1
	case "${answer}" in
	y | Y) return 0 ;;
	esac
	return 1
}

# cycle_ask_yes_no QUESTION [STOP] - print "QUESTION [y/n] " and read a line
# from the standard input until it is y or n. There is no default: a key
# pressed by mistake, or an empty line, asks again. End of input is "no".
# Return 0 for yes, 1 for no. With STOP, the name of a function, the wait ends
# with 2 as soon as STOP succeeds, checked every second: bash goes back to
# read after the trap of a signal, so without it a signal would wait for the
# answer.
cycle_ask_yes_no() {
	local answer part rc
	while :; do
		printf '%s [y/n] ' "$1"
		if [ -z "${2:-}" ]; then
			IFS= read -r answer || return 1
		else
			answer=""
			while :; do
				part=""
				IFS= read -r -t 1 part
				rc=$?
				# A read that timed out keeps what it got of the line.
				answer+=${part}
				[ "${rc}" -gt 128 ] || break
				! "$2" || return 2
			done
			[ "${rc}" -eq 0 ] || return 1
		fi
		case "${answer}" in
		y | Y) return 0 ;;
		n | N) return 1 ;;
		esac
		printf 'Please answer y or n.\n'
	done
}

# cycle_flatpak_present - succeed when there is a Flatpak program to call. A
# separate root never reaches the real /usr/bin/flatpak, so a test of the
# cycle in a separate root cannot touch the real installations; a fixture
# program under another path is allowed.
cycle_flatpak_present() {
	if [ -n "${CY_ROOT}" ] && [ "${CY_FLATPAK}" = /usr/bin/flatpak ]; then
		return 1
	fi
	[ -x "${CY_FLATPAK}" ]
}

# cycle_flatpak_glob_field VALUE PATTERN - succeed when PATTERN matches VALUE,
# where "*" is the only wildcard and every other character is literal. An
# empty PATTERN matches anything.
cycle_flatpak_glob_field() {
	local value=$1 pattern=$2 escaped="" char i
	[ -n "${pattern}" ] || return 0
	for ((i = 0; i < ${#pattern}; i++)); do
		char=${pattern:i:1}
		if [ "${char}" = "*" ]; then
			escaped+="*"
		else
			escaped+="\\${char}"
		fi
	done
	# shellcheck disable=SC2053 # the unquoted pattern is the point
	[[ ${value} == ${escaped} ]]
}

# cycle_flatpak_mask_match REF PATTERN - succeed when the "flatpak mask"
# PATTERN masks REF (kind/id/arch/branch). In a pattern with a "/", a first
# field "app" or "runtime" must be the kind of REF; a pattern without one is an
# id, even "app". The other fields are id, arch and branch, and a missing one
# matches anything.
cycle_flatpak_mask_match() {
	local ref=$1 pattern=$2 i
	local -a rf pf
	IFS=/ read -r -a rf <<<"${ref}"
	IFS=/ read -r -a pf <<<"${pattern}"
	if [[ ${pattern} == */* ]] && { [ "${pf[0]:-}" = app ] || [ "${pf[0]:-}" = runtime ]; }; then
		[ "${pf[0]}" = "${rf[0]:-}" ] || return 1
		pf=("${pf[@]:1}")
	fi
	[ "${#pf[@]}" -le 3 ] || return 1
	for ((i = 0; i < ${#pf[@]}; i++)); do
		cycle_flatpak_glob_field "${rf[i + 1]:-}" "${pf[i]}" || return 1
	done
	return 0
}

# cycle_flatpak_run LIMIT KILL_DELAY ARGUMENT... - run flatpak in the C locale
# under a time limit, with descriptors 6 to 9 closed so that it never keeps a
# lock of the cycle.
cycle_flatpak_run() {
	local limit=$1 delay=$2
	shift 2
	LC_ALL=C timeout -k "${delay}" "${limit}" "${CY_FLATPAK}" "$@" 6>&- 7>&- 8>&- 9>&-
}

# cycle_flatpak_pending SCOPE - ask Flatpak which refs of the installation
# (system or user) have an update, and leave the answer in FP_ANSWER (none,
# available, failed or timeout), the refs that no mask holds back in FP_REFS
# (one per line) and their number in FP_COUNT. Always returns 0.
cycle_flatpak_pending() {
	local scope=$1 out rc line masks ref pattern masked
	FP_ANSWER=none
	FP_REFS=""
	FP_COUNT=0
	out=$(cycle_flatpak_run "${CY_FLATPAK_TIMEOUT}" 10 remote-ls --updates \
		"--${scope}" --all --columns=ref 2>/dev/null)
	rc=$?
	case "${rc}" in
	0) ;;
	124 | 137)
		FP_ANSWER=timeout
		return 0
		;;
	*)
		FP_ANSWER=failed
		return 0
		;;
	esac
	[ -n "${out}" ] || return 0
	while IFS= read -r line; do
		if ! [[ ${line} =~ ^(app|runtime)/[^/]+/[^/]+/[^/]+$ ]]; then
			FP_ANSWER=failed
			return 0
		fi
	done <<<"${out}"

	# remote-ls lists masked refs, and flatpak update skips them.
	masks=$(cycle_flatpak_run 5 2 mask "--${scope}" 2>/dev/null) || {
		FP_ANSWER=failed
		return 0
	}
	while IFS= read -r ref; do
		masked=0
		while IFS= read -r pattern; do
			case "${pattern}" in
			"  "*) ;;
			*) continue ;;
			esac
			pattern=${pattern#"${pattern%%[![:space:]]*}"}
			pattern=${pattern%"${pattern##*[![:space:]]}"}
			[ -n "${pattern}" ] || continue
			if cycle_flatpak_mask_match "${ref}" "${pattern}"; then
				masked=1
				break
			fi
		done <<<"${masks}"
		[ "${masked}" -eq 0 ] || continue
		FP_REFS+="${FP_REFS:+$'\n'}${ref}"
		FP_COUNT=$((FP_COUNT + 1))
	done <<<"${out}"
	if [ "${FP_COUNT}" -gt 0 ]; then
		FP_ANSWER=available
	fi
	return 0
}

# cycle_flatpak_commits SCOPE - print every installed ref of the installation
# with its active commit, one per line. Return the exit code of flatpak.
cycle_flatpak_commits() {
	cycle_flatpak_run "${CY_FLATPAK_TIMEOUT}" 10 list "--$1" --all \
		--columns=ref,active 2>/dev/null
}

# cycle_flatpak_changed BEFORE AFTER - print how many refs differ between two
# lists made by cycle_flatpak_commits, counting a ref that appeared or went.
cycle_flatpak_changed() {
	local -A before after seen
	local ref rest count=0
	while read -r ref rest; do
		[ -z "${ref}" ] || before[${ref}]=${rest}
	done <<<"$1"
	while read -r ref rest; do
		[ -z "${ref}" ] || after[${ref}]=${rest}
	done <<<"$2"
	for ref in "${!before[@]}" "${!after[@]}"; do
		[ -z "${seen[${ref}]+x}" ] || continue
		seen[${ref}]=1
		if [ "${before[${ref}]-<none>}" != "${after[${ref}]-<none>}" ]; then
			count=$((count + 1))
		fi
	done
	printf '%d\n' "${count}"
}

# cycle_flatpak_log_declined SCOPE LOG - succeed when LOG holds Flatpak's
# question for this installation and the text after the last one holds neither
# "updating" nor "error", in any case. The log of a long download has several
# MB, often on one line once its carriage returns are gone, so it is streamed
# through awk: expanding it in bash takes minutes, with the run lock held.
cycle_flatpak_log_declined() {
	tr -d '\r\000\001' <"$2" | LC_ALL=C awk -v scope="$1" '
		BEGIN { question = "Proceed with these changes to the " scope " installation[?]" }
		{
			line = $0
			if (gsub(question, "\001", line) > 0) {
				seen = 1
				busy = 0
				count = split(line, parts, "\001")
				line = parts[count]
			}
			if (seen && !busy) {
				line = tolower(line)
				if (index(line, "updating") || index(line, "error"))
					busy = 1
			}
		}
		END { exit !(seen && !busy) }'
}

# cycle_flatpak_judge SCOPE EXIT LOG BEFORE AFTER - judge a "flatpak update":
# print done, declined, unchanged or failed. LOG is the file that holds what
# the terminal showed; BEFORE and AFTER are lists from cycle_flatpak_commits.
# Declined means a non-zero exit with no change, after Flatpak's question for
# this installation and with no sign of work or error after the last one.
# shellcheck disable=SC2128,SC2178,SC2179 # before (and after) is a local string here; shellcheck does not
# follow function scope and takes it for an array of the same name elsewhere.
cycle_flatpak_judge() {
	local scope=$1 status=$2 log=$3 before=$4 after=$5
	local changed
	changed=$(cycle_flatpak_changed "${before}" "${after}")
	if [ "${status}" -eq 0 ]; then
		if [ "${changed}" -gt 0 ]; then
			printf 'done\n'
		else
			printf 'unchanged\n'
		fi
		return 0
	fi
	if [ "${changed}" -eq 0 ] && [ -f "${log}" ] &&
		cycle_flatpak_log_declined "${scope}" "${log}"; then
		printf 'declined\n'
		return 0
	fi
	printf 'failed\n'
}

# cycle_flush_input - discard what was typed and not read yet, when standard
# input is a terminal. A Flatpak step is silent during its query, and at
# Flatpak's question Enter means yes, so a key typed then must not answer it.
# No key may end a pass early, or each pass would discard that one key only,
# so read -N, which has no delimiter. The passes are bounded so that a held key
# cannot keep the run here: 100 passes of 4096 bytes are far more than the
# terminal queues (4095 bytes) or a key repeats in a 120-second query (about
# 3600).
cycle_flush_input() {
	local pass
	[ -t 0 ] || return 0
	for ((pass = 0; pass < 100; pass++)); do
		IFS= read -r -s -N 4096 -t 0.05 _ || break
	done
	return 0
}

# cycle_flatpak_step SCOPE LOG CANCELLED RUN JOURNAL END - the update of one
# Flatpak installation, the same in the root phase and in the user's phase:
# query the pending refs, save the list of active commits, run the update,
# save the list again and judge. A list that cannot be read is a failure: an
# empty list would read as a change. The caller supplies five functions, which
# it names here and which read its own local variables:
#   CANCELLED EXIT WHERE  succeed after ending the step as cancelled when a
#                         signal came (EXIT is the exit code of the update, or
#                         - before it ran); it is asked at every point before
#                         the result of that point is read
#   RUN                   run the update, attached to the terminal, logged in
#                         LOG; set SP_EXIT
#   JOURNAL EXIT RESULT CHANGED  write the journal line
#   END RESULT REASON     record the result of the step
cycle_flatpak_step() {
	local scope=$1 log=$2 cancelled=$3 run=$4 journal=$5 end=$6
	local before after changed result reason rc
	cycle_flatpak_pending "${scope}"
	"${cancelled}" - "while the pending updates were queried" && return 0
	case "${FP_ANSWER}" in
	none)
		"${journal}" - nothing 0
		"${end}" nothing "no Flatpak update is pending"
		return 0
		;;
	failed | timeout)
		"${journal}" - failed -
		"${end}" failed "the query of the pending updates ${FP_ANSWER/timeout/timed out}"
		return 0
		;;
	esac
	before=$(cycle_flatpak_commits "${scope}")
	rc=$?
	"${cancelled}" - "while the installed refs were listed" && return 0
	if [ "${rc}" -ne 0 ]; then
		"${journal}" - failed -
		"${end}" failed "the list of installed refs could not be read before the update"
		return 0
	fi
	printf '%s ref(s) to update in the Flatpak %s installation.\n' "${FP_COUNT}" "${scope}"
	# The log is judged after the update: what an earlier run left in it,
	# if script does not start, must not read as this run's answer.
	if ! { : >"${log}"; } 2>/dev/null; then
		"${journal}" - failed -
		"${end}" failed "the log ${log} could not be written"
		return 0
	fi
	cycle_flush_input
	"${cancelled}" - "before flatpak update started" && return 0
	"${run}"
	"${cancelled}" "${SP_EXIT}" "during flatpak update" && return 0
	after=$(cycle_flatpak_commits "${scope}")
	rc=$?
	"${cancelled}" "${SP_EXIT}" "while the installed refs were listed again" && return 0
	if [ "${rc}" -ne 0 ]; then
		"${journal}" "${SP_EXIT}" failed -
		"${end}" failed "the list of installed refs could not be read after the update"
		return 0
	fi
	changed=$(cycle_flatpak_changed "${before}" "${after}")
	result=$(cycle_flatpak_judge "${scope}" "${SP_EXIT}" "${log}" "${before}" "${after}")
	case "${result}" in
	done) reason="${changed} ref(s) changed" ;;
	declined) reason="nothing was changed: declined in flatpak" ;;
	unchanged) reason="flatpak changed nothing; still pending: ${FP_REFS//$'\n'/, }" ;;
	*)
		result=failed
		reason="flatpak exited with code ${SP_EXIT}"
		;;
	esac
	"${journal}" "${SP_EXIT}" "${result}" "${changed}"
	"${end}" "${result}" "${reason}"
}
