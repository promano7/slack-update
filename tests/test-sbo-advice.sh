#!/bin/bash
#
# Tests of the rebuild advice of src/sbo-common.sh: the repository, the
# command for each broken SBo package, its notes and the order.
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
repo_dir=$(dirname "${tests_dir}")
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=src/cycle-common.sh
. "${repo_dir}/src/cycle-common.sh"
# shellcheck source=src/sbo-common.sh
. "${repo_dir}/src/sbo-common.sh"
# shellcheck source=tests/sbo-fixture.sh
. "${tests_dir}/sbo-fixture.sh"

sbo_fixture_new
fx=${SBO_FIXTURE}
copy=${CY_ROOT}/var/lib/sbopkg/SBo-git
fake_uname=${fx}/uname
printf '#!/bin/sh\ncase "$1" in -m) echo x86_64 ;; *) echo 6.12.0 ;; esac\n' >"${fake_uname}"
chmod +x "${fake_uname}"
CY_UNAME=${fake_uname}

# fresh - an empty local copy (a git repository), no installed package, an
# empty blacklist, no queue file.
fresh() {
	rm -rf "${copy}" "${CY_PKG_DB:?}"/* "${CY_ROOT}/var/lib/sbopkg/queues"
	mkdir -p "${copy}/misc"
	: >"${CY_SBO_ETC}/blacklist"
}

# rp NAME VERSION BUILD [REQUIRES] - NAME in the local copy.
rp() {
	sbo_repo_pkg "${copy}" misc "$@"
}

# commit - commit the local copy and make it the source.
commit() {
	sbo_git_repo "${copy}" current
	sbo_advice_source
}

# kern NAME LINE - add LINE to the SlackBuild of NAME in the local copy.
kern() {
	printf '%s\n' "$2" >>"${copy}/misc/$1/$1.SlackBuild"
}

fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
commit
assert_equal "source: repository" "SBo-git current" "${SB_ADV_REPO}"
assert_equal "source: queue directory" "${CY_ROOT}/var/lib/sbopkg/queues" "${SB_ADV_QUEUEDIR}"

# Same version.
sbo_advice 0 foo
assert_equal "same: order" "foo" "${SB_ADV_ORDER[*]}"
assert_equal "same: no note" "" "${SB_ADV_NOTE[foo]-}"
assert_equal "same: no reason" "" "${SB_ADV_NONE[foo]-}"
assert_equal "same: command" "sbopkg -i foo" "$(sbo_advice_command)"

# Newer.
fresh
rp foo 1.1 1
sbo_pkg_add foo 1.0 1 _SBo
commit
sbo_advice 0 foo
assert_equal "newer: order" "foo" "${SB_ADV_ORDER[*]}"
assert_equal "newer: note" \
	"the repository has 1.1-1, newer than the installed 1.0-1: this upgrades it" "${SB_ADV_NOTE[foo]}"

# Older.
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.1 1 _SBo
commit
sbo_advice 0 foo
assert_equal "older: no command" "" "${SB_ADV_ORDER[*]-}"
assert_equal "older: reason" \
	"the repository has 1.0-1, older than the installed 1.1-1: a rebuild would downgrade it" "${SB_ADV_NONE[foo]}"

# Not compared.
fresh
rp foo 1.0 1
sed -i 's/^VERSION=.*/VERSION="1.0 beta"/' "${copy}/misc/foo/foo.info"
sbo_pkg_add foo 1.0 1 _SBo
commit
sbo_advice 0 foo
assert_equal "not compared: reason" "the version in the repository is not recognised" "${SB_ADV_NONE[foo]}"

# Not in the repository.
fresh
rp other 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
commit
sbo_advice 0 foo
assert_equal "missing: reason" "not in the repository SBo-git current" "${SB_ADV_NONE[foo]}"

# Blacklisted.
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
printf 'foo\n' >"${CY_SBO_ETC}/blacklist"
commit
sbo_advice 0 foo
assert_equal "blacklisted: reason" "blacklisted in /etc/sbopkg/blacklist" "${SB_ADV_NONE[foo]}"

# Kernel modules.
fresh
rp foo 1.0 1
kern foo 'KERNEL=${KERNEL:-$(uname -r)}'
sbo_pkg_add foo 1.0 1 _SBo lib/modules/7.3.6/extra/foo.ko
commit
sbo_advice 1 foo
assert_equal "modules, restart: reason" \
	"has kernel modules and a restart is pending: rebuild it after the restart" "${SB_ADV_NONE[foo]}"
assert_equal "modules, restart: no command" "" "${SB_ADV_ORDER[*]-}"
sbo_advice 0 foo
assert_equal "modules, no restart: command" "foo" "${SB_ADV_ORDER[*]}"
assert_equal "modules, default uname -r: no note" "" "${SB_ADV_NOTE[foo]-}"

# The spellings of the KERNEL default.
spell() {
	local line=$1 title=$2
	fresh
	rp foo 1.0 1
	kern foo "${line}"
	sbo_pkg_add foo 1.0 1 _SBo lib/modules/7.3.6/extra/foo.ko
	commit
	sbo_advice 0 foo
	assert_equal "kernel default ${title}" "$3" "${SB_ADV_NOTE[foo]-}"
}
note="its SlackBuild does not build the kernel module by default: see its README"
spell '	KERNEL=${KERNEL:-no}' "no" "${note}"
spell 'KERNEL=${KERNEL:-"$(uname -r)"}' "quoted inside" ""
spell 'KERNEL=${KERNEL:-$( uname -r )}' "with blanks" ""
spell 'KERNEL="${KERNEL:-$(uname -r)}"' "quoted around" ""
spell 'KERNEL="${KERNEL:-"$(uname -r)"}"' "quoted twice" ""
spell '	KERNEL=${KERNEL:-$(uname -r)}' "indented" ""

# A package without kernel modules never gets the kernel note.
fresh
rp foo 1.0 1
kern foo 'KERNEL=${KERNEL:-no}'
sbo_pkg_add foo 1.0 1 _SBo usr/bin/foo
commit
sbo_advice 0 foo
assert_equal "no modules: no kernel note" "" "${SB_ADV_NOTE[foo]-}"

# Kernel modules and no KERNEL line at all: a command, with the note.
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo lib/modules/7.3.6/extra/foo.ko
commit
sbo_advice 0 foo
assert_equal "no KERNEL line: command" "foo" "${SB_ADV_ORDER[*]-}"
assert_equal "no KERNEL line: note" "${note}" "${SB_ADV_NOTE[foo]-}"

# A kernel-module package named with its kernel is compared without it.
fresh
rp foo 1.0 1
kern foo 'KERNEL=${KERNEL:-$(uname -r)}'
sbo_pkg_add foo 1.0_7.3.6 1 _SBo lib/modules/7.3.6/extra/foo.ko
commit
sbo_advice 0 foo
assert_equal "suffix: command" "foo" "${SB_ADV_ORDER[*]-}"
assert_equal "suffix: no note" "" "${SB_ADV_NOTE[foo]-}"

# Queue file.
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
commit
mkdir -p "${SB_ADV_QUEUEDIR}"
: >"${SB_ADV_QUEUEDIR}/foo.sqf"
sbo_advice 0 foo
assert_equal "queue file: note" \
	"sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P" "${SB_ADV_NOTE[foo]}"

# Order.
fresh
rp a 1.0 1 c
rp b 1.0 1
rp c 1.0 1 b
sbo_pkg_add a 1.0 1 _SBo
sbo_pkg_add b 1.0 1 _SBo
commit
sbo_advice 0 a b
assert_equal "order: dependencies first" "b a" "${SB_ADV_ORDER[*]}"
assert_equal "order: no loop" "" "${SB_ADV_LOOP}"
assert_equal "order: command" 'sbopkg -i "b a"' "$(sbo_advice_command)"
sbo_pkg_add c 1.0 1 _SBo
sbo_advice 0 a b
assert_equal "order: a needed package that is current is not listed" "b a" "${SB_ADV_ORDER[*]}"

# The block for people.
sbo_pkg_add nope 1.0 1 _SBo
sbo_advice 0 a b nope
expected='To rebuild the broken SBo packages, run as root:
  sbopkg -i "b a"
No command for:
  nope: not in the repository SBo-git current'
assert_equal "text: block" "${expected}" "$(sbo_advice_text 'To rebuild the broken SBo packages, run as root:')"
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
commit
mkdir -p "${SB_ADV_QUEUEDIR}"
: >"${SB_ADV_QUEUEDIR}/foo.sqf"
sbo_advice 0 foo
expected='HEAD
  sbopkg -i foo
  foo: sbopkg asks Use (Q)ueuefile, (P)ackage, or (A)bort?: answer P'
assert_equal "text: notes" "${expected}" "$(sbo_advice_text HEAD)"
sbo_advice 0
assert_equal "text: nothing" "" "$(sbo_advice_text HEAD)"

# Loop.
fresh
rp a 1.0 1 b
rp b 1.0 1 a
sbo_pkg_add a 1.0 1 _SBo
sbo_pkg_add b 1.0 1 _SBo
commit
sbo_advice 0 b a
assert_equal "loop: order by name" "a b" "${SB_ADV_ORDER[*]}"
assert_equal "loop: names" "a b" "${SB_ADV_LOOP}"
assert_contains "loop: text" "a b" "$(sbo_advice_text HEAD)"

# A loop whose other members are not in the command: a is broken, a needs c,
# c and d need each other.
fresh
rp a 1.0 1 c
rp c 1.0 1 d
rp d 1.0 1 c
sbo_pkg_add a 1.0 1 _SBo
commit
sbo_advice 0 a
assert_equal "loop outside: order" "a" "${SB_ADV_ORDER[*]}"
assert_equal "loop outside: no names" "" "${SB_ADV_LOOP}"
text=$(sbo_advice_text HEAD)
case "${text}" in
*"need each other"*) assert_equal "loop outside: no line" "no line" "${text}" ;;
*) assert_equal "loop outside: no line" "no line" "no line" ;;
esac

# Duplicates.
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
commit
sbo_advice 0 foo foo
assert_equal "duplicates: once" "foo" "${SB_ADV_ORDER[*]}"
assert_equal "duplicates: command" "sbopkg -i foo" "$(sbo_advice_command)"

# A name with a plus.
fresh
rp 'libsigc++' 3.0 1
rp 'libsigc' 3.0 1
sbo_pkg_add 'libsigc++' 3.0 1 _SBo
commit
sbo_advice 0 'libsigc++'
assert_equal "plus in the name" "libsigc++" "${SB_ADV_ORDER[*]}"

# A source that cannot give advice.
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
commit
sbo_advice_source
printf 'REPO_NAME=SBo\nREPO_BRANCH=current\n' >"${CY_SBO_ETC}/sbopkg.conf"
rc=0
sbo_advice_source || rc=$?
assert_equal "other repository: status" "1" "${rc}"
assert_equal "other repository: reason" "sbopkg uses SBo current, not SBo-git current" "${SB_ADV_ERROR}"
printf 'REPO_NAME=${REPO_NAME:-SBo-git}\nREPO_BRANCH=${REPO_BRANCH:-current}\n' >"${CY_SBO_ETC}/sbopkg.conf"
rm -rf "${copy}"
rc=0
sbo_advice_source || rc=$?
assert_equal "no copy: status" "1" "${rc}"
assert_equal "no copy: reason" \
	"the local copy of the SBo repository is missing: run sbopkg -r as root" "${SB_ADV_ERROR}"

# A copy whose blobs are missing: nothing is fetched.
fresh
rp foo 1.0 1
sbo_pkg_add foo 1.0 1 _SBo
sbo_git_repo "${copy}" current
rm -rf "${fx}/origin" "${fx}/lazy"
mv "${copy}" "${fx}/origin"
git clone -q --filter=blob:none --no-checkout "file://${fx}/origin" "${fx}/lazy"
mv "${fx}/lazy" "${copy}"
rm -rf "${fx}/origin"
sbo_advice_source
sbo_advice 0 foo
assert_equal "lazy copy: reason" "cannot read the repository" "${SB_ADV_NONE[foo]-}"
assert_equal "lazy copy: no command" "" "${SB_ADV_ORDER[*]-}"

# An rsync copy is a directory.
fresh
rm -rf "${copy}"
printf 'REPO_NAME=SBo\nREPO_BRANCH=15.0\n' >"${CY_SBO_ETC}/sbopkg.conf"
printf 'VERSION_ID=15.0\nVERSION_CODENAME=stable\n' >"${CY_ROOT}/etc/os-release"
sbo_repos_line 'SBo 15.0 "SBo" _SBo rsync rsync://example.invalid/slackbuilds/15.0/ ""'
dir=${CY_ROOT}/var/lib/sbopkg/SBo/15.0
mkdir -p "${dir}"
sbo_repo_pkg "${dir}" misc foo 1.1 1
sbo_pkg_add foo 1.0 1 _SBo
rc=0
sbo_advice_source || rc=$?
assert_equal "rsync: status" "0" "${rc}"
assert_equal "rsync: repository" "SBo 15.0" "${SB_ADV_REPO}"
sbo_advice 0 foo
assert_equal "rsync: order" "foo" "${SB_ADV_ORDER[*]-}"

# A category directory that cannot be read may hold the package.
sbo_pkg_add gone 1.0 1 _SBo
mkdir -p "${dir}/zz-locked"
sbo_advice 0 foo gone
assert_equal "rsync, readable categories: not in the repository" \
	"not in the repository SBo 15.0" "${SB_ADV_NONE[gone]-}"
chmod 000 "${dir}/zz-locked"
sbo_advice 0 foo gone
chmod 755 "${dir}/zz-locked"
assert_equal "rsync, unreadable category: reason" "cannot read the repository" "${SB_ADV_NONE[gone]-}"
assert_equal "rsync, unreadable category: the others keep their command" "foo" "${SB_ADV_ORDER[*]-}"
mkdir -p "${dir}/misc/gone"
chmod 000 "${dir}/misc/gone"
sbo_advice 0 gone
chmod 755 "${dir}/misc/gone"
assert_equal "rsync, unreadable package directory: reason" "cannot read the repository" "${SB_ADV_NONE[gone]-}"

# A copy with no category directory at all is readable.
rm -rf "${dir}"
mkdir -p "${dir}"
sbo_advice 0 gone
assert_equal "rsync, empty copy: not in the repository" \
	"not in the repository SBo 15.0" "${SB_ADV_NONE[gone]-}"

finish
