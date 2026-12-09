# slack-update - shared code of the SBo upgrades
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
# into slack-update-root at their sbo-common marker line, after cycle-common.sh,
# whose cycle_config and cycle_pkg_split it uses.

# shellcheck disable=SC2034 # the SB_ variables set here are read by
# slack-update and slack-update-root, which this file is built into.

# sbo_present - succeed when sbopkg can be used: CY_SBOPKG is executable, and
# a separate root (CY_ROOT set) does not use the real /usr/sbin/sbopkg.
sbo_present() {
	if [ -n "${CY_ROOT}" ] && [ "${CY_SBOPKG}" = /usr/sbin/sbopkg ]; then
		return 1
	fi
	[ -x "${CY_SBOPKG}" ]
}

# sbo_conf_get FILE KEY - print the value of the last assignment of KEY in
# FILE, which sbopkg sources as shell; this reads it line by line and
# understands only [export ]KEY=VALUE, KEY='VALUE', KEY="VALUE",
# KEY=${KEY:-VALUE} and KEY="${KEY:-VALUE}", each followed at most by blanks
# and a # comment. As in the shell, the two ${KEY:-VALUE} forms set VALUE only
# while the key is empty. A key that is not set, or a missing file, prints
# nothing.
# Return 1, printing nothing, when a line assigns the key in any other form
# (the caller must fail closed).
sbo_conf_get() {
	local file=$1 key=$2 line value=""
	local tail='([[:blank:]]+#.*|[[:blank:]]*)$' sq="'" dq='"'
	local val='([A-Za-z0-9_./:@%+,=-]*)'
	local head='^(export[[:blank:]]+)?'"${key}"'='
	local re_plain re_single re_double re_default re_default_dq
	local re_assigns="(^|[^A-Za-z0-9_])${key}[+]?="
	re_plain="${head}${val}${tail}"
	re_single="${head}${sq}([^${sq}]*)${sq}${tail}"
	# shellcheck disable=SC1003 # a backslash inside single quotes, on purpose
	re_double="${head}${dq}([^${dq}"'$`\\'"]*)${dq}${tail}"
	re_default="${head}"'\$\{'"${key}"':-'"${val}"'\}'"${tail}"
	re_default_dq="${head}${dq}"'\$\{'"${key}"':-'"${val}"'\}'"${dq}${tail}"
	[ -r "${file}" ] || return 0
	while IFS= read -r line || [ -n "${line}" ]; do
		line=${line#"${line%%[![:space:]]*}"}
		case "${line}" in
		"#"*) continue ;;
		esac
		[[ ${line} =~ ${re_assigns} ]] || continue
		if [[ ${line} =~ ${re_plain} ]]; then
			value=${BASH_REMATCH[2]}
		elif [[ ${line} =~ ${re_default} ]]; then
			[ -n "${value}" ] || value=${BASH_REMATCH[2]}
		elif [[ ${line} =~ ${re_default_dq} ]]; then
			[ -n "${value}" ] || value=${BASH_REMATCH[2]}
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

# sbo_split_fields LINE - split a line of a .repo file into the array
# SBO_FIELDS: fields are separated by blanks, and a field that starts with a
# double quote runs to the next one. No expansion is done.
sbo_split_fields() {
	local rest=$1 field
	SBO_FIELDS=()
	while :; do
		rest=${rest#"${rest%%[![:space:]]*}"}
		[ -n "${rest}" ] || break
		if [ "${rest:0:1}" = '"' ]; then
			rest=${rest:1}
			field=${rest%%\"*}
			if [ "${field}" = "${rest}" ]; then
				rest=""
			else
				rest=${rest#*\"}
			fi
		else
			field=${rest%%[[:space:]]*}
			rest=${rest#"${field}"}
		fi
		SBO_FIELDS+=("${field}")
	done
}

# sbo_repo_find NAME BRANCH - look NAME and BRANCH up in the .repo files of
# sbopkg, in file order and line order, comments and blank lines skipped. On
# the first line whose first two fields match, set SBO_FIELDS and succeed.
sbo_repo_find() {
	local file line
	for file in "${CY_SBO_ETC}"/repos.d/*.repo; do
		[ -r "${file}" ] || continue
		while IFS= read -r line || [ -n "${line}" ]; do
			sbo_split_fields "${line}"
			case "${SBO_FIELDS[0]:-#}" in
			"#"*) continue ;;
			esac
			if [ "${SBO_FIELDS[0]}" = "$1" ] && [ "${SBO_FIELDS[1]:-}" = "$2" ]; then
				return 0
			fi
		done <"${file}"
	done
	return 1
}

# sbo_url_split TOOL URL - set SB_URL_PART and SB_URL_BRANCH: for git, the
# URL before and after its last "@"; otherwise the whole URL and nothing.
sbo_url_split() {
	SB_URL_PART=$2
	SB_URL_BRANCH=""
	if [ "$1" = git ]; then
		case "$2" in
		*@*)
			SB_URL_PART=${2%@*}
			SB_URL_BRANCH=${2##*@}
			;;
		esac
	fi
}

# sbo_repo_select RELEASE - choose the repository for the installed RELEASE
# ("current" or a version) from sbopkg's configuration. Always succeed. Set
# SB_REPO_NAME and SB_REPO_BRANCH from sbopkg.conf; SB_TOOL, SB_URL and
# SB_GIT_BRANCH from the repository line of that pair; SB_MATCH_TOOL,
# SB_MATCH_URL and SB_MATCH_GIT_BRANCH from the line that matches RELEASE
# (SBo-git current, or SBo RELEASE); and SB_UNSUPPORTED: empty, or one of
# release-unknown, conf-unrecognised, no-line, other-repository, other-tool,
# other-tag.
sbo_repo_select() {
	local release=$1 want_name want_tool conf=${CY_SBO_ETC}/sbopkg.conf
	local tag
	SB_REPO_NAME="" SB_REPO_BRANCH="" SB_TOOL="" SB_URL="" SB_GIT_BRANCH=""
	SB_UNSUPPORTED="" SB_MATCH_TOOL="" SB_MATCH_URL="" SB_MATCH_GIT_BRANCH=""

	if [ -z "${release}" ]; then
		SB_UNSUPPORTED=release-unknown
	elif [ "${release}" = current ]; then
		want_name=SBo-git
		want_tool=git
	else
		want_name=SBo
		want_tool=rsync
	fi

	if [ -n "${want_name:-}" ] && sbo_repo_find "${want_name}" "${release}"; then
		SB_MATCH_TOOL=${SBO_FIELDS[4]:-}
		sbo_url_split "${SB_MATCH_TOOL}" "${SBO_FIELDS[5]:-}"
		SB_MATCH_URL=${SB_URL_PART}
		SB_MATCH_GIT_BRANCH=${SB_URL_BRANCH}
	fi

	if ! SB_REPO_NAME=$(sbo_conf_get "${conf}" REPO_NAME) ||
		! SB_REPO_BRANCH=$(sbo_conf_get "${conf}" REPO_BRANCH) ||
		[ -z "${SB_REPO_NAME}" ] || [ -z "${SB_REPO_BRANCH}" ]; then
		SB_REPO_NAME=""
		SB_REPO_BRANCH=""
		[ -n "${SB_UNSUPPORTED}" ] || SB_UNSUPPORTED=conf-unrecognised
		return 0
	fi

	tag=""
	if sbo_repo_find "${SB_REPO_NAME}" "${SB_REPO_BRANCH}"; then
		SB_TOOL=${SBO_FIELDS[4]:-}
		tag=${SBO_FIELDS[3]:-}
		sbo_url_split "${SB_TOOL}" "${SBO_FIELDS[5]:-}"
		SB_URL=${SB_URL_PART}
		SB_GIT_BRANCH=${SB_URL_BRANCH}
		[ -n "${SB_UNSUPPORTED}" ] && return 0
		if [ "${SB_REPO_NAME}" != "${want_name}" ] || [ "${SB_REPO_BRANCH}" != "${release}" ]; then
			SB_UNSUPPORTED=other-repository
		elif [ "${SB_TOOL}" != "${want_tool}" ]; then
			SB_UNSUPPORTED=other-tool
		elif [ "${tag}" != _SBo ]; then
			SB_UNSUPPORTED=other-tag
		fi
	elif [ -n "${SB_UNSUPPORTED}" ]; then
		return 0
	elif [ "${SB_REPO_NAME}" != "${want_name}" ] || [ "${SB_REPO_BRANCH}" != "${release}" ]; then
		SB_UNSUPPORTED=other-repository
	else
		SB_UNSUPPORTED=no-line
	fi
	return 0
}

# sbo_release_text RELEASE - print the release in words: "Slackware
# -current" or "Slackware 16.0".
sbo_release_text() {
	case "$1" in
	"") printf 'this Slackware\n' ;;
	current) printf 'Slackware -current\n' ;;
	*) printf 'Slackware %s\n' "$1" ;;
	esac
}

# sbo_unsupported_text CODE REPO RELEASE - print why SBo is not checked or
# upgraded, in words. REPO is what sbopkg is set to ("SBo master"), empty
# when its setting could not be read.
sbo_unsupported_text() {
	local want
	case "$3" in
	current) want="SBo-git current" ;;
	"") want="" ;;
	*) want="SBo $3" ;;
	esac
	case "$1" in
	release-unknown) printf 'the installed Slackware release is not known\n' ;;
	conf-unrecognised) printf 'REPO_NAME or REPO_BRANCH in /etc/sbopkg/sbopkg.conf is not in a form that is understood\n' ;;
	no-line) printf 'no line for %s in /etc/sbopkg/repos.d/\n' "$2" ;;
	other-repository) printf 'sbopkg uses %s, not %s\n' "$2" "${want}" ;;
	other-tool) printf 'the line of %s in /etc/sbopkg/repos.d/ does not use the expected tool\n' "$2" ;;
	other-tag) printf 'the line of %s in /etc/sbopkg/repos.d/ does not use the tag _SBo\n' "$2" ;;
	*) printf '%s\n' "$1" ;;
	esac
}

# sbo_blacklist_read - set SB_BLACKLIST to the names in the blacklist of
# sbopkg, each on a line of its own between two newlines (one name per line in
# the file; # starts a comment; blanks around a name are dropped), so that a
# name is looked up as a fixed string by *"<newline>NAME<newline>"*.
sbo_blacklist_read() {
	local line blacklist=${CY_SBO_ETC}/blacklist
	SB_BLACKLIST=""
	if [ -r "${blacklist}" ]; then
		while IFS= read -r line || [ -n "${line}" ]; do
			line=${line%%#*}
			line=${line#"${line%%[![:space:]]*}"}
			line=${line%"${line##*[![:space:]]}"}
			[ -n "${line}" ] && SB_BLACKLIST="${SB_BLACKLIST}
${line}
"
		done <"${blacklist}"
	fi
	return 0
}

# sbo_installed - print NAME<TAB>VERSION<TAB>BUILD for each installed package
# whose build field is exactly _SBo after its leading digits (BUILD is those
# digits, which may be none), sorted by name, without the names in the
# blacklist of sbopkg.
sbo_installed() {
	local record name listed
	sbo_blacklist_read
	listed=${SB_BLACKLIST}
	for record in "${CY_PKG_DB}"/*; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		[ "${PK_TAG}" = _SBo ] || continue
		name=${PK_NAME}
		case "${listed}" in
		*"
${name}
"*) continue ;;
		esac
		printf '%s\t%s\t%s\n' "${name}" "${PK_VERSION}" "${PK_BUILD%_SBo}"
	done | LC_ALL=C sort -t "$(printf '\t')" -k1,1
}

# sbo_installed_record NAME - print the path of the package record of NAME
# installed with the _SBo tag, or nothing. NAME is a fixed string.
sbo_installed_record() {
	local record
	for record in "${CY_PKG_DB}/$1-"*; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		if [ "${PK_NAME}" = "$1" ] && [ "${PK_TAG}" = _SBo ]; then
			printf '%s\n' "${record}"
			return 0
		fi
	done
	return 0
}

# sbo_record_has_modules RECORD - succeed when the package record RECORD has
# files under lib/modules/ in its file list; return 1 when RECORD is empty or
# not a file.
sbo_record_has_modules() {
	[ -n "$1" ] && [ -f "$1" ] || return 1
	sed -n '/^FILE LIST:$/,$p' "$1" | LC_ALL=C grep -q '^lib/modules/.'
}

# sbo_module_packages - print the names of the installed _SBo packages, not
# blacklisted (as sbo_installed), whose record has files under lib/modules/,
# one per line, sorted.
sbo_module_packages() {
	local name version build
	while IFS=$'\t' read -r name version build; do
		sbo_record_has_modules "$(sbo_installed_record "${name}")" && printf '%s\n' "${name}"
	done < <(sbo_installed) | LC_ALL=C sort
}

# sbo_modules_lacking KERNEL NAME... - print each NAME that is installed with
# the _SBo tag, has files under lib/modules/, and has none under
# lib/modules/KERNEL/. KERNEL is a fixed string ("7.3.6" is not "7.3.6-smp").
sbo_modules_lacking() {
	local kernel=$1 name record
	shift
	for name in "$@"; do
		record=$(sbo_installed_record "${name}")
		sbo_record_has_modules "${record}" || continue
		if ! sed -n '/^FILE LIST:$/,$p' "${record}" |
			K=${kernel} awk 'BEGIN { p = "lib/modules/" ENVIRON["K"] "/" }
				index($0, p) == 1 { found = 1 } END { exit !found }'; then
			printf '%s\n' "${name}"
		fi
	done
}

# sbo_version_cmp V1 B1 V2 B2 - print "newer" when V2 with build B2 is newer
# than V1 with build B1, "equal" or "older". The versions go by sort -V, the
# builds are integers.
sbo_version_cmp() {
	local le12=0 le21=0
	if printf '%s\n%s\n' "$1" "$3" | LC_ALL=C sort -V -C; then
		le12=1
	fi
	if printf '%s\n%s\n' "$3" "$1" | LC_ALL=C sort -V -C; then
		le21=1
	fi
	if [ "${le12}" -eq 1 ] && [ "${le21}" -eq 1 ]; then
		if [ $((10#$4)) -gt $((10#$2)) ]; then
			printf 'newer\n'
		elif [ $((10#$4)) -eq $((10#$2)) ]; then
			printf 'equal\n'
		else
			printf 'older\n'
		fi
	elif [ "${le12}" -eq 1 ]; then
		printf 'newer\n'
	else
		printf 'older\n'
	fi
}

# sbo_info_get TEXT KEY - print the value of the KEY="value" line of the text
# of a .info file (the first line that starts with KEY=").
sbo_info_get() {
	local line value
	while IFS= read -r line || [ -n "${line}" ]; do
		case "${line}" in
		"$2=\""*)
			value=${line#*=\"}
			printf '%s\n' "${value%%\"*}"
			return 0
			;;
		esac
	done <<<"$1"
	return 0
}

# sbo_slackbuild_build TEXT - print N of the first BUILD=${BUILD:-N} line in
# the text of a .SlackBuild, or return 1 when there is none.
sbo_slackbuild_build() {
	local line re='^[[:space:]]*BUILD=\$\{BUILD:-([^}]*)\}'
	while IFS= read -r line || [ -n "${line}" ]; do
		if [[ ${line} =~ ${re} ]]; then
			printf '%s\n' "${BASH_REMATCH[1]}"
			return 0
		fi
	done <<<"$1"
	return 1
}

# sbo_record NAME VERSION BUILD - print the package record of the installed
# NAME-VERSION-ARCH-BUILD_SBo, or nothing when there is none. NAME is a fixed
# string.
sbo_record() {
	local record
	for record in "${CY_PKG_DB}/$1-$2-"*"-$3_SBo"; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		if [ "${PK_NAME}" = "$1" ] && [ "${PK_VERSION}" = "$2" ] && [ "${PK_BUILD}" = "$3_SBo" ]; then
			printf '%s\n' "${record}"
			return 0
		fi
	done
	return 0
}

# sbo_compared_version VERSION RECORD - print VERSION as it is compared: for a
# kernel-module package, whose VERSION is V_KERNEL and whose package record
# RECORD has files under lib/modules/KERNEL/, V; else VERSION as it is.
sbo_compared_version() {
	local version=$1 kernel
	if [ -n "$2" ] && [ -f "$2" ]; then
		while IFS= read -r kernel; do
			case "${version}" in
			?*"_${kernel}")
				printf '%s\n' "${version%"_${kernel}"}"
				return 0
				;;
			esac
		done < <(sed -n '/^FILE LIST:$/,$p' "$2" |
			LC_ALL=C sed -n 's|^lib/modules/\([^/][^/]*\)/..*$|\1|p' | LC_ALL=C sort -u)
	fi
	printf '%s\n' "${version}"
}

# sbo_compare VERSION BUILD INFO_TEXT SLACKBUILD_TEXT [RECORD] - compare the
# installed VERSION and BUILD with the repository's .info and .SlackBuild.
# With RECORD, the package record of the installed package, a kernel-module
# package is compared without the kernel suffix of its version
# (sbo_compared_version). Print "update", "current", "installed-newer" or
# "not-compared" (a version that is not of letters, digits and . _ + ~, or a
# build that is not an integer, on either side), and set SB_NEW_VERSION and
# SB_NEW_BUILD.
sbo_compare() {
	local re_version='^[A-Za-z0-9._+~]+$' re_build='^[0-9]+$' version
	SB_NEW_VERSION=$(sbo_info_get "$3" VERSION)
	SB_NEW_BUILD=$(sbo_slackbuild_build "$4") || SB_NEW_BUILD=""
	version=$(sbo_compared_version "$1" "${5:-}")
	if [[ ${version} =~ ${re_version} ]] && [[ ${SB_NEW_VERSION} =~ ${re_version} ]] &&
		[[ $2 =~ ${re_build} ]] && [[ ${SB_NEW_BUILD} =~ ${re_build} ]]; then
		case "$(sbo_version_cmp "${version}" "$2" "${SB_NEW_VERSION}" "${SB_NEW_BUILD}")" in
		newer) printf 'update\n' ;;
		equal) printf 'current\n' ;;
		*) printf 'installed-newer\n' ;;
		esac
	else
		printf 'not-compared\n'
	fi
}

# sbo_net LIMIT CMD... - run CMD as a network command: LC_ALL=C, no prompt for
# git, descriptors 6 to 9 closed, under timeout -k 10 with the smaller of
# LIMIT (at most 120) and the seconds left before SB_DEADLINE, an epoch
# second. Return 124 without running CMD when no second is left. Standard
# output goes to the caller, standard error to SB_ERR_LOG (default
# /dev/null).
sbo_net() {
	local limit=$1 left
	shift
	[ "${limit}" -le 120 ] || limit=120
	left=$((SB_DEADLINE - $(date +%s)))
	[ "${left}" -gt 0 ] || return 124
	[ "${limit}" -le "${left}" ] || limit=${left}
	LC_ALL=C GIT_TERMINAL_PROMPT=0 timeout -k 10 "${limit}" "$@" \
		6>&- 7>&- 8>&- 9>&- 2>>"${SB_ERR_LOG:-/dev/null}"
}

# sbo_net_fail RC - set SB_NET from the status RC of sbo_net: timeout for a
# command stopped by its limit or the deadline, failed for any other.
sbo_net_fail() {
	case "$1" in
	124 | 137) SB_NET=timeout ;;
	*) SB_NET=failed ;;
	esac
}

# sbo_cache_dir - print the cache directory of SB_REPO_NAME and SB_REPO_BRANCH
# below $XDG_CACHE_HOME (absolute) or $HOME/.cache. Return 1 when
# XDG_CACHE_HOME is set and not absolute, when neither is usable, or when the
# name or branch could not be one directory.
sbo_cache_dir() {
	local base
	if [ -n "${XDG_CACHE_HOME:-}" ]; then
		case "${XDG_CACHE_HOME}" in
		/*) base=${XDG_CACHE_HOME%/} ;;
		*) return 1 ;;
		esac
	else
		case "${HOME:-}" in
		/*) base=${HOME%/}/.cache ;;
		*) return 1 ;;
		esac
	fi
	case "${SB_REPO_NAME}:${SB_REPO_BRANCH}" in
	"" | : | :* | *: | */* | .:* | ..:* | *:. | *:..) return 1 ;;
	esac
	printf '%s/slack-update/sbo/%s-%s\n' "${base}" "${SB_REPO_NAME}" "${SB_REPO_BRANCH}"
}

# sbo_marker TOOL URL GIT_BRANCH - read what marks the version of the
# repository: for git, the head of GIT_BRANCH at URL; for rsync, the size and
# time of ChangeLog.txt. Set SB_MARKER and succeed, or set SB_NET to failed or
# timeout and return 1.
sbo_marker() {
	local out rc=0 line size date time
	local re_head='^([0-9a-f]{40})[[:space:]]'
	local re_list='^[-a-z]+[[:space:]]+([0-9,]+)[[:space:]]+([0-9/-]+)[[:space:]]+([0-9:]+)[[:space:]]+ChangeLog.txt$'
	SB_MARKER=""
	case "$1" in
	git)
		[ -n "$3" ] || { SB_NET=failed; return 1; }
		out=$(sbo_net "${CY_SBO_TIMEOUT}" git ls-remote "$2" "refs/heads/$3") || rc=$?
		if [ "${rc}" -ne 0 ]; then
			sbo_net_fail "${rc}"
			return 1
		fi
		while IFS= read -r line; do
			if [[ ${line} =~ ${re_head} ]] && [ "${line#*[[:space:]]}" = "refs/heads/$3" ]; then
				SB_MARKER=${BASH_REMATCH[1]}
				return 0
			fi
		done <<<"${out}"
		;;
	rsync)
		out=$(sbo_net "${CY_SBO_TIMEOUT}" rsync --list-only "${2%/}/ChangeLog.txt") || rc=$?
		if [ "${rc}" -ne 0 ]; then
			sbo_net_fail "${rc}"
			return 1
		fi
		while IFS= read -r line; do
			if [[ ${line} =~ ${re_list} ]]; then
				size=${BASH_REMATCH[1]//,/}
				date=${BASH_REMATCH[2]}
				time=${BASH_REMATCH[3]}
				SB_MARKER="${size} ${date} ${time}"
				return 0
			fi
		done <<<"${out}"
		;;
	esac
	SB_NET=failed
	return 1
}

# sbo_source_name URL - print the name under which sbopkg 0.38.3 looks for
# the source of URL in its SRCDIR, as get_source_names of /usr/sbin/sbopkg
# makes it: the URL without a trailing /download, its last path part (a query
# kept), the corrections of its fix_urls, then each %XX escape replaced by
# its character. Where wget stores the file can differ: it names it after the
# original URL ("download" for a /download URL) unless the server's answer
# says otherwise, which the URL cannot tell.
sbo_source_name() {
	local name=${1%/download}
	name=${name##*/}
	# The sed program of fix_urls, as sbopkg has it.
	name=$(LC_ALL=C sed '
		/get\.cgi?calcurse/s/^.*?//
		/src=zarafa-/{s/.*=//;s/$/.tar.gz/}
		/dzen2-/s/?attachauth=.*//
		s/?format=.*$//
		' <<<"${name}")
	if [[ ${name} == *%* ]]; then
		# shellcheck disable=SC2059 # sbopkg decodes the escapes this way
		printf -v name -- "${name//\%/\\x}"
	fi
	printf '%s\n' "${name}"
}

# sbo_source_set KIND ARG - select the source of sbo_path and sbo_cat: git
# (ARG is a git directory, or a work tree with a .git; files are read at HEAD)
# or dir (ARG holds CATEGORY/NAME/ trees).
sbo_source_set() {
	SB_SRC_KIND=$1
	SB_SRC_ARG=$2
	if [ "$1" = git ] && [ -d "$2/.git" ]; then
		SB_SRC_ARG=$2/.git
	fi
}

# sbo_path NAME - print CATEGORY/NAME for the first, in sorted order, of
# */NAME/NAME.info in the source, or return 1; return 2 when the source cannot
# be read, or when NAME is not found and a category directory or a directory
# NAME, which may hold it, cannot be read. NAME is a fixed string.
sbo_path() {
	local name=$1 line category listing unreadable=0
	case "${SB_SRC_KIND:-}" in
	git)
		listing=$(git --git-dir="${SB_SRC_ARG}" ls-tree -r --name-only HEAD 2>/dev/null) || return 2
		while IFS= read -r line; do
			category=${line%%/*}
			if [ "${line}" = "${category}/${name}/${name}.info" ]; then
				printf '%s/%s\n' "${category}" "${name}"
				return 0
			fi
		done < <(grep -F -e "/${name}/${name}.info" <<<"${listing}" | LC_ALL=C sort)
		;;
	dir)
		for line in "${SB_SRC_ARG}"/*/; do
			[ -d "${line}" ] || continue
			category=${line%/}
			category=${category##*/}
			if [ -f "${SB_SRC_ARG}/${category}/${name}/${name}.info" ]; then
				printf '%s/%s\n' "${category}" "${name}"
				return 0
			fi
			if [ ! -x "${line}" ] || { [ -d "${line}${name}" ] && [ ! -x "${line}${name}" ]; }; then
				unreadable=1
			fi
		done
		[ "${unreadable}" -eq 0 ] || return 2
		;;
	esac
	return 1
}

# sbo_cat RELPATH - print a file of the source, or return 1. A git source may
# fetch the blob from the remote, so that runs as a network command: on its
# failure SB_NET is set.
sbo_cat() {
	local rc=0
	case "${SB_SRC_KIND:-}" in
	git)
		sbo_net "${CY_SBO_TIMEOUT}" git --git-dir="${SB_SRC_ARG}" show "HEAD:$1" || rc=$?
		if [ "${rc}" -ne 0 ]; then
			sbo_net_fail "${rc}"
			return 1
		fi
		;;
	dir)
		[ -f "${SB_SRC_ARG}/$1" ] || return 1
		cat "${SB_SRC_ARG}/$1" || return 1
		;;
	*) return 1 ;;
	esac
}

# sbo_git_sync CACHE URL BRANCH - bring CACHE/repo to the head of BRANCH at
# URL, without a checkout; the + of the refspec lets a forced update replace
# the old head. Set SB_MARKER to the head reached. On failure set SB_NET and
# return 1, the copy as it was.
sbo_git_sync() {
	local repo=$1/repo rc=0 ref=refs/remotes/sbo/$3 head
	if [ ! -d "${repo}/.git" ]; then
		rm -rf "${repo}"
		git init -q "${repo}" >/dev/null 2>>"${SB_ERR_LOG:-/dev/null}" || { SB_NET=failed; return 1; }
	fi
	sbo_net "${CY_SBO_TIMEOUT}" git --git-dir="${repo}/.git" fetch -q --depth=1 --filter=blob:none \
		"$2" "+refs/heads/$3:${ref}" >/dev/null || rc=$?
	if [ "${rc}" -ne 0 ]; then
		sbo_net_fail "${rc}"
		return 1
	fi
	git --git-dir="${repo}/.git" --work-tree="${repo}" reset -q --soft "${ref}" >/dev/null 2>>"${SB_ERR_LOG:-/dev/null}" ||
		{ SB_NET=failed; return 1; }
	head=$(git --git-dir="${repo}/.git" rev-parse --verify -q HEAD 2>/dev/null) || { SB_NET=failed; return 1; }
	SB_MARKER=${head}
}

# sbo_rsync_sync CACHE URL INSTALLED - build CACHE/tree from SLACKBUILDS.TXT.gz
# and the .info and .SlackBuild of each installed package it lists (INSTALLED
# is the output of sbo_installed), in a new directory that replaces the old
# one only when all went well. On failure set SB_NET, return 1.
sbo_rsync_sync() {
	local new=$1/tree.new url=${2%/} rc=0 line name location category
	local -A where=()
	local re_name='^SLACKBUILD NAME:[[:space:]]*(.*[^[:space:]])[[:space:]]*$'
	local re_loc='^SLACKBUILD LOCATION:[[:space:]]*\./([^/]+)/([^/]+)[[:space:]]*$'
	local want="" current="" listing
	rm -rf "${new}"
	mkdir -p "${new}" || { SB_NET=failed; return 1; }
	sbo_net "${CY_SBO_TIMEOUT}" rsync -q "${url}/SLACKBUILDS.TXT.gz" "${new}/" >/dev/null || rc=$?
	if [ "${rc}" -ne 0 ]; then
		sbo_net_fail "${rc}"
		return 1
	fi
	if ! listing=$(gzip -dc "${new}/SLACKBUILDS.TXT.gz" 2>/dev/null); then
		rm -rf "${new}"
		SB_NET=failed
		return 1
	fi
	case "${listing}" in
	*"SLACKBUILD NAME:"*) ;;
	*)
		rm -rf "${new}"
		SB_NET=failed
		return 1
		;;
	esac
	while IFS=$'\t' read -r name _; do
		want="${want}
${name}
"
	done <<<"$3"
	while IFS= read -r line; do
		if [[ ${line} =~ ${re_name} ]]; then
			current=${BASH_REMATCH[1]}
		elif [[ ${line} =~ ${re_loc} ]]; then
			case "${want}" in
			*"
${current}
"*)
				if [ "${BASH_REMATCH[2]}" = "${current}" ] && [ -z "${where[${current}]+x}" ]; then
					where[${current}]=${BASH_REMATCH[1]}
				fi
				;;
			esac
		fi
	done < <(grep -E '^SLACKBUILD (NAME|LOCATION):' <<<"${listing}")
	for name in "${!where[@]}"; do
		category=${where[${name}]}
		location=${category}/${name}
		mkdir -p "${new}/${location}" || { SB_NET=failed; return 1; }
		rc=0
		sbo_net "${CY_SBO_TIMEOUT}" rsync -q "${url}/${location}/${name}.info" \
			"${url}/${location}/${name}.SlackBuild" "${new}/${location}/" >/dev/null || rc=$?
		if [ "${rc}" -ne 0 ]; then
			sbo_net_fail "${rc}"
			return 1
		fi
	done
	rm -rf "$1/tree"
	mv "${new}" "$1/tree" || { SB_NET=failed; return 1; }
}

# sbo_compare_all CACHE INSTALLED - compare each installed package with the
# source selected by sbo_source_set and write CACHE/result.new, one
# NAME<TAB>INSTALLED<TAB>NEW<TAB>CLASS line each. Set SB_COUNT to the number
# of updates. On a network failure set SB_NET and return 1.
sbo_compare_all() {
	local out=$1/result.new class_file=$1/class text=$1/text name version build rel info slackbuild
	local new class rc
	SB_COUNT=0
	: >"${out}" || { SB_NET=failed; return 1; }
	while IFS=$'\t' read -r name version build; do
		[ -n "${name}" ] || continue
		rel=$(sbo_path "${name}") && rc=0 || rc=$?
		if [ "${rc}" -eq 2 ]; then
			SB_NET=failed
			SB_DAMAGED=1
			return 1
		elif [ "${rc}" -ne 0 ]; then
			printf '%s\t%s-%s\t\tnot-in-repository\n' "${name}" "${version}" "${build}" >>"${out}"
			continue
		fi
		# Not read inside $(...): a failure sets SB_NET, which must survive.
		if ! sbo_cat "${rel}/${name}.info" >"${text}"; then
			[ -n "${SB_NET}" ] || { SB_NET=failed; SB_DAMAGED=1; }
			return 1
		fi
		info=$(<"${text}")
		if ! sbo_cat "${rel}/${name}.SlackBuild" >"${text}"; then
			[ -n "${SB_NET}" ] || { SB_NET=failed; SB_DAMAGED=1; }
			return 1
		fi
		slackbuild=$(<"${text}")
		sbo_compare "${version}" "${build}" "${info}" "${slackbuild}" \
			"$(sbo_record "${name}" "${version}" "${build}")" >"${class_file}"
		read -r class <"${class_file}"
		new=""
		if [ -n "${SB_NEW_VERSION}" ] && [ -n "${SB_NEW_BUILD}" ]; then
			new=${SB_NEW_VERSION}-${SB_NEW_BUILD}
		fi
		[ "${class}" != update ] || SB_COUNT=$((SB_COUNT + 1))
		printf '%s\t%s-%s\t%s\t%s\n' "${name}" "${version}" "${build}" "${new}" "${class}" >>"${out}"
	done <<<"$2"
	rm -f "${class_file}" "${text}"
}

# sbo_query - check the installed _SBo packages against the repository of
# sbopkg. Always succeed. Set SB_ANSWER (absent, unsupported, none, available,
# failed, timeout) and SB_COUNT; for unsupported set SB_MATCH_MARKER, the
# marker of the matching repository, empty when there is none or it could not
# be read. SB_REPO_NAME and SB_REPO_BRANCH are those of sbo_repo_select, empty
# for absent. The comparison is kept in the cache, CACHE/result, for the next
# query that finds the same marker and packages.
sbo_query() {
	local installed release cache key stored
	SB_ANSWER="" SB_COUNT=0 SB_NET="" SB_MARKER="" SB_MATCH_MARKER=""
	# Set by sbo_repo_select, which an absent answer does not reach.
	SB_REPO_NAME="" SB_REPO_BRANCH=""
	SB_DEADLINE=$(($(date +%s) + CY_SBO_DEADLINE))

	installed=""
	if sbo_present; then
		installed=$(sbo_installed)
	fi
	if [ -z "${installed}" ]; then
		SB_ANSWER=absent
		return 0
	fi

	release=$(cycle_installed_release)
	sbo_repo_select "${release}"
	if [ -n "${SB_UNSUPPORTED}" ]; then
		SB_ANSWER=unsupported
		if [ -n "${SB_MATCH_TOOL}" ] && [ -n "${SB_MATCH_URL}" ] &&
			sbo_marker "${SB_MATCH_TOOL}" "${SB_MATCH_URL}" "${SB_MATCH_GIT_BRANCH}"; then
			SB_MATCH_MARKER=${SB_MARKER}
		fi
		return 0
	fi

	if ! cache=$(sbo_cache_dir) ||
		! (umask 077 && mkdir -p "${cache}") 2>/dev/null || [ ! -w "${cache}" ]; then
		SB_ANSWER=failed
		return 0
	fi
	case "${SB_TOOL}" in
	git | rsync) ;;
	*)
		SB_ANSWER=failed
		return 0
		;;
	esac

	# A damaged copy is removed, then fetched again.
	if [ "${SB_TOOL}" = git ] && { [ -e "${cache}/repo" ] || [ -e "${cache}/synced" ]; } &&
		! { [ -d "${cache}/repo/.git" ] &&
			git --git-dir="${cache}/repo/.git" rev-parse --verify -q HEAD >/dev/null 2>&1; }; then
		rm -rf "${cache}/repo" "${cache}/synced" "${cache}/key" "${cache}/result"
	fi
	if [ "${SB_TOOL}" = rsync ] && [ -e "${cache}/synced" ] && [ ! -d "${cache}/tree" ]; then
		rm -rf "${cache}/tree" "${cache}/synced" "${cache}/key" "${cache}/result"
	fi

	if ! sbo_marker "${SB_TOOL}" "${SB_URL}" "${SB_GIT_BRANCH}"; then
		SB_ANSWER=${SB_NET}
		return 0
	fi

	key="${SB_MARKER}
${installed}"
	if [ -r "${cache}/key" ] && [ -r "${cache}/result" ] &&
		stored=$(<"${cache}/key") && [ "${stored}" = "${key}" ]; then
		sbo_result_read "${cache}/result"
		return 0
	fi

	# synced is what the copy was brought to: the head for git, the marker
	# and the packages for rsync, whose copy holds only their files.
	stored=""
	[ ! -r "${cache}/synced" ] || stored=$(<"${cache}/synced")
	if { [ "${SB_TOOL}" = git ] && [ "${stored}" != "${SB_MARKER}" ]; } ||
		{ [ "${SB_TOOL}" = rsync ] && [ "${stored}" != "${key}" ]; }; then
		if [ "${SB_TOOL}" = git ]; then
			sbo_git_sync "${cache}" "${SB_URL}" "${SB_GIT_BRANCH}"
		else
			sbo_rsync_sync "${cache}" "${SB_URL}" "${installed}"
		fi || {
			SB_ANSWER=${SB_NET}
			return 0
		}
		key="${SB_MARKER}
${installed}"
		if [ "${SB_TOOL}" = git ]; then
			printf '%s\n' "${SB_MARKER}" >"${cache}/synced" || { SB_ANSWER=failed; return 0; }
		else
			printf '%s\n' "${key}" >"${cache}/synced" || { SB_ANSWER=failed; return 0; }
		fi
	fi

	if [ "${SB_TOOL}" = git ]; then
		sbo_source_set git "${cache}/repo"
	else
		sbo_source_set dir "${cache}/tree"
	fi
	SB_DAMAGED=""
	if ! sbo_compare_all "${cache}" "${installed}"; then
		# A copy that cannot be read is removed, to be fetched again.
		[ -z "${SB_DAMAGED}" ] || rm -rf "${cache}/repo" "${cache}/tree" "${cache}/synced" \
			"${cache}/key" "${cache}/result"
		SB_COUNT=0
		SB_ANSWER=${SB_NET:-failed}
		return 0
	fi
	if ! mv "${cache}/result.new" "${cache}/result" || ! printf '%s\n' "${key}" >"${cache}/key"; then
		SB_COUNT=0
		SB_ANSWER=failed
		return 0
	fi
	sbo_result_read "${cache}/result"
	return 0
}

# sbo_result_read FILE - set SB_COUNT and SB_ANSWER from a result file.
sbo_result_read() {
	local line
	SB_COUNT=0
	while IFS= read -r line; do
		case "${line}" in
		*"	update") SB_COUNT=$((SB_COUNT + 1)) ;;
		esac
	done <"$1"
	if [ "${SB_COUNT}" -gt 0 ]; then
		SB_ANSWER=available
	else
		SB_ANSWER=none
	fi
}

# sbo_set_load NAME - read the .info and .SlackBuild of NAME from the source
# into SB_INFO[NAME] and SBS_SB[NAME] (backslash-newline joined, once per
# name). Return 1 when NAME is not in the source, 2 (SB_ERROR set) when the
# source cannot be read.
sbo_set_load() {
	local name=$1 rel rc=0 info sb
	[ -z "${SB_INFO[${name}]+x}" ] || return 0
	rel=$(sbo_path "${name}") || rc=$?
	if [ "${rc}" -eq 1 ]; then
		return 1
	elif [ "${rc}" -ne 0 ]; then
		SB_ERROR="cannot read the repository"
		return 2
	fi
	if ! info=$(sbo_cat "${rel}/${name}.info") || ! sb=$(sbo_cat "${rel}/${name}.SlackBuild"); then
		SB_ERROR="cannot read ${name}"
		return 2
	fi
	SB_INFO[${name}]=${info//$'\\\n'/ }
	SBS_SB[${name}]=${sb}
}

# sbo_set_unsupported NAME - succeed when the download of NAME for this
# architecture (DOWNLOAD_ARCH when it is set, else DOWNLOAD) is UNSUPPORTED or
# UNTESTED. NAME is loaded.
sbo_set_unsupported() {
	local download
	download=$(sbo_info_get "${SB_INFO[$1]}" "DOWNLOAD_${SBS_ARCH}")
	[ -n "${download}" ] || download=$(sbo_info_get "${SB_INFO[$1]}" DOWNLOAD)
	[ "${download}" = UNSUPPORTED ] || [ "${download}" = UNTESTED ]
}

# sbo_set_modules NAME - succeed when the installed _SBo package NAME has
# files under lib/modules/ in its file list.
sbo_set_modules() {
	sbo_record_has_modules "${SBS_INST_REC[$1]:-}"
}

# sbo_set_visit NAME WHY - enter NAME, which is loaded, for the build set:
# block it ("version") when its new version or build is not in the form that
# sbo_compare recognises (only a new dependency can get here so: the others
# were compared), when it is not for this architecture, or ("restart") when
# SB_RESTART is 1 and it has kernel modules, else walk its REQUIRES, then
# append it to SB_SET unless it is blocked. Return 1 for a loop (SB_LOOP set),
# 2 for a read error (SB_ERROR set).
sbo_set_visit() {
	local name=$1 requires dep version build
	local re_version='^[A-Za-z0-9._+~]+$' re_build='^[0-9]+$'
	local -a deps
	[ "${SBS_STATE[${name}]:-}" != done ] || return 0
	version=$(sbo_info_get "${SB_INFO[${name}]}" VERSION)
	build=$(sbo_slackbuild_build "${SBS_SB[${name}]}") || build=""
	SB_WHY[${name}]=$2
	SB_OLD[${name}]=""
	if [ -n "${SBS_INST_VER[${name}]+x}" ]; then
		SB_OLD[${name}]=${SBS_INST_VER[${name}]}-${SBS_INST_BUILD[${name}]}
	fi
	SB_NEW[${name}]=${version}-${build}
	SBS_STATE[${name}]=visiting
	SBS_STACK+=("${name}")
	if ! [[ ${version} =~ ${re_version} ]] || ! [[ ${build} =~ ${re_build} ]]; then
		SB_BLOCKED[${name}]=version
	elif sbo_set_unsupported "${name}"; then
		SB_BLOCKED[${name}]=arch
	elif [ "${SB_RESTART:-0}" = 1 ] && sbo_set_modules "${name}"; then
		SB_BLOCKED[${name}]=restart
	else
		requires=$(sbo_info_get "${SB_INFO[${name}]}" REQUIRES)
		SB_REQ[${name}]=${requires}
		read -ra deps <<<"${requires}"
		for dep in "${deps[@]}"; do
			if [ "${dep}" = '%README%' ]; then
				SB_NOTES+=("readme ${name}")
				continue
			fi
			sbo_set_dep "${dep}" "${name}" || return $?
			if [ -z "${SB_BLOCKED[${name}]+x}" ] && [ -n "${SB_BLOCKED[${dep}]+x}" ]; then
				SB_BLOCKED[${name}]="needs ${dep}"
			fi
		done
	fi
	unset 'SBS_STACK[-1]'
	SBS_STATE[${name}]=done
	[ -n "${SB_BLOCKED[${name}]+x}" ] || SB_SET+=("${name}")
	return 0
}

# sbo_set_dep DEP PARENT - class the dependency DEP of PARENT as the table of
# the spec says, and visit it when it is rebuilt or new. A dependency that is
# neither installed nor in the repository blocks PARENT with "missing DEP".
# Return as sbo_set_visit.
sbo_set_dep() {
	local dep=$1 parent=$2 i rc=0 class tag why
	case "${SBS_STATE[${dep}]:-}" in
	done) return 0 ;;
	visiting)
		SB_LOOP=""
		for i in "${!SBS_STACK[@]}"; do
			if [ -n "${SB_LOOP}" ] || [ "${SBS_STACK[${i}]}" = "${dep}" ]; then
				SB_LOOP="${SB_LOOP:+${SB_LOOP} }${SBS_STACK[${i}]}"
			fi
		done
		return 1
		;;
	esac
	case "${SB_BLACKLIST}" in
	*"
${dep}
"*)
		SB_NOTES+=("blacklisted ${dep} ${parent}")
		# Only an installed package is left alone; one that is not installed
		# cannot be installed, so PARENT lacks it.
		if [ -z "${SBS_INST_TAG[${dep}]+x}" ] && [ -z "${SB_BLOCKED[${parent}]+x}" ]; then
			SB_BLOCKED[${parent}]="missing ${dep}"
		fi
		return 0
		;;
	esac
	if [ -n "${SBS_INST_TAG[${dep}]+x}" ]; then
		tag=${SBS_INST_TAG[${dep}]}
		if [ "${tag}" != _SBo ]; then
			SB_NOTES+=("skipped ${dep} ${tag:--} ${parent}")
			return 0
		fi
		sbo_set_load "${dep}" || rc=$?
		if [ "${rc}" -eq 1 ]; then
			SB_NOTES+=("held ${dep} ${parent} not-in-repository")
			return 0
		elif [ "${rc}" -ne 0 ]; then
			return 2
		fi
		class=$(sbo_compare "${SBS_INST_VER[${dep}]}" "${SBS_INST_BUILD[${dep}]}" \
			"${SB_INFO[${dep}]}" "${SBS_SB[${dep}]}" "${SBS_INST_REC[${dep}]}")
		case "${class}" in
		update | current)
			why="dependency ${parent}"
			[ -z "${SBS_ROOT[${dep}]+x}" ] || why=update
			sbo_set_visit "${dep}" "${why}"
			return $?
			;;
		*) SB_NOTES+=("held ${dep} ${parent} ${class}") ;;
		esac
		return 0
	fi
	sbo_set_load "${dep}" || rc=$?
	if [ "${rc}" -eq 1 ]; then
		[ -n "${SB_BLOCKED[${parent}]+x}" ] || SB_BLOCKED[${parent}]="missing ${dep}"
		return 0
	elif [ "${rc}" -ne 0 ]; then
		return 2
	fi
	sbo_set_visit "${dep}" "new ${parent}"
}

# sbo_set_prune - after the walk of sbo_build_set, keep in SB_SET only what is
# built for an update: each root (an update) that is not blocked, and what a
# kept name requires, down the REQUIRES of the walk (SB_REQ). A dependency
# that only a blocked parent needs is dropped, with its SB_WHY, SB_OLD and
# SB_NEW; the blocked line of its parent says why. The order of SB_SET stays.
# A kept dependency whose SB_WHY names a parent that was dropped or blocked
# gets the first kept parent that requires it.
sbo_set_prune() {
	local name dep kind parent
	local -a work=() deps=() kept=()
	local -A inset=() keep=()
	for name in "${SB_SET[@]}"; do
		inset[${name}]=1
		if [ -n "${SBS_ROOT[${name}]+x}" ]; then
			keep[${name}]=1
			work+=("${name}")
		fi
	done
	while [ "${#work[@]}" -gt 0 ]; do
		name=${work[-1]}
		unset 'work[-1]'
		read -ra deps <<<"${SB_REQ[${name}]:-}"
		for dep in "${deps[@]}"; do
			if [ -n "${inset[${dep}]+x}" ] && [ -z "${keep[${dep}]+x}" ]; then
				keep[${dep}]=1
				work+=("${dep}")
			fi
		done
	done
	for name in "${SB_SET[@]}"; do
		if [ -n "${keep[${name}]+x}" ]; then
			kept+=("${name}")
		else
			unset "SB_WHY[${name}]" "SB_OLD[${name}]" "SB_NEW[${name}]"
		fi
	done
	SB_SET=("${kept[@]}")
	for name in "${SB_SET[@]}"; do
		[ "${SB_WHY[${name}]}" != update ] || continue
		kind=${SB_WHY[${name}]%% *}
		[ -z "${keep[${SB_WHY[${name}]#* }]+x}" ] || continue
		for parent in "${SB_SET[@]}"; do
			read -ra deps <<<"${SB_REQ[${parent}]:-}"
			for dep in "${deps[@]}"; do
				if [ "${dep}" = "${name}" ]; then
					SB_WHY[${name}]="${kind} ${parent}"
					continue 3
				fi
			done
		done
	done
}

# sbo_build_set NAME... - work out what to build to upgrade the installed _SBo
# packages NAME..., which have an update, read from the source selected by
# sbo_source_set: the dependencies, by the table of the spec ("The build set").
# Set SB_SET (names in build order, each once; only what an update that is not
# blocked needs, see sbo_set_prune), SB_WHY ("update", "dependency PARENT" or
# "new PARENT"), SB_OLD and SB_NEW (VERSION-BUILD; SB_OLD is empty for a new
# package), SB_BLOCKED ("missing DEP", "version", "arch", "restart" or "needs
# NAME" for a name that will not be built, which is not in SB_SET; "version" for
# a new dependency whose version or build is not recognised; "restart" only when
# SB_RESTART is 1, a restart is pending for a new kernel, for an installed _SBo
# package with files under lib/modules/), SB_NOTES (lines "held NAME PARENT
# REASON" with REASON installed-newer, not-compared or not-in-repository,
# "skipped NAME TAG PARENT" with TAG "-" for none, "blacklisted NAME PARENT" and
# "readme PARENT"), SB_INFO (the .info text of each name read, backslash-newline
# joined) and SB_REQ (the REQUIRES of each name visited that is not for another
# architecture: the edges the root step follows to skip what needs a package
# that was not built). Return 1 for a dependency loop, with the names in
# SB_LOOP; return 2 when the source cannot be read, with a short reason in
# SB_ERROR. SB_SET is empty on every non-zero return.
sbo_build_set() {
	local record name rc
	local -A SBS_SB=() SBS_STATE=() SBS_INST_TAG=() SBS_INST_VER=() SBS_INST_BUILD=() SBS_ROOT=()
	local -A SBS_INST_REC=()
	local -a SBS_STACK=()
	local SBS_ARCH
	declare -gA SB_WHY=() SB_OLD=() SB_NEW=() SB_BLOCKED=() SB_INFO=() SB_REQ=()
	declare -ga SB_SET=() SB_NOTES=()
	SB_LOOP="" SB_ERROR=""
	SBS_ARCH=$("${CY_UNAME}" -m 2>/dev/null)
	sbo_blacklist_read
	for record in "${CY_PKG_DB}"/*; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		# A second package of the same name does not displace an _SBo one.
		[ "${SBS_INST_TAG[${PK_NAME}]:-}" != _SBo ] || continue
		SBS_INST_TAG[${PK_NAME}]=${PK_TAG}
		SBS_INST_VER[${PK_NAME}]=${PK_VERSION}
		SBS_INST_BUILD[${PK_NAME}]=${PK_BUILD%"${PK_TAG}"}
		SBS_INST_REC[${PK_NAME}]=${record}
	done
	for name in "$@"; do
		SBS_ROOT[${name}]=1
	done
	for name in "$@"; do
		rc=0
		sbo_set_load "${name}" || rc=$?
		if [ "${rc}" -eq 1 ]; then
			SB_ERROR="${name} is not in the repository"
			rc=2
		fi
		[ "${rc}" -ne 0 ] || sbo_set_visit "${name}" update || rc=$?
		if [ "${rc}" -ne 0 ]; then
			SB_SET=()
			return "${rc}"
		fi
	done
	sbo_set_prune
	return 0
}

# sbo_advice_source - find where the advice for broken SBo packages reads
# from, as files only. Return 0 when it can be given: the local copy that
# sbopkg keeps for the repository it is set to (REPO_ROOT/REPO_NAME, with
# /REPO_BRANCH added unless the branch is current or master, in
# /etc/sbopkg/sbopkg.conf, defaulting to sbopkg's /var/lib/sbopkg, with
# CY_ROOT in front) is selected with sbo_source_set, SB_ADV_REPO is "NAME
# BRANCH" and SB_ADV_QUEUEDIR is the QUEUEDIR of the file (default
# /var/lib/sbopkg/queues, with CY_ROOT in front). Otherwise return 1 and set
# SB_ADV_ERROR to the reason: why the repository is not the matching one, or
# that the copy is missing or cannot be read. A git copy is read at HEAD
# with GIT_NO_LAZY_FETCH=1, so that a missing blob is a failure, never a
# download; SB_DEADLINE is set as sbo_query sets it.
sbo_advice_source() {
	local conf=${CY_SBO_ETC}/sbopkg.conf release root queue dir
	SB_ADV_ERROR="" SB_ADV_REPO="" SB_ADV_QUEUEDIR=""
	SB_DEADLINE=$(($(date +%s) + CY_SBO_DEADLINE))
	export GIT_NO_LAZY_FETCH=1
	release=$(cycle_installed_release)
	sbo_repo_select "${release}"
	if [ -n "${SB_UNSUPPORTED}" ]; then
		SB_ADV_ERROR=$(sbo_unsupported_text "${SB_UNSUPPORTED}" \
			"${SB_REPO_NAME}${SB_REPO_BRANCH:+ ${SB_REPO_BRANCH}}" "${release}")
		return 1
	fi
	if ! root=$(sbo_conf_get "${conf}" REPO_ROOT) || ! queue=$(sbo_conf_get "${conf}" QUEUEDIR); then
		SB_ADV_ERROR="REPO_ROOT or QUEUEDIR in /etc/sbopkg/sbopkg.conf is not in a form that is understood"
		return 1
	fi
	[ -n "${root}" ] || root=/var/lib/sbopkg
	[ -n "${queue}" ] || queue=/var/lib/sbopkg/queues
	case "${root}" in
	/*) ;;
	*)
		SB_ADV_ERROR="REPO_ROOT in /etc/sbopkg/sbopkg.conf is not an absolute path"
		return 1
		;;
	esac
	while [ "${root%/}" != "${root}" ]; do
		root=${root%/}
	done
	dir=${CY_ROOT}${root}/${SB_REPO_NAME}
	case "${SB_REPO_BRANCH}" in
	current | master) ;;
	*) dir+=/${SB_REPO_BRANCH} ;;
	esac
	if [ "${SB_TOOL}" = git ]; then
		if [ ! -d "${dir}/.git" ] ||
			! git --git-dir="${dir}/.git" rev-parse --verify -q HEAD >/dev/null 2>&1; then
			SB_ADV_ERROR="the local copy of the SBo repository is missing: run sbopkg -r as root"
			return 1
		fi
		sbo_source_set git "${dir}"
	else
		if [ ! -d "${dir}" ] || [ ! -r "${dir}" ]; then
			SB_ADV_ERROR="the local copy of the SBo repository is missing: run sbopkg -r as root"
			return 1
		fi
		sbo_source_set dir "${dir}"
	fi
	SB_ADV_REPO="${SB_REPO_NAME} ${SB_REPO_BRANCH}"
	SB_ADV_QUEUEDIR=${CY_ROOT}${queue}
	return 0
}

# sbo_advice_kernel_default TEXT - succeed when the text of a .SlackBuild has
# a line KERNEL=${KERNEL:-$(uname -r)}, with blanks around uname -r and with
# or without double quotes around the value and around the command
# substitution; the line may be indented and end in a comment.
sbo_advice_kernel_default() {
	local line
	local re='^\$\{KERNEL:-\$\([[:space:]]*uname[[:space:]]+-r[[:space:]]*\)\}[[:space:]]*(#.*)?$'
	while IFS= read -r line || [ -n "${line}" ]; do
		line=${line#"${line%%[![:space:]]*}"}
		case "${line}" in
		KERNEL=*) ;;
		*) continue ;;
		esac
		line=${line#KERNEL=}
		line=${line//\"/}
		[[ ${line} =~ ${re} ]] && return 0
	done <<<"$1"
	return 1
}

# sbo_advice_visit NAME - walk NAME and the REQUIRES of the repository, depth
# first, and append the names with a command to SB_ADV_ORDER after their
# dependencies. Uses the variables of sbo_advice (adv_cmd, adv_state,
# adv_stack, adv_loop) and SB_INFO and SBS_SB of sbo_set_load. A name that
# cannot be read is skipped; a name that is being walked again is a loop: its
# members are put in adv_loop and the walk does not enter it again.
sbo_advice_visit() {
	local name=$1 dep member found=0
	local -a deps=()
	case "${adv_state[${name}]:-}" in
	2) return 0 ;;
	1)
		for member in "${adv_stack[@]}"; do
			[ "${member}" != "${name}" ] || found=1
			[ "${found}" -eq 0 ] || adv_loop[${member}]=1
		done
		return 0
		;;
	esac
	adv_state[${name}]=1
	adv_stack+=("${name}")
	if sbo_set_load "${name}"; then
		read -r -a deps <<<"$(sbo_info_get "${SB_INFO[${name}]}" REQUIRES)"
		for dep in "${deps[@]}"; do
			[ "${dep}" != "%README%" ] || continue
			sbo_advice_visit "${dep}"
		done
	fi
	unset 'adv_stack[-1]'
	adv_state[${name}]=2
	[ -z "${adv_cmd[${name}]+x}" ] || SB_ADV_ORDER+=("${name}")
	return 0
}

# sbo_advice RESTART NAME... - decide for each broken installed _SBo package
# NAME (repeated names count once) whether sbopkg -i can rebuild it, in the
# source that sbo_advice_source selected (call that first, and only go on
# when it returned 0). RESTART is 1 when a restart is pending. The rows are
# checked in the order of the table of the design, the first one without a
# command deciding. Set SB_ADV_ORDER (the names with a command, each once, in
# dependency order), SB_ADV_NOTE (NAME -> its note lines, separated by
# newlines, for names with a command and a note), SB_ADV_NONE (NAME -> why
# there is no command) and SB_ADV_LOOP (the names of a loop in the
# dependencies that are in the command, which is broken by name order,
# space-separated; empty unless two or more are).
# SB_INFO is reset, as sbo_set_load fills it. Always return 0.
sbo_advice() {
	local restart=$1 name record version build reason compare shown note
	local info sb rc i modules new_version new_build
	local -A SBS_SB=() adv_cmd=() adv_state=() adv_loop=()
	local -a adv_stack=() names=() loop=() slots=()
	declare -gA SB_INFO=()
	SB_ADV_ORDER=()
	declare -gA SB_ADV_NOTE=() SB_ADV_NONE=()
	SB_ADV_LOOP=""
	shift
	sbo_blacklist_read
	[ "$#" -eq 0 ] || mapfile -t names < <(printf '%s\n' "$@" | LC_ALL=C sort -u)
	for name in "${names[@]}"; do
		record=$(sbo_installed_record "${name}")
		if [ -n "${record}" ]; then
			cycle_pkg_split "${record##*/}"
			version=${PK_VERSION}
			build=${PK_BUILD%"${PK_TAG}"}
		fi
		if [ -z "${record}" ]; then
			SB_ADV_NONE[${name}]="not installed as an SBo package"
			continue
		fi
		rc=0
		sbo_set_load "${name}" || rc=$?
		if [ "${rc}" -eq 1 ]; then
			SB_ADV_NONE[${name}]="not in the repository ${SB_ADV_REPO}"
			continue
		elif [ "${rc}" -ne 0 ]; then
			SB_ADV_NONE[${name}]="cannot read the repository"
			continue
		fi
		info=${SB_INFO[${name}]}
		sb=${SBS_SB[${name}]}
		shown=$(sbo_compared_version "${version}" "${record}")
		note=""
		reason=""
		compare=$(sbo_compare "${version}" "${build}" "${info}" "${sb}" "${record}")
		new_version=$(sbo_info_get "${info}" VERSION)
		new_build=$(sbo_slackbuild_build "${sb}") || new_build=""
		case "${compare}" in
		update) note="the repository has ${new_version}-${new_build}, newer than the installed ${shown}-${build}: this upgrades it" ;;
		installed-newer) reason="the repository has ${new_version}-${new_build}, older than the installed ${shown}-${build}: a rebuild would downgrade it" ;;
		not-compared) reason="the version in the repository is not recognised" ;;
		esac
		modules=0
		! sbo_record_has_modules "${record}" || modules=1
		if [ -n "${reason}" ]; then
			:
		elif [[ ${SB_BLACKLIST} == *$'\n'"${name}"$'\n'* ]]; then
			reason="blacklisted in /etc/sbopkg/blacklist"
		elif [ "${modules}" -eq 1 ] && [ "${restart}" = 1 ]; then
			reason="has kernel modules and a restart is pending: rebuild it after the restart"
		fi
		if [ -n "${reason}" ]; then
			SB_ADV_NONE[${name}]=${reason}
			continue
		fi
		if [ "${modules}" -eq 1 ] && ! sbo_advice_kernel_default "${sb}"; then
			note+=${note:+$'\n'}"its SlackBuild does not build the kernel module by default: see its README"
		fi
		if [ -e "${SB_ADV_QUEUEDIR}/${name}.sqf" ]; then
			note+=${note:+$'\n'}"sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P"
		fi
		adv_cmd[${name}]=1
		[ -z "${note}" ] || SB_ADV_NOTE[${name}]=${note}
	done
	for name in "${names[@]}"; do
		[ -z "${adv_cmd[${name}]+x}" ] || sbo_advice_visit "${name}"
	done
	if [ "${#adv_loop[@]}" -gt 0 ]; then
		# Break the loop by name order: the listed members of a loop take
		# the places they have, sorted by name.
		for i in "${!SB_ADV_ORDER[@]}"; do
			[ -z "${adv_loop[${SB_ADV_ORDER[${i}]}]+x}" ] || slots+=("${i}")
		done
		mapfile -t loop < <(for i in "${slots[@]}"; do printf '%s\n' "${SB_ADV_ORDER[${i}]}"; done | LC_ALL=C sort)
		# Only the members that are in the command count: a loop of one
		# listed name needs no line.
		[ "${#loop[@]}" -lt 2 ] || SB_ADV_LOOP="${loop[*]}"
		for i in "${!slots[@]}"; do
			SB_ADV_ORDER[${slots[${i}]}]=${loop[${i}]}
		done
	fi
	return 0
}

# sbo_advice_command - print the command that rebuilds the names in
# SB_ADV_ORDER, as one line to run as root: sbopkg -i NAME, or sbopkg -i "A B"
# for several. Print nothing when there is none.
sbo_advice_command() {
	[ "${#SB_ADV_ORDER[@]}" -gt 0 ] || return 0
	if [ "${#SB_ADV_ORDER[@]}" -eq 1 ]; then
		printf 'sbopkg -i %s\n' "${SB_ADV_ORDER[0]}"
	else
		printf 'sbopkg -i "%s"\n' "${SB_ADV_ORDER[*]}"
	fi
}

# sbo_advice_text HEADER - print the advice of sbo_advice for people: HEADER,
# the command indented by two spaces, each note line as "  NAME: NOTE", then
# "No command for:" with a line "  NAME: REASON" for each name without one
# (sorted by name), and a line naming the loop, when there is one. Print
# nothing when there is neither a command nor a name without one.
sbo_advice_text() {
	local name line
	[ "${#SB_ADV_ORDER[@]}" -gt 0 ] || [ "${#SB_ADV_NONE[@]}" -gt 0 ] || return 0
	printf '%s\n' "$1"
	if [ "${#SB_ADV_ORDER[@]}" -gt 0 ]; then
		printf '  %s\n' "$(sbo_advice_command)"
		for name in "${SB_ADV_ORDER[@]}"; do
			[ -n "${SB_ADV_NOTE[${name}]+x}" ] || continue
			while IFS= read -r line; do
				printf '  %s: %s\n' "${name}" "${line}"
			done <<<"${SB_ADV_NOTE[${name}]}"
		done
	fi
	if [ "${#SB_ADV_NONE[@]}" -gt 0 ]; then
		printf 'No command for:\n'
		while IFS= read -r name; do
			printf '  %s: %s\n' "${name}" "${SB_ADV_NONE[${name}]}"
		done < <(printf '%s\n' "${!SB_ADV_NONE[@]}" | LC_ALL=C sort)
	fi
	if [ -n "${SB_ADV_LOOP}" ]; then
		printf 'These packages need each other, so they are listed in name order: %s\n' "${SB_ADV_LOOP}"
	fi
}

# sbo_advice_block HEADER RESTART KEEP NAME... - print the rebuild advice
# for the _SBo packages NAME (see sbo_advice; RESTART is 1 when a restart is
# pending): the text of sbo_advice_text under HEADER, or, when the local copy
# of the repository cannot be used, one line "No rebuild command: REASON".
# Print nothing when there is neither a command nor a name without one. KEEP
# is 0 for broken, where the findings above give the context: with no command
# the header is left out, and the reason stands alone. KEEP is 1 for the
# kernel-module block and the breakage forecast, which have no such context:
# the header stays, and with an unusable copy a line with the names (two
# spaces and the names) follows it. The status says what was printed: 0 a
# command, 1 the reason for an unusable copy, 2 no command (the names without
# one, or nothing). The advice only reads files, and a failure in it is shown
# as a reason. The caller runs this in a command substitution and reads the
# status there, as sbo_advice_source sets the SB_ variables (and broken_advice
# and upgrade_modules_advice call cycle_config).
sbo_advice_block() {
	local header=$1 restart=$2 keep=$3 block
	shift 3
	if ! sbo_advice_source; then
		if [ "${keep}" = 1 ]; then
			printf '%s\n  %s\n' "${header}" "$*"
		fi
		printf 'No rebuild command: %s\n' "${SB_ADV_ERROR}"
		return 1
	fi
	sbo_advice "${restart}" "$@"
	block=$(sbo_advice_text "${header}")
	[ -n "${block}" ] || return 2
	if [ "${#SB_ADV_ORDER[@]}" -eq 0 ]; then
		if [ "${keep}" != 1 ]; then
			# Only "No command for:": the header would promise a command.
			block=${block#*$'\n'}
		fi
		printf '%s\n' "${block}"
		return 2
	fi
	printf '%s\n' "${block}"
	return 0
}
