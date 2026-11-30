#!/bin/bash
#
# Tests of the rebuild advice in "slack-update broken": the block after the
# list of broken packages, for the people report only.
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
# shellcheck source=tests/broken-fixture.sh
. "${tests_dir}/broken-fixture.sh"
# shellcheck source=tests/sbo-fixture.sh
. "${tests_dir}/sbo-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

# Both fixture files set an EXIT trap; run both cleanups.
trap 'fixture_cleanup; sbo_fixture_cleanup' EXIT

fake_uname=$(mktemp -p "${TMPDIR:-/tmp}") || exit 1
SBO_FIXTURE_ALL+=("${fake_uname}")
printf '#!/bin/sh\ncase "$1" in -m) echo x86_64 ;; *) echo "${FAKE_UNAME_R:-6.12.0}" ;; esac\n' >"${fake_uname}"
chmod +x "${fake_uname}"

# setup [SBOPKG] - a new fixture with the files of sbopkg under the root, a
# local copy (a git repository, SBo-git current) holding foo 1.0-1 in misc,
# and the environment of the test mode. SBOPKG is the sbopkg program (default
# the fake one); the copy is at $copy.
setup() {
	fixture_new
	fixture_stock bash
	local root=${SLACK_UPDATE_ROOT}
	copy=${root}/var/lib/sbopkg/SBo-git
	mkdir -p "${root}/etc/sbopkg/repos.d"
	supported_system "${root}"
	: >"${root}/etc/sbopkg/blacklist"
	printf 'REPO_NAME=${REPO_NAME:-SBo-git}\nREPO_BRANCH=${REPO_BRANCH:-current}\n' \
		>"${root}/etc/sbopkg/sbopkg.conf"
	printf '%s\n' 'SBo-git current "SBo git repository" _SBo git https://github.com/Ponce/slackbuilds.git@current ""' \
		>"${root}/etc/sbopkg/repos.d/60-test.repo"
	mkdir -p "${copy}/misc"
	sbo_repo_pkg "${copy}" misc foo 1.0 1
	export SLACK_UPDATE_TEST_MODE=1
	export SLACK_UPDATE_SBOPKG=${1:-${tests_dir}/fake-sbopkg.sh}
	export SLACK_UPDATE_UNAME=${fake_uname}
	unset FAKE_UNAME_R
}

# broken_foo FULLNAME - install the package FULLNAME with a binary that needs
# a library that is not there.
broken_foo() {
	local full=$1 name=${1%-*-*-*}
	fixture_package "${full}" "usr/bin/${name}"
	fixture_elf "usr/bin/${name}"
	fixture_ldd "usr/bin/${name}" $'\tlibbar.so.3 => not found'
}

# committed - commit the local copy.
committed() {
	sbo_git_repo "${copy}" current
}

# report ARGS... - the output of a new fixture built by the function in
# BUILD, with the sbopkg of SBOPKG; sets OUT and STATUS.
report() {
	local sbopkg=$1
	shift
	setup "${sbopkg}"
	"${BUILD}"
	committed
	run_broken "$@"
}

build_foo() {
	broken_foo foo-1.0-x86_64-1_SBo
}

build_csb() {
	broken_foo foo-1.0-x86_64-1_csb
}

build_bundled() {
	fixture_package foo-1.0-x86_64-1_SBo usr/lib64/foo/libfoo-0.so.0.0.0 \
		usr/lib64/foo/plugin.so
	fixture_elf usr/lib64/foo/plugin.so
	fixture_ldd usr/lib64/foo/plugin.so $'\tlibfoo-0.so.0 => not found'
}

# One broken _SBo package in the copy.
BUILD=build_foo
report "${tests_dir}/fake-sbopkg.sh"
assert_equal "foo: exit 1" 1 "${STATUS}"
assert_equal "foo: report with the advice" "slack-update: 1 broken third-party package

foo-1.0-x86_64-1_SBo (tag _SBo) - no earlier check to compare with
  /usr/bin/foo needs libbar.so.3: not found

To rebuild the broken SBo packages, run as root:
  sbopkg -i foo
Then run slack-update broken again to see what remains.

Checked: 1 third-party package, 1 ELF file.
Not checked: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python
imports, kernel modules." "${OUT}"

# The advice goes before "Not counted as broken".
setup
build_foo
fixture_package bar-1.0-x86_64-1_SBo usr/lib64/bar/libbar-0.so.0.0.0 \
	usr/lib64/bar/plugin.so
fixture_elf usr/lib64/bar/plugin.so
fixture_ldd usr/lib64/bar/plugin.so $'\tlibbar-0.so.0 => not found'
committed
run_broken
before=${OUT%%Not counted as broken*}
case "${before}" in
*"Then run slack-update broken again to see what remains."$'\n\n') pass "advice: before Not counted as broken" ;;
*) fail "advice: before Not counted as broken" "got '${before}'" ;;
esac

# --tsv is the same with and without sbopkg.
BUILD=build_foo
report "${tests_dir}/fake-sbopkg.sh" --tsv
with=${OUT}
with_status=${STATUS}
report /nonexistent --tsv
assert_equal "tsv: same output" "${OUT}" "${with}"
assert_equal "tsv: same exit" "${STATUS}" "${with_status}"
assert_equal "tsv: exit 1" 1 "${with_status}"

# Only a bundled library: nothing added.
BUILD=build_bundled
report "${tests_dir}/fake-sbopkg.sh"
with=${OUT}
with_status=${STATUS}
report /nonexistent
assert_equal "${BUILD}: same report" "${OUT}" "${with}"
assert_equal "${BUILD}: same exit" "${STATUS}" "${with_status}"

# Only a _csb package: the csb line, with and without sbopkg, and no sbopkg
# command.
BUILD=build_csb
report "${tests_dir}/fake-sbopkg.sh"
with=${OUT}
with_status=${STATUS}
report /nonexistent
assert_equal "csb: same report with and without sbopkg" "${OUT}" "${with}"
assert_equal "csb: same exit" "${STATUS}" "${with_status}"
assert_equal "csb: exit 1" 1 "${with_status}"
assert_equal "csb: the report with the advice" "slack-update: 1 broken third-party package

foo-1.0-x86_64-1_csb (tag _csb) - no earlier check to compare with
  /usr/bin/foo needs libbar.so.3: not found

To rebuild the broken csb packages, run slack-update upgrade from a text console (tty).

Checked: 1 third-party package, 1 ELF file.
Not checked: libraries opened by name at run time, symbols removed from a
library whose name did not change, GObject introspection files, Python
imports, kernel modules." "${with}"
case "${with}" in
*"sbopkg"* | *"Then run slack-update broken again"*) fail "csb: no SBo advice" "got '${with}'" ;;
*) pass "csb: no SBo advice" ;;
esac

# Two broken _csb packages: the line once. An _SBo package beside them: its
# block first, then the csb line.
setup
broken_foo foo-1.0-x86_64-1_csb
broken_foo bar-1.0-x86_64-1_csb
committed
run_broken
assert_equal "two csb: the line once" 1 "$(printf '%s\n' "${OUT}" | grep -c 'To rebuild the broken csb packages')"
run_broken --tsv
tsv_two=${OUT}
setup
build_foo
broken_foo bar-1.0-x86_64-1_csb
committed
run_broken
assert_equal "mixed: the SBo block, then the csb line" \
	"To rebuild the broken SBo packages, run as root:|Then run slack-update broken again to see what remains.|To rebuild the broken csb packages, run slack-update upgrade from a text console (tty)." \
	"$(printf '%s\n' "${OUT}" | grep -e '^To rebuild' -e '^Then run' | paste -sd'|')"
assert_equal "mixed: one SBo line" 1 "$(printf '%s\n' "${OUT}" | grep -c 'sbopkg -i')"

# Where upgrade refuses, the csb line does not send the user to it. The SBo
# block is the same.
refused="The broken csb packages are not rebuilt here: slack-update upgrade does not run on this system."
setup
build_foo
broken_foo bar-1.0-x86_64-1_csb
committed
: >"${SLACK_UPDATE_ROOT}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh"
run_broken
assert_equal "slackpkg+: the SBo block, then the csb line" \
	"To rebuild the broken SBo packages, run as root:|Then run slack-update broken again to see what remains.|${refused}" \
	"$(printf '%s\n' "${OUT}" | grep -e '^To rebuild' -e '^Then run' -e 'broken csb' | paste -sd'|')"
assert_equal "slackpkg+: exit 1" 1 "${STATUS}"
rm -f "${SLACK_UPDATE_ROOT}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh"
: >"${SLACK_UPDATE_ROOT}/etc/lilo.conf"
run_broken
assert_contains "lilo: the csb line" "${refused}" "${OUT}"

# --tsv of csb packages has no advice and keeps its exit code.
assert_equal "csb tsv: no advice" 0 "$(printf '%s\n' "${tsv_two}" | grep -c 'To rebuild')"
assert_equal "csb tsv: two rows" 2 "$(printf '%s\n' "${tsv_two}" | grep -c '^missing-lib')"

# No sbopkg: no advice line, and the report is the one of a machine without a
# copy.
BUILD=build_foo
report /nonexistent
without=${OUT}
case "${without}" in
*$'\n'"To rebuild"* | *$'\n'"No command for"* | *$'\n'"No rebuild command"*)
	fail "no sbopkg: no advice line" "got '${without}'" ;;
*) pass "no sbopkg: no advice line" ;;
esac
setup /nonexistent
build_foo
rm -rf "${copy}"
run_broken
assert_equal "no sbopkg: same as without a copy" "${without}" "${OUT}"

# Several findings in one package: it is named once.
setup
fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo usr/bin/foo2
fixture_elf usr/bin/foo
fixture_elf usr/bin/foo2
fixture_ldd usr/bin/foo $'\tlibbar.so.3 => not found\n\tlibbaz.so.1 => not found'
fixture_ldd usr/bin/foo2 $'\tlibbar.so.3 => not found'
committed
run_broken
assert_equal "several findings: exit 1" 1 "${STATUS}"
assert_equal "several findings: the lines of the findings" 3 \
	"$(printf '%s\n' "${OUT}" | grep -c ': not found$')"
assert_contains "several findings: one package" "1 broken third-party package" "${OUT}"
assert_equal "several findings: the command names it once" "  sbopkg -i foo" \
	"$(printf '%s\n' "${OUT}" | grep 'sbopkg -i')"

# An unsupported repository.
setup
build_foo
committed
printf 'REPO_NAME=${REPO_NAME:-SBo}\nREPO_BRANCH=${REPO_BRANCH:-15.0}\n' \
	>"${SLACK_UPDATE_ROOT}/etc/sbopkg/sbopkg.conf"
printf '%s\n' 'SBo 15.0 "SBo" _SBo rsync rsync://example.invalid/15.0/ ""' \
	>"${SLACK_UPDATE_ROOT}/etc/sbopkg/repos.d/60-test.repo"
run_broken
assert_equal "other repository: exit 1" 1 "${STATUS}"
assert_equal "other repository: one line" "No rebuild command: sbopkg uses SBo 15.0, not SBo-git current" \
	"$(printf '%s\n' "${OUT}" | grep '^No rebuild command')"
assert_equal "other repository: only one such line" 1 \
	"$(printf '%s\n' "${OUT}" | grep -c 'No rebuild command')"

# An unreadable local copy: exit 1, not 2, and the "missing" reason.
setup
build_foo
committed
chmod 000 "${copy}"
run_broken
chmod 755 "${copy}"
assert_equal "unreadable copy: exit 1" 1 "${STATUS}"
assert_contains "unreadable copy: reason" "No rebuild command: the local copy of the SBo repository is missing: run sbopkg -r as root" "${OUT}"

# A pending restart and a kernel-module package.
setup
fixture_package kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-generic-7.3.6 lib/modules/7.3.6/
broken_foo foo-1.0-x86_64-1_SBo
fixture_package foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.6/extra/foo.ko
fixture_elf usr/bin/foo
fixture_ldd usr/bin/foo $'\tlibbar.so.3 => not found'
committed
export FAKE_UNAME_R=7.3.5
run_broken
assert_equal "restart: exit 1" 1 "${STATUS}"
assert_contains "restart: no command" "No command for:
  foo: has kernel modules and a restart is pending: rebuild it after the restart" "${OUT}"
case "${OUT}" in
*"To rebuild"*) fail "restart: no header without a command" "got '${OUT}'" ;;
*) pass "restart: no header without a command" ;;
esac
case "${OUT}" in
*"sbopkg -i"*) fail "restart: no sbopkg -i line" "got '${OUT}'" ;;
*) pass "restart: no sbopkg -i line" ;;
esac
assert_contains "restart: closing line" "Then run slack-update broken again to see what remains." "${OUT}"

finish
