#!/bin/bash
#
# Tests of the clean-system guard (D26) and of the report of lost blacklist
# lines, through the hidden test commands --guard and --blacklist-lost of the
# root phase.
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
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=tests/cycle-fixture.sh
. "${tests_dir}/cycle-fixture.sh"

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

TAB=$'\t'

# new_guard - a fresh fixture with a programmed fake and a stock list that
# holds one package, so that an empty list is never mistaken for a real one.
new_guard() {
	cycle_fixture_new
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	mkdir -p "${FAKE_SLACKPKG_DIR}"
	unset FAKE_CLOCK_FILE
	printf 'a aaa_base 16.0 x86_64 1 aaa_base-16.0-x86_64-1 ./a txz\n' \
		>"${R}/var/lib/slackpkg/pkglist"
}

# dry_run RECORD... - program the output of "slackpkg -dialog=off -batch=on
# -default_answer=n clean-system" in the form slackpkg really prints it. The
# source is /usr/libexec/slackpkg/core-functions.sh: makelist prints
# "Looking for packages to remove. Please wait... " and later "DONE", the
# end of its line (L703 and the last line of makelist); showlist prints
# every entry of the list on a line of its own (L952, the entries are the
# sixth field of /usr/libexec/slackpkg/pkglist.awk, the full record name),
# a blank line, countpkg's "Total package(s): N" (L882), and the question
# with the answer the batch mode gives (L955 and answer). With -batch=on
# slackpkg sets SPINNING=off and MORECMD=cat (L113 to L119).
dry_run() {
	local out=$'Looking for packages to remove. Please wait... DONE\n\n' record
	for record in "$@"; do
		out+="${record}"$'\n'
	done
	out+=$'\nTotal package(s): '"$#"$'\n\nDo you wish to remove selected packages (Y/n)? n\n'
	printf '%s' "${out}" >"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
}

# guard_is NAME EXPECTED - run the guard and compare its whole output.
guard_is() {
	run_root --guard "${FIXTURE}/guard.log"
	assert_equal "$1" "$2" "${OUT}"
}

# --- former stock: run ---
new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
guard_is "former stock candidate is run" run
assert_contains "the dry run was called with the listing options" \
	"clean-system${TAB}LC_ALL=C${TAB}clock=-${TAB}opts=-dialog=off -batch=on -default_answer=n" \
	"$(cat "${FAKE_SLACKPKG_DIR}/calls.log")"
assert_equal "the guard calls slackpkg once, and only to list" 1 \
	"$(wc -l <"${FAKE_SLACKPKG_DIR}/calls.log")"

new_guard
pkg_add gst-plugins-base-1.0-x86_64-1
changelog_removed l/gst-plugins-base-1.0-x86_64-1.txz
dry_run gst-plugins-base-1.0-x86_64-1
guard_is "a name with dashes and its exact record is run" run

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
printf '%s' "$(sed 's/$/\r/' "${FAKE_SLACKPKG_DIR}/clean-system.stdout")" \
	>"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
guard_is "carriage returns in the recorded output do not matter" run

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run "  grantlee-5.3.1-x86_64-2  "
guard_is "blanks around a candidate are trimmed" run

# --- not former stock: skip ---
new_guard
pkg_add foo-1.0-x86_64-1_test
dry_run foo-1.0-x86_64-1_test
guard_is "a tagged candidate is skipped with the tag line" \
	"skip${TAB}foo-1.0-x86_64-1_test${TAB}[0-9]+_test"

new_guard
pkg_add foo-1.0-x86_64-1_test
changelog_removed l/foo-1.0-x86_64-1_test.txz
dry_run foo-1.0-x86_64-1_test
guard_is "a tagged candidate with a Removed record is still skipped" \
	"skip${TAB}foo-1.0-x86_64-1_test${TAB}[0-9]+_test"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-1.txz
dry_run grantlee-5.3.1-x86_64-2
guard_is "a record of another build is not a record" \
	"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.4.0-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
guard_is "a record of another version is not a record" \
	"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-i586-2.txz
dry_run grantlee-5.3.1-x86_64-2
guard_is "a record of another architecture is not a record" \
	"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
dry_run grantlee-5.3.1-x86_64-2
guard_is "no record at all is skipped" \
	"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
printf 'l grantlee 5.3.1 x86_64 2 grantlee-5.3.1-x86_64-2 ./l txz\n' \
	>>"${R}/var/lib/slackpkg/pkglist"
dry_run grantlee-5.3.1-x86_64-2
guard_is "a name that is in the stock list is skipped" \
	"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
printf 'l grantlee-qt 5.3.1 x86_64 2 grantlee-qt-5.3.1-x86_64-2 ./l txz\n' \
	>>"${R}/var/lib/slackpkg/pkglist"
dry_run grantlee-5.3.1-x86_64-2
guard_is "a longer stock name that starts with the name does not count" run

new_guard
pkg_add grantlee-5.3.1-x86_64-2
printf '  Removed: libgrantlee.so.5\n' >>"${R}/var/lib/slackpkg/ChangeLog.txt"
printf 'l/grantlee-5.3.1-x86_64-2.txz:  Removed: libgrantlee.so.5\n' \
	>>"${R}/var/lib/slackpkg/ChangeLog.txt"
dry_run grantlee-5.3.1-x86_64-2
guard_is "a comment line that mentions the package is not a record" \
	"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

for variant in 'l/grantlee-5.3.1-x86_64-2.tbz:  Removed.' \
	'l/grantlee-5.3.1-x86_64-2.txz:  Removed. ' \
	'l/grantlee-5.3.1-x86_64-2.txz:Removed.' \
	'L/grantlee-5.3.1-x86_64-2.txz:  Removed.' \
	'l/xgrantlee-5.3.1-x86_64-2.txz:  Removed.' \
	'/grantlee-5.3.1-x86_64-2.txz:  Removed.' \
	'l/grantlee-5.3.1-x86_64-2.txz:  Added.'; do
	new_guard
	pkg_add grantlee-5.3.1-x86_64-2
	printf '%s\n' "${variant}" >>"${R}/var/lib/slackpkg/ChangeLog.txt"
	dry_run grantlee-5.3.1-x86_64-2
	guard_is "ChangeLog line '${variant}' is not a record" \
		"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"
done

new_guard
pkg_add grantlee-5.3.1-x86_64-2
printf 'noise\nl/grantlee-5.3.1-x86_64-2.txz:  Removed.\nmore\n' \
	>>"${R}/var/lib/slackpkg/ChangeLog.txt"
dry_run grantlee-5.3.1-x86_64-2
guard_is "a record among other lines is found, with a .txz or .tgz tail" run

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.tgz
dry_run grantlee-5.3.1-x86_64-2
guard_is "the .tgz tail is accepted" run

# --- the record is taken literally ---
new_guard
pkg_add 'libsigc++-2.12.1-x86_64-1'
changelog_removed 'l/libsigc++-2.12.1-x86_64-1.txz'
dry_run 'libsigc++-2.12.1-x86_64-1'
guard_is "a record with + and . is found by its exact line" run

for variant in 'l/libsigc-2.12.1-x86_64-1.txz:  Removed.' \
	'l/libsigcc-2.12.1-x86_64-1.txz:  Removed.' \
	'l/libsigcccc-2.12.1-x86_64-1.txz:  Removed.' \
	'l/libsigc++-2x12x1-x86_64-1.txz:  Removed.' \
	'l/libsigc++-2.12.1-x86_64-1x.txz:  Removed.' \
	'l/libsigc-2x12x1-x86_64-1.txz:  Removed.'; do
	new_guard
	pkg_add 'libsigc++-2.12.1-x86_64-1'
	printf '%s\n' "${variant}" >>"${R}/var/lib/slackpkg/ChangeLog.txt"
	dry_run 'libsigc++-2.12.1-x86_64-1'
	guard_is "no metacharacter acts as one: '${variant}' is not the record" \
		"skip${TAB}libsigc++-2.12.1-x86_64-1${TAB}libsigc\\+\\+"
done

# The suggested line, used as slackpkg uses a blacklist line (" LINE " with
# grep -E on a pkglist-style line), covers the package and not a lookalike.
new_guard
pkg_add 'libsigc++-2.12.1-x86_64-1'
dry_run 'libsigc++-2.12.1-x86_64-1'
run_root --guard "${FIXTURE}/guard.log"
line=${OUT##*"${TAB}"}
assert_equal "the suggested line escapes the plus signs" 'libsigc\+\+' "${line}"
if printf 'local libsigc++ 2.12.1 x86_64 1\n' | grep -qE " ${line} "; then
	pass "the suggested line matches the package"
else
	fail "the suggested line matches the package" "no match for '${line}'"
fi
if printf 'local libsigcc 2.12.1 x86_64 1\n' | grep -qE " ${line} "; then
	fail "the suggested line does not match a lookalike" "matched libsigcc"
else
	pass "the suggested line does not match a lookalike"
fi

new_guard
pkg_add 'foo-1.0-x86_64-1_a+b'
dry_run 'foo-1.0-x86_64-1_a+b'
guard_is "a plus in a tag is escaped" \
	"skip${TAB}foo-1.0-x86_64-1_a+b${TAB}[0-9]+_a\\+b"

# --- several candidates ---
new_guard
pkg_add grantlee-5.3.1-x86_64-2
pkg_add foo-1.0-x86_64-1_test
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run foo-1.0-x86_64-1_test grantlee-5.3.1-x86_64-2
guard_is "one former stock and one tagged: one skip line and no run" \
	"skip${TAB}foo-1.0-x86_64-1_test${TAB}[0-9]+_test"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
pkg_add bar-2.0-x86_64-3
pkg_add foo-1.0-x86_64-1_test
dry_run bar-2.0-x86_64-3 foo-1.0-x86_64-1_test grantlee-5.3.1-x86_64-2
guard_is "every candidate that is not former stock is named" \
	"skip${TAB}bar-2.0-x86_64-3${TAB}bar
skip${TAB}foo-1.0-x86_64-1_test${TAB}[0-9]+_test
skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
pkg_add bar-2.0-x86_64-3
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
changelog_removed l/bar-2.0-x86_64-3.txz
dry_run bar-2.0-x86_64-3 grantlee-5.3.1-x86_64-2
guard_is "two former stock candidates are run" run

# --- candidates that are not records: fail closed ---
new_guard
pkg_add grantlee-5.3.1-x86_64-2
dry_run '  Removed: libgrantlee.so.5'
guard_is "a comment line alone is skipped with -" \
	"skip${TAB}Removed: libgrantlee.so.5${TAB}-"

new_guard
dry_run ghost-1.0-x86_64-1
guard_is "a record that is not installed is skipped with -" \
	"skip${TAB}ghost-1.0-x86_64-1${TAB}-"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee
guard_is "a bare name is not a record" "skip${TAB}grantlee${TAB}-"

new_guard
dry_run '../etc/passwd'
guard_is "a path is not a record" "skip${TAB}../etc/passwd${TAB}-"

new_guard
dry_run 'foo bar-1.0-x86_64-1'
guard_is "two words on a line are not a record" "skip${TAB}foo bar-1.0-x86_64-1${TAB}-"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
printf 'Looking for packages to remove. Please wait... DONE\n\ngrantlee-5.3.1-x86_64-2\n\nTotal package(s): 2\n' \
	>"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
guard_is "a count that differs from the lines is unrecognised" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

new_guard
printf 'Looking for packages to remove. Please wait... DONE\n\nTotal package(s): 0\n' \
	>"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
guard_is "an empty list with a total is unrecognised" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

new_guard
printf 'Looking for packages to remove. Please wait... DONE\n\ngrantlee-5.3.1-x86_64-2\n' \
	>"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
guard_is "a list without its end marker is unrecognised" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

# --- nothing to do and unrecognised output ---
new_guard
printf 'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n\n' \
	>"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
printf '20\n' >"${FAKE_SLACKPKG_DIR}/clean-system.status"
guard_is "exit 20 with No packages match is nothing" nothing

new_guard
printf 'Looking for packages to remove. Please wait... DONE\n\n' \
	>"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
printf '20\n' >"${FAKE_SLACKPKG_DIR}/clean-system.status"
guard_is "exit 20 without the No packages match line is unrecognised" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

new_guard
printf 'No packages match the pattern for clean-system\n\n' \
	>"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
guard_is "No packages match with exit 0 is unrecognised" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

new_guard
printf 'Some other text\n' >"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
guard_is "output without the markers is skipped with -" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

new_guard
guard_is "no output at all is skipped with -" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

new_guard
printf 'Another instance of slackpkg is running\n' >"${FAKE_SLACKPKG_DIR}/clean-system.stdout"
guard_is "another instance at exit 0 is skipped with -" \
	"skip${TAB}(the clean-system list was not recognised)${TAB}-"

for code in 1 2 7 50; do
	new_guard
	pkg_add grantlee-5.3.1-x86_64-2
	changelog_removed l/grantlee-5.3.1-x86_64-2.txz
	dry_run grantlee-5.3.1-x86_64-2
	printf '%s\n' "${code}" >"${FAKE_SLACKPKG_DIR}/clean-system.status"
	guard_is "a good list with exit ${code} is unrecognised" \
		"skip${TAB}(the clean-system list was not recognised)${TAB}-"
done

# --- the dry run must not change the package database ---
new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
printf 'rm -f "%s/var/lib/pkgtools/packages/grantlee-5.3.1-x86_64-2"\n' "${R}" \
	>"${FAKE_SLACKPKG_DIR}/clean-system.run"
guard_is "a dry run that removed a package is skipped with -" \
	"skip${TAB}(the dry run changed the package database)${TAB}-"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
printf 'touch "%s/var/lib/pkgtools/packages/new-1.0-x86_64-1"\n' "${R}" \
	>"${FAKE_SLACKPKG_DIR}/clean-system.run"
guard_is "a dry run that added a package is skipped with -" \
	"skip${TAB}(the dry run changed the package database)${TAB}-"

# --- the stock list and the ChangeLog must be readable ---
new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
rm -f "${R}/var/lib/slackpkg/pkglist"
guard_is "a missing stock list is skipped" \
	"skip${TAB}(the stock list is missing or empty)${TAB}-"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
dry_run grantlee-5.3.1-x86_64-2
: >"${R}/var/lib/slackpkg/pkglist"
guard_is "an empty stock list is skipped" \
	"skip${TAB}(the stock list is missing or empty)${TAB}-"

new_guard
pkg_add grantlee-5.3.1-x86_64-2
dry_run grantlee-5.3.1-x86_64-2
rm -f "${R}/var/lib/slackpkg/ChangeLog.txt"
guard_is "a missing ChangeLog is skipped" \
	"skip${TAB}grantlee-5.3.1-x86_64-2${TAB}grantlee"

# --- lost blacklist lines ---
lost_is() {
	run_root --blacklist-lost "${FIXTURE}/blacklist.copy"
	assert_equal "$1" "$2" "${OUT}"
	assert_equal "$1: exit 0" 0 "${STATUS}"
}

new_guard
printf '# a comment\n[0-9]+_SBo\n[0-9]+_csb\n\n[0-9]+_wsr\n' >"${FIXTURE}/blacklist.copy"
printf '[0-9]+_SBo\n[0-9]+_wsr\n' >"${R}/etc/slackpkg/blacklist"
lost_is "a line of the copy that the current file lacks is printed" '[0-9]+_csb'

new_guard
printf '# a comment\n[0-9]+_SBo\n\n' >"${FIXTURE}/blacklist.copy"
printf '[0-9]+_SBo\n# another comment\n' >"${R}/etc/slackpkg/blacklist"
lost_is "nothing is printed when only comments differ" ''

new_guard
printf '[0-9]+_SBo\n' >"${FIXTURE}/blacklist.copy"
printf '[0-9]+_SBo\n[0-9]+_new\n' >"${R}/etc/slackpkg/blacklist"
lost_is "a line added to the current file is not lost" ''

new_guard
printf '  [0-9]+_SBo  \n#[0-9]+_old\n  # indented comment\n-odd\n' >"${FIXTURE}/blacklist.copy"
printf '[0-9]+_SBo\n' >"${R}/etc/slackpkg/blacklist"
lost_is "blanks around a line are ignored, a line beginning with - works" '-odd'

new_guard
printf '[0-9]+_SBo\n[0-9]+_csb\n' >"${FIXTURE}/blacklist.copy"
rm -f "${R}/etc/slackpkg/blacklist"
lost_is "with no current file every line is lost" '[0-9]+_SBo
[0-9]+_csb'

new_guard
printf '[0-9]+_SBo\n[0-9]+_csb' >"${FIXTURE}/blacklist.copy"
: >"${R}/etc/slackpkg/blacklist"
lost_is "an empty current file loses every line, and a last line without newline counts" \
	'[0-9]+_SBo
[0-9]+_csb'

new_guard
rm -f "${FIXTURE}/blacklist.copy"
run_root --blacklist-lost "${FIXTURE}/blacklist.copy"
assert_equal "a missing copy fails" 1 "${STATUS}"
assert_contains "a missing copy is reported" "slack-update: " "${ERR}"

finish
