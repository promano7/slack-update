# slack-update - shared code of the csb upgrades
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
	local re_version='^[A-Za-z0-9._+~]+$' re_build='^[0-9]+$'
	csb_fields "$3"
	CB_NEW_VERSION=${CB_VERSION}
	CB_NEW_BUILD=${CB_BUILD}
	if [[ $1 =~ ${re_version} ]] && [[ ${CB_NEW_VERSION} =~ ${re_version} ]] &&
		[[ $2 =~ ${re_build} ]] && [[ ${CB_NEW_BUILD} =~ ${re_build} ]]; then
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
# package list CY_STOCK_LIST (fields 2, 3 and 5 of its lines), or nothing.
# NAME is a fixed string.
csb_stock_version() {
	[ -r "${CY_STOCK_LIST}" ] || return 0
	N=$1 awk '$2 == ENVIRON["N"] { printf "%s\t%s\n", $3, $5; exit }' "${CY_STOCK_LIST}"
}
