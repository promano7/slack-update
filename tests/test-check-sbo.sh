#!/bin/bash
#
# Tests for SBo in the update check: "check", "status" and the notifications,
# among them the one for a repository that sbopkg is not set to.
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
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"
trap 'run_lock_release; fixture_cleanup; sbo_fixture_cleanup' EXIT

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

REFS_A=$'runtime/org.a.Platform/x86_64/23.08\napp/org.b.App/x86_64/stable'
real_path=${PATH}
real_git=$(command -v git)

# env_new - a new fixture of the update check, with a separate root that has
# sbopkg set to SBo-git current, a local repository of Ponce, and a fake
# sbopkg (it only has to be executable).
env_new() {
	update_fixture_new
	sbo_fixture_new
	RUN_STATE_DIR="${SLACK_UPDATE_ROOT}/var/lib/slack-update"
	mkdir -p "${RUN_STATE_DIR}"
	export HOME=${FIXTURE}/home
	export XDG_CACHE_HOME=${FIXTURE}/cache
	mkdir -p "${HOME}"
	export PATH=${real_path}
	export SLACK_UPDATE_SBO_TIMEOUT=10
	export SLACK_UPDATE_SBOPKG=${FIXTURE}/sbopkg
	printf '#!/bin/sh\nexit 0\n' >"${SLACK_UPDATE_SBOPKG}"
	chmod +x "${SLACK_UPDATE_SBOPKG}"
	export FAKE_NOTIFY_STATUS=0
	export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
	PONCE=${FIXTURE}/ponce
	sbo_repo_pkg "${PONCE}" desktop fastfetch 2.66.1 1
	sbo_repo_pkg "${PONCE}" misc claude-desktop 1.25927.0 1
	sbo_git_repo "${PONCE}" current
	GOOD_LINE="SBo-git current \"SBo git repository\" _SBo git file://${PONCE}@current \"\""
	BAD_LINE='SBo-git current "SBo git repository" _SBo git file:///no/such/repository@current ""'
	sbo_repos_line "${GOOD_LINE}"
}

# flatpak_fake SYSTEM_STDOUT SYSTEM_STATUS USER_STDOUT USER_STATUS
flatpak_fake() {
	export FAKE_FLATPAK_DIR="${FIXTURE}/flatpak"
	export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
	export SLACK_UPDATE_FLATPAK_TIMEOUT=2
	rm -rf "${FAKE_FLATPAK_DIR}"
	mkdir -p "${FAKE_FLATPAK_DIR}"
	printf '%s\n' "$2" >"${FAKE_FLATPAK_DIR}/remote-ls.system.status"
	printf '%s\n' "$4" >"${FAKE_FLATPAK_DIR}/remote-ls.user.status"
	[ -z "$1" ] || printf '%s\n' "$1" >"${FAKE_FLATPAK_DIR}/remote-ls.system.stdout"
	[ -z "$3" ] || printf '%s\n' "$3" >"${FAKE_FLATPAK_DIR}/remote-ls.user.stdout"
	return 0
}

flatpak_case() {
	case "$1" in
	absent) export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak" ;;
	none) flatpak_fake "" 0 "" 0 ;;
	2-refs) flatpak_fake "${REFS_A}" 0 "" 0 ;;
	failed) flatpak_fake "" 1 "" 1 ;;
	esac
}

slackpkg_case() {
	case "$1" in
	none) slackpkg_no_updates ;;
	updates) slackpkg_updates ;;
	down) slackpkg_unreachable ;;
	esac
}

# slow_git - put a git first in PATH that does not answer ls-remote.
slow_git() {
	mkdir -p "${FIXTURE}/slow"
	printf '#!/bin/bash\ncase "$*" in *ls-remote*) exec sleep 30 ;; esac\nexec "%s" "$@"\n' \
		"${real_git}" >"${FIXTURE}/slow/git"
	chmod +x "${FIXTURE}/slow/git"
	export PATH=${FIXTURE}/slow:${real_path}
}

# sbo_case NAME - set up one of the named SBo answers.
sbo_case() {
	case "$1" in
	absent)
		export SLACK_UPDATE_SBOPKG="${FIXTURE}/no-such-sbopkg"
		sbo_pkg_add fastfetch 2.66.1 1 _SBo
		;;
	none) sbo_pkg_add fastfetch 2.66.1 1 _SBo ;;
	update) sbo_pkg_add fastfetch 2.60 1 _SBo ;;
	failed)
		sbo_pkg_add fastfetch 2.66.1 1 _SBo
		sbo_repos_line "${BAD_LINE}"
		;;
	timeout)
		sbo_pkg_add fastfetch 2.66.1 1 _SBo
		slow_git
		export SLACK_UPDATE_SBO_TIMEOUT=1
		;;
	unsupported)
		sbo_pkg_add fastfetch 2.66.1 1 _SBo
		sbo_conf REPO_NAME SBo
		sbo_conf REPO_BRANCH master
		;;
	esac
}

# row NAME SLACKPKG FLATPAK SBO STATE REASON PARTIAL SBO_KEY PACKAGES EXIT
row() {
	env_new
	slackpkg_case "$2"
	flatpak_case "$3"
	sbo_case "$4"
	run_update check
	assert_equal "$1: state" "$5" "$(status_get state)"
	assert_equal "$1: reason" "$6" "$(status_get reason)"
	assert_equal "$1: partial" "$7" "$(status_get partial)"
	assert_equal "$1: sbo" "$8" "$(status_get sbo)"
	assert_equal "$1: sbo_packages" "$9" "$(status_get sbo_packages)"
	assert_equal "$1: exit" "${10}" "${STATUS}"
}

row "all clean" none none none no-new-updates "" "" none 0 0
row "no sbopkg" none none absent no-new-updates "" "" absent 0 0
row "sbo only" none absent update updates-available "" "" available 1 1
row "sbo failed" none none failed check-failed sbo-failed "" failed 0 2
row "sbo timeout" none none timeout check-failed sbo-timeout "" failed 0 2
row "slackpkg, sbo failed" updates none failed updates-available "" sbo-failed failed 0 1
row "both partial" updates failed failed updates-available "" flatpak-failed,sbo-failed failed 0 1
row "flatpak, sbo failed" none 2-refs failed updates-available "" sbo-failed failed 0 1
row "slackpkg failed" down none update check-failed mirror-unreachable "" available 1 2
row "unsupported" none none unsupported no-new-updates "" "" unsupported 0 0
row "flatpak failed, sbo update" none failed update updates-available "" flatpak-failed available 1 1

# The keys of the SBo answer.
env_new
slackpkg_no_updates
sbo_case update
run_update check
assert_equal "update: sbo_packages" 1 "$(status_get sbo_packages)"
assert_equal "update: sbo_repo" "SBo-git current" "$(status_get sbo_repo)"
assert_equal "update: sbo_unsupported" "" "$(status_get sbo_unsupported)"
assert_equal "update: sbo_notified" "" "$(status_get sbo_notified)"
assert_contains "update: the log says 1 update" "1 SBo update is pending." \
	"$(cat "${XDG_STATE_HOME}/slack-update/check.log")"
env_new
slackpkg_no_updates
sbo_case unsupported
run_update check
assert_equal "unsupported: sbo_packages" 0 "$(status_get sbo_packages)"
assert_equal "unsupported: sbo_unsupported" other-repository "$(status_get sbo_unsupported)"

# The output of check names the SBo reason.
env_new
slackpkg_no_updates
sbo_case failed
run_update check
assert_equal "failed check says why" "Check failed: the SBo query failed." "${OUT}"
env_new
slackpkg_no_updates
sbo_case timeout
run_update check
assert_equal "timeout check says why" "Check failed: SBo did not answer in time." "${OUT}"

# Without sbopkg the output is today's.
env_new
slackpkg_no_updates
sbo_case absent
run_update check
assert_equal "absent: output" "No new updates." "${OUT}"
assert_equal "absent: stderr" "" "${ERR}"

# A cache that cannot be written fails the answer; check still saves its status.
env_new
slackpkg_no_updates
sbo_case none
: >"${FIXTURE}/cache"
run_update check
assert_equal "no cache: exit" 2 "${STATUS}"
assert_equal "no cache: state" check-failed "$(status_get state)"
assert_equal "no cache: reason" sbo-failed "$(status_get reason)"
assert_equal "no cache: sbo" failed "$(status_get sbo)"
assert_equal "no cache: the file is untouched" 0 "$(wc -c <"${FIXTURE}/cache" | tr -d ' ')"
assert_equal "no cache: the home is empty" "" "$(find "${HOME}" -mindepth 1 2>/dev/null)"

# The summary names every source that has updates.
notes() {
	cat "${FAKE_NOTIFY_LOG}"
}
env_new
slackpkg_no_updates
sbo_case update
run_update check
assert_equal "only sbo: notification" \
	"--app-name=slack-update|SBo updates available|1 SBo update is pending." "$(notes)"
env_new
slackpkg_updates
sbo_case update
run_update check
assert_equal "slackpkg and sbo: notification" \
	"--app-name=slack-update|Slackware and SBo updates available|There are new ChangeLog entries since the last slackpkg update, and 1 SBo update is pending." \
	"$(notes)"
env_new
slackpkg_updates
flatpak_case 2-refs
sbo_case update
run_update check
assert_equal "all three: notification" \
	"--app-name=slack-update|Slackware, SBo and Flatpak updates available|There are new ChangeLog entries since the last slackpkg update, 1 SBo update is pending, and 2 Flatpak updates are pending." \
	"$(notes)"
env_new
slackpkg_no_updates
flatpak_case 2-refs
sbo_case update
run_update check
assert_equal "sbo and flatpak: notification" \
	"--app-name=slack-update|SBo and Flatpak updates available|1 SBo update is pending, and 2 Flatpak updates are pending." \
	"$(notes)"

# status.
env_new
slackpkg_no_updates
sbo_case update
sbo_pkg_add claude-desktop 2.0.0 1 _SBo
sbo_pkg_add local-thing 1.0 1 _SBo
run_update check
run_update status
assert_equal "status: exit" 1 "${STATUS}"
assert_contains "status: sbo line" "SBo: 1 update pending (SBo-git current)" "${OUT}"
assert_contains "status: installed newer" "Installed newer than the repository: claude-desktop" "${OUT}"
assert_contains "status: not in the repository" "Not in the repository: local-thing" "${OUT}"
case "${OUT}" in
*ChangeLog*) fail "status: sbo only has no ChangeLog line" "got: ${OUT}" ;;
*) pass "status: sbo only has no ChangeLog line" ;;
esac

env_new
slackpkg_no_updates
sbo_case unsupported
run_update check
run_update status
assert_equal "status unsupported: exit" 0 "${STATUS}"
assert_contains "status unsupported: says why" "sbopkg uses SBo master, not SBo-git current" "${OUT}"

env_new
slackpkg_no_updates
sbo_case failed
run_update check
run_update status
assert_contains "status failed: says so" "SBo query failed" "${OUT}"
assert_equal "status failed: exit" 2 "${STATUS}"

env_new
slackpkg_updates
sbo_case failed
run_update check
run_update status
assert_contains "status partial: says so" "SBo query failed" "${OUT}"
assert_contains "status partial: ChangeLog line" "ChangeLog entries" "${OUT}"

env_new
slackpkg_no_updates
sbo_case none
run_update check
run_update status
case "${OUT}" in
*SBo*) fail "status none: no sbo line" "got: ${OUT}" ;;
*) pass "status none: no sbo line" ;;
esac

env_new
slackpkg_no_updates
sbo_case absent
run_update check
run_update status
case "${OUT}" in
*SBo*) fail "status absent: no sbo line" "got: ${OUT}" ;;
*) pass "status absent: no sbo line" ;;
esac

# The notification for an unsupported repository, with a matching line.
env_new
slackpkg_no_updates
sbo_case unsupported
head1=$(git -C "${PONCE}" rev-parse current)
run_update check
assert_equal "unsupported: one notification" 1 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_contains "unsupported: summary" "|SBo updates not checked|" "$(notes)"
assert_contains "unsupported: names the repository" "sbopkg uses SBo master" "$(notes)"
assert_contains "unsupported: names the release" "Slackware -current" "$(notes)"
assert_equal "unsupported: sbo_notified" "other-repository ${head1} $(clock_now)" "$(status_get sbo_notified)"
assert_equal "unsupported: notified unchanged" none "$(status_get notified)"
run_update check
assert_equal "same marker: still one" 1 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
sbo_repo_pkg "${PONCE}" desktop fastfetch 2.67 1
sbo_git_repo "${PONCE}" current
head2=$(git -C "${PONCE}" rev-parse current)
clock_set $(($(clock_now) + 60))
run_update check
assert_equal "new commit: two" 2 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_equal "new commit: sbo_notified" "other-repository ${head2} $(clock_now)" "$(status_get sbo_notified)"
# A marker that cannot be read sends nothing and changes nothing.
kept_marker=$(status_get sbo_notified)
sbo_repos_line "${BAD_LINE}"
run_update check
assert_equal "marker unreadable: still two" 2 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_equal "marker unreadable: sbo_notified kept" "${kept_marker}" "$(status_get sbo_notified)"
assert_equal "marker unreadable: still unsupported" unsupported "$(status_get sbo)"
# A supported setting clears it.
sbo_repos_line "${GOOD_LINE}"
sbo_conf REPO_NAME SBo-git
sbo_conf REPO_BRANCH current
run_update check
assert_equal "supported: sbo" available "$(status_get sbo)"
assert_equal "supported: sbo_notified cleared" "" "$(status_get sbo_notified)"

# A notification that cannot be sent keeps the old sbo_notified.
env_new
slackpkg_no_updates
sbo_case unsupported
export FAKE_NOTIFY_STATUS=1
run_update check
assert_equal "send failed: nothing logged" 0 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_equal "send failed: sbo_notified empty" "" "$(status_get sbo_notified)"
export FAKE_NOTIFY_STATUS=0
run_update check
assert_equal "after a failure: sent" 1 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
head1=$(git -C "${PONCE}" rev-parse current)
assert_equal "after a failure: sbo_notified" "other-repository ${head1} $(clock_now)" "$(status_get sbo_notified)"

# The body names the reason, and gives the sbopkg.conf advice only when it fits.
env_new
slackpkg_no_updates
sbo_pkg_add fastfetch 2.66.1 1 _SBo
sbo_repos_line 'SBo master "SBo master" _SBo rsync rsync://example.invalid/slackbuilds/ ""'
run_update check
assert_equal "no line: status says why" no-line "$(status_get sbo_unsupported)"
assert_equal "no line: body" \
	"--app-name=slack-update|SBo updates not checked|SBo is not checked for Slackware -current: no line for SBo-git current in /etc/sbopkg/repos.d/." \
	"$(notes)"
env_new
slackpkg_no_updates
sbo_pkg_add fastfetch 2.66.1 1 _SBo
sbo_repos_line "SBo-git current \"SBo git repository\" _csb git file://${PONCE}@current \"\""
run_update check
assert_equal "other tag: status says why" other-tag "$(status_get sbo_unsupported)"
assert_equal "other tag: body" \
	"--app-name=slack-update|SBo updates not checked|SBo has new changes for Slackware -current, but the line of SBo-git current in /etc/sbopkg/repos.d/ does not use the tag _SBo." \
	"$(notes)"
env_new
slackpkg_no_updates
sbo_case unsupported
run_update check
assert_equal "other repository: body" \
	"--app-name=slack-update|SBo updates not checked|SBo has new changes for Slackware -current, but sbopkg uses SBo master. Set REPO_NAME and REPO_BRANCH in /etc/sbopkg/sbopkg.conf." \
	"$(notes)"

# The unsupported notification does not touch notified, and an
# updates-available notification still goes out in the same check.
env_new
slackpkg_updates
sbo_case unsupported
run_update check
assert_equal "both notifications: two" 2 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_contains "both: slackware" "|Slackware updates available|" "$(notes)"
assert_contains "both: sbo" "|SBo updates not checked|" "$(notes)"
assert_equal "both: notified" updates-available "$(status_get notified)"

# Without a matching line: at once, not after 6 days, again after 7.
env_new
slackpkg_no_updates
sbo_case unsupported
sbo_repos_line 'SBo master "SBo master" _SBo rsync rsync://example.invalid/slackbuilds/ ""'
run_update check
assert_equal "no line: sent" 1 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_equal "no line: sbo_notified" "other-repository - $(clock_now)" "$(status_get sbo_notified)"
first=$(clock_now)
clock_set $((first + 6 * 86400))
run_update check
assert_equal "no line, 6 days: still one" 1 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_equal "no line, 6 days: sbo_notified kept" "other-repository - ${first}" "$(status_get sbo_notified)"
clock_set $((first + 7 * 86400))
run_update check
assert_equal "no line, 7 days: two" 2 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
assert_equal "no line, 7 days: sbo_notified" "other-repository - $(clock_now)" "$(status_get sbo_notified)"

# An old file without the SBo keys is valid; bad values are not.
env_new
status_seed state=updates-available
run_update status
assert_equal "old file: exit" 1 "${STATUS}"
status_seed state=no-new-updates
run_update status
assert_equal "old file, clean: exit" 0 "${STATUS}"
for bad in sbo=bogus sbo_packages=x partial=sbo-failed,bogus partial=sbo-failed,flatpak-failed \
	sbo_unsupported=bogus sbo_notified=bogus; do
	env_new
	status_seed "${bad}"
	run_update status
	assert_equal "${bad}: unknown" 3 "${STATUS}"
done
env_new
status_seed state=updates-available sbo=available sbo_packages=3 \
	partial=flatpak-timeout,sbo-failed slackpkg_updates=1 sbo_repo="SBo-git current" \
	sbo_unsupported=other-repository sbo_notified="other-repository 123 2026/11/24 10:00 1795000000"
run_update status
assert_equal "good new keys: exit" 1 "${STATUS}"

# Two checks in one process (watch): when SBo is absent at the second, the
# repository of the first is not kept.
env_new
slackpkg_no_updates
sbo_case none
printf '76\n' >"${FAKE_BUS_ANSWERS}"
export FAKE_SLEEP_RUN="[ ! -f '${XDG_STATE_HOME}/slack-update/status' ] || rm -f '${CY_PKG_DB}'/*_SBo"
run_update watch
unset FAKE_SLEEP_RUN
assert_equal "watch, SBo gone at the second check: two checks" 2 \
	"$(grep -c '^check-updates' "${FAKE_SLACKPKG_DIR}/calls.log")"
assert_equal "watch, SBo gone at the second check: sbo and sbo_repo" "absent|" \
	"$(status_get sbo)|$(status_get sbo_repo)"

# The default of the lock wait of watch.
assert_contains "watch lock wait default" 'SLACK_UPDATE_WATCH_LOCK_WAIT:-$((1030 + CY_CSB_DEADLINE + 10))' "$(cat "${SLACK_UPDATE}")"

finish
