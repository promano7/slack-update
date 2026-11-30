# Fixture helpers for the tests of "slack-update broken". Sourced by the
# tests/test-broken-*.sh files, after lib.sh.
#
# Each fixture is a temporary directory that stands in for the package
# database, the stock package list, the removed-packages directory, the
# installed files and the state directory. The command is pointed at it
# through its SLACK_UPDATE_* environment overrides.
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

FIXTURE_TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
FIXTURE=""
FIXTURE_ALL=()
# Fixtures are created here; each fixture sets TMPDIR to a directory of its
# own for the command, so it cannot be used for the next fixture.
FIXTURE_BASE_TMP=${TMPDIR:-/tmp}

fixture_cleanup() {
	local dir
	for dir in "${FIXTURE_ALL[@]}"; do
		chmod -R u+rwx "${dir}" 2>/dev/null
		rm -rf "${dir}"
	done
}
trap fixture_cleanup EXIT

# fixture_new - start a new, empty fixture and point the command at it.
fixture_new() {
	FIXTURE=$(mktemp -d -p "${FIXTURE_BASE_TMP}") || exit 1
	FIXTURE_ALL+=("${FIXTURE}")
	mkdir -p "${FIXTURE}/root" "${FIXTURE}/packages" "${FIXTURE}/removed" \
		"${FIXTURE}/state" "${FIXTURE}/ldd" "${FIXTURE}/home" "${FIXTURE}/tmp"
	export TMPDIR="${FIXTURE}/tmp"
	: >"${FIXTURE}/pkglist"
	printf '#!/bin/sh\necho 3.12\n' >"${FIXTURE}/python3"
	chmod 755 "${FIXTURE}/python3"
	export SLACK_UPDATE_ROOT="${FIXTURE}/root"
	export SLACK_UPDATE_PKG_DB="${FIXTURE}/packages"
	export SLACK_UPDATE_STOCK_LIST="${FIXTURE}/pkglist"
	export SLACK_UPDATE_REMOVED_DB="${FIXTURE}/removed"
	export SLACK_UPDATE_LDD="${FIXTURE_TESTS_DIR}/fake-ldd.sh"
	export SLACK_UPDATE_PYTHON="${FIXTURE}/python3"
	export XDG_STATE_HOME="${FIXTURE}/state"
	export HOME="${FIXTURE}/home"
	export FAKE_LDD_DIR="${FIXTURE}/ldd"
	# The rebuild advice reads sbopkg and its files only through the root
	# above, and only when sbopkg is there: by default it is not.
	export SLACK_UPDATE_TEST_MODE=1
	export SLACK_UPDATE_SBOPKG=/nonexistent
}

# fixture_stock NAME... - add package names to the stock package list.
fixture_stock() {
	local name
	for name in "$@"; do
		printf 'slackware64 %s 1.0 x86_64 1 %s-1.0-x86_64-1 ./slackware64/a txz\n' \
			"${name}" "${name}" >>"${FIXTURE}/pkglist"
	done
}

# fixture_record FILE FULLNAME ENTRY... - write a package record.
fixture_record() {
	local file=$1 full=$2 entry
	shift 2
	{
		printf 'PACKAGE NAME:     %s\n' "${full}"
		printf 'PACKAGE DESCRIPTION:\n'
		printf 'FILE LIST:\n'
		printf './\n'
		for entry in "$@"; do
			printf '%s\n' "${entry}"
		done
	} >"${file}"
}

# fixture_package FULLNAME ENTRY... - install a package: write its record
# and create its files (directories for entries that end in a slash).
fixture_package() {
	local full=$1 entry
	shift
	fixture_record "${FIXTURE}/packages/${full}" "${full}" "$@"
	for entry in "$@"; do
		if [ "${entry: -1}" = "/" ]; then
			mkdir -p "${FIXTURE}/root/${entry}"
		else
			mkdir -p "$(dirname "${FIXTURE}/root/${entry}")"
			printf 'not a program\n' >"${FIXTURE}/root/${entry}"
		fi
	done
}

# fixture_elf PATH - make an installed file start with the ELF magic number.
fixture_elf() {
	printf '\177ELF fixture\n' >"${FIXTURE}/root/$1"
}

# fixture_ldd PATH OUTPUT [STATUS] - what the fake ldd prints for a file.
fixture_ldd() {
	local key="${FIXTURE}/root/$1"
	key=${key//\//_}
	printf '%s\n' "$2" >"${FAKE_LDD_DIR}/${key}.out"
	printf '%s\n' "${3:-0}" >"${FAKE_LDD_DIR}/${key}.status"
}

# fixture_ldd_hook PATH SCRIPT - a shell script the fake ldd runs before it
# answers for a file. The command's temporary directory is under
# $FIXTURE/tmp, which fixture_new makes the TMPDIR.
fixture_ldd_hook() {
	local key="${FIXTURE}/root/$1"
	key=${key//\//_}
	printf '%s\n' "$2" >"${FAKE_LDD_DIR}/${key}.run"
}

# fixture_removed RECORD ENTRY... - add a record of a removed package.
fixture_removed() {
	local record=$1
	shift
	fixture_record "${FIXTURE}/removed/${record}" "${record%-upgraded-*}" "$@"
}

# run_broken ARGS... - run the command; sets OUT, ERR and STATUS.
# shellcheck disable=SC2034 # OUT, STATUS and ERR are read by the tests that source this
run_broken() {
	OUT=$("${SLACK_UPDATE}" broken "$@" 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
}
