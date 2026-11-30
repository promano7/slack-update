#!/bin/bash
#
# Tests for "slack-update broken": naming the package that used to ship a
# missing library, from the removed-packages records.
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

# new_case - a fresh fixture with one package that misses libicuuc.so.78.
new_case() {
	fixture_new
	fixture_stock bash icu4c
	fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo
	fixture_elf usr/bin/foo
	fixture_ldd usr/bin/foo $'\tlibicuuc.so.78 => not found'
}

# run_origin - run with --tsv and set ORIGIN to field 5 of the output.
run_origin() {
	run_broken --tsv
	ORIGIN=$(printf '%s\n' "${OUT}" | cut -f5)
}

new_case
fixture_removed 'icu4c-78.3-x86_64-1-upgraded-2026-11-11,18:20:42' \
	usr/lib64/libicuuc.so.78.3 usr/lib64/libicudata.so.78.3
run_origin
assert_equal "an upgraded record names the package" \
	"icu4c-78.3-x86_64-1" "${ORIGIN}"
assert_equal "a named origin keeps exit 1" 1 "${STATUS}"

new_case
fixture_removed 'oldicu-1.0-x86_64-1' usr/lib64/libicuuc.so.78
run_origin
assert_equal "a removed record names the package" \
	"oldicu-1.0-x86_64-1" "${ORIGIN}"

new_case
fixture_removed 'icu4c-78.3-x86_64-1_csb-upgraded-2026-11-11,18:20:42' \
	usr/lib64/libicuuc.so.78.3
run_origin
assert_equal "a tagged record is not used" "-" "${ORIGIN}"

new_case
fixture_removed 'icu4c-78.3-x86_64-1-upgraded-2026-11-11,18:20:42' \
	usr/lib64/libicuuc.so.78.3
fixture_removed 'icu4c-78.2-x86_64-1-upgraded-2026-08-21,09:25:34' \
	usr/lib64/libicuuc.so.78.2
touch -d 2026-01-01 \
	"${FIXTURE}/removed/icu4c-78.3-x86_64-1-upgraded-2026-11-11,18:20:42"
run_origin
assert_equal "the record modified last wins" \
	"icu4c-78.2-x86_64-1" "${ORIGIN}"

new_case
fixture_removed 'other-1.0-x86_64-1' usr/lib64/libicuuc.so.789
run_origin
assert_equal "a longer library name does not match" "-" "${ORIGIN}"

new_case
SLACK_UPDATE_REMOVED_DB="${FIXTURE}/none" run_broken --tsv
assert_equal "missing removed-packages directory gives no origin" "-" \
	"$(printf '%s\n' "${OUT}" | cut -f5)"
assert_equal "missing removed-packages directory keeps exit 1" 1 "${STATUS}"
assert_contains "missing removed-packages directory warns" "warning" "${ERR}"
case "${ERR}" in
*"not completed"*) fail "missing removed-packages directory is not a failure" "${ERR}" ;;
*) pass "missing removed-packages directory is not a failure" ;;
esac

finish
