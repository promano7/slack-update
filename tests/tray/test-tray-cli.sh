#!/bin/bash
#
# Tests for the command line of slack-update-tray and for the make targets.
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

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_dir=$(dirname "$(dirname "${tests_dir}")")
# shellcheck source=tests/lib.sh
. "${tests_dir}/../lib.sh"

: "${SLACK_UPDATE_TRAY_BUILT:?SLACK_UPDATE_TRAY_BUILT must be the path of the built slack-update-tray}"
: "${EXPECTED_VERSION:?EXPECTED_VERSION must be the version of the build}"

err_file=$(mktemp)
trap 'rm -f "${err_file}"' EXIT

OUT=$("${SLACK_UPDATE_TRAY_BUILT}" --version 2>"${err_file}")
STATUS=$?
assert_equal "--version: exit 0" 0 "${STATUS}"
assert_equal "--version: prints the version" \
	"slack-update-tray ${EXPECTED_VERSION}" "${OUT}"

OUT=$("${SLACK_UPDATE_TRAY_BUILT}" --bogus 2>"${err_file}")
STATUS=$?
assert_equal "--bogus: exit 64" 64 "${STATUS}"
assert_equal "--bogus: nothing on stdout" "" "${OUT}"
assert_contains "--bogus: usage on stderr" "usage" "$(cat "${err_file}")"

# Root is refused. A user namespace (unshare -r) gives an EUID of 0 without
# real root.
if unshare -r true 2>/dev/null; then
	OUT=$(unshare -r "${SLACK_UPDATE_TRAY_BUILT}" 2>"${err_file}")
	STATUS=$?
	assert_equal "root: exit 2" 2 "${STATUS}"
	assert_contains "root: says why" \
		"slack-update-tray: the tray never runs as root" "$(cat "${err_file}")"
else
	printf '# skipped: unshare -r not available\n'
fi

# The tray stays out of the default build and the install of the first version.
for target in all install; do
	OUT=$(make -n -C "${repo_dir}" "${target}" 2>&1)
	case "${OUT}" in
	*tray*) fail "make ${target} does not mention the tray" "${OUT}" ;;
	*) pass "make ${target} does not mention the tray" ;;
	esac
done

finish
