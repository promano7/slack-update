#!/bin/bash
#
# Tests of the SBo query of src/sbo-common.sh: the cache of the user, the git
# and rsync paths, the answers and their failures.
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

real_git=$(command -v git)
real_rsync=$(command -v rsync)
real_path=${PATH}

sbo_fixture_new
fx=${SBO_FIXTURE}
ponce=${fx}/ponce
sbo15=${fx}/sbo15
calls=${fx}/calls.log
wrap=${fx}/wrap
slow=${fx}/slow
slow_show=${fx}/slow-show
mkdir -p "${wrap}" "${slow}" "${slow_show}"

for tool in git rsync; do
	real=${real_git}
	[ "${tool}" = git ] || real=${real_rsync}
	printf '#!/bin/bash\nprintf "%s %%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' \
		"${tool}" "${calls}" "${real}" >"${wrap}/${tool}"
	chmod +x "${wrap}/${tool}"
done
printf '#!/bin/bash\ncase "$*" in *ls-remote*|*fetch*) exec sleep 30 ;; esac\nexec "%s" "$@"\n' \
	"${real_git}" >"${slow}/git"
chmod +x "${slow}/git"

export HOME=${fx}/home
export XDG_CACHE_HOME=${fx}/cache
mkdir -p "${HOME}"
export PATH=${wrap}:${real_path}
export SB_ERR_LOG=${fx}/err.log
cache=${XDG_CACHE_HOME}/slack-update/sbo/SBo-git-current

# Repository of Ponce, and the stable one for rsync.
sbo_repo_pkg "${ponce}" desktop fastfetch 2.66.1 1
sbo_repo_pkg "${ponce}" libraries voro++ 0.4.6 1
sbo_repo_pkg "${ponce}" libraries voro 0.4.5 1
sbo_repo_pkg "${ponce}" misc claude-desktop 1.25927.0 1
sbo_git_repo "${ponce}" current
sbo_repo_pkg "${sbo15}" desktop fastfetch 2.66.1 1
sbo_repo_pkg "${sbo15}" libraries voro++ 0.4.6 1
sbo_repo_pkg "${sbo15}" misc claude-desktop 1.25927.0 1
sbo_rsync_tree "${sbo15}"

git_line="SBo-git current \"SBo git repository\" _SBo git file://${ponce}@current \"\""
sbo_repos_line "${git_line}"

fake_sbopkg=${fx}/sbopkg
printf '#!/bin/sh\nexit 0\n' >"${fake_sbopkg}"
chmod +x "${fake_sbopkg}"
export SLACK_UPDATE_SBOPKG=${fake_sbopkg}
cycle_config

install_all() {
	rm -f "${CY_PKG_DB:?}"/*
	sbo_pkg_add fastfetch "$1" 1 _SBo
	sbo_pkg_add voro++ 0.4.6 1 _SBo
	sbo_pkg_add claude-desktop 6.28899.6 1 _SBo
	sbo_pkg_add local-thing 1.0 1 _SBo
	sbo_pkg_add bash 5.3 1 ""
}
install_all 2.66.0

# q - run sbo_query in this shell; SB_ANSWER and SB_COUNT are then set.
q() {
	: >"${calls}"
	sbo_query
}

# net_calls - the network calls of the last query, one per line.
net_calls() {
	grep -E '^(git (ls-remote|-C [^ ]+ (fetch|show))|rsync )' "${calls}"
}

result() {
	cat "${cache}/result" 2>/dev/null
}

tab=$(printf '\t')

bad=${fx}/bad
mkdir -p "${bad}"

# bad_tool TOOL PATTERN OUTPUT - a TOOL wrapper in ${bad} that prints OUTPUT
# instead of running when its arguments match PATTERN, else runs the real one.
bad_tool() {
	local real=${real_git}
	[ "$1" = git ] || real=${real_rsync}
	printf '#!/bin/bash\ncase "$*" in %s) printf "%%s\\n" "%s"; exit 0 ;; esac\nexec "%s" "$@"\n' \
		"$2" "$3" "${real}" >"${bad}/$1"
	chmod +x "${bad}/$1"
}

# with_path DIR - run q with DIR first in PATH.
with_path() {
	PATH=$1:${wrap}:${real_path}
	q
	PATH=${wrap}:${real_path}
}

# git path
q
assert_equal "git: available" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_contains "git: update line" "fastfetch${tab}2.66.0-1${tab}2.66.1-1${tab}update" "$(result)"
assert_contains "git: current line" "voro++${tab}0.4.6-1${tab}0.4.6-1${tab}current" "$(result)"
assert_contains "git: installed-newer line" \
	"claude-desktop${tab}6.28899.6-1${tab}1.25927.0-1${tab}installed-newer" "$(result)"
assert_contains "git: not in repository line" \
	"local-thing${tab}1.0-1${tab}${tab}not-in-repository" "$(result)"
assert_equal "git: stock package not listed" "0" "$(result | grep -c '^bash')"
assert_equal "git: cache mode" "700" "$(stat -c %a "${cache}")"
assert_contains "git: partial clone requested" "--filter=blob:none" "$(cat "${calls}")"
head1=$("${real_git}" -C "${ponce}" rev-parse HEAD)
assert_equal "git: copy at the remote head" "${head1}" "$("${real_git}" -C "${cache}/repo" rev-parse HEAD)"

# name lookup: voro++ is found and voro+ is not matched by voro++
sbo_source_set git "${cache}/repo"
assert_equal "lookup: voro++ found" "libraries/voro++" "$(sbo_path 'voro++')"
assert_equal "lookup: voro is another package" "libraries/voro" "$(sbo_path voro)"
assert_equal "lookup: voro+ not matched" "1" "$(sbo_path 'voro+' >/dev/null 2>&1; echo $?)"
assert_equal "lookup: pattern name not matched" "1" "$(sbo_path 'vor.*' >/dev/null 2>&1; echo $?)"
assert_equal "lookup: cat" "2.66.1" "$(sbo_cat desktop/fastfetch/fastfetch.info | sed -n 's/^VERSION="\(.*\)"$/\1/p')"
sbo_source_set dir "${sbo15}"
assert_equal "lookup dir: voro++ found" "libraries/voro++" "$(sbo_path 'voro++')"
assert_equal "lookup dir: voro+ not matched" "1" "$(sbo_path 'voro+' >/dev/null 2>&1; echo $?)"
assert_equal "lookup dir: missing file" "1" "$(sbo_cat nothing/here >/dev/null 2>&1; echo $?)"

# second query, same head and packages
q
assert_equal "reuse: same answer" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "reuse: only ls-remote" "git ls-remote file://${ponce} refs/heads/current" "$(net_calls)"

# new commit in ponce
sbo_repo_pkg "${ponce}" desktop fastfetch 2.66.1 2
sbo_git_repo "${ponce}" current
q
assert_equal "new commit: still update" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_contains "new commit: build 2" "fastfetch${tab}2.66.0-1${tab}2.66.1-2${tab}update" "$(result)"

# forced update: a new root commit that does not descend from the cached head
sbo_repo_pkg "${ponce}" desktop fastfetch 2.66.1 3
"${real_git}" -C "${ponce}" add -A
"${real_git}" -C "${ponce}" -c user.name=test -c user.email=test@example.invalid \
	commit -q --amend -m "rebased"
q
assert_equal "forced update: answer follows" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_contains "forced update: build 3" "fastfetch${tab}2.66.0-1${tab}2.66.1-3${tab}update" "$(result)"
assert_equal "forced update: copy at the new head" "$("${real_git}" -C "${ponce}" rev-parse HEAD)" \
	"$("${real_git}" -C "${cache}/repo" rev-parse HEAD)"

# installed list changed: the copy is not fetched again
install_all 2.66.3
sbo_pkg_add fastfetch 2.66.1 3 _SBo
q
assert_equal "packages changed: none" "none:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "packages changed: no fetch" "0" "$(grep -c ' fetch ' "${calls}")"
install_all 2.66.0

# a timeout while reading files after the marker is a timeout
install_all 2.66.5
chmod +x "${slow_show}/git" 2>/dev/null
printf '#!/bin/bash\ncase "$*" in *" show "*) exec sleep 30 ;; esac\nexec "%s" "$@"\n' \
	"${real_git}" >"${slow_show}/git"
chmod +x "${slow_show}/git"
CY_SBO_TIMEOUT=1
with_path "${slow_show}"
CY_SBO_TIMEOUT=120
assert_equal "timeout in show: timeout" "timeout:0" "${SB_ANSWER}:${SB_COUNT}"
install_all 2.66.0

# malformed answers of ls-remote
for out in "0123456789012345678901234567890123456789	refs/heads/other" \
	"zz23456789012345678901234567890123456789	refs/heads/current" \
	"0123456789	refs/heads/current" ""; do
	bad_tool git '*ls-remote*' "${out}"
	with_path "${bad}"
	assert_equal "ls-remote answer '${out}': failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"
done

# damaged copy that is a mere empty .git inside the work tree of the user
outer=${fx}/outer
"${real_git}" init -q "${outer}"
"${real_git}" -C "${outer}" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m outer
saved_xdg=${XDG_CACHE_HOME}
saved_cache=${cache}
XDG_CACHE_HOME=${outer}/cache
cache=${XDG_CACHE_HOME}/slack-update/sbo/SBo-git-current
q
assert_equal "enclosing repository: first query" "available:1" "${SB_ANSWER}:${SB_COUNT}"
outer_state=$("${real_git}" -C "${outer}" for-each-ref; "${real_git}" -C "${outer}" rev-parse HEAD)
rm -rf "${cache}/repo/.git"
mkdir "${cache}/repo/.git"
q
assert_equal "enclosing repository: answer" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "enclosing repository: outer untouched" "${outer_state}" \
	"$("${real_git}" -C "${outer}" for-each-ref; "${real_git}" -C "${outer}" rev-parse HEAD)"
assert_equal "enclosing repository: copy at the head" "$("${real_git}" -C "${ponce}" rev-parse HEAD)" \
	"$("${real_git}" --git-dir="${cache}/repo/.git" rev-parse HEAD)"
assert_equal "enclosing repository: no change tracked" "" "$("${real_git}" -C "${outer}" status --porcelain --untracked-files=no)"
XDG_CACHE_HOME=${saved_xdg}
cache=${saved_cache}

# a copy whose tree cannot be read answers failed and is fetched again
q
rm -f "${cache}/repo/.git/objects/pack"/pack-*
install_all 2.66.6
GIT_NO_LAZY_FETCH=1 q
assert_equal "unreadable tree: failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "unreadable tree: copy removed" "no" "$(test -e "${cache}/repo" && echo yes || echo no)"
install_all 2.66.0
q
assert_equal "unreadable tree: fetched again" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_contains "unreadable tree: fetch call" " fetch " "$(cat "${calls}")"

# unreachable URL with a cached result: failed, never the cached answer
q
assert_equal "cached: available first" "available:1" "${SB_ANSWER}:${SB_COUNT}"
sbo_repos_line "SBo-git current \"x\" _SBo git file://${fx}/missing@current \"\""
q
assert_equal "unreachable: failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "unreachable: cache kept" "1" "$(test -s "${cache}/result" && echo 1)"
sbo_repos_line "${git_line}"

# timeout, deadline
CY_SBO_TIMEOUT=1
start=$(date +%s)
PATH=${slow}:${wrap}:${real_path}
q
PATH=${wrap}:${real_path}
assert_equal "timeout: answer" "timeout:0" "${SB_ANSWER}:${SB_COUNT}"
elapsed=$(($(date +%s) - start))
assert_equal "timeout: stopped soon" "1" "$((elapsed < 20 ? 1 : 0))"
CY_SBO_TIMEOUT=120
CY_SBO_DEADLINE=0
q
assert_equal "deadline 0: timeout" "timeout:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "deadline 0: no network command" "0" "$(net_calls | wc -l)"
CY_SBO_DEADLINE=300

# damaged cache
q
rm -rf "${cache}/repo/.git"
q
assert_equal "damaged: same answer" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_contains "damaged: fetched again" " fetch " "$(cat "${calls}")"
assert_equal "damaged: copy rebuilt" "yes" "$(test -d "${cache}/repo/.git" && echo yes)"

# cache directory not usable
(
	cd "${fx}" || exit 1
	# shellcheck disable=SC2030 # the relative directory is for this subshell only
	XDG_CACHE_HOME=relative/cache
	q
	printf '%s:%s\n' "${SB_ANSWER}" "${SB_COUNT}" >"${fx}/rel.out"
)
assert_equal "relative XDG_CACHE_HOME: failed" "failed:0" "$(cat "${fx}/rel.out")"
assert_equal "relative XDG_CACHE_HOME: nothing written" "no" "$(test -e "${fx}/relative" && echo yes || echo no)"
chmod 500 "${cache}"
q
chmod 700 "${cache}"
assert_equal "cache not writable: failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "cache dir: relative" "1" "$(XDG_CACHE_HOME=rel sbo_cache_dir >/dev/null; echo $?)"
assert_equal "cache dir: HOME" "${HOME}/.cache/slack-update/sbo/SBo-git-current" \
	"$(XDG_CACHE_HOME='' sbo_cache_dir)"

# absent
CY_SBOPKG=${fx}/missing-sbopkg
q
assert_equal "no sbopkg: absent" "absent:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "no sbopkg: no call" "0" "$(wc -l <"${calls}")"
cycle_config
rm -f "${CY_PKG_DB:?}"/*
sbo_pkg_add bash 5.3 1 ""
sbo_pkg_add foo 1.0 1 alien
q
assert_equal "no _SBo package: absent" "absent:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "no _SBo package: no call" "0" "$(wc -l <"${calls}")"
install_all 2.66.0

# unsupported
sbo_conf REPO_BRANCH master
sbo_repos_line "${git_line}
SBo-git master \"master\" _SBo git file://${ponce}@master \"\""
q
assert_equal "unsupported: answer" "unsupported:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "unsupported: marker is the head of ponce" "$("${real_git}" -C "${ponce}" rev-parse HEAD)" "${SB_MATCH_MARKER}"
assert_equal "unsupported: only ls-remote" "git ls-remote file://${ponce} refs/heads/current" "$(net_calls)"
sbo_repos_line "SBo-git master \"master\" _SBo git file://${ponce}@master \"\""
q
assert_equal "unsupported, no line: answer" "unsupported:0" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "unsupported, no line: marker empty" "" "${SB_MATCH_MARKER}"
assert_equal "unsupported, no line: no call" "0" "$(wc -l <"${calls}")"
sbo_conf REPO_BRANCH current
sbo_repos_line "${git_line}"

# rsync path, stable release
printf 'VERSION_ID=15.0\nVERSION_CODENAME=stable\n' >"${CY_ETC}/os-release"
sbo_conf REPO_NAME SBo
sbo_conf REPO_BRANCH 15.0
sbo_repos_line "SBo 15.0 \"SBo\" _SBo rsync ${sbo15}/ \"\""
# shellcheck disable=SC2031 # the subshell above changed it for itself only
cache=${XDG_CACHE_HOME}/slack-update/sbo/SBo-15.0
q
assert_equal "rsync: available" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_contains "rsync: update line" "fastfetch${tab}2.66.0-1${tab}2.66.1-1${tab}update" "$(result)"
assert_contains "rsync: current line" "voro++${tab}0.4.6-1${tab}0.4.6-1${tab}current" "$(result)"
assert_contains "rsync: installed-newer line" \
	"claude-desktop${tab}6.28899.6-1${tab}1.25927.0-1${tab}installed-newer" "$(result)"
assert_contains "rsync: not in repository line" \
	"local-thing${tab}1.0-1${tab}${tab}not-in-repository" "$(result)"
assert_equal "rsync: one list fetch" "1" "$(grep -c 'SLACKBUILDS.TXT.gz' "${calls}")"
assert_equal "rsync: one SlackBuild per package found" "3" "$(grep -c '\.SlackBuild' "${calls}")"
assert_equal "rsync: none for the package not in the repository" "0" "$(grep -c 'local-thing' "${calls}")"
q
assert_equal "rsync reuse: same answer" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "rsync reuse: one marker call" "1" "$(net_calls | wc -l)"
sbo_repo_pkg "${sbo15}" desktop fastfetch 2.66.1 2
sbo_rsync_tree "${sbo15}"
q
assert_contains "rsync new change: followed" "fastfetch${tab}2.66.0-1${tab}2.66.1-2${tab}update" "$(result)"
sbo_repos_line "SBo 15.0 \"SBo\" _SBo rsync ${fx}/missing/ \"\""
q
assert_equal "rsync unreachable: failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"
rm -rf "${cache:?}/tree"
sbo_repos_line "SBo 15.0 \"SBo\" _SBo rsync ${sbo15}/ \"\""
q
assert_equal "rsync damaged: same answer" "available:1" "${SB_ANSWER}:${SB_COUNT}"
assert_equal "rsync damaged: fetched again" "1" "$(grep -c 'SLACKBUILDS.TXT.gz' "${calls}")"

# malformed answers of rsync --list-only
bad_tool rsync '*list-only*' "this is not a listing"
with_path "${bad}"
assert_equal "list-only answer: failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"

# a truncated or unrecognised SLACKBUILDS.TXT.gz is failed, and the old copy stays
good_gz=${fx}/good.gz
cp "${sbo15}/SLACKBUILDS.TXT.gz" "${good_gz}"
sbo_rsync_tree "${sbo15}"
head -c 60 "${good_gz}" >"${sbo15}/SLACKBUILDS.TXT.gz"
q
assert_equal "truncated list: failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"
printf 'no names in here\n' | gzip -n >"${sbo15}/SLACKBUILDS.TXT.gz"
q
assert_equal "unrecognised list: failed" "failed:0" "${SB_ANSWER}:${SB_COUNT}"
sbo_rsync_tree "${sbo15}"
q
assert_equal "repaired list: available" "available:1" "${SB_ANSWER}:${SB_COUNT}"

# kernel-module packages are compared without the kernel suffix of their
# version: one current, one with an update
sbo_repo_pkg "${sbo15}" system virtualbox-kernel 7.1.4 1
sbo_repo_pkg "${sbo15}" system nvidia-kernel 580.95.05 1
sbo_rsync_tree "${sbo15}"
sbo_pkg_add virtualbox-kernel 7.1.4_6.12.1 1 _SBo lib/modules/6.12.1/misc/vboxdrv.ko
sbo_pkg_add nvidia-kernel 580.95_6.12 1 _SBo lib/modules/6.12/kernel/nvidia.ko
q
assert_equal "kernel modules: one more update" "available:2" "${SB_ANSWER}:${SB_COUNT}"
assert_contains "kernel modules: the suffix is not compared" \
	"virtualbox-kernel${tab}7.1.4_6.12.1-1${tab}7.1.4-1${tab}current" "$(result)"
assert_contains "kernel modules: an update behind the suffix" \
	"nvidia-kernel${tab}580.95_6.12-1${tab}580.95.05-1${tab}update" "$(result)"

# an absent answer after one that read sbopkg's setting leaves no repository
# name or branch behind for the caller (watch checks again in one process)
assert_equal "before absent: the repository is set" "SBo 15.0" "${SB_REPO_NAME} ${SB_REPO_BRANCH}"
rm -f "${CY_PKG_DB:?}"/*_SBo
q
assert_equal "absent: answer" "absent" "${SB_ANSWER}"
assert_equal "absent: no repository left from the query before" "|" "${SB_REPO_NAME}|${SB_REPO_BRANCH}"

finish
