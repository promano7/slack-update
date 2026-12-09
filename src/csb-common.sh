# slack-update - shared code of the csb upgrades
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
# into slack-update-root at their csb-common marker line, after sbo-common.sh,
# whose sbo_version_cmp it uses, and cycle-common.sh, whose cycle_pkg_split it
# uses.

# shellcheck disable=SC2034 # the CB_ variables set here are read by
# slack-update and slack-update-root, which this file is built into.

# csb_branch RELEASE - print the branch of csb for RELEASE: master for
# "current", RELEASE itself for a release of the form N.N. Return 1, printing
# nothing, for anything else.
csb_branch() {
	local re='^[0-9]+\.[0-9]+$'
	if [ "$1" = current ]; then
		printf 'master\n'
	elif [[ $1 =~ ${re} ]]; then
		printf '%s\n' "$1"
	else
		return 1
	fi
}

# csb_installed - print NAME<TAB>VERSION<TAB>BUILD for each installed package
# whose build field is digits followed by exactly _csb (BUILD is the digits),
# sorted by name.
# shellcheck disable=SC2153 # the PK_ variables are set by cycle_pkg_split
csb_installed() {
	local record
	for record in "${CY_PKG_DB}"/*; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		[ "${PK_TAG}" = _csb ] || continue
		printf '%s\t%s\t%s\n' "${PK_NAME}" "${PK_VERSION}" "${PK_BUILD%_csb}"
	done | LC_ALL=C sort -t "$(printf '\t')" -k1,1
}

# csb_installed_any NAME - print VERSION<TAB>BUILD<TAB>TAG of the installed
# package named NAME, with any tag (TAG is empty for none), or nothing. NAME
# is a fixed string.
csb_installed_any() {
	local record
	for record in "${CY_PKG_DB}/$1-"*; do
		[ -f "${record}" ] || continue
		cycle_pkg_split "${record##*/}"
		if [ "${PK_NAME}" = "$1" ]; then
			printf '%s\t%s\t%s\n' "${PK_VERSION}" "${PK_BUILD%"${PK_TAG}"}" "${PK_TAG}"
			return 0
		fi
	done
	return 0
}

# csb_order TEXT - print the names in the text of a BUILD_ORDER file, one per
# line, in order. A carriage return is removed and the blanks around a name
# trimmed; blank lines are skipped; a name with a "/" or a blank inside, or
# one that starts with ".", is dropped; a name that repeats is kept once, at
# its first place.
csb_order() {
	local line seen=$'\n'
	while IFS= read -r line || [ -n "${line}" ]; do
		line=${line//$'\r'/}
		line=${line#"${line%%[![:space:]]*}"}
		line=${line%"${line##*[![:space:]]}"}
		[ -n "${line}" ] || continue
		case "${line}" in
		*/* | *[[:space:]]* | .*) continue ;;
		esac
		case "${seen}" in
		*$'\n'"${line}"$'\n'*) continue ;;
		esac
		seen+=${line}$'\n'
		printf '%s\n' "${line}"
	done <<<"$1"
}

# csb_name_ok NAME - succeed when NAME, a name of BUILD_ORDER, can be a
# package name: letters, digits and . _ + -. The user check and the step csb
# both skip any other name.
csb_name_ok() {
	local re='^[A-Za-z0-9._+-]+$'
	[[ $1 =~ ${re} ]]
}

# csb_names ORDER - print the names of ORDER (one per line, from csb_order)
# that csb_name_ok accepts, in order.
csb_names() {
	local name
	while IFS= read -r name || [ -n "${name}" ]; do
		[ -n "${name}" ] && csb_name_ok "${name}" && printf '%s\n' "${name}"
	done <<<"$1"
	return 0
}

# csb_vb_ok VERSION BUILD - succeed when VERSION is of letters, digits and
# . _ + ~ and BUILD is an integer: a version and build that csb_compare
# compares and that the step csb builds.
csb_vb_ok() {
	local re_version='^[A-Za-z0-9._+~]+$' re_build='^[0-9]+$'
	[[ $1 =~ ${re_version} ]] && [[ $2 =~ ${re_build} ]]
}

# csb_fields TEXT - from the text of a SlackBuild, set CB_VERSION (the V of
# the first VERSION=${VERSION:-V} line) and CB_BUILD (the N of the first
# BUILD=${BUILD:-N} line), each empty when there is none.
csb_fields() {
	local line re_version='^[[:space:]]*VERSION=\$\{VERSION:-([^}]*)\}'
	local re_build='^[[:space:]]*BUILD=\$\{BUILD:-([^}]*)\}'
	local have_version=0 have_build=0
	CB_VERSION=""
	CB_BUILD=""
	while IFS= read -r line || [ -n "${line}" ]; do
		if [ "${have_version}" -eq 0 ] && [[ ${line} =~ ${re_version} ]]; then
			CB_VERSION=${BASH_REMATCH[1]}
			have_version=1
		elif [ "${have_build}" -eq 0 ] && [[ ${line} =~ ${re_build} ]]; then
			CB_BUILD=${BASH_REMATCH[1]}
			have_build=1
		fi
	done <<<"$1"
}

# csb_compare VERSION BUILD SLACKBUILD_TEXT - compare the installed VERSION
# and BUILD with the SlackBuild. Print "update", "current", "installed-newer"
# or "not-compared" (a version that is not of letters, digits and . _ + ~, or
# a build that is not an integer, on either side), and set CB_NEW_VERSION and
# CB_NEW_BUILD.
csb_compare() {
	csb_fields "$3"
	CB_NEW_VERSION=${CB_VERSION}
	CB_NEW_BUILD=${CB_BUILD}
	if csb_vb_ok "$1" "$2" && csb_vb_ok "${CB_NEW_VERSION}" "${CB_NEW_BUILD}"; then
		case "$(sbo_version_cmp "$1" "$2" "${CB_NEW_VERSION}" "${CB_NEW_BUILD}")" in
		newer) printf 'update\n' ;;
		equal) printf 'current\n' ;;
		*) printf 'installed-newer\n' ;;
		esac
	else
		printf 'not-compared\n'
	fi
}

# csb_new_names ORDER_NOW ORDER_BUILT - print, in the order of ORDER_NOW (a
# list of names, one per line), the names for which csb_installed_any prints
# nothing and that are not in ORDER_BUILT: new in csb. When ORDER_BUILT is
# empty (no build is recorded: the first run), a name is new instead when no
# file of CY_REMOVED_DB has it as its package name (the part of the file name
# before -upgraded- or -removed-).
csb_new_names() {
	local name file base removed=$'\n'
	if [ -z "$2" ]; then
		for file in "${CY_REMOVED_DB}"/*; do
			[ -e "${file}" ] || continue
			base=${file##*/}
			base=${base%-upgraded-*}
			base=${base%-removed-*}
			cycle_pkg_split "${base}"
			removed+=${PK_NAME}$'\n'
		done
	fi
	while IFS= read -r name || [ -n "${name}" ]; do
		[ -n "${name}" ] || continue
		[ -z "$(csb_installed_any "${name}")" ] || continue
		if [ -z "$2" ]; then
			case "${removed}" in
			*$'\n'"${name}"$'\n'*) continue ;;
			esac
		else
			case $'\n'"$2"$'\n' in
			*$'\n'"${name}"$'\n'*) continue ;;
			esac
		fi
		printf '%s\n' "${name}"
	done <<<"$1"
}

# csb_stock_version NAME - print VERSION<TAB>BUILD of NAME in the stock
# package list CY_STOCK_LIST (fields 2, 3 and 5 of its lines), or nothing. Only
# stock lines count (D28), and of several the first. NAME is a fixed string.
csb_stock_version() {
	[ -r "${CY_STOCK_LIST}" ] || return 0
	N=$1 awk -v first="${CY_STOCK_FIRST}" '$1 ~ first && NF >= 5 && $2 == ENVIRON["N"] {
		printf "%s\t%s\n", $3, $5
		exit
	}' "${CY_STOCK_LIST}"
}

# csb_cache_dir BRANCH - print the cache directory of BRANCH below
# $XDG_CACHE_HOME (absolute) or $HOME/.cache. Return 1 when XDG_CACHE_HOME is
# set and not absolute, when neither is usable, or when BRANCH could not be
# one directory.
csb_cache_dir() {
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
	case "$1" in
	"" | . | .. | */*) return 1 ;;
	esac
	printf '%s/slack-update/csb/%s\n' "${base}" "$1"
}

# csb_built_commit - print the commit of the first line of CY_CSB_BUILT
# ("COMMIT EPOCH", COMMIT of 40 hex digits), or nothing.
csb_built_commit() {
	local line re='^([0-9a-f]{40})[[:space:]]'
	[ -r "${CY_CSB_BUILT}" ] || return 0
	IFS= read -r line <"${CY_CSB_BUILT}" || [ -n "${line}" ] || return 0
	if [[ ${line} =~ ${re} ]]; then
		printf '%s\n' "${BASH_REMATCH[1]}"
	fi
	return 0
}

# csb_head BRANCH - set CB_HEAD to the head of BRANCH at CY_CSB_URL and
# succeed; return 2 when the remote has no such branch; return 1, with SB_NET
# set to failed or timeout, when it cannot be asked.
csb_head() {
	local out rc=0 line re='^([0-9a-f]{40})[[:space:]]'
	CB_HEAD=""
	out=$(sbo_net "${CY_CSB_TIMEOUT}" git ls-remote "${CY_CSB_URL}" "refs/heads/$1") || rc=$?
	if [ "${rc}" -ne 0 ]; then
		sbo_net_fail "${rc}"
		return 1
	fi
	while IFS= read -r line; do
		if [[ ${line} =~ ${re} ]] && [ "${line#*[[:space:]]}" = "refs/heads/$1" ]; then
			CB_HEAD=${BASH_REMATCH[1]}
			return 0
		fi
	done <<<"${out}"
	return 2
}

# csb_sync CACHE BRANCH - bring the work tree CACHE/repo to the head of BRANCH
# at CY_CSB_URL (a depth-1 fetch; the + of the refspec lets a forced update
# replace the old head). On failure set SB_NET and return 1, the copy as it
# was.
csb_sync() {
	local repo=$1/repo rc=0 ref=refs/remotes/csb/$2
	if [ ! -d "${repo}/.git" ]; then
		rm -rf "${repo}"
		git init -q "${repo}" >/dev/null 2>>"${SB_ERR_LOG:-/dev/null}" || { SB_NET=failed; return 1; }
	fi
	sbo_net "${CY_CSB_TIMEOUT}" git --git-dir="${repo}/.git" fetch -q --depth=1 \
		"${CY_CSB_URL}" "+refs/heads/$2:${ref}" >/dev/null || rc=$?
	if [ "${rc}" -ne 0 ]; then
		sbo_net_fail "${rc}"
		return 1
	fi
	git --git-dir="${repo}/.git" --work-tree="${repo}" reset -q --hard "${ref}" \
		>/dev/null 2>>"${SB_ERR_LOG:-/dev/null}" || { SB_NET=failed; return 1; }
}

# csb_sbo_load - from the SBo cache that sbo_query used, prepare the lookup of
# csb_sbo_version: CB_SBO_KIND is git (files read from the cache's
# repository), rsync (CB_SBO_VER holds name -> version from the cache's
# SLACKBUILDS.TXT.gz: the tree has files only for the packages installed from
# SBo) or empty (nothing to look up: SBo has no answer).
# shellcheck disable=SC2153 # SB_ANSWER is set by sbo-common.sh
csb_sbo_load() {
	local cache line name="" re_name='^SLACKBUILD NAME:[[:space:]]*(.*[^[:space:]])[[:space:]]*$'
	local re_version='^SLACKBUILD VERSION:[[:space:]]*(.*[^[:space:]])[[:space:]]*$'
	declare -gA CB_SBO_VER=()
	CB_SBO_KIND=""
	case "${SB_ANSWER}" in
	none | available) ;;
	*) return 0 ;;
	esac
	cache=$(sbo_cache_dir) || return 0
	case "${SB_TOOL}" in
	git)
		[ -d "${cache}/repo" ] || return 0
		sbo_source_set git "${cache}/repo"
		CB_SBO_KIND=git
		;;
	rsync)
		[ -r "${cache}/tree/SLACKBUILDS.TXT.gz" ] || return 0
		while IFS= read -r line; do
			if [[ ${line} =~ ${re_name} ]]; then
				name=${BASH_REMATCH[1]}
			elif [[ ${line} =~ ${re_version} ]] && [ -n "${name}" ]; then
				[ -n "${CB_SBO_VER[${name}]+x}" ] || CB_SBO_VER[${name}]=${BASH_REMATCH[1]}
				name=""
			fi
		done < <(gzip -dc "${cache}/tree/SLACKBUILDS.TXT.gz" 2>/dev/null | grep -E '^SLACKBUILD (NAME|VERSION):')
		CB_SBO_KIND=rsync
		;;
	esac
	return 0
}

# csb_sbo_version NAME - print VERSION-BUILD of NAME in the SBo source, or
# VERSION alone when there is no build to read (rsync), or nothing when NAME
# is not there or the lookup fails: that never fails the query.
csb_sbo_version() {
	local rel info text version build
	case "${CB_SBO_KIND}" in
	git)
		rel=$(sbo_path "$1") || return 0
		info=$(sbo_cat "${rel}/$1.info") || return 0
		version=$(sbo_info_get "${info}" VERSION)
		[ -n "${version}" ] || return 0
		text=$(sbo_cat "${rel}/$1.SlackBuild") || text=""
		build=$(sbo_slackbuild_build "${text}") || build=""
		if [ -n "${build}" ]; then
			printf '%s-%s\n' "${version}" "${build}"
		else
			printf '%s\n' "${version}"
		fi
		;;
	rsync)
		[ -z "${CB_SBO_VER[$1]+x}" ] || printf '%s\n' "${CB_SBO_VER[$1]}"
		;;
	esac
	return 0
}

# csb_slackbuild REPO NAME - print the text of NAME/NAME.SlackBuild in the
# work tree REPO, or nothing. A link is not read.
csb_slackbuild() {
	local file=$1/$2/$2.SlackBuild
	[ -f "${file}" ] && [ ! -L "${file}" ] || return 0
	cat "${file}"
}

# csb_vb REPO NAME - print the csb VERSION-BUILD of NAME, or nothing when its
# SlackBuild gives no version and build that csb_vb_ok accepts.
csb_vb() {
	csb_fields "$(csb_slackbuild "$1" "$2")"
	if csb_vb_ok "${CB_VERSION}" "${CB_BUILD}"; then
		printf '%s-%s\n' "${CB_VERSION}" "${CB_BUILD}"
	fi
}

# csb_result_build REPO ORDER ORDER_BUILT INSTALLED OUT - write the lines of
# the result to OUT, NAME<TAB>INSTALLED<TAB>NEW<TAB>CLASS. ORDER is the names
# of BUILD_ORDER, ORDER_BUILT those of the recorded build (empty when there is
# none), INSTALLED the output of csb_installed. The installed _csb packages
# come first, each with its csb class and then its conflicts; then the names
# of BUILD_ORDER installed from another source, then the new ones: a new name
# whose SlackBuild gives no version (csb_vb) is not-compared, as the step csb
# does not build it.
csb_result_build() {
	local repo=$1 order=$2 name version build text class new tag
	local other other_vb stock sbo
	: >"$5" || return 1
	while IFS=$'\t' read -r name version build; do
		[ -n "${name}" ] || continue
		new=""
		case $'\n'"${order}"$'\n' in
		*$'\n'"${name}"$'\n'*)
			text=$(csb_slackbuild "${repo}" "${name}")
			class=$(csb_compare "${version}" "${build}" "${text}")
			new=$(csb_vb "${repo}" "${name}")
			;;
		*) class=not-in-csb ;;
		esac
		printf '%s\t%s-%s\t%s\t%s\n' "${name}" "${version}" "${build}" "${new}" "${class}" >>"$5"
		stock=$(csb_stock_version "${name}")
		if [ -n "${stock}" ] && [ "${stock%$'\t'*}-${stock#*$'\t'}" != "${version}-${build}" ]; then
			printf '%s\t%s-%s\t%s-%s\tconflict:stock\n' "${name}" "${version}" "${build}" \
				"${stock%$'\t'*}" "${stock#*$'\t'}" >>"$5"
		fi
		sbo=$(csb_sbo_version "${name}")
		if [ -n "${sbo}" ] && [ "${sbo}" != "${version}-${build}" ] && [ "${sbo}" != "${version}" ]; then
			printf '%s\t%s-%s\t%s\tconflict:SBo\n' "${name}" "${version}" "${build}" "${sbo}" >>"$5"
		fi
	done <<<"$4"
	while IFS= read -r name || [ -n "${name}" ]; do
		[ -n "${name}" ] || continue
		other=$(csb_installed_any "${name}")
		[ -n "${other}" ] || continue
		IFS=$'\t' read -r version build tag <<<"${other}"
		[ "${tag}" != _csb ] || continue
		other_vb=${version}-${build}
		new=$(csb_vb "${repo}" "${name}")
		printf '%s\t%s\t%s\tother-source:%s\n' "${name}" "${other_vb}" "${new}" "${tag:-none}" >>"$5"
		if [ -n "${new}" ] && [ "${new}" != "${other_vb}" ]; then
			printf '%s\t%s\t%s\tconflict:%s\n' "${name}" "${other_vb}" "${new}" "${tag:-none}" >>"$5"
		fi
	done <<<"${order}"
	while IFS= read -r name || [ -n "${name}" ]; do
		[ -n "${name}" ] || continue
		new=$(csb_vb "${repo}" "${name}")
		if [ -n "${new}" ]; then
			printf '%s\t-\t%s\tnew\n' "${name}" "${new}" >>"$5"
		else
			printf '%s\t-\t\tnot-compared\n' "${name}" >>"$5"
		fi
	done < <(csb_new_names "${order}" "$3")
}

# csb_conflict_shown INSTALLED OTHER - succeed when `status` shows the conflict
# of an installed VERSION-BUILD with the one of another source, OTHER: OTHER is
# newer, or the two cannot be compared (a build that is not a number). OTHER is
# VERSION alone when the source gives no build, and then the version decides;
# it is empty when the source gives nothing.
csb_conflict_shown() {
	local re='^[0-9]+$' build=${1##*-} other=$2
	[ -n "${other}" ] && [ "${other}" != "$1" ] || return 1
	case "${other}" in
	*-*) ;;
	*) other+="-${build}" ;;
	esac
	[[ ${build} =~ ${re} ]] && [[ ${other##*-} =~ ${re} ]] || return 0
	[ "$(sbo_version_cmp "${1%-*}" "${build}" "${other%-*}" "${other##*-}")" = newer ]
}

# csb_result_read FILE - set CB_COUNT and CB_ANSWER from a result file: the
# updates and the new names are counted.
csb_result_read() {
	local line
	CB_COUNT=0
	while IFS= read -r line; do
		case "${line}" in
		*"	update" | *"	new") CB_COUNT=$((CB_COUNT + 1)) ;;
		esac
	done <"$1"
	if [ "${CB_COUNT}" -gt 0 ]; then
		CB_ANSWER=available
	else
		CB_ANSWER=none
	fi
}

# csb_built_order - print the names of BUILD_ORDER at the recorded build: the
# lines of CY_CSB_BUILT after the first, through csb_order. Nothing when
# there is no such file or it holds no name (the first run).
csb_built_order() {
	local text
	[ -r "${CY_CSB_BUILT}" ] || return 0
	text=$(tail -n +2 "${CY_CSB_BUILT}" 2>/dev/null) || return 0
	csb_order "${text}"
}

# csb_query_run INSTALLED BRANCH SBO_MARKER - the part of csb_query that
# talks to the network, run under the csb deadline.
csb_query_run() {
	local installed=$1 branch=$2 sbo_marker=$3 cache repo rc=0 head order built
	local built_order key stored name any
	if ! cache=$(csb_cache_dir "${branch}") ||
		! (umask 077 && mkdir -p "${cache}") 2>/dev/null || [ ! -w "${cache}" ]; then
		CB_ANSWER=failed
		return 0
	fi
	repo=${cache}/repo

	# A damaged copy is removed, then fetched again.
	if [ -e "${repo}" ] && ! { [ -d "${repo}/.git" ] &&
		git --git-dir="${repo}/.git" rev-parse --verify -q HEAD >/dev/null 2>&1; }; then
		rm -rf "${repo}" "${cache}/key" "${cache}/result"
	fi

	SB_NET=""
	csb_head "${branch}" || rc=$?
	case "${rc}" in
	0) ;;
	2)
		CB_ANSWER=unsupported
		CB_UNSUPPORTED=no-branch
		return 0
		;;
	*)
		CB_ANSWER=${SB_NET:-failed}
		return 0
		;;
	esac

	head=$(git --git-dir="${repo}/.git" rev-parse --verify -q HEAD 2>/dev/null) || head=""
	if [ "${head}" != "${CB_HEAD}" ]; then
		if ! csb_sync "${cache}" "${branch}"; then
			CB_ANSWER=${SB_NET:-failed}
			return 0
		fi
		head=$(git --git-dir="${repo}/.git" rev-parse --verify -q HEAD 2>/dev/null) || head=""
	fi
	if [ -z "${head}" ] || [ ! -f "${repo}/BUILD_ORDER" ]; then
		rm -rf "${repo}" "${cache}/key" "${cache}/result"
		CB_ANSWER=failed
		return 0
	fi
	# The names the step csb would consider: it ignores the others.
	order=$(csb_names "$(csb_order "$(<"${repo}/BUILD_ORDER")")")

	built=$(csb_built_commit)
	built_order=""
	[ -z "${built}" ] || built_order=$(csb_built_order)

	# The first line is the format of the result: it changes when the code gives
	# another result for the same state, so that an older one is not used.
	key="format 2
${head}
${installed}
"
	while IFS= read -r name || [ -n "${name}" ]; do
		any=$(csb_installed_any "${name}")
		[ -z "${any}" ] || key+="${name} ${any}"$'\n'
	done <<<"${order}"
	key+="${built}
${sbo_marker}
$(stat -c '%s %Y' "${CY_STOCK_LIST}" 2>/dev/null || printf -- '-')"
	# The recorded order, or without one the names removed once; the last
	# line keeps the stored key from ending in a newline, which reading it
	# back would strip.
	key+=$'\n'"${built_order}"$'\n'
	if [ -z "${built_order}" ]; then
		key+=$(ls "${CY_REMOVED_DB}" 2>/dev/null)
		key+=$'\n'
	fi
	key+=end

	if [ -r "${cache}/key" ] && [ -r "${cache}/result" ] &&
		stored=$(<"${cache}/key") && [ "${stored}" = "${key}" ]; then
		csb_result_read "${cache}/result"
		return 0
	fi

	csb_sbo_load
	if ! csb_result_build "${repo}" "${order}" "${built_order}" "${installed}" "${cache}/result.new" ||
		! mv "${cache}/result.new" "${cache}/result" || ! printf '%s\n' "${key}" >"${cache}/key"; then
		CB_ANSWER=failed
		return 0
	fi
	csb_result_read "${cache}/result"
}

# csb_query - check the installed _csb packages against csb. Always succeed.
# Set CB_ANSWER (absent, unsupported, none, available, failed, timeout),
# CB_COUNT (updates plus new names), CB_BRANCH and CB_UNSUPPORTED
# (release-unknown or no-branch, else empty). It runs after sbo_query in the
# same check: the SBo answer and cache serve the conflicts with SBo. The
# comparison is kept in the cache, CACHE/result, for the next query that finds
# the same key.
csb_query() {
	local installed release sbo_marker=- saved_deadline=${SB_DEADLINE:-0}
	case "${SB_ANSWER:-}" in
	none | available) sbo_marker=${SB_MARKER:--} ;;
	esac
	CB_ANSWER="" CB_COUNT=0 CB_BRANCH="" CB_UNSUPPORTED=""

	installed=$(csb_installed)
	if [ -z "${installed}" ]; then
		CB_ANSWER=absent
		return 0
	fi

	release=$(cycle_installed_release)
	if ! CB_BRANCH=$(csb_branch "${release}"); then
		CB_BRANCH=""
		CB_ANSWER=unsupported
		CB_UNSUPPORTED=release-unknown
		return 0
	fi

	SB_DEADLINE=$(($(date +%s) + CY_CSB_DEADLINE))
	csb_query_run "${installed}" "${CB_BRANCH}" "${sbo_marker}"
	SB_DEADLINE=${saved_deadline}
	return 0
}
