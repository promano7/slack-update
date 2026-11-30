# Fixture helpers for the tests of the csb upgrades. Sourced after lib.sh,
# src/cycle-common.sh and tests/sbo-fixture.sh.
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

# csb_fixture_new - a new separate root with an os-release, an empty package
# database, an empty stock package list and an empty removed packages
# directory, and CY_* resolved against it; csb is a repository that is not
# there, never the network (a test that queries csb sets its own).
csb_fixture_new() {
	export SLACK_UPDATE_CSB_URL=file:///nonexistent-csb
	sbo_fixture_new
	mkdir -p "${CY_SLACKPKG_LIB}" "${CY_REMOVED_DB}"
	: >"${CY_STOCK_LIST}"
}

# csb_pkg_add NAME VERSION BUILD TAG [FILE...] - install a package record.
csb_pkg_add() {
	sbo_pkg_add "$@"
}

# csb_repo_new DIR BRANCH NAME... - a git repository on BRANCH whose
# BUILD_ORDER lists the names, one per line. Nothing is committed.
csb_repo_new() {
	local dir=$1 branch=$2 name
	shift 2
	mkdir -p "${dir}"
	[ -d "${dir}/.git" ] || git init -q -b "${branch}" "${dir}" >/dev/null
	git -C "${dir}" checkout -q -B "${branch}" >/dev/null 2>&1
	: >"${dir}/BUILD_ORDER"
	for name in "$@"; do
		printf '%s\n' "${name}" >>"${dir}/BUILD_ORDER"
	done
}

# csb_repo_pkg DIR NAME VERSION BUILD [RESULT] - write NAME/NAME.SlackBuild in
# DIR: a fake that honours TMP, OUTPUT, VERSION, BUILD and TAG and records its
# environment in $TMP/../calls. RESULT is ok (the default; it writes the
# package $OUTPUT/NAME-VERSION-x86_64-BUILD_csb.txz), fail (exit 1), nopkg
# (exit 0, no file) or wrongver (a package of version 0.0).
csb_repo_pkg() {
	local dir=$1/$2 name=$2 version=$3 build=$4 result=${5:-ok} file
	mkdir -p "${dir}"
	file=${dir}/${name}.SlackBuild
	{
		printf '#!/bin/bash\n\nPRGNAM=%s\n' "${name}"
		printf 'VERSION=${VERSION:-%s}\nBUILD=${BUILD:-%s}\n' "${version}" "${build}"
		printf 'TAG=${TAG:-_csb}\nTMP=${TMP:-/tmp/csb}\nOUTPUT=${OUTPUT:-/tmp}\n\n'
		cat <<'FAKE'
mkdir -p "${TMP}"
{
	printf 'PRGNAM=%s\n' "${PRGNAM}"
	printf 'VERSION=%s\n' "${VERSION}"
	printf 'BUILD=%s\n' "${BUILD}"
	printf 'TAG=%s\n' "${TAG}"
	printf 'TMP=%s\n' "${TMP}"
	printf 'OUTPUT=%s\n' "${OUTPUT}"
	printf 'PWD=%s\n' "$(pwd)"
} >>"${TMP}/../calls"
FAKE
		case "${result}" in
		ok) printf ': >"${OUTPUT}/${PRGNAM}-${VERSION}-x86_64-${BUILD}${TAG}.txz"\n' ;;
		wrongver) printf ': >"${OUTPUT}/${PRGNAM}-0.0-x86_64-${BUILD}${TAG}.txz"\n' ;;
		fail) printf 'exit 1\n' ;;
		nopkg) ;;
		esac
		printf 'exit 0\n'
	} >"${file}"
	chmod 0755 "${file}"
}

# csb_repo_commit DIR MESSAGE - commit everything in DIR. The repository
# serves partial clones.
csb_repo_commit() {
	git -C "$1" config uploadpack.allowFilter true
	git -C "$1" add -A
	git -C "$1" -c user.name=test -c user.email=test@example.invalid \
		commit -q --allow-empty -m "$2" >/dev/null
}

# csb_stock_add NAME VERSION BUILD - add NAME to the stock package list.
csb_stock_add() {
	printf 'slackware64 %s %s x86_64 %s %s-%s-x86_64-%s ./slackware64/l txz\n' \
		"$1" "$2" "$3" "$1" "$2" "$3" >>"${CY_STOCK_LIST}"
}

# csb_removed_add FILENAME - an empty file in the removed packages directory
# of the separate root.
csb_removed_add() {
	: >"${CY_REMOVED_DB}/$1"
}

# csb_built_write COMMIT NAME... - write csb-built as the root step does: the
# line "COMMIT EPOCH", then the names of BUILD_ORDER at that commit.
csb_built_write() {
	local commit=$1 name
	shift
	mkdir -p "$(dirname "${CY_CSB_BUILT}")"
	{
		printf '%s 1700000000\n' "${commit}"
		for name in "$@"; do
			printf '%s\n' "${name}"
		done
	} >"${CY_CSB_BUILT}"
}
