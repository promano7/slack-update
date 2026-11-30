#!/bin/bash
#
# Tests for the command line of slack-update.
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

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${EXPECTED_VERSION:?EXPECTED_VERSION must be the version being built}"

output=$("${SLACK_UPDATE}" --version 2>&1)
status=$?
assert_equal "--version exits 0" 0 "${status}"
assert_equal "--version prints name and version" \
	"slack-update ${EXPECTED_VERSION}" "${output}"

output=$("${SLACK_UPDATE}" -V 2>&1)
assert_equal "-V prints the same as --version" \
	"slack-update ${EXPECTED_VERSION}" "${output}"

output=$("${SLACK_UPDATE}" --help 2>/dev/null)
status=$?
assert_equal "--help exits 0" 0 "${status}"
assert_contains "--help prints the usage on stdout" "Usage: slack-update" "${output}"

output=$("${SLACK_UPDATE}" 2>/dev/null)
status=$?
assert_equal "no argument exits 64" 64 "${status}"
assert_equal "no argument prints nothing on stdout" "" "${output}"

output=$("${SLACK_UPDATE}" --no-such-option 2>&1 >/dev/null)
status=$?
assert_equal "unknown argument exits 64" 64 "${status}"
assert_contains "unknown argument is named on stderr" \
	"unknown argument: --no-such-option" "${output}"

finish
