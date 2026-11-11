#!/bin/bash
#
# Tests for the checks of "slack-update broken" and its --tsv output.
#
# Copyright (C) 2026 promano7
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

tab=$'\t'
not_completed="The breakage check was not completed."

# new_case - a fresh fixture with one stock package.
new_case() {
	fixture_new
	fixture_stock bash
}

# Package classes: a stock package is skipped; a tagged and an untagged
# package that are not in the stock list are both checked.
new_case
fixture_package bash-5.3-x86_64-1 usr/bin/bash
fixture_elf usr/bin/bash
fixture_ldd usr/bin/bash $'\tlibgone.so.1 => not found'
fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo
fixture_elf usr/bin/foo
fixture_ldd usr/bin/foo $'\tlibicuuc.so.78 => not found\n\tlibc.so.6 => /lib64/libc.so.6 (0x1)'
fixture_package bar-2.0-x86_64-1 usr/lib64/python3.11/ \
	usr/lib64/python3.11/site-packages/bar.py \
	usr/lib64/python3.11/site-packages/baz.py
run_broken --tsv
assert_equal "broken packages exit 1" 1 "${STATUS}"
assert_equal "tsv lists the third-party findings only" \
	"missing-lib${tab}foo-1.0-x86_64-1_SBo${tab}/usr/bin/foo${tab}libicuuc.so.78${tab}-${tab}unknown
python-dir${tab}bar-2.0-x86_64-1${tab}/usr/lib64/python3.11${tab}python=3.12${tab}-${tab}unknown" \
	"${OUT}"

# A Python directory of the system version is not a finding.
new_case
fixture_package ok-1.0-x86_64-1_SBo usr/lib/python3.12/site-packages/ok.py
run_broken --tsv
assert_equal "current Python directory exits 0" 0 "${STATUS}"
assert_equal "current Python directory gives no line" "" "${OUT}"

# A library shipped by the same package is informational.
new_case
fixture_package muffin-6.4-x86_64-1_csb \
	usr/lib64/muffin/libmuffin-clutter-0.so.0.0.0 \
	usr/lib64/muffin/plugins/libdefault.so
fixture_elf usr/lib64/muffin/plugins/libdefault.so
fixture_ldd usr/lib64/muffin/plugins/libdefault.so \
	$'\tlibmuffin-clutter-0.so.0 => not found'
run_broken --tsv
assert_equal "bundled library exits 0" 0 "${STATUS}"
assert_equal "bundled library is reported as bundled-lib" \
	"bundled-lib${tab}muffin-6.4-x86_64-1_csb${tab}/usr/lib64/muffin/plugins/libdefault.so${tab}libmuffin-clutter-0.so.0${tab}-${tab}unknown" \
	"${OUT}"

# A static program is not a failure.
new_case
fixture_package static-1.0-x86_64-1_SBo usr/bin/static
fixture_elf usr/bin/static
fixture_ldd usr/bin/static $'\tnot a dynamic executable' 1
run_broken --tsv
assert_equal "static program exits 0" 0 "${STATUS}"

# Any other ldd failure stops the check.
new_case
fixture_package odd-1.0-x86_64-1_SBo usr/bin/odd
fixture_elf usr/bin/odd
fixture_ldd usr/bin/odd 'ldd: something went wrong' 1
run_broken --tsv
assert_equal "ldd failure exits 2" 2 "${STATUS}"
assert_contains "ldd failure names the file" "/usr/bin/odd" "${ERR}"
assert_contains "ldd failure says not completed" "${not_completed}" "${ERR}"
assert_equal "ldd failure prints no report" "" "${OUT}"

# A file that cannot be read stops the check.
new_case
fixture_package locked-1.0-x86_64-1_SBo usr/bin/locked
fixture_elf usr/bin/locked
chmod 000 "${FIXTURE}/root/usr/bin/locked"
run_broken --tsv
assert_equal "unreadable file exits 2" 2 "${STATUS}"
assert_contains "unreadable file is named" "/usr/bin/locked" "${ERR}"

# A file under a directory that cannot be searched stops the check.
new_case
fixture_package hidden-1.0-x86_64-1_SBo usr/lib64/secret/libhidden.so
chmod 000 "${FIXTURE}/root/usr/lib64/secret"
run_broken --tsv
assert_equal "unsearchable directory exits 2" 2 "${STATUS}"
assert_contains "unsearchable directory names the file" \
	"/usr/lib64/secret/libhidden.so" "${ERR}"

# A listed file that is missing from the disk is skipped.
new_case
fixture_package gone-1.0-x86_64-1_SBo usr/bin/gone
rm "${FIXTURE}/root/usr/bin/gone"
run_broken --tsv
assert_equal "missing file is skipped" 0 "${STATUS}"

# A symlink is not passed to ldd.
new_case
fixture_package link-1.0-x86_64-1_SBo usr/lib64/liblink.so
printf '\177ELF target\n' >"${FIXTURE}/target"
rm "${FIXTURE}/root/usr/lib64/liblink.so"
ln -s "${FIXTURE}/target" "${FIXTURE}/root/usr/lib64/liblink.so"
fixture_ldd usr/lib64/liblink.so $'\tlibnope.so.1 => not found'
run_broken --tsv
assert_equal "symlink is not checked" 0 "${STATUS}"

# Files under the skip list are not opened.
new_case
fixture_package docs-1.0-x86_64-1_SBo usr/doc/docs-1.0/example
fixture_elf usr/doc/docs-1.0/example
fixture_ldd usr/doc/docs-1.0/example $'\tlibnope.so.1 => not found'
run_broken --tsv
assert_equal "skip list is not opened" 0 "${STATUS}"

# A path with a space is kept whole.
new_case
fixture_package spaced-1.0-x86_64-1_SBo "usr/lib64/foo bar/plug.so"
fixture_elf "usr/lib64/foo bar/plug.so"
fixture_ldd "usr/lib64/foo bar/plug.so" $'\tlibnope.so.1 => not found'
run_broken --tsv
assert_equal "path with a space" \
	"missing-lib${tab}spaced-1.0-x86_64-1_SBo${tab}/usr/lib64/foo bar/plug.so${tab}libnope.so.1${tab}-${tab}unknown" \
	"${OUT}"

# A record without a file list is a package with no files.
new_case
printf 'PACKAGE NAME:     empty-1.0-x86_64-1_SBo\n' \
	>"${FIXTURE}/packages/empty-1.0-x86_64-1_SBo"
run_broken --tsv
assert_equal "record without file list exits 0" 0 "${STATUS}"

# One line per file, and no line twice.
new_case
fixture_package two-1.0-x86_64-1_SBo usr/bin/one usr/bin/two
fixture_elf usr/bin/one
fixture_elf usr/bin/two
fixture_ldd usr/bin/one $'\tlibnope.so.1 => not found\n\tlibnope.so.1 => not found'
fixture_ldd usr/bin/two $'\tlibnope.so.1 => not found'
run_broken --tsv
assert_equal "one line per file, no duplicates" \
	"missing-lib${tab}two-1.0-x86_64-1_SBo${tab}/usr/bin/one${tab}libnope.so.1${tab}-${tab}unknown
missing-lib${tab}two-1.0-x86_64-1_SBo${tab}/usr/bin/two${tab}libnope.so.1${tab}-${tab}unknown" \
	"${OUT}"

# The real ldd: a program whose library was deleted is reported.
if command -v gcc >/dev/null 2>&1; then
	new_case
	build="${FIXTURE}/build"
	mkdir -p "${build}"
	printf 'int probe(void) { return 0; }\n' >"${build}/probe.c"
	printf 'int probe(void);\nint main(void) { return probe(); }\n' \
		>"${build}/main.c"
	if gcc -shared -fPIC -Wl,-soname,libprobe.so.1 \
		-o "${build}/libprobe.so.1" "${build}/probe.c" &&
		gcc -o "${build}/probe" "${build}/main.c" \
			-L"${build}" -l:libprobe.so.1; then
		fixture_package probe-1.0-x86_64-1_SBo usr/bin/probe
		cp "${build}/probe" "${FIXTURE}/root/usr/bin/probe"
		rm "${build}/libprobe.so.1"
		SLACK_UPDATE_LDD=ldd run_broken --tsv
		assert_equal "real ldd reports the deleted library" \
			"missing-lib${tab}probe-1.0-x86_64-1_SBo${tab}/usr/bin/probe${tab}libprobe.so.1${tab}-${tab}unknown" \
			"${OUT}"
	else
		fail "real ldd test" "gcc could not build the test program"
	fi
else
	printf '# skipped: gcc not installed, the real ldd test did not run\n'
	pass "real ldd test skipped"
fi

# A findings file that cannot be written in the middle of the scan stops the
# check; it never turns into a clean result.
new_case
fixture_package wr-1.0-x86_64-1_SBo usr/bin/one usr/bin/two
fixture_elf usr/bin/one
fixture_elf usr/bin/two
# The write fails for the first file only; the file is writable again by
# the time the findings are sorted, so only the lost line shows the fault.
fixture_ldd_hook usr/bin/one 'chmod a-w "${TMPDIR}"/tmp.*/findings'
fixture_ldd usr/bin/one $'\tlibnope.so.1 => not found'
fixture_ldd_hook usr/bin/two 'chmod u+w "${TMPDIR}"/tmp.*/findings'
run_broken
assert_equal "unwritable findings exits 2" 2 "${STATUS}"
assert_contains "unwritable findings says not completed" "${not_completed}" "${ERR}"
assert_equal "unwritable findings prints no report" "" "${OUT}"

# A blank line in a file list is ignored.
new_case
fixture_package blank-1.0-x86_64-1_SBo usr/lib64/python3.11/site-packages/b.py
printf '\n' >>"${FIXTURE}/packages/blank-1.0-x86_64-1_SBo"
run_broken --tsv
assert_equal "blank line in a file list" \
	"python-dir${tab}blank-1.0-x86_64-1_SBo${tab}/usr/lib64/python3.11${tab}python=3.12${tab}-${tab}unknown" \
	"${OUT}"

# An unreadable third-party record stops the check.
new_case
fixture_package secret-1.0-x86_64-1_SBo usr/share/secret/data
chmod 000 "${FIXTURE}/packages/secret-1.0-x86_64-1_SBo"
run_broken --tsv
assert_equal "unreadable record exits 2" 2 "${STATUS}"
assert_contains "unreadable record is named" "secret-1.0-x86_64-1_SBo" "${ERR}"

# A temporary directory that cannot be created stops the check.
new_case
TMPDIR="${FIXTURE}/none" run_broken --tsv
assert_equal "no temporary directory exits 2" 2 "${STATUS}"
assert_contains "no temporary directory says not completed" "${not_completed}" "${ERR}"

finish
