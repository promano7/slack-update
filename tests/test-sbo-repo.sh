#!/bin/bash
#
# Tests of src/sbo-common.sh: the sbopkg configuration, the choice of the SBo
# repository, the installed _SBo packages and the comparison of versions.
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
conf_file=${SBO_FIXTURE}/test.conf

# conf_is LINE EXPECTED - sbo_conf_get REPO_BRANCH on a file of LINE prints
# EXPECTED.
conf_is() {
	printf '%s\n' "$1" >"${conf_file}"
	assert_equal "conf: $1" "$2" "$(sbo_conf_get "${conf_file}" REPO_BRANCH 2>&1)"
}

# conf_fails LINE - the same call returns 1 and prints nothing.
conf_fails() {
	local out
	printf '%s\n' "$1" >"${conf_file}"
	out=$(sbo_conf_get "${conf_file}" REPO_BRANCH 2>&1)
	assert_equal "conf unrecognised: $1" "1:" "$?:${out}"
}

conf_is 'REPO_BRANCH=15.0' 15.0
conf_is 'REPO_BRANCH=${REPO_BRANCH:-current}' current
conf_is 'REPO_BRANCH="${REPO_BRANCH:-15.0}"' 15.0
conf_is 'REPO_BRANCH="15.0"' 15.0
conf_is 'export REPO_BRANCH=15.0' 15.0
conf_is "REPO_BRANCH='current'" current
conf_is 'OTHER=1' ""
conf_is '# REPO_BRANCH=zzz' ""
conf_is 'REPO_BRANCH=a
REPO_BRANCH=b' b
conf_is 'REPO_BRANCH=y
REPO_BRANCH=${REPO_BRANCH:-current}' y
conf_is 'REPO_BRANCH=y
REPO_BRANCH="${REPO_BRANCH:-current}"' y
conf_is 'REPO_BRANCH=
REPO_BRANCH=${REPO_BRANCH:-current}' current
conf_is 'REPO_BRANCH=${REPO_BRANCH:-a}
REPO_BRANCH=${REPO_BRANCH:-b}' a
conf_is 'REPO_BRANCH=y
REPO_BRANCH=z' z
conf_fails 'REPO_BRANCH=$(cat /x)'
conf_fails 'REPO_BRANCH=${OTHER:-current}'
conf_fails 'REPO_BRANCH="a$b"'
sbo_conf_get "${SBO_FIXTURE}/missing.conf" REPO_BRANCH
assert_equal "a missing file is not an error" 0 "$?"

# pick RELEASE CONF_PAIR LINES UNSUPPORTED TOOL - select for RELEASE with the
# pair in sbopkg.conf and LINES in the repository file.
pick() {
	local release=$1 pair=$2 lines=$3 want=$4 tool=$5
	printf 'REPO_NAME=${REPO_NAME:-%s}\nREPO_BRANCH=${REPO_BRANCH:-%s}\n' \
		"${pair% *}" "${pair#* }" >"${CY_SBO_ETC}/sbopkg.conf"
	sbo_repos_line "${lines}"
	sbo_repo_select "${release}"
	assert_equal "select ${release:-none} ${pair}: status 0" 0 "$?"
	assert_equal "select ${release:-none} ${pair}: unsupported" "${want}" "${SB_UNSUPPORTED}"
	assert_equal "select ${release:-none} ${pair}: tool" "${tool}" "${SB_TOOL}"
}

ponce='SBo-git current "x" _SBo git https://github.com/Ponce/slackbuilds.git@current ""'
sbo15='SBo 15.0 "x" _SBo rsync slackbuilds.org::slackbuilds/15.0 GPG'
master='SBo master "x" _SBo git git://git.slackbuilds.org/slackbuilds.git@master ""'

pick current "SBo-git current" "${ponce}" "" git
assert_equal "git url split at last @" https://github.com/Ponce/slackbuilds.git "${SB_URL}"
assert_equal "git branch after the last @" current "${SB_GIT_BRANCH}"
assert_equal "repo name" SBo-git "${SB_REPO_NAME}"
assert_equal "repo branch" current "${SB_REPO_BRANCH}"
assert_equal "match tool" git "${SB_MATCH_TOOL}"
pick 15.0 "SBo 15.0" "${sbo15}" "" rsync
assert_equal "rsync url whole" slackbuilds.org::slackbuilds/15.0 "${SB_URL}"
assert_equal "rsync has no git branch" "" "${SB_GIT_BRANCH}"
pick current "SBo master" "${ponce}
${master}" other-repository git
assert_equal "match url kept for master on current" \
	https://github.com/Ponce/slackbuilds.git "${SB_MATCH_URL}"
assert_equal "match branch kept for master on current" current "${SB_MATCH_GIT_BRANCH}"
pick current "SBo master" "${master}" other-repository git
assert_equal "no matching line, no match url" "" "${SB_MATCH_URL}"
pick 15.0 "SBo-git current" "${ponce}" other-repository git
assert_equal "no SBo 15.0 line" "" "${SB_MATCH_TOOL}"
pick 16.0 "SBo 16.0" "${sbo15}" no-line ""
pick current "SBo-git current" 'SBo-git current "x" _SBo rsync /x ""' other-tool rsync
pick current "SBo-git current" 'SBo-git current "x" _Foo git file:///x@current ""' other-tag git
pick "" "SBo-git current" "${ponce}" release-unknown git
pick 15.0 "SBo 15.0" 'SBo 15.0 "x" _SBo git git://x/y.git@15.0 ""' other-tool git
pick 15.0 "SBo 15.0" '# SBo 15.0 "x" _SBo rsync x GPG' no-line ""
pick 15.0 "SBo 15.0" '
# comment

  SBo	15.0   "a  b c"  _SBo rsync x::y/15.0 GPG' "" rsync
assert_equal "quoted description and tab separators" x::y/15.0 "${SB_URL}"
printf 'REPO_NAME=$(x)\nREPO_BRANCH=current\n' >"${CY_SBO_ETC}/sbopkg.conf"
sbo_repo_select current
assert_equal "unrecognised conf" conf-unrecognised "${SB_UNSUPPORTED}"
rm -f "${CY_SBO_ETC}/sbopkg.conf"
sbo_repo_select current
assert_equal "no conf file" conf-unrecognised "${SB_UNSUPPORTED}"

# presence
CY_ROOT=/tmp/x CY_SBOPKG=/usr/sbin/sbopkg
sbo_present
assert_equal "real sbopkg is never used with a separate root" 1 "$?"
CY_ROOT=/tmp/x CY_SBOPKG=/bin/true
sbo_present
assert_equal "a stand-in sbopkg is used with a separate root" 0 "$?"
CY_ROOT="" CY_SBOPKG=${SBO_FIXTURE}/nonexistent
sbo_present
assert_equal "a missing sbopkg is absent" 1 "$?"
sbo_fixture_new

# installed and blacklist
sbo_pkg_add fastfetch 2.66.1 1 _SBo
sbo_pkg_add nemo 6.8.4 1 _csb
sbo_pkg_add libsigc++ 3.6.0 2 _SBo
sbo_pkg_add foo 1.0 1 _SBox
sbo_pkg_add bash 5.3 1 ""
sbo_pkg_add voro++ 0.4.6 1 _SBo
printf '  fastfetch  # mine\n# voro++\n\n' >"${CY_SBO_ETC}/blacklist"
assert_equal "only _SBo, minus blacklist, sorted" \
	"libsigc++	3.6.0	2
voro++	0.4.6	1" "$(sbo_installed)"
printf 'libsigc\n' >"${CY_SBO_ETC}/blacklist"
assert_contains "blacklist names are fixed strings" "libsigc++" "$(sbo_installed)"
rm "${CY_SBO_ETC}/blacklist"
assert_contains "no blacklist file" "fastfetch	2.66.1	1" "$(sbo_installed)"

# cmp_is V1 B1 V2 B2 EXPECTED - sbo_compare of installed V1-B1 with a
# repository that has VERSION V2 and BUILD B2.
cmp_is() {
	local info slackbuild
	info="VERSION=\"$3\""
	slackbuild="BUILD=\${BUILD:-$4}"
	assert_equal "compare $1-$2 with $3-$4" "$5" "$(sbo_compare "$1" "$2" "${info}" "${slackbuild}")"
}

cmp_is 2.66.0 1 2.66.1 1 update
cmp_is 2.66.1 1 2.66.1 2 update
cmp_is 2.66.1 2 2.66.1 2 current
cmp_is 6.28899.6 1 1.25927.0 1 installed-newer
cmp_is 2.66.1 3 2.66.1 2 installed-newer
cmp_is 1.10 1 1.9 1 installed-newer
cmp_is 1.9 1 1.10 1 update
cmp_is 3.6.0 1 3.6.0 10 update
cmp_is 1.2_beta 1 1.2-beta 1 not-compared
cmp_is 1.0 1 "" 1 not-compared
cmp_is 1.0 1 1.1 x not-compared
cmp_is 1.0 x 1.1 1 not-compared
cmp_is "" 1 1.1 1 not-compared
cmp_is 1.0 1 1.1 "" not-compared
cmp_is 1.0 1 '1.1 2' 1 not-compared

# A kernel-module package: its version carries the kernel it was built for,
# VERSION_KERNEL, and its file list has files under lib/modules/KERNEL/.
rm -f "${CY_PKG_DB:?}"/*
sbo_pkg_add virtualbox-kernel 7.1.4_6.12.1 1 _SBo lib/modules/6.12.1/misc/vboxdrv.ko
vbox_record=${CY_PKG_DB}/virtualbox-kernel-7.1.4_6.12.1-x86_64-1_SBo
sbo_pkg_add nvidia-kernel 580.95_6.12 1 _SBo lib/modules/6.12/kernel/nvidia.ko
nvidia_record=${CY_PKG_DB}/nvidia-kernel-580.95_6.12-x86_64-1_SBo
sbo_pkg_add other-kernel 7.1.4_6.12.1 1 _SBo lib/modules/6.13.0/misc/x.ko
other_record=${CY_PKG_DB}/other-kernel-7.1.4_6.12.1-x86_64-1_SBo
sbo_pkg_add empty-kernel 7.1.4_6.12.1 1 _SBo lib/modules/6.12.1/
empty_record=${CY_PKG_DB}/empty-kernel-7.1.4_6.12.1-x86_64-1_SBo

# kcmp_is RECORD V1 B1 V2 B2 EXPECTED - cmp_is with the installed record.
kcmp_is() {
	local info slackbuild
	info="VERSION=\"$4\""
	slackbuild="BUILD=\${BUILD:-$5}"
	assert_equal "compare $2-$3 (${1##*/}) with $4-$5" "$6" \
		"$(sbo_compare "$2" "$3" "${info}" "${slackbuild}" "$1")"
}
kcmp_is "${vbox_record}" 7.1.4_6.12.1 1 7.1.4 1 current
kcmp_is "${vbox_record}" 7.1.4_6.12.1 1 7.1.6 1 update
kcmp_is "${vbox_record}" 7.1.4_6.12.1 1 7.1.2 1 installed-newer
kcmp_is "${nvidia_record}" 580.95_6.12 1 580.95.05 1 update
kcmp_is "${other_record}" 7.1.4_6.12.1 1 7.1.4 1 installed-newer
kcmp_is "${empty_record}" 7.1.4_6.12.1 1 7.1.4 1 installed-newer
kcmp_is "" 7.1.4_6.12.1 1 7.1.4 1 installed-newer
assert_equal "the record of an installed package" "${vbox_record}" \
	"$(sbo_record virtualbox-kernel 7.1.4_6.12.1 1)"
assert_equal "no record for another version" "" "$(sbo_record virtualbox-kernel 7.1.4 1)"

sbo_compare 1.0 1 'VERSION="1.1"' 'BUILD=${BUILD:-3}' >/dev/null
assert_equal "new version set" 1.1 "${SB_NEW_VERSION}"
assert_equal "new build set" 3 "${SB_NEW_BUILD}"
assert_equal "version cmp newer build" newer "$(sbo_version_cmp 1.0 1 1.0 2)"
assert_equal "version cmp equal" equal "$(sbo_version_cmp 1.0 1 1.0 1)"
assert_equal "version cmp older" older "$(sbo_version_cmp 1.1 1 1.0 9)"
assert_equal "info key exact" '1.1' "$(sbo_info_get 'XVERSION="9"
VERSION="1.1"
' VERSION)"
sbo_slackbuild_build 'echo hi'
assert_equal "no BUILD line" 1 "$?"
assert_equal "BUILD default read" 7 "$(sbo_slackbuild_build 'a=1
BUILD=${BUILD:-7}
')"

finish
