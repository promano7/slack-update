#!/bin/bash
#
# check-broken.sh - prototype of the read-only breakage check (Milestone 1a)
#
# Reports installed third-party packages that look broken. It changes nothing
# on the system and needs no root. It exists to collect evidence over several
# real upgrades before the final command is specified; see ROADMAP.md.
#
# It runs ldd on the ELF files of installed packages. ldd asks the dynamic
# loader to resolve the file, so only run this on packages you already trust
# enough to have installed.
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

# The output of ldd is parsed, so it must not be translated.
export LC_ALL=C

readonly PKG_DB=${PKG_DB:-/var/lib/pkgtools/packages}
readonly STOCK_LIST=${STOCK_LIST:-/var/lib/slackpkg/pkglist}

readonly EXIT_CLEAN=0
readonly EXIT_BROKEN=1
readonly EXIT_FAILED=2
readonly EXIT_USAGE=64

# Directories that hold no programs or libraries. Entries under them are not
# opened, which keeps the scan of icon and theme packages short.
readonly SKIP_PREFIXES='^(install/|usr/doc/|usr/man/|usr/info/|usr/include/|usr/share/(icons|themes|locale|help|man|doc|pixmaps|sounds|backgrounds|fonts)/)'

usage() {
	cat <<'EOF'
Usage:
  check-broken.sh scan [--save DIR]
  check-broken.sh compare OLD_SNAPSHOT NEW_SNAPSHOT

scan
  Looks at every installed package whose name is not in the stock package
  list and prints one finding per line, tab-separated:

    missing-lib  PACKAGE  FILE  LIBRARY   a needed library does not resolve
    python-dir   PACKAGE  DIR   CURRENT   files under another Python version
    bundled-lib  PACKAGE  FILE  LIBRARY   unresolved, but shipped in the
                                          same package (informational)

  With --save DIR it also writes a snapshot (the findings and the list of
  installed packages) to a new directory under DIR and prints its path.

  Exit status: 0 no missing-lib or python-dir finding, 1 at least one,
  2 the scan could not run.

compare
  Prints the packages that changed and the findings that appeared or went
  away between two snapshots written by "scan --save".
EOF
}

die() {
	printf 'check-broken: %s\n' "$1" >&2
	exit "${EXIT_FAILED}"
}

# ships_library LIBRARY - true when the package being scanned ships LIBRARY.
# Uses the package_files array of the caller. A package lists the real file
# (libfoo.so.1.2.3) while the needed name (libfoo.so.1) is a symlink made by
# its install script, so a file name that extends LIBRARY also counts.
ships_library() {
	local shipped
	[ -n "${package_files["$1"]:-}" ] && return 0
	for shipped in "${!package_files[@]}"; do
		[[ "${shipped}" == "$1".* ]] && return 0
	done
	return 1
}

# is_elf FILE - true when FILE starts with the ELF magic number.
is_elf() {
	local magic=""
	IFS= read -r -N 4 magic <"$1" 2>/dev/null || true
	[ "${magic}" = $'\x7fELF' ]
}

scan() {
	local save_dir=""
	if [ "$#" -eq 2 ] && [ "$1" = "--save" ]; then
		save_dir=$2
	elif [ "$#" -ne 0 ]; then
		usage >&2
		exit "${EXIT_USAGE}"
	fi

	[ -d "${PKG_DB}" ] || die "package database not found: ${PKG_DB}"
	[ -r "${STOCK_LIST}" ] ||
		die "stock package list not readable: ${STOCK_LIST} (run 'slackpkg update' as root first)"
	command -v ldd >/dev/null 2>&1 || die "ldd not found"

	local python_version=""
	if command -v python3 >/dev/null 2>&1; then
		python_version=$(python3 -c \
			'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) ||
			python_version=""
	fi

	local -A stock_names=()
	local name
	while read -r _ name _; do
		[ -n "${name}" ] && stock_names["${name}"]=1
	done <"${STOCK_LIST}"
	[ "${#stock_names[@]}" -gt 0 ] || die "stock package list is empty: ${STOCK_LIST}"

	local findings
	findings=$(mktemp) || die "cannot create a temporary file"
	# shellcheck disable=SC2064
	trap "rm -f '${findings}'" EXIT

	local packages=0 elf_files=0 unreadable=0
	local record full entry path in_list ldd_output line library version dir
	local -A package_files seen_python_dirs

	for record in "${PKG_DB}"/*; do
		[ -f "${record}" ] || continue
		full=${record##*/}
		name=${full%-*-*-*}
		[ -n "${stock_names["${name}"]:-}" ] && continue
		packages=$((packages + 1))

		# First pass: the base names of the files the package ships, to tell
		# a bundled library from a missing one.
		package_files=()
		in_list=0
		while IFS= read -r entry; do
			if [ "${in_list}" -eq 0 ]; then
				[ "${entry}" = "FILE LIST:" ] && in_list=1
				continue
			fi
			[ "${entry: -1}" = "/" ] && continue
			package_files["${entry##*/}"]=1
		done <"${record}"

		# Second pass: the checks.
		seen_python_dirs=()
		in_list=0
		while IFS= read -r entry; do
			if [ "${in_list}" -eq 0 ]; then
				[ "${entry}" = "FILE LIST:" ] && in_list=1
				continue
			fi
			[ "${entry: -1}" = "/" ] && continue

			if [ -n "${python_version}" ] &&
				[[ "${entry}" =~ ^(usr/lib(64)?/python([0-9]+\.[0-9]+))/ ]]; then
				dir=${BASH_REMATCH[1]}
				version=${BASH_REMATCH[3]}
				if [ "${version}" != "${python_version}" ] &&
					[ -z "${seen_python_dirs["${dir}"]:-}" ]; then
					seen_python_dirs["${dir}"]=1
					printf 'python-dir\t%s\t/%s\tcurrent=%s\n' \
						"${full}" "${dir}" "${python_version}" >>"${findings}"
				fi
			fi

			[[ "${entry}" =~ ${SKIP_PREFIXES} ]] && continue
			path="/${entry}"
			[ -f "${path}" ] && [ ! -L "${path}" ] || continue
			if [ ! -r "${path}" ]; then
				unreadable=$((unreadable + 1))
				continue
			fi
			is_elf "${path}" || continue
			elf_files=$((elf_files + 1))

			ldd_output=$(ldd "${path}" 2>&1) || true
			while IFS= read -r line; do
				[[ "${line}" == *"=> not found"* ]] || continue
				read -r library _ <<<"${line}"
				if ships_library "${library}"; then
					printf 'bundled-lib\t%s\t%s\t%s\n' \
						"${full}" "${path}" "${library}" >>"${findings}"
				else
					printf 'missing-lib\t%s\t%s\t%s\n' \
						"${full}" "${path}" "${library}" >>"${findings}"
				fi
			done <<<"${ldd_output}"
		done <"${record}"
	done

	sort -u -o "${findings}" "${findings}"
	cat "${findings}"

	local broken informational
	broken=$(grep -c -E '^(missing-lib|python-dir)	' "${findings}") || true
	informational=$(grep -c '^bundled-lib	' "${findings}") || true
	{
		printf 'check-broken: %d third-party packages, %d ELF files checked\n' \
			"${packages}" "${elf_files}"
		printf 'check-broken: %d findings, %d informational, %d files not readable\n' \
			"${broken}" "${informational}" "${unreadable}"
		[ -n "${python_version}" ] ||
			printf 'check-broken: python3 not found, Python directories not checked\n'
		printf 'check-broken: checks done: needed libraries (ldd), Python module directories\n'
	} >&2

	if [ -n "${save_dir}" ]; then
		local snapshot
		snapshot="${save_dir}/$(date +%Y-%m-%dT%H-%M-%S)"
		mkdir -p "${snapshot}" || die "cannot create ${snapshot}"
		cp "${findings}" "${snapshot}/findings.txt"
		# shellcheck disable=SC2012
		ls "${PKG_DB}" | sort >"${snapshot}/packages.txt"
		{
			printf 'date=%s\n' "$(date -Is)"
			printf 'kernel=%s\n' "$(uname -r)"
			printf 'python=%s\n' "${python_version}"
			printf 'third_party_packages=%d\n' "${packages}"
			printf 'elf_files=%d\n' "${elf_files}"
		} >"${snapshot}/meta.txt"
		printf 'check-broken: snapshot written to %s\n' "${snapshot}" >&2
	fi

	[ "${broken}" -eq 0 ] && exit "${EXIT_CLEAN}"
	exit "${EXIT_BROKEN}"
}

compare() {
	if [ "$#" -ne 2 ]; then
		usage >&2
		exit "${EXIT_USAGE}"
	fi
	local old=$1 new=$2 file
	for file in "${old}/packages.txt" "${old}/findings.txt" \
		"${new}/packages.txt" "${new}/findings.txt"; do
		[ -r "${file}" ] || die "not a snapshot, missing ${file}"
	done

	printf '# Packages removed or replaced\n'
	comm -23 "${old}/packages.txt" "${new}/packages.txt"
	printf '\n# Packages added or upgraded\n'
	comm -13 "${old}/packages.txt" "${new}/packages.txt"
	printf '\n# Findings that appeared\n'
	comm -13 "${old}/findings.txt" "${new}/findings.txt"
	printf '\n# Findings that went away\n'
	comm -23 "${old}/findings.txt" "${new}/findings.txt"
}

main() {
	if [ "$#" -eq 0 ]; then
		usage >&2
		exit "${EXIT_USAGE}"
	fi
	local command=$1
	shift
	case "${command}" in
	scan) scan "$@" ;;
	compare) compare "$@" ;;
	-h | --help) usage ;;
	*)
		printf 'check-broken: unknown command: %s\n' "${command}" >&2
		usage >&2
		exit "${EXIT_USAGE}"
		;;
	esac
}

main "$@"
