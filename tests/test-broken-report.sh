#!/bin/bash
#
# Tests for the report for people of "slack-update broken".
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

not_checked="Not checked: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python
imports, kernel modules."

# A clean system.
fixture_new
fixture_stock bash
fixture_package ok-1.0-x86_64-1_SBo usr/bin/ok
fixture_elf usr/bin/ok
run_broken
assert_equal "clean report exits 0" 0 "${STATUS}"
assert_equal "clean report text" "No breakage detected by these checks.

Checked: 1 third-party package, 1 ELF file.
${not_checked}" "${OUT}"

# A broken system, first run.
fixture_new
fixture_stock bash icu4c
fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo
fixture_elf usr/bin/foo
fixture_ldd usr/bin/foo $'\tlibicuuc.so.78 => not found'
fixture_removed 'icu4c-78.3-x86_64-1-upgraded-2026-11-11,18:20:42' \
	usr/lib64/libicuuc.so.78.3
fixture_package bar-2.0-x86_64-1 usr/lib64/python3.11/site-packages/bar.py
fixture_package muffin-6.4-x86_64-1_csb \
	usr/lib64/muffin/libmuffin-clutter-0.so.0.0.0 \
	usr/lib64/muffin/plugins/libdefault.so
fixture_elf usr/lib64/muffin/plugins/libdefault.so
fixture_ldd usr/lib64/muffin/plugins/libdefault.so \
	$'\tlibmuffin-clutter-0.so.0 => not found'
run_broken
assert_equal "broken report exits 1" 1 "${STATUS}"
assert_equal "broken report text" "slack-update: 2 broken third-party packages

bar-2.0-x86_64-1 (no tag) - no earlier check to compare with
  /usr/lib64/python3.11: files for Python 3.11; the system has Python 3.12
foo-1.0-x86_64-1_SBo (tag _SBo) - no earlier check to compare with
  /usr/bin/foo needs libicuuc.so.78: not found
    it was shipped by icu4c-78.3-x86_64-1, replaced on 2026-11-11

Not counted as broken: 1 library shipped inside its own package
  muffin-6.4-x86_64-1_csb: /usr/lib64/muffin/plugins/libdefault.so needs libmuffin-clutter-0.so.0

Checked: 3 third-party packages, 2 ELF files.
${not_checked}" "${OUT}"

# After a package change: known and new marks, with the date of the check.
fixture_package baz-1.0-x86_64-1_csb usr/lib/python3.10/site-packages/baz.py
run_broken
reference_date=$(sed -n 's/^date=//p' \
	"${FIXTURE}/state/slack-update/broken-reference")
reference_date="${reference_date:0:10} ${reference_date:11:5}"
assert_contains "a known package names the earlier check" \
	"foo-1.0-x86_64-1_SBo (tag _SBo) - already broken at the check of ${reference_date}" \
	"${OUT}"
assert_contains "a new package names the earlier check" \
	"baz-1.0-x86_64-1_csb (tag _csb) - new since the check of ${reference_date}" \
	"${OUT}"
assert_contains "three broken packages" \
	"slack-update: 3 broken third-party packages" "${OUT}"

# One broken package, whose library came from a removed package.
fixture_new
fixture_stock bash
fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo
fixture_elf usr/bin/foo
fixture_ldd usr/bin/foo $'\tlibold.so.1 => not found'
fixture_removed 'oldlib-1.0-x86_64-2' usr/lib64/libold.so.1.0
# removepkg moves the record with mv, which keeps its modification time, the
# time the package was installed; the removal shows only in the change time.
touch -d 2026-10-01 "${FIXTURE}/removed/oldlib-1.0-x86_64-2"
removal_date=$(date -d "@$(stat -c %Z "${FIXTURE}/removed/oldlib-1.0-x86_64-2")" +%F)
run_broken
assert_contains "one broken package" \
	"slack-update: 1 broken third-party package
" "${OUT}"
assert_contains "a removed package is named with its removal date" \
	"it was shipped by oldlib-1.0-x86_64-2, removed on ${removal_date}" "${OUT}"

# A report that cannot be built stops the check and leaves the state alone.
fixture_new
fixture_stock bash
fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo
fixture_elf usr/bin/foo
fixture_ldd usr/bin/foo $'\tlibnope.so.1 => not found'
fixture_ldd_hook usr/bin/foo \
	'for dir in "${TMPDIR}"/tmp.*; do mkdir "${dir}/broken-lines"; done'
run_broken
assert_equal "unwritable report file exits 2" 2 "${STATUS}"
case "${OUT}" in
*"No breakage"*) fail "unwritable report file never says clean" "${OUT}" ;;
*) pass "unwritable report file never says clean" ;;
esac
assert_equal "unwritable report file leaves no state" "no" \
	"$([ -e "${FIXTURE}/state/slack-update/broken-last" ] && echo yes || echo no)"

# A record without a file list is counted, and a path with a space is
# printed whole in the report for people.
fixture_new
fixture_stock bash
printf 'PACKAGE NAME:     empty-1.0-x86_64-1_SBo\n' \
	>"${FIXTURE}/packages/empty-1.0-x86_64-1_SBo"
fixture_package spaced-1.0-x86_64-1_SBo "usr/lib64/foo bar/plug.so"
fixture_elf "usr/lib64/foo bar/plug.so"
fixture_ldd "usr/lib64/foo bar/plug.so" $'\tlibnope.so.1 => not found'
run_broken
assert_contains "record without file list is counted" \
	"Checked: 2 third-party packages, 1 ELF file." "${OUT}"
assert_contains "path with a space in the report" \
	"  /usr/lib64/foo bar/plug.so needs libnope.so.1: not found" "${OUT}"

finish
