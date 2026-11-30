#!/bin/bash
#
# Tests for the command line and the fail-closed preconditions of
# "slack-update broken".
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
# shellcheck source=tests/broken-fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/broken-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

not_completed="The breakage check was not completed."

# Command line.
fixture_new
fixture_stock bash

run_broken --bogus
assert_equal "unknown option exits 64" 64 "${STATUS}"
assert_contains "unknown option is named" "--bogus" "${ERR}"

run_broken --tsv --tsv
assert_equal "repeated option exits 64" 64 "${STATUS}"

run_broken extra
assert_equal "extra argument exits 64" 64 "${STATUS}"

output=$("${SLACK_UPDATE}" --help)
assert_contains "--help lists the broken command" "broken [--tsv]" "${output}"

# A clean fixture: one stock name, no third-party package.
run_broken
assert_equal "clean fixture exits 0" 0 "${STATUS}"

# Fail closed.
fixture_new
fixture_stock bash

SLACK_UPDATE_STOCK_LIST="${FIXTURE}/none" run_broken
assert_equal "missing stock list exits 2" 2 "${STATUS}"
assert_contains "missing stock list names slackpkg update" \
	"slackpkg update" "${ERR}"
assert_contains "missing stock list says not completed" \
	"${not_completed}" "${ERR}"
assert_equal "nothing on stdout when the check failed" "" "${OUT}"

: >"${FIXTURE}/empty-pkglist"
SLACK_UPDATE_STOCK_LIST="${FIXTURE}/empty-pkglist" run_broken
assert_equal "empty stock list exits 2" 2 "${STATUS}"

printf 'SLACKPKGPLUS_repo foo 1.0 x86_64 1 foo-1.0-x86_64-1 ./SLACKPKGPLUS_repo txz\n' \
	>"${FIXTURE}/repo-pkglist"
SLACK_UPDATE_STOCK_LIST="${FIXTURE}/repo-pkglist" run_broken
assert_equal "a list with no stock line exits 2" 2 "${STATUS}"
assert_contains "a list with no stock line says so" \
	"the stock package list has no stock line" "${ERR}"
assert_contains "a list with no stock line says not completed" \
	"${not_completed}" "${ERR}"

SLACK_UPDATE_PKG_DB="${FIXTURE}/none" run_broken
assert_equal "missing package database exits 2" 2 "${STATUS}"
assert_contains "missing package database says not completed" \
	"${not_completed}" "${ERR}"

SLACK_UPDATE_LDD=/nonexistent/ldd run_broken
assert_equal "missing ldd exits 2" 2 "${STATUS}"

SLACK_UPDATE_PYTHON=/nonexistent/python3 run_broken
assert_equal "missing python3 exits 2" 2 "${STATUS}"

printf '#!/bin/sh\necho garbage\n' >"${FIXTURE}/bad-python"
chmod 755 "${FIXTURE}/bad-python"
SLACK_UPDATE_PYTHON="${FIXTURE}/bad-python" run_broken
assert_equal "unreadable Python version exits 2" 2 "${STATUS}"
assert_contains "unreadable Python version says not completed" \
	"${not_completed}" "${ERR}"

finish
