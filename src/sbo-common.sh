# slack-update - shared code of the SBo upgrades
#
# Copyright (C) 2026 promano7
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
# and a # comment. A key that is not set, or a missing file, prints nothing.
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
			value=${BASH_REMATCH[2]}
		elif [[ ${line} =~ ${re_default_dq} ]]; then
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

# sbo_installed - print NAME<TAB>VERSION<TAB>BUILD for each installed package
# whose build field is a number followed by exactly _SBo (BUILD is the
# number), sorted by name, without the names in the blacklist of sbopkg (one
# per line; # starts a comment; blanks around a name are dropped).
sbo_installed() {
	local record line name listed="" blacklist=${CY_SBO_ETC}/blacklist
	if [ -r "${blacklist}" ]; then
		while IFS= read -r line || [ -n "${line}" ]; do
			line=${line%%#*}
			line=${line#"${line%%[![:space:]]*}"}
			line=${line%"${line##*[![:space:]]}"}
			[ -n "${line}" ] && listed="${listed}
${line}
"
		done <"${blacklist}"
	fi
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

# sbo_compare VERSION BUILD INFO_TEXT SLACKBUILD_TEXT - compare the installed
# VERSION and BUILD with the repository's .info and .SlackBuild. Print
# "update", "current", "installed-newer" or "not-compared" (a version that is
# not of letters, digits and . _ + ~, or a build that is not an integer, on
# either side), and set SB_NEW_VERSION and SB_NEW_BUILD.
sbo_compare() {
	local re_version='^[A-Za-z0-9._+~]+$' re_build='^[0-9]+$'
	SB_NEW_VERSION=$(sbo_info_get "$3" VERSION)
	SB_NEW_BUILD=$(sbo_slackbuild_build "$4") || SB_NEW_BUILD=""
	if [[ $1 =~ ${re_version} ]] && [[ ${SB_NEW_VERSION} =~ ${re_version} ]] &&
		[[ $2 =~ ${re_build} ]] && [[ ${SB_NEW_BUILD} =~ ${re_build} ]]; then
		case "$(sbo_version_cmp "$1" "$2" "${SB_NEW_VERSION}" "${SB_NEW_BUILD}")" in
		newer) printf 'update\n' ;;
		equal) printf 'current\n' ;;
		*) printf 'installed-newer\n' ;;
		esac
	else
		printf 'not-compared\n'
	fi
}
