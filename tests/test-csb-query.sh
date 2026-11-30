#!/bin/bash
#
# Tests of the csb query of src/csb-common.sh: the cache of the user, the
# answers and their failures, and the classes in the result.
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

real_git=$(command -v git)
real_path=${PATH}

csb_fixture_new
fx=${SBO_FIXTURE}
csb=${fx}/csb
ponce=${fx}/ponce
sbo15=${fx}/sbo15
calls=${fx}/calls.log
wrap=${fx}/wrap
slow=${fx}/slow
mkdir -p "${wrap}" "${slow}"
printf '#!/bin/bash\nprintf "git %%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' \
	"${calls}" "${real_git}" >"${wrap}/git"
printf '#!/bin/bash\ncase "$*" in *ls-remote*|*fetch*) exec sleep 30 ;; esac\nexec "%s" "$@"\n' \
	"${real_git}" >"${slow}/git"
chmod +x "${wrap}/git" "${slow}/git"

export HOME=${fx}/home
export XDG_CACHE_HOME=${fx}/cache
mkdir -p "${HOME}"
export PATH=${wrap}:${real_path}
export SB_ERR_LOG=${fx}/err.log
cache=${XDG_CACHE_HOME}/slack-update/csb/master
tab=$(printf '\t')

fake_sbopkg=${fx}/sbopkg
printf '#!/bin/sh\nexit 0\n' >"${fake_sbopkg}"
chmod +x "${fake_sbopkg}"
export SLACK_UPDATE_SBOPKG=${fake_sbopkg}
export SLACK_UPDATE_CSB_URL=file://${csb}
cycle_config

# The SBo repository: it carries xapp and nemo 6.8.1.
sbo_repo_pkg "${ponce}" desktop xapp 3.4.2 1
sbo_repo_pkg "${ponce}" desktop nemo 6.8.1 1
sbo_git_repo "${ponce}" current
sbo_repos_line "SBo-git current \"SBo git repository\" _SBo git file://${ponce}@current \"\""

# q - the check as the user does it: the SBo query, then the csb query.
q() {
	: >"${calls}"
	sbo_query
	csb_query
}

result() {
	cat "${cache}/result" 2>/dev/null
}

# net_calls - the network calls of the last query, one per line.
net_calls() {
	grep -E '^git (ls-remote|--git-dir=[^ ]+ (fetch|show))' "${calls}"
}

# csb_calls - the network calls of the last query to the csb repository.
csb_calls() {
	net_calls | grep -F -e "${csb}"
}

# commit_repo MESSAGE - the fixture csb repository with its SlackBuilds, xapp
# at ${xapp_csb}, committed.
commit_repo() {
	csb_repo_new "${csb}" master muffin nemo gtk4-layer-shell xapp cinnamon-sounds pia-manager
	csb_repo_pkg "${csb}" muffin 6.8.4 1
	csb_repo_pkg "${csb}" nemo 6.8.4 1
	csb_repo_pkg "${csb}" gtk4-layer-shell 1.3.0 1
	csb_repo_pkg "${csb}" xapp "${xapp_csb}" 1
	csb_repo_pkg "${csb}" cinnamon-sounds 1.0 1
	csb_repo_pkg "${csb}" pia-manager 1.0.8 1
	csb_repo_commit "${csb}" "$1"
}
xapp_csb=3.4.3

# no csb package: absent, csb is not even asked
csb_pkg_add xapp 3.4.2 1 _SBo
commit_repo first
q
assert_equal "absent: answer" "absent" "${CB_ANSWER}"
assert_equal "absent: count" "0" "${CB_COUNT}"
assert_equal "absent: no csb call" "0" "$(csb_calls | wc -l)"

csb_pkg_add muffin 6.8.3 1 _csb
csb_pkg_add nemo 6.8.4 1 _csb
csb_pkg_add gtk4-layer-shell 1.3.0 1 _csb
csb_pkg_add caribou 0.4.21 1 _csb
csb_stock_add gtk4-layer-shell 1.4.0 1

# unsupported: a release without branch, and an unknown release
printf 'VERSION_ID=16.0\nVERSION_CODENAME=stable\n' >"${CY_ETC}/os-release"
q
assert_equal "no branch: answer" "unsupported" "${CB_ANSWER}"
assert_equal "no branch: code" "no-branch" "${CB_UNSUPPORTED}"
assert_equal "no branch: the branch" "16.0" "${CB_BRANCH}"
printf 'VERSION_ID=\nVERSION_CODENAME=\n' >"${CY_ETC}/os-release"
q
assert_equal "release unknown: answer" "unsupported" "${CB_ANSWER}"
assert_equal "release unknown: code" "release-unknown" "${CB_UNSUPPORTED}"
printf 'VERSION_ID=16.0\nVERSION_CODENAME=current\n' >"${CY_ETC}/os-release"

# failed and timeout
CY_CSB_URL=file://${fx}/nowhere
q
assert_equal "url to nowhere: answer" "failed" "${CB_ANSWER}"
assert_equal "url to nowhere: count" "0" "${CB_COUNT}"
CY_CSB_URL=file://${csb}
CY_CSB_TIMEOUT=1
PATH=${slow}:${wrap}:${real_path}
q
PATH=${wrap}:${real_path}
CY_CSB_TIMEOUT=60
assert_equal "git that sleeps: answer" "timeout" "${CB_ANSWER}"

# the first query: nothing built yet, so cinnamon-sounds is new, pia-manager
# (removed once) is not
# nothing removed, nothing built: the second query only asks for the head
q
q
assert_equal "empty removed DB: reuse, one csb call" "1" "$(csb_calls | wc -l)"
csb_removed_add pia-manager-1.0.8-noarch-1_csb-removed-2026-11-01,10:00:00
q
SB_DEADLINE=12345
csb_query
assert_equal "available: answer" "available" "${CB_ANSWER}"
assert_equal "available: count (one update, one new name)" "2" "${CB_COUNT}"
assert_equal "available: branch" "master" "${CB_BRANCH}"
assert_equal "available: unsupported empty" "" "${CB_UNSUPPORTED}"
assert_equal "SB_DEADLINE of the SBo query is restored" "12345" "${SB_DEADLINE}"
assert_equal "the cache is private" "700" "$(stat -c %a "${cache}")"
assert_contains "muffin: update" "muffin${tab}6.8.3-1${tab}6.8.4-1${tab}update" "$(result)"
assert_contains "nemo: current" "nemo${tab}6.8.4-1${tab}6.8.4-1${tab}current" "$(result)"
assert_contains "caribou: not in csb" "caribou${tab}0.4.21-1${tab}${tab}not-in-csb" "$(result)"
assert_contains "cinnamon-sounds: new" "cinnamon-sounds${tab}-${tab}1.0-1${tab}new" "$(result)"
case "$(result)" in
*pia-manager*) fail "pia-manager removed once is not new" "$(result)" ;;
*) pass "pia-manager removed once is not new" ;;
esac
assert_contains "gtk4-layer-shell: conflict with stock" \
	"gtk4-layer-shell${tab}1.3.0-1${tab}1.4.0-1${tab}conflict:stock" "$(result)"
assert_contains "gtk4-layer-shell: csb class too" \
	"gtk4-layer-shell${tab}1.3.0-1${tab}1.3.0-1${tab}current" "$(result)"
assert_contains "xapp: other-source" \
	"xapp${tab}3.4.2-1${tab}3.4.3-1${tab}other-source:_SBo" "$(result)"
assert_contains "xapp: conflict" \
	"xapp${tab}3.4.2-1${tab}3.4.3-1${tab}conflict:_SBo" "$(result)"
assert_contains "nemo: conflict with SBo, from the SBo git cache" \
	"nemo${tab}6.8.4-1${tab}6.8.1-1${tab}conflict:SBo" "$(result)"
assert_contains "nemo: csb class too" "nemo${tab}6.8.4-1${tab}6.8.4-1${tab}current" "$(result)"

# same state: only ls-remote runs
q
assert_equal "reuse: answer" "available:2" "${CB_ANSWER}:${CB_COUNT}"
assert_equal "reuse: one csb call" "1" "$(csb_calls | wc -l)"
assert_contains "reuse: it is ls-remote" "ls-remote" "$(csb_calls)"

# a result that other code wrote, with a key of no format or of another one
for sed_key in 1d '1s/.*/format 1/'; do
	sed -i "${sed_key}" "${cache}/key"
	printf 'old\t1.0-1\t9.9-1\tconflict:stock\n' >"${cache}/result"
	q
	case "$(result)" in
	old*) fail "key after sed ${sed_key}: the old result is not used" "$(result)" ;;
	*) pass "key after sed ${sed_key}: the old result is not used" ;;
	esac
	assert_equal "key after sed ${sed_key}: answer" "available:2" "${CB_ANSWER}:${CB_COUNT}"
	assert_equal "the key begins with its format" "format 2" "$(head -n 1 "${cache}/key")"
done

# the stock list changes: the result is computed again
csb_stock_add gtk4-layer-shell 1.4.0 2
touch -d '2030-01-01' "${CY_STOCK_LIST}"
q
assert_contains "stock list changed: the result follows" \
	"gtk4-layer-shell${tab}1.3.0-1${tab}1.4.0-1${tab}conflict:stock" "$(result)"
assert_equal "stock list changed: no fetch" "0" "$(csb_calls | grep -c fetch)"

# xapp at csb's version: only other-source
xapp_csb=3.4.2
commit_repo "xapp as SBo"
q
assert_contains "xapp same version: other-source" \
	"xapp${tab}3.4.2-1${tab}3.4.2-1${tab}other-source:_SBo" "$(result)"
case "$(result)" in
*conflict:_SBo*) fail "xapp same version: no conflict" "$(result)" ;;
*) pass "xapp same version: no conflict" ;;
esac
assert_equal "new commit: fetched" "1" "$(csb_calls | grep -c -F "+refs/heads")"

# a name of BUILD_ORDER with no tag, at another version
csb_pkg_add cinnamon-sounds 0.9 1 ""
q
assert_contains "no tag: other-source none" \
	"cinnamon-sounds${tab}0.9-1${tab}1.0-1${tab}other-source:none" "$(result)"
assert_contains "no tag: conflict none" \
	"cinnamon-sounds${tab}0.9-1${tab}1.0-1${tab}conflict:none" "$(result)"
assert_equal "no tag: no longer new" "1" "${CB_COUNT}"
rm -f "${CY_PKG_DB}/cinnamon-sounds-0.9-x86_64-1"

# a recorded build: only names added to BUILD_ORDER since are new
old=$(git -C "${csb}" rev-parse HEAD)
csb_built_write "${old}" muffin nemo gtk4-layer-shell xapp cinnamon-sounds pia-manager
assert_equal "built commit" "${old}" "$(csb_built_commit)"
assert_equal "built order" "muffin,nemo,gtk4-layer-shell,xapp,cinnamon-sounds,pia-manager" \
	"$(csb_built_order | paste -sd,)"
csb_repo_new "${csb}" master muffin nemo gtk4-layer-shell xapp cinnamon-sounds pia-manager lightdm-slick
csb_repo_pkg "${csb}" lightdm-slick 2.0 1
csb_repo_commit "${csb}" "one more name"
q
assert_contains "built: the added name is new" "lightdm-slick${tab}-${tab}2.0-1${tab}new" "$(result)"
assert_equal "built: a name of the built order is not new" "0" \
	"$(grep -c -e "cinnamon-sounds${tab}-" -e "pia-manager" "${cache}/result")"
assert_equal "built: count is the update and the new name" "2" "${CB_COUNT}"
q
assert_equal "built: reused, one csb call" "1" "$(csb_calls | wc -l)"
csb_built_write "${old}" muffin nemo gtk4-layer-shell xapp cinnamon-sounds pia-manager lightdm-slick
q
assert_equal "built: a changed order is followed" "1" "${CB_COUNT}"

# a new name whose SlackBuild gives a version that is not one (a control
# character), one whose SlackBuild gives none, and a name of BUILD_ORDER that
# is not a package name: none is counted, as root builds none of them; the
# first two are not compared, the last is not listed
csb_repo_new "${csb}" master muffin nemo gtk4-layer-shell xapp cinnamon-sounds pia-manager lightdm-slick \
	odd-ver no-ver 'wei@rd'
csb_repo_pkg "${csb}" odd-ver $'1.0\001' 1
mkdir -p "${csb}/no-ver"
printf '#!/bin/bash\nexit 0\n' >"${csb}/no-ver/no-ver.SlackBuild"
csb_repo_pkg "${csb}" 'wei@rd' 1.0 1
csb_repo_commit "${csb}" "odd names"
q
assert_equal "odd names: only the update is counted" "available:1" "${CB_ANSWER}:${CB_COUNT}"
assert_contains "odd names: a bad version is not compared" "odd-ver${tab}-${tab}${tab}not-compared" "$(result)"
assert_contains "odd names: no version is not compared" "no-ver${tab}-${tab}${tab}not-compared" "$(result)"
assert_equal "odd names: no control character in the result" 0 "$(grep -c $'\001' "${cache}/result")"
assert_equal "odd names: a name that is not a package name is not listed" 0 \
	"$(grep -c 'wei@rd' "${cache}/result")"
git -C "${csb}" reset -q --hard HEAD~1
q
assert_equal "odd names gone: same answer as before" "available:1" "${CB_ANSWER}:${CB_COUNT}"

# a csb-built with a commit and no names is the first run
csb_built_write "${old}"
q
assert_equal "built without names: no built order" "" "$(csb_built_order)"
assert_equal "built without names: first-run rule" "3" "${CB_COUNT}"
assert_contains "built without names: cinnamon-sounds new" "cinnamon-sounds${tab}-${tab}1.0-1${tab}new" "$(result)"
csb_built_write "${old}" muffin nemo gtk4-layer-shell xapp cinnamon-sounds pia-manager lightdm-slick

# the copy in the cache is removed by hand: fetched again, same answer
rm -rf "${cache}/repo"
q
assert_equal "repo removed: same answer" "available:1" "${CB_ANSWER}:${CB_COUNT}"
assert_equal "repo removed: fetched again" "1" "$(csb_calls | grep -c -F "+refs/heads")"
rm -rf "${cache}/repo/.git"
q
assert_equal "repo damaged: same answer" "available:1" "${CB_ANSWER}:${CB_COUNT}"

# a force-pushed branch is followed
git -C "${csb}" reset -q --hard HEAD~1
csb_repo_pkg "${csb}" muffin 6.8.9 1
csb_repo_commit "${csb}" "forced"
q
assert_contains "force-push: followed" "muffin${tab}6.8.3-1${tab}6.8.9-1${tab}update" "$(result)"
assert_equal "force-push: head" "$(git -C "${csb}" rev-parse HEAD)" \
	"$(git --git-dir="${cache}/repo/.git" rev-parse HEAD)"

# no network after a good query: failed, never the cached answer
CY_CSB_URL=file://${fx}/nowhere
q
assert_equal "no network: failed" "failed:0" "${CB_ANSWER}:${CB_COUNT}"
CY_CSB_URL=file://${csb}

# the cache directory
assert_equal "cache dir" "${XDG_CACHE_HOME}/slack-update/csb/16.0" "$(csb_cache_dir 16.0)"
out=$(csb_cache_dir "a/b")
assert_equal "cache dir: a branch with a slash" "1:" "$?:${out}"
out=$(csb_cache_dir "..")
assert_equal "cache dir: .." "1:" "$?:${out}"
assert_equal "cache dir: relative XDG_CACHE_HOME" "1:" "$(XDG_CACHE_HOME=rel csb_cache_dir master >/dev/null; printf '%s:' "$?")"
XDG_CACHE_HOME=rel q
assert_equal "relative XDG_CACHE_HOME: failed" "failed" "${CB_ANSWER}"

# SBo answered by rsync: the version alone comes from SLACKBUILDS.TXT.gz
sbo_repo_pkg "${sbo15}" desktop xapp 3.4.2 1
sbo_repo_pkg "${sbo15}" desktop nemo 6.8.1 1
sbo_rsync_tree "${sbo15}"
printf 'VERSION_ID=15.0\nVERSION_CODENAME=stable\n' >"${CY_ETC}/os-release"
sbo_conf REPO_NAME SBo
sbo_conf REPO_BRANCH 15.0
sbo_repos_line "SBo 15.0 \"SBo\" _SBo rsync ${sbo15}/ \"\""
git -C "${csb}" branch -q 15.0
cache=${XDG_CACHE_HOME}/slack-update/csb/15.0
q
assert_equal "rsync SBo: answer" "available" "${CB_ANSWER}"
assert_contains "rsync SBo: conflict with the version alone" \
	"nemo${tab}6.8.4-1${tab}6.8.1${tab}conflict:SBo" "$(result)"

finish
