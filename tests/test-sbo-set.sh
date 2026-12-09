#!/bin/bash
#
#
# Tests of the SBo build set of src/sbo-common.sh: the classes of the
# dependencies, the order, the blocked packages and the loops.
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
repo=${fx}/repo
fake_uname=${fx}/uname
printf '#!/bin/sh\ncase "$1" in -m) echo x86_64 ;; *) echo 6.12.0 ;; esac\n' >"${fake_uname}"
chmod +x "${fake_uname}"
CY_UNAME=${fake_uname}

# fresh - an empty repository, no installed package, an empty blacklist.
fresh() {
	rm -rf "${repo}" "${CY_PKG_DB:?}"/*
	mkdir -p "${repo}/misc"
	: >"${CY_SBO_ETC}/blacklist"
	sbo_source_set dir "${repo}"
}

# rp NAME VERSION BUILD [REQUIRES] [DOWNLOAD] [DOWNLOAD_x86_64] - repository.
rp() {
	sbo_repo_pkg "${repo}" misc "$@"
}

# inst NAME VERSION BUILD TAG - installed.
inst() {
	sbo_pkg_add "$1" "$2" "$3" "$4"
}

# upd NAME REQUIRES - NAME installed at 1.0 and in the repository at 1.1.
upd() {
	inst "$1" 1.0 1 _SBo
	rp "$1" 1.1 1 "$2"
}

# cur NAME REQUIRES - NAME installed and in the repository at 1.0.
cur() {
	inst "$1" 1.0 1 _SBo
	rp "$1" 1.0 1 "$2"
}

# check TITLE SET - run sbo_build_set on the names in ROOTS and compare
# SB_SET with SET.
roots=A
check() {
	local title=$1 expected=$2
	# shellcheck disable=SC2086 # the roots are split into names on purpose
	sbo_build_set ${roots}
	assert_equal "${title}: set" "${expected}" "${SB_SET[*]}"
}

notes() {
	local IFS='|'
	printf '%s' "${SB_NOTES[*]}"
}

fresh; upd A "B"; cur B ""
check "rebuilt dependency" "B A"
assert_equal "rebuilt dependency: why" "dependency A" "${SB_WHY[B]}"
assert_equal "rebuilt dependency: update why" "update" "${SB_WHY[A]}"
assert_equal "rebuilt dependency: versions" "1.0-1 1.0-1 1.0-1 1.1-1" \
	"${SB_OLD[B]} ${SB_NEW[B]} ${SB_OLD[A]} ${SB_NEW[A]}"

fresh; upd A "C"; rp C 2.0 3
check "new dependency" "C A"
assert_equal "new dependency: why" "new A" "${SB_WHY[C]}"
assert_equal "new dependency: old and new" "|2.0-3" "${SB_OLD[C]}|${SB_NEW[C]}"

fresh; upd A "N"; inst N 1.0 1 _csb; rp N 1.0 1 "X"
check "csb dependency" "A"
assert_equal "csb dependency: note, X never read" "skipped N _csb A" "$(notes)"
assert_equal "csb dependency: not blocked" "0" "${#SB_BLOCKED[@]}"

fresh; upd A "S"; inst S 1.0 1 ""
check "stock dependency" "A"
assert_equal "stock dependency: note" "skipped S - A" "$(notes)"

fresh; upd A "H"; inst H 2.0 1 _SBo; rp H 1.0 1
check "held dependency" "A"
assert_equal "held dependency: note" "held H A installed-newer" "$(notes)"

fresh; upd A "K"; cur K ""; printf 'K\n' >"${CY_SBO_ETC}/blacklist"
check "blacklisted dependency" "A"
assert_equal "blacklisted dependency: note" "blacklisted K A" "$(notes)"

fresh; upd A "K"; rp K 1.0 1; printf 'K\n' >"${CY_SBO_ETC}/blacklist"
check "blacklisted dependency, not installed" ""
assert_equal "blacklisted not installed: blocked and noted" "missing K|blacklisted K A" \
	"${SB_BLOCKED[A]}|$(notes)"

fresh; upd A "I"; inst I 1.0 1 _SBo
check "installed _SBo dependency not in the repository" "A"
assert_equal "not in repository: note" "held I A not-in-repository" "$(notes)"

fresh; upd A "I"; inst I 1.2_beta 1 _SBo; rp I 1.2-beta 1
check "not-compared dependency" "A"
assert_equal "not-compared: note" "held I A not-compared" "$(notes)"

fresh; upd A "g*"; cur gx ""
mkdir -p "${fx}/cwd" && : >"${fx}/cwd/gx"
cd "${fx}/cwd" || exit 1
check "requires word is not globbed" ""
cd "${tests_dir}" || exit 1
assert_equal "requires word: missing, literally" "missing g*" "${SB_BLOCKED[A]}"

fresh; upd A "B"; cur B ""; cur C ""
sed -i '/^REQUIRES=/d' "${repo}/misc/A/A.info"
printf 'REQUIRES="B \\\n  C"\n' >>"${repo}/misc/A/A.info"
check "backslash-continued REQUIRES" "B C A"

fresh; inst A 1.0 1 _SBo; rp A 1.1 1
sed -i '/^DOWNLOAD=/d' "${repo}/misc/A/A.info"
printf 'DOWNLOAD="https://example.invalid/a \\\n  UNSUPPORTED"\n' >>"${repo}/misc/A/A.info"
check "backslash-continued DOWNLOAD is not UNSUPPORTED" "A"

fresh; inst A 1.0 1 _SBo
roots=A
sbo_build_set A
assert_equal "root not in repository: status and reason" "2|1" \
	"$?|$([ -n "${SB_ERROR}" ] && echo 1)"

fresh; upd A "C"; rp C 2.0-rc1 3
check "new dependency, version not recognised" ""
assert_equal "version not recognised: blocked, A needs C" "version|needs C" \
	"${SB_BLOCKED[C]:-}|${SB_BLOCKED[A]:-}"

fresh; upd A "C"; rp C 2.0 3
sed -i 's/^BUILD=.*/BUILD=${BUILD:-3a}/' "${repo}/misc/C/C.SlackBuild"
check "new dependency, build not recognised" ""
assert_equal "build not recognised: blocked, A needs C" "version|needs C" \
	"${SB_BLOCKED[C]:-}|${SB_BLOCKED[A]:-}"

fresh; upd A "K"; rp K 7.1.4 1
sbo_pkg_add K 7.1.4_6.12.1 1 _SBo lib/modules/6.12.1/misc/k.ko
check "kernel-module dependency: compared without its kernel suffix" "K A"
assert_equal "kernel-module dependency: why" "dependency A" "${SB_WHY[K]}"

fresh; upd A "M"
check "missing dependency" ""
assert_equal "missing dependency: blocked" "missing M" "${SB_BLOCKED[A]}"

fresh; upd A '%README% B'; cur B ""
check "readme" "B A"
assert_equal "readme: note" "readme A" "$(notes)"

fresh; inst A 1.0 1 _SBo; rp A 1.1 1 "" "" UNSUPPORTED
check "arch" ""
assert_equal "arch: blocked" "arch" "${SB_BLOCKED[A]}"

fresh; upd A "D"; rp D 1.0 1 "" UNTESTED
check "arch dependency" ""
assert_equal "arch dependency: blocked" "arch|needs D" "${SB_BLOCKED[D]}|${SB_BLOCKED[A]}"

fresh; inst A 1.0 1 _SBo; rp A 1.1 1 "" UNSUPPORTED https://example.invalid/a
check "x86_64 download only" "A"
assert_equal "x86_64 download only: not blocked" "0" "${#SB_BLOCKED[@]}"

fresh; upd A "B C"; upd Z "B"; cur B ""; cur C ""
roots="A Z"
check "shared dependency once" "B C A Z"
assert_equal "shared dependency: why" "dependency A" "${SB_WHY[B]}"

fresh; upd A "B"; cur B "C"; cur C ""
roots=A
check "deep chain" "C B A"

fresh; upd A "B"; upd B ""
roots="A B"
check "dependency that is also updated" "B A"
assert_equal "dependency that is also updated: why" "update" "${SB_WHY[B]}"

fresh; upd A "B"; cur B "D"; rp D 1.0 1 "" UNSUPPORTED
roots=A
check "needs a blocked dependency" ""
assert_equal "needs: transitive" "arch|needs D|needs B" "${SB_BLOCKED[D]}|${SB_BLOCKED[B]}|${SB_BLOCKED[A]}"

# What only a blocked parent needs is not built, however deep.
fresh; upd A "N M"; rp N 1.0 1 "P"; rp P 1.0 1
roots=A
check "new dependencies of a blocked parent" ""
assert_equal "new dependencies of a blocked parent: the parent is blocked" "missing M" "${SB_BLOCKED[A]}"
assert_equal "new dependencies of a blocked parent: no versions kept" "||" \
	"${SB_WHY[N]:-}|${SB_NEW[N]:-}|${SB_WHY[P]:-}"

fresh; upd A "B M"; cur B ""
check "rebuilt dependency of a blocked parent" ""

fresh; upd A "B M"; upd Z "B"; cur B ""
roots="A Z"
check "dependency shared with a parent that is built" "B Z"
assert_equal "shared with a parent that is built: why names that parent" "dependency Z" "${SB_WHY[B]}"

fresh; upd A "B M"; upd B ""
roots="A B"
check "update needed by a blocked parent" "B"
assert_equal "update needed by a blocked parent: why" "update" "${SB_WHY[B]}"

fresh; upd A "B"; cur B "A"
roots=A
sbo_build_set A
rc=$?
assert_equal "loop: status" "1" "${rc}"
assert_equal "loop: names" "A B" "${SB_LOOP}"
assert_equal "loop: nothing to build" "0" "${#SB_SET[@]}"

fresh; upd A "B"; cur B "C"; cur C "B"
sbo_build_set A
rc=$?
assert_equal "loop below the root: status and names" "1 B C" "${rc} ${SB_LOOP}"
assert_equal "loop below the root: nothing to build" "0" "${#SB_SET[@]}"

fresh; upd libsigc++ "voro++"; cur voro++ ""; inst voro 1.0 1 _SBo; rp voro 9.9 1
roots=libsigc++
check "plus names" "voro++ libsigc++"

fresh; upd A "B"; inst B 1.0 1 _SBo
rm -f "${repo}/misc/B/B.SlackBuild"; mkdir -p "${repo}/misc/B"; : >"${repo}/misc/B/B.info"
roots=A
sbo_build_set A
rc=$?
assert_equal "read error: status" "2" "${rc}"
assert_equal "read error: reason set, nothing else" "1|0|" \
	"$([ -n "${SB_ERROR}" ] && echo 1)|${#SB_SET[@]}|${SB_LOOP}"

# --- kernel modules after a new kernel (SB_RESTART) ---
# B is rebuilt for A and has kernel modules; N is new and only B needs it.
modules_fixture() {
	fresh
	upd A "B"
	sbo_pkg_add B 1.0 1 _SBo usr/bin/b lib/modules/7.3.6/extra/b.ko
	rp B 1.0 1 "N"
	rp N 1.0 1 ""
	upd Z ""
}
modules_fixture
roots="A Z"
SB_RESTART=1
check "restart: B blocked, A needs it, N dropped" "Z"
assert_equal "restart: the reasons" "restart|needs B" "${SB_BLOCKED[B]}|${SB_BLOCKED[A]}"
assert_equal "restart: N is not in the set and not blocked" "|" "${SB_WHY[N]:-}|${SB_BLOCKED[N]:-}"
SB_RESTART=""
modules_fixture
check "no restart: B is built" "N B A Z"
SB_RESTART=1
fresh
upd A "B"
sbo_pkg_add B 1.0 1 _SBo usr/bin/b lib/modules/
rp B 1.0 1 ""
roots=A
check "restart, only an empty lib/modules/ line: built" "B A"
fresh
upd A "N"
rp N 1.0 1 ""
sbo_pkg_add N 0.9 1 _csb lib/modules/7.3.6/n.ko
check "restart, a csb dependency with modules: left alone, A built" "A"
SB_RESTART=""
roots=A

# --- the name sbopkg gives a source (get_source_names of sbopkg 0.38.3) ---
assert_equal "source name: last part of the URL" "fastfetch-2.66.1.tar.gz" \
	"$(sbo_source_name https://github.com/fastfetch-cli/fastfetch/archive/2.66.1/fastfetch-2.66.1.tar.gz)"
assert_equal "source name: a query is kept (fact 142)" \
	"getpubzip?code=XZrYdRJZLS6RF4kf6Jy6GFr4jqkc4S34Rlgy&filename=pcloud-2.3.0.zip" \
	"$(sbo_source_name 'https://api.pcloud.com/getpubzip?code=XZrYdRJZLS6RF4kf6Jy6GFr4jqkc4S34Rlgy&filename=pcloud-2.3.0.zip')"
assert_equal "source name: a trailing /download is dropped" "foo-1.0.tar.gz" \
	"$(sbo_source_name https://sourceforge.net/projects/foo/files/foo-1.0.tar.gz/download)"
assert_equal "source name: %XX escapes are decoded" "libsigc++-2.10 x.tar.xz" \
	"$(sbo_source_name 'https://example.invalid/libsigc%2B%2B-2.10%20x.tar.xz')"
assert_equal "source name: the trac quirk drops ?format=" "bar-0.3.tar.gz" \
	"$(sbo_source_name 'https://trac.example.invalid/raw-attachment/wiki/bar-0.3.tar.gz?format=raw')"
assert_equal "source name: the calcurse quirk" "calcurse-4.8.tar.gz" \
	"$(sbo_source_name 'https://calcurse.org/files/get.cgi?calcurse-4.8.tar.gz')"
assert_equal "source name: the zarafa quirk" "zarafa-7.1.tar.gz" \
	"$(sbo_source_name 'https://example.invalid/download.php?src=zarafa-7.1')"
assert_equal "source name: the dzen2 quirk" "dzen2-0.8.5.tar.gz" \
	"$(sbo_source_name 'https://sites.example.invalid/dzen2-0.8.5.tar.gz?attachauth=ABC')"

finish
