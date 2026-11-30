#!/bin/bash
#
# Tests for csb in the update check: "check", "status" and the notification.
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
# shellcheck source=tests/csb-fixture.sh
. "${tests_dir}/csb-fixture.sh"
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"
trap 'run_lock_release; fixture_cleanup; sbo_fixture_cleanup' EXIT

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

REFS_A=$'runtime/org.a.Platform/x86_64/23.08\napp/org.b.App/x86_64/stable'
real_path=${PATH}
real_git=$(command -v git)

# env_new - a new fixture of the update check with a separate root, a local
# csb repository (muffin 6.8.4) and no sbopkg and no Flatpak.
env_new() {
	update_fixture_new
	csb_fixture_new
	RUN_STATE_DIR="${SLACK_UPDATE_ROOT}/var/lib/slack-update"
	mkdir -p "${RUN_STATE_DIR}"
	export HOME=${FIXTURE}/home
	export XDG_CACHE_HOME=${FIXTURE}/cache
	mkdir -p "${HOME}"
	export PATH=${real_path}
	export SLACK_UPDATE_SBO_TIMEOUT=10
	export SLACK_UPDATE_CSB_TIMEOUT=10
	export SLACK_UPDATE_SBOPKG=${FIXTURE}/no-such-sbopkg
	export FAKE_NOTIFY_STATUS=0
	export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
	CSB=${FIXTURE}/csb
	export SLACK_UPDATE_CSB_URL=file://${CSB}
	csb_repo_new "${CSB}" master muffin
	csb_repo_pkg "${CSB}" muffin 6.8.4 1
	csb_repo_commit "${CSB}" first
}

notes() {
	cat "${FAKE_NOTIFY_LOG}"
}

# sbo_on - give the check an SBo with an update (fastfetch 2.66.1 available).
sbo_on() {
	local ponce=${FIXTURE}/ponce
	printf '#!/bin/sh\nexit 0\n' >"${FIXTURE}/sbopkg"
	chmod +x "${FIXTURE}/sbopkg"
	export SLACK_UPDATE_SBOPKG=${FIXTURE}/sbopkg
	sbo_repo_pkg "${ponce}" desktop fastfetch 2.66.1 1
	sbo_git_repo "${ponce}" current
	sbo_repos_line "SBo-git current \"SBo git repository\" _SBo git file://${ponce}@current \"\""
	sbo_pkg_add fastfetch 2.60 1 _SBo
}

# flatpak_on STATUS - the Flatpak queries end with STATUS; with 0, two refs
# are pending.
flatpak_on() {
	export FAKE_FLATPAK_DIR="${FIXTURE}/flatpak"
	export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
	export SLACK_UPDATE_FLATPAK_TIMEOUT=2
	mkdir -p "${FAKE_FLATPAK_DIR}"
	printf '%s\n' "$1" >"${FAKE_FLATPAK_DIR}/remote-ls.system.status"
	printf '%s\n' "$1" >"${FAKE_FLATPAK_DIR}/remote-ls.user.status"
	[ "$1" != 0 ] || printf '%s\n' "${REFS_A}" >"${FAKE_FLATPAK_DIR}/remote-ls.system.stdout"
}

# csb_update - muffin 6.8.3 is installed, csb has 6.8.4.
csb_update() {
	csb_pkg_add muffin 6.8.3 1 _csb
}

# csb_down - the csb repository cannot be read.
csb_down() {
	export SLACK_UPDATE_CSB_URL=file://${FIXTURE}/no-such-csb
}

# csb available alone
env_new
slackpkg_no_updates
csb_update
run_update check
assert_equal "csb alone: exit" 1 "${STATUS}"
assert_equal "csb alone: state" updates-available "$(status_get state)"
assert_equal "csb alone: csb" available "$(status_get csb)"
assert_equal "csb alone: csb_packages" 1 "$(status_get csb_packages)"
assert_equal "csb alone: csb_branch" master "$(status_get csb_branch)"
assert_equal "csb alone: csb_unsupported" "" "$(status_get csb_unsupported)"
assert_equal "csb alone: slackpkg_updates" 0 "$(status_get slackpkg_updates)"
assert_equal "csb alone: notification" \
	"--app-name=slack-update|csb updates available|1 csb update is pending." "$(notes)"
assert_contains "csb alone: the log says it" "1 csb update is pending." \
	"$(cat "${XDG_STATE_HOME}/slack-update/check.log")"

# slackpkg and csb
env_new
slackpkg_updates
csb_update
run_update check
assert_equal "slackpkg and csb: notification" \
	"--app-name=slack-update|Slackware and csb updates available|There are new ChangeLog entries since the last slackpkg update, and 1 csb update is pending." \
	"$(notes)"

# SBo and csb, and all four
env_new
slackpkg_no_updates
sbo_on
csb_update
run_update check
assert_equal "sbo and csb: notification" \
	"--app-name=slack-update|SBo and csb updates available|1 SBo update is pending, and 1 csb update is pending." \
	"$(notes)"
env_new
slackpkg_updates
sbo_on
flatpak_on 0
csb_update
run_update check
assert_equal "four sources: notification" \
	"--app-name=slack-update|Slackware, SBo, Flatpak and csb updates available|There are new ChangeLog entries since the last slackpkg update, 1 SBo update is pending, 2 Flatpak updates are pending, and 1 csb update is pending." \
	"$(notes)"

# csb failed alone
env_new
slackpkg_no_updates
csb_update
csb_down
run_update check
assert_equal "csb failed: exit" 2 "${STATUS}"
assert_equal "csb failed: state" check-failed "$(status_get state)"
assert_equal "csb failed: reason" csb-failed "$(status_get reason)"
assert_equal "csb failed: csb" failed "$(status_get csb)"
assert_equal "csb failed: csb_packages" 0 "$(status_get csb_packages)"
assert_equal "csb failed: output" "Check failed: the csb query failed." "${OUT}"
assert_contains "csb failed: the log says it" "The csb query did not get an answer." \
	"$(cat "${XDG_STATE_HOME}/slack-update/check.log")"

# csb timeout alone
env_new
slackpkg_no_updates
csb_update
mkdir -p "${FIXTURE}/slow"
printf '#!/bin/bash\ncase "$*" in *ls-remote*) exec sleep 30 ;; esac\nexec "%s" "$@"\n' \
	"${real_git}" >"${FIXTURE}/slow/git"
chmod +x "${FIXTURE}/slow/git"
export PATH=${FIXTURE}/slow:${real_path}
export SLACK_UPDATE_CSB_TIMEOUT=1
run_update check
assert_equal "csb timeout: reason" csb-timeout "$(status_get reason)"
assert_equal "csb timeout: output" "Check failed: csb did not answer in time." "${OUT}"

# csb failed with SBo available
env_new
slackpkg_no_updates
sbo_on
csb_update
csb_down
run_update check
assert_equal "csb failed, sbo available: exit" 1 "${STATUS}"
assert_equal "csb failed, sbo available: state" updates-available "$(status_get state)"
assert_equal "csb failed, sbo available: reason" "" "$(status_get reason)"
assert_equal "csb failed, sbo available: partial" csb-failed "$(status_get partial)"
assert_equal "csb failed, sbo available: notification" \
	"--app-name=slack-update|SBo updates available|1 SBo update is pending." "$(notes)"
run_update status
assert_contains "csb partial: status says so" "csb: not counted; the csb query failed" "${OUT}"

# Flatpak, SBo and csb all failed, with slackpkg's updates: all three are
# listed, in this order.
env_new
slackpkg_updates
sbo_on
csb_update
csb_down
sbo_repos_line 'SBo-git current "SBo git repository" _SBo git file:///no/such/repository@current ""'
flatpak_on 1
run_update check
assert_equal "three failures: partial" flatpak-failed,sbo-failed,csb-failed "$(status_get partial)"
run_update status
assert_equal "three failures: status exit" 1 "${STATUS}"

# Flatpak failed and csb failed: Flatpak's reason wins, csb is not counted.
env_new
slackpkg_no_updates
csb_update
csb_down
flatpak_on 1
run_update check
assert_equal "flatpak and csb failed: reason" flatpak-failed "$(status_get reason)"
run_update status
assert_contains "flatpak and csb failed: status line" "csb: not counted; the csb query failed" "${OUT}"

# Unsupported: no branch, and an unknown release
env_new
slackpkg_no_updates
csb_update
printf 'VERSION_ID=16.0\nVERSION_CODENAME=stable\n' >"${CY_ETC}/os-release"
run_update check
assert_equal "no branch: exit" 0 "${STATUS}"
assert_equal "no branch: csb" unsupported "$(status_get csb)"
assert_equal "no branch: csb_unsupported" no-branch "$(status_get csb_unsupported)"
assert_equal "no branch: csb_branch" "" "$(status_get csb_branch)"
run_update status
assert_contains "no branch: status" "csb: not checked; csb has no branch for Slackware 16.0" "${OUT}"
env_new
slackpkg_no_updates
csb_update
printf 'VERSION_ID=\nVERSION_CODENAME=\n' >"${CY_ETC}/os-release"
run_update check
assert_equal "release unknown: csb_unsupported" release-unknown "$(status_get csb_unsupported)"
run_update status
assert_contains "release unknown: status" \
	"csb: not checked; the installed Slackware release is not known" "${OUT}"

# Without a _csb package nothing is new: today's output, exit code and status.
env_new
slackpkg_no_updates
csb_pkg_add xapp 3.4.2 1 _SBo
run_update check
assert_equal "no _csb: output" "No new updates." "${OUT}"
assert_equal "no _csb: exit" 0 "${STATUS}"
assert_equal "no _csb: stderr" "" "${ERR}"
assert_equal "no _csb: csb keys" "absent|0||" \
	"$(status_get csb)|$(status_get csb_packages)|$(status_get csb_branch)|$(status_get csb_unsupported)"
assert_equal "no _csb: no notification" 0 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_equal "no _csb: no cache" "" "$(find "${XDG_CACHE_HOME}" -mindepth 1 2>/dev/null)"
run_update status
case "${OUT}" in
*csb*) fail "no _csb: status has no csb line" "got: ${OUT}" ;;
*) pass "no _csb: status has no csb line" ;;
esac
env_new
slackpkg_updates
run_update check
assert_equal "no _csb, slackpkg: output" "Updates available." "${OUT}"
assert_equal "no _csb, slackpkg: exit" 1 "${STATUS}"

# csb up to date: none
env_new
slackpkg_no_updates
csb_pkg_add muffin 6.8.4 1 _csb
run_update check
assert_equal "csb none: exit" 0 "${STATUS}"
assert_equal "csb none: csb" none "$(status_get csb)"
assert_equal "csb none: csb_branch" master "$(status_get csb_branch)"
assert_equal "csb none: output" "No new updates." "${OUT}"

# An old status file without the csb keys, and bad values.
env_new
status_seed state=updates-available
run_update status
assert_equal "old file: exit" 1 "${STATUS}"
case "${OUT}" in
*csb*) fail "old file: no csb line" "got: ${OUT}" ;;
*) pass "old file: no csb line" ;;
esac
status_seed state=no-new-updates
run_update status
assert_equal "old file, clean: exit" 0 "${STATUS}"
for bad in csb=bogus csb_packages=x csb_unsupported=bogus csb_branch=a/b \
	partial=csb-failed,sbo-failed partial=sbo-failed,csb-failed,csb-failed partial=csb-bogus; do
	env_new
	status_seed "${bad}"
	run_update status
	assert_equal "${bad}: unknown" 3 "${STATUS}"
done
env_new
status_seed state=check-failed reason=csb-timeout failures=1 failing_since=100 \
	csb=failed csb_packages=0 csb_branch=master csb_unsupported=
run_update status
assert_equal "reason csb-timeout: exit" 2 "${STATUS}"
assert_contains "reason csb-timeout: text" "csb did not answer in time" "${OUT}"
env_new
status_seed state=updates-available csb=available csb_packages=3 csb_branch=15.0 \
	partial=flatpak-timeout,sbo-failed,csb-failed slackpkg_updates=1 csb_unsupported=
run_update status
assert_equal "good csb keys: exit" 1 "${STATUS}"

# status prints each csb line.
env_new
slackpkg_no_updates
csb_repo_new "${CSB}" master muffin nemo xapp cinnamon-sounds gtk4-layer-shell weird \
	libgnomekbd cjs
csb_repo_pkg "${CSB}" muffin 6.8.4 1
csb_repo_pkg "${CSB}" nemo 6.8.0 1
csb_repo_pkg "${CSB}" xapp 3.4.3 1
csb_repo_pkg "${CSB}" cinnamon-sounds 1.0 1
csb_repo_pkg "${CSB}" gtk4-layer-shell 1.3.0 1
csb_repo_pkg "${CSB}" weird 1.0 1
csb_repo_pkg "${CSB}" libgnomekbd 3.28.1 1
csb_repo_pkg "${CSB}" cjs 140.3 1
csb_repo_commit "${CSB}" second
csb_pkg_add muffin 6.8.3 1 _csb
csb_pkg_add nemo 6.8.1 1 _csb
csb_pkg_add local-thing 1.0 1 _csb
csb_pkg_add weird 1.0@x 1 _csb
csb_pkg_add xapp 3.4.2 1 _SBo
csb_pkg_add gtk4-layer-shell 1.2.0 1 ""
csb_pkg_add libgnomekbd 3.28.1 1 _SBo
csb_pkg_add cjs 140.4 1 _SBo
csb_stock_add muffin 6.8.2 1
csb_stock_add nemo 6.9.0 1
run_update check
assert_equal "status fixture: count" 2 "$(status_get csb_packages)"
run_update status
assert_equal "status fixture: exit" 1 "${STATUS}"
assert_contains "status: pending line" "csb: 2 updates pending (master)" "${OUT}"
assert_contains "status: installed newer" "  Installed newer than csb: nemo" "${OUT}"
assert_contains "status: not in csb" "  Not in csb: local-thing" "${OUT}"
assert_contains "status: not compared" "  Not compared: weird" "${OUT}"
assert_contains "status: new" "  New in csb: cinnamon-sounds" "${OUT}"
assert_equal "status: other source, less the conflicts" \
	"  Installed from another source: libgnomekbd (_SBo), cjs (_SBo)" \
	"$(printf '%s\n' "${OUT}" | grep -F 'another source')"
assert_contains "status: conflict with a newer stock version" \
	"  Conflict: nemo 6.8.1-1 (_csb) and 6.9.0-1 (stock)" "${OUT}"
assert_equal "status: no conflict with an older version" "" \
	"$(printf '%s\n' "${OUT}" | grep -E 'Conflict: (muffin|libgnomekbd|cjs) ')"
assert_contains "status: tag conflict" "  Conflict: xapp 3.4.2-1 (_SBo) and 3.4.3-1 (csb)" "${OUT}"
assert_contains "status: no tag conflict" \
	"  Conflict: gtk4-layer-shell 1.2.0-1 (no tag) and 1.3.0-1 (csb)" "${OUT}"
# The line of one update.
env_new
slackpkg_no_updates
csb_update
run_update check
run_update status
assert_contains "status: one update" "csb: 1 update pending (master)" "${OUT}"
# A check of a machine that is up to date prints no pending line.
env_new
slackpkg_no_updates
csb_pkg_add muffin 6.8.4 1 _csb
run_update check
run_update status
case "${OUT}" in
*csb*) fail "status none: no csb line" "got: ${OUT}" ;;
*) pass "status none: no csb line" ;;
esac

# Nor when the only other version is an older one.
env_new
slackpkg_no_updates
csb_pkg_add muffin 6.8.4 1 _csb
csb_stock_add muffin 6.8.2 1
run_update check
run_update status
case "${OUT}" in
*csb*) fail "status, older stock version: no csb line" "got: ${OUT}" ;;
*) pass "status, older stock version: no csb line" ;;
esac

# The default of the lock wait of watch grows by the csb deadline and 10 s.
assert_contains "watch lock wait default" \
	'SLACK_UPDATE_WATCH_LOCK_WAIT:-$((1030 + CY_CSB_DEADLINE + 10))' "$(cat "${SLACK_UPDATE}")"

finish
