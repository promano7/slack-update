#!/bin/bash
#
# Tests of the network guard of the tests (tests/net-guard and lib.sh): git
# and rsync refuse and record a remote, run as before for a local one, and a
# refused call fails the test file; the fixtures of the update check point
# csb and the cache at the fixture.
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
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"

update_fixture_new

# --- the wrappers are the ones on PATH ---
assert_equal "git is the guard" "${tests_dir}/net-guard/git" "$(command -v git)"
assert_equal "rsync is the guard" "${tests_dir}/net-guard/rsync" "$(command -v rsync)"
assert_equal "git keeps to local repositories" file "${GIT_ALLOW_PROTOCOL}"

# --- a remote is refused and recorded ---
rc=0
git ls-remote https://github.com/CinnamonSlackBuilds/csb refs/heads/master \
	>/dev/null 2>"${FIXTURE}/err" || rc=$?
assert_equal "https: refused" 128 "${rc}"
assert_contains "https: the reason" "may not reach the network" "$(cat "${FIXTURE}/err")"
assert_contains "https: recorded" "git ls-remote https://github.com/CinnamonSlackBuilds/csb" \
	"$(cat "${NET_GUARD_LOG}")"
rc=0
rsync --list-only rsync://slackbuilds.org/slackbuilds/15.0/ChangeLog.txt >/dev/null 2>&1 || rc=$?
assert_equal "rsync URL: refused" 5 "${rc}"
rc=0
rsync -q example.invalid:/x "${FIXTURE}/" >/dev/null 2>&1 || rc=$?
assert_equal "rsync HOST:PATH: refused" 5 "${rc}"
assert_equal "both recorded" 3 "$(wc -l <"${NET_GUARD_LOG}")"

# --- a refused call fails the test file ---
rc=0
out=$(bash -c '. "$1/lib.sh"; git fetch -q https://example.invalid/x 2>/dev/null; finish' _ \
	"${tests_dir}") || rc=$?
assert_equal "a refused call: the file fails" 1 "${rc}"
assert_contains "a refused call: the failed check" "not ok - no test reaches the network" "${out}"
rm -f "${NET_GUARD_LOG}"

# --- a local repository and a local copy run as before ---
repo=${FIXTURE}/repo
git init -q -b master "${repo}"
git -C "${repo}" -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m first
assert_equal "file://: runs" 1 "$(git ls-remote "file://${repo}" refs/heads/master | wc -l)"
mkdir -p "${FIXTURE}/src" "${FIXTURE}/dst"
printf 'x\n' >"${FIXTURE}/src/f"
rsync -q "${FIXTURE}/src/f" "${FIXTURE}/dst/"
assert_equal "local rsync: runs" x "$(cat "${FIXTURE}/dst/f")"
assert_equal "nothing recorded" no "$([ -s "${NET_GUARD_LOG}" ] && echo yes || echo no)"

# --- the fixture keeps csb and the cache local ---
assert_equal "fixture: csb is local" "file:///nonexistent-csb" "${SLACK_UPDATE_CSB_URL:-}"
assert_equal "fixture: the cache is the fixture's" "${FIXTURE}/cache" "${XDG_CACHE_HOME:-}"

finish
