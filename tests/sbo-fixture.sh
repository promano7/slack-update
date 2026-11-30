# Fixture helpers for the tests of the SBo upgrades. Sourced after lib.sh and
# src/cycle-common.sh.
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

SBO_FIXTURE=""
SBO_FIXTURE_ALL=()

sbo_fixture_cleanup() {
	local dir
	for dir in "${SBO_FIXTURE_ALL[@]}"; do
		chmod -R u+rwx "${dir}" 2>/dev/null
		rm -rf "${dir}"
	done
}
trap sbo_fixture_cleanup EXIT

# sbo_fixture_new - a new separate root with an os-release, an sbopkg
# configuration for SBo-git current, one repository line, an empty blacklist
# and an empty package database, a cache directory of its own, and CY_*
# resolved against it.
sbo_fixture_new() {
	SBO_FIXTURE=$(mktemp -d -p "${TMPDIR:-/tmp}") || exit 1
	SBO_FIXTURE_ALL+=("${SBO_FIXTURE}")
	local root=${SBO_FIXTURE}/root
	mkdir -p "${root}/etc/sbopkg/repos.d" "${root}/var/lib/pkgtools/packages"
	printf 'VERSION_ID=16.0\nVERSION_CODENAME=current\n' >"${root}/etc/os-release"
	: >"${root}/etc/sbopkg/blacklist"
	export SLACK_UPDATE_TEST_MODE=1
	export SLACK_UPDATE_ROOT=${root}
	cycle_config
	printf 'REPO_NAME=${REPO_NAME:-SBo-git}\nREPO_BRANCH=${REPO_BRANCH:-current}\n' \
		>"${CY_SBO_ETC}/sbopkg.conf"
	# A repository that is not there, never the network; the cache is the
	# fixture's. A test that queries SBo sets its own line.
	sbo_repos_line 'SBo-git current "SBo git repository" _SBo git file:///nonexistent-sbo@current ""'
	export XDG_CACHE_HOME=${SBO_FIXTURE}/cache
}

# sbo_pkg_add NAME VERSION BUILD TAG [FILE...] - install a package record
# NAME-VERSION-x86_64-BUILDTAG that lists the FILEs.
sbo_pkg_add() {
	local name=$1 version=$2 build=$3 tag=$4 record file
	shift 4
	record=${name}-${version}-x86_64-${build}${tag}
	{
		printf 'PACKAGE NAME:  %s\n' "${record}"
		printf 'FILE LIST:\n'
		for file in "$@"; do
			printf '%s\n' "${file}"
		done
	} >"${CY_PKG_DB}/${record}"
}

# sbo_conf KEY VALUE - set KEY in sbopkg.conf to the default form
# KEY=${KEY:-VALUE}, as the file that sbopkg ships has it.
sbo_conf() {
	local file=${CY_SBO_ETC}/sbopkg.conf
	{
		grep -v "^$1=" "${file}"
		printf '%s=${%s:-%s}\n' "$1" "$1" "$2"
	} >"${file}.new"
	mv "${file}.new" "${file}"
}

# sbo_repos_line LINE - make LINE (it may hold several lines) the only
# content of the repository file repos.d/60-test.repo, and remove the others.
sbo_repos_line() {
	rm -f "${CY_SBO_ETC}"/repos.d/*.repo
	printf '%s\n' "$1" >"${CY_SBO_ETC}/repos.d/60-test.repo"
}

# sbo_repo_pkg DIR CATEGORY NAME VERSION BUILD [REQUIRES] [DOWNLOAD]
# [DOWNLOAD_x86_64] - add a SlackBuild to the repository tree in DIR, with its
# .info and a .SlackBuild whose BUILD default is BUILD.
sbo_repo_pkg() {
	local dir=$1/$2/$3 name=$3 version=$4 build=$5
	local requires=${6:-} download=${7:-} download64=${8:-}
	mkdir -p "${dir}"
	{
		printf 'PRGNAM="%s"\n' "${name}"
		printf 'VERSION="%s"\n' "${version}"
		printf 'HOMEPAGE="https://example.invalid/%s"\n' "${name}"
		printf 'DOWNLOAD="%s"\n' "${download}"
		printf 'MD5SUM="00000000000000000000000000000000"\n'
		printf 'DOWNLOAD_x86_64="%s"\n' "${download64}"
		printf 'MD5SUM_x86_64=""\n'
		printf 'REQUIRES="%s"\n' "${requires}"
		printf 'MAINTAINER="Test"\n'
		printf 'EMAIL="test@example.invalid"\n'
	} >"${dir}/${name}.info"
	{
		printf '#!/bin/bash\n\nPRGNAM=%s\nVERSION=${VERSION:-%s}\n' "${name}" "${version}"
		printf 'BUILD=${BUILD:-%s}\nTAG=${TAG:-_SBo}\n' "${build}"
	} >"${dir}/${name}.SlackBuild"
	chmod 0755 "${dir}/${name}.SlackBuild"
}

# sbo_git_repo DIR BRANCH - make DIR a git repository on BRANCH, if it is not
# one, and commit everything in it. The repository serves partial clones, as
# the ones of SBo do.
sbo_git_repo() {
	local dir=$1
	mkdir -p "${dir}"
	[ -d "${dir}/.git" ] || git init -q -b "$2" "${dir}" >/dev/null
	git -C "${dir}" config uploadpack.allowFilter true
	git -C "${dir}" add -A
	git -C "${dir}" -c user.name=test -c user.email=test@example.invalid \
		commit -q --allow-empty -m "sbo fixture" >/dev/null
}

# sbo_rsync_tree DIR - write ChangeLog.txt and SLACKBUILDS.TXT.gz in DIR, in
# the format of SBo, from the CATEGORY/NAME trees in it. Every call changes
# the size or the time of ChangeLog.txt.
sbo_rsync_tree() {
	local dir=$1 info name category n=0
	[ ! -f "${dir}/.changes" ] || n=$(<"${dir}/.changes")
	n=$((n + 1))
	printf '%s\n' "${n}" >"${dir}/.changes"
	printf 'Fixture change %s\n' "${n}" >"${dir}/ChangeLog.txt"
	touch -d "@$((1700000000 + n * 60))" "${dir}/ChangeLog.txt"
	{
		for info in "${dir}"/*/*/*.info; do
			[ -f "${info}" ] || continue
			name=${info##*/}
			name=${name%.info}
			category=${info#"${dir}/"}
			category=${category%%/*}
			printf 'SLACKBUILD NAME: %s\n' "${name}"
			printf 'SLACKBUILD LOCATION: ./%s/%s\n' "${category}" "${name}"
			printf 'SLACKBUILD FILES: \n'
			printf 'SLACKBUILD VERSION: %s\n' \
				"$(sed -n 's/^VERSION="\(.*\)"$/\1/p' "${info}")"
			printf 'SLACKBUILD DOWNLOAD: \n'
			printf 'SLACKBUILD REQUIRES: %s\n' \
				"$(sed -n 's/^REQUIRES="\(.*\)"$/\1/p' "${info}")"
			printf 'SLACKBUILD SHORT DESCRIPTION: %s (fixture)\n\n' "${name}"
		done
	} | gzip -n >"${dir}/SLACKBUILDS.TXT.gz"
}
