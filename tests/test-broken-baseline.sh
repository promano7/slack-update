#!/bin/bash
#
# Tests for the baseline of "slack-update broken": the state files and the
# new, known and unknown marks.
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

# new_case - a fresh fixture with one broken package, foo.
new_case() {
	fixture_new
	fixture_stock bash
	fixture_package foo-1.0-x86_64-1_SBo usr/lib64/python3.11/site-packages/foo.py
	STATE="${FIXTURE}/state/slack-update"
}

# mark_of NAME - field 6 of the --tsv line of package NAME in OUT.
mark_of() {
	printf '%s\n' "${OUT}" | awk -F '\t' -v name="$1" \
		'index($2, name "-") == 1 { print $6 }'
}

new_case
run_broken --tsv
assert_equal "first run marks unknown" "unknown" "$(mark_of foo)"
assert_equal "first run writes broken-last" "slack-update broken state 1" \
	"$(head -n 1 "${STATE}/broken-last" 2>/dev/null)"
assert_equal "first run writes no reference" "no" \
	"$([ -e "${STATE}/broken-reference" ] && echo yes || echo no)"
assert_equal "state directory is private" "700" \
	"$(stat -c %a "${STATE}" 2>/dev/null)"

run_broken --tsv
assert_equal "same packages keep unknown" "unknown" "$(mark_of foo)"
assert_equal "same packages write no reference" "no" \
	"$([ -e "${STATE}/broken-reference" ] && echo yes || echo no)"

fixture_package other-1.0-x86_64-1_SBo usr/share/other/data
run_broken --tsv
assert_equal "changed packages create the reference" "yes" \
	"$([ -e "${STATE}/broken-reference" ] && echo yes || echo no)"
assert_equal "a finding of the earlier check is known" "known" \
	"$(mark_of foo)"

fixture_package baz-1.0-x86_64-1_csb usr/lib/python3.10/site-packages/baz.py
run_broken --tsv
assert_equal "a finding that appeared is new" "new" "$(mark_of baz)"
assert_equal "the older finding stays known" "known" "$(mark_of foo)"

run_broken --tsv
assert_equal "a second run keeps new" "new" "$(mark_of baz)"
assert_equal "a second run keeps known" "known" "$(mark_of foo)"

mv "${FIXTURE}/packages/foo-1.0-x86_64-1_SBo" \
	"${FIXTURE}/packages/foo-1.1-x86_64-1_SBo"
run_broken --tsv
assert_equal "a rebuilt package that is still broken is known" "known" \
	"$(mark_of foo)"

printf 'garbage\n' >"${STATE}/broken-reference"
run_broken --tsv
assert_equal "a corrupt reference gives unknown" "unknown" "$(mark_of foo)"
assert_contains "a corrupt reference warns" "warning" "${ERR}"
assert_equal "a corrupt reference keeps exit 1" 1 "${STATUS}"

# A failed check leaves the state as it was.
new_case
run_broken --tsv
fixture_package other-1.0-x86_64-1_SBo usr/share/other/data
run_broken --tsv
cp "${STATE}/broken-last" "${FIXTURE}/last.before"
cp "${STATE}/broken-reference" "${FIXTURE}/reference.before"
fixture_package third-1.0-x86_64-1_SBo usr/share/third/data
: >"${FIXTURE}/empty-pkglist"
SLACK_UPDATE_STOCK_LIST="${FIXTURE}/empty-pkglist" run_broken --tsv
assert_equal "the failed check exits 2" 2 "${STATUS}"
assert_equal "a failed check leaves broken-last" "same" \
	"$(cmp -s "${FIXTURE}/last.before" "${STATE}/broken-last" && echo same)"
assert_equal "a failed check leaves broken-reference" "same" \
	"$(cmp -s "${FIXTURE}/reference.before" "${STATE}/broken-reference" && echo same)"

# The report for people also updates the state.
new_case
run_broken
assert_equal "the plain report writes broken-last" "yes" \
	"$([ -e "${STATE}/broken-last" ] && echo yes || echo no)"

# A state directory that cannot be written does not change the result.
new_case
mkdir -p "${STATE}"
chmod 500 "${STATE}"
run_broken --tsv
assert_equal "unwritable state keeps exit 1" 1 "${STATUS}"
assert_contains "unwritable state warns" "warning" "${ERR}"

# A relative XDG_STATE_HOME is ignored.
new_case
XDG_STATE_HOME=relative run_broken --tsv
assert_equal "relative XDG_STATE_HOME uses HOME" "yes" \
	"$([ -e "${FIXTURE}/home/.local/state/slack-update/broken-last" ] && echo yes || echo no)"

# A reference with a valid header and a blank line in its findings works.
new_case
run_broken --tsv
fixture_package other-1.0-x86_64-1_SBo usr/share/other/data
run_broken --tsv
printf '\n' >>"${STATE}/broken-reference"
run_broken --tsv
assert_equal "blank line in the reference keeps exit 1" 1 "${STATUS}"
assert_equal "blank line in the reference keeps the mark" "known" \
	"$(mark_of foo)"
run_broken --tsv
assert_equal "blank line in the reference: next run works" 1 "${STATUS}"

# An old format and a corrupt broken-last are ignored.
new_case
run_broken --tsv
sed -i '1s/.*/slack-update broken state 0/' "${STATE}/broken-last"
run_broken --tsv
assert_equal "old format keeps exit 1" 1 "${STATUS}"
assert_contains "old format warns" "warning" "${ERR}"
assert_equal "old format is replaced" "slack-update broken state 1" \
	"$(head -n 1 "${STATE}/broken-last")"
printf 'garbage\n' >"${STATE}/broken-last"
run_broken --tsv
assert_equal "corrupt broken-last keeps exit 1" 1 "${STATUS}"
assert_equal "corrupt broken-last gives unknown" "unknown" "$(mark_of foo)"

# A state file that is a directory is a write that failed: nothing is moved
# into it, the result is unchanged and a warning names the file.
new_case
mkdir -p "${STATE}/broken-last"
run_broken --tsv
assert_equal "broken-last directory keeps exit 1" 1 "${STATUS}"
assert_contains "broken-last directory warns" "cannot write ${STATE}/broken-last" "${ERR}"
assert_equal "broken-last directory: nothing moved into it" "" \
	"$(ls -A "${STATE}/broken-last")"

new_case
run_broken --tsv
fixture_package other-1.0-x86_64-1_SBo usr/share/other/data
mkdir -p "${STATE}/broken-reference"
run_broken --tsv
assert_equal "broken-reference directory keeps exit 1" 1 "${STATUS}"
assert_contains "broken-reference directory warns" \
	"cannot write ${STATE}/broken-reference" "${ERR}"
assert_equal "broken-reference directory: nothing moved into it" "" \
	"$(ls -A "${STATE}/broken-reference")"
if ls "${STATE}"/*.tmp.* >/dev/null 2>&1; then
	fail "state directories: no temporary file left" "$(ls "${STATE}")"
else
	pass "state directories: no temporary file left"
fi

finish
