#!/bin/bash
#
# Tests of src/csb-common.sh: the csb branch, the BUILD_ORDER, the installed
# _csb packages and the comparison of versions.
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
# shellcheck source=src/csb-common.sh
. "${repo_dir}/src/csb-common.sh"
# shellcheck source=tests/sbo-fixture.sh
. "${tests_dir}/sbo-fixture.sh"
# shellcheck source=tests/csb-fixture.sh
. "${tests_dir}/csb-fixture.sh"

csb_fixture_new

assert_equal "branch current" master "$(csb_branch current)"
assert_equal "branch 16.0" 16.0 "$(csb_branch 16.0)"
assert_equal "branch 15.0" 15.0 "$(csb_branch 15.0)"
out=$(csb_branch "")
assert_equal "empty release has no branch" "1:" "$?:${out}"
out=$(csb_branch "15.0+")
assert_equal "15.0+ is not a release" "1:" "$?:${out}"
out=$(csb_branch "../x")
assert_equal "a path is not a release" "1:" "$?:${out}"

state=${SLACK_UPDATE_ROOT}/var/lib/slack-update
assert_equal "derived paths" \
	"${state}/csb|${state}/csb-work|${state}/csb-built|${SLACK_UPDATE_ROOT}/var/lib/slackpkg/pkglist|${SLACK_UPDATE_ROOT}/var/log/pkgtools/removed_packages" \
	"${CY_CSB_DIR}|${CY_CSB_WORK}|${CY_CSB_BUILT}|${CY_STOCK_LIST}|${CY_REMOVED_DB}"
# The fixture points csb at a local repository; the default is the real one.
assert_equal "csb settings" \
	"https://github.com/CinnamonSlackBuilds/csb 60 120 /sbin/upgradepkg" \
	"$(unset SLACK_UPDATE_CSB_URL && cycle_config &&
		printf '%s' "${CY_CSB_URL} ${CY_CSB_TIMEOUT} ${CY_CSB_DEADLINE} ${CY_UPGRADEPKG}")"
assert_equal "csb settings: the fixture's" "file:///nonexistent-csb" "${CY_CSB_URL}"

csb_pkg_add muffin 6.8.4 1 _csb
csb_pkg_add xapp 3.4.2 1 _SBo
csb_pkg_add foo 1 1 _csbx
csb_pkg_add bash 5.3 1 ""
csb_pkg_add cjs 6.8.0 2 _csb
assert_equal "only _csb" "cjs	6.8.0	2
muffin	6.8.4	1" "$(csb_installed)"
assert_equal "any tag" "3.4.2	1	_SBo" "$(csb_installed_any xapp)"
assert_equal "no tag" "5.3	1	" "$(csb_installed_any bash)"
assert_equal "none" "" "$(csb_installed_any cinnamon-sounds)"
assert_equal "a name is not a prefix" "" "$(csb_installed_any mu)"

# Review Focus 1.
assert_equal "order cleaned" $'gtk4-layer-shell\nxapp\ncjs' \
	"$(csb_order $'gtk4-layer-shell\r\n\n  xapp \n../etc\n.hidden\na b\nxapp\ncjs\n')"
assert_equal "order without a final newline" $'a\nb' "$(csb_order $'a\nb')"
assert_equal "empty order" "" "$(csb_order "")"

csb_fields $'#!/bin/bash\nPRGNAM=x\nVERSION=${VERSION:-6.8.6}\nBUILD=${BUILD:-3}\n'
assert_equal "fields" "6.8.6 3" "${CB_VERSION} ${CB_BUILD}"
csb_fields "nothing here"
assert_equal "fields missing" "[] []" "[${CB_VERSION}] [${CB_BUILD}]"

# cmp_is OLD_V OLD_B NEW_V NEW_B CLASS
cmp_is() {
	local text
	text=$(printf 'VERSION=${VERSION:-%s}\nBUILD=${BUILD:-%s}\n' "$3" "$4")
	assert_equal "compare $1-$2 with $3-$4" "$5" "$(csb_compare "$1" "$2" "${text}")"
}
cmp_is 6.8.4 1 6.8.6 1 update
cmp_is 6.8.4 1 6.8.4 2 update
cmp_is 6.8.4 1 6.8.4 1 current
cmp_is 6.8.5 1 6.8.4 1 installed-newer
cmp_is 6.8.4 2 6.8.4 1 installed-newer
cmp_is 6.8.4 1 "" 1 not-compared
cmp_is 6.8.4 1 6.8.4 x not-compared
cmp_is "6 8" 1 6.8.4 1 not-compared
csb_compare 6.8.4 1 $'VERSION=${VERSION:-6.8.6}\nBUILD=${BUILD:-2}\n' >/dev/null
assert_equal "compare sets the new version and build" "6.8.6 2" "${CB_NEW_VERSION} ${CB_NEW_BUILD}"
assert_equal "compare of no SlackBuild" not-compared "$(csb_compare 6.8.4 1 "")"

assert_equal "new in csb" cinnamon-sounds \
	"$(csb_new_names $'xapp\ncinnamon-sounds\nmuffin\npia-manager' $'xapp\nmuffin\npia-manager')"
assert_equal "new names keep the order" $'zz\naa' "$(csb_new_names $'zz\nmuffin\naa' $'muffin')"
assert_equal "first run: never installed is new" cinnamon-sounds "$(csb_new_names $'cinnamon-sounds' "")"
csb_removed_add pia-manager-1.0.8-noarch-1_csb-removed-2026-11-01,10:00:00
csb_removed_add pia-2-1.0-noarch-1_csb-upgraded-2026-11-01,10:00:00
assert_equal "first run: removed once stays out" "" "$(csb_new_names $'pia-manager' "")"
assert_equal "first run: upgraded once stays out" "" "$(csb_new_names $'pia-2' "")"
assert_equal "first run: a prefix is not a name" pia "$(csb_new_names $'pia' "")"
assert_equal "first run: installed is not new" "" "$(csb_new_names $'muffin' "")"
assert_equal "new but installed from SBo" "" "$(csb_new_names $'xapp' $'muffin')"

csb_stock_add gtk4-layer-shell 1.4.0 1
csb_stock_add gtk4 4.0 2
assert_equal "stock version" "1.4.0	1" "$(csb_stock_version gtk4-layer-shell)"
assert_equal "stock name is exact" "" "$(csb_stock_version gtk)"
printf 'slackware64 muffin 6.8\n' >>"${CY_STOCK_LIST}"
assert_equal "a short line is not a stock line" "" "$(csb_stock_version muffin)"
# The lines of a slackpkg+ repository are not stock, before or after the stock one.
printf 'SLACKPKGPLUS_repo muffin 9.9 x86_64 1alien muffin-9.9-x86_64-1alien ./SLACKPKGPLUS_repo txz\n' \
	>>"${CY_STOCK_LIST}"
assert_equal "a repository line is not stock" "" "$(csb_stock_version muffin)"
csb_stock_add muffin 6.8.1 2
assert_equal "the stock line after a repository line" "6.8.1	2" "$(csb_stock_version muffin)"
printf 'extra muffin 6.8.2 x86_64 1 muffin-6.8.2-x86_64-1 ./extra txz\n' >>"${CY_STOCK_LIST}"
assert_equal "the first stock line with the name" "6.8.1	2" "$(csb_stock_version muffin)"

# conflict_is INSTALLED OTHER yes|no - whether status shows the conflict.
conflict_is() {
	local shown=no
	! csb_conflict_shown "$1" "$2" || shown=yes
	assert_equal "conflict of $1 with $2 shown" "$3" "${shown}"
}
conflict_is 6.8.4-1 6.8.6-1 yes
conflict_is 1.0.3-1 1.0.3-2 yes
conflict_is 1.8.9-1 1.8.10-1 yes
conflict_is 6.8.4-1 6.8.1-1 no
conflict_is 4.9.0-3 4.9.0-1 no
conflict_is 6.8.4-1 6.8.4-1 no
# SBo by rsync gives no build: the version decides alone.
conflict_is 6.8.4-1 6.8.6 yes
conflict_is 6.8.4-1 6.8.1 no
conflict_is 6.8.4-1 6.8.4 no
# No newer csb version to show.
conflict_is 6.8.4-1 "" no
# A build that is not a number is not compared: the conflict is not hidden.
conflict_is 6.8.4-1 6.8.1-1_slack15.0 yes
conflict_is 6.8.4-1alien 6.8.1-1 yes

finish
