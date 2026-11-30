#!/bin/bash
#
# Tests for Flatpak in the update check: "check", "status" and the
# notifications.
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

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

REFS_A=$'runtime/org.a.Platform/x86_64/23.08\napp/org.b.App/x86_64/stable'

# flatpak_fake SYSTEM_STDOUT SYSTEM_STATUS USER_STDOUT USER_STATUS - point the
# command at the fake Flatpak and program remote-ls for both installations.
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

# flatpak_case NAME - program the fake for one of the named Flatpak answers.
flatpak_case() {
	case "$1" in
	absent) export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak" ;;
	none) flatpak_fake "" 0 "" 0 ;;
	2-refs) flatpak_fake "${REFS_A}" 0 "" 0 ;;
	failed) flatpak_fake "" 1 "" 1 ;;
	timeout)
		flatpak_fake "" 0 "" 0
		printf '5\n' >"${FAKE_FLATPAK_DIR}/remote-ls.system.sleep"
		;;
	system-ok-user-failed) flatpak_fake "${REFS_A}" 0 "" 1 ;;
	esac
}

# slackpkg_case NAME - program the fake slackpkg.
slackpkg_case() {
	case "$1" in
	none) slackpkg_no_updates ;;
	updates) slackpkg_updates ;;
	down) slackpkg_unreachable ;;
	esac
}

# row NAME SLACKPKG FLATPAK STATE REASON PARTIAL FLATPAK_KEY REFS SLACKPKG_KEY EXIT
row() {
	update_fixture_new
	slackpkg_case "$2"
	flatpak_case "$3"
	run_update check
	assert_equal "$1: state" "$4" "$(status_get state)"
	assert_equal "$1: reason" "$5" "$(status_get reason)"
	assert_equal "$1: partial" "$6" "$(status_get partial)"
	assert_equal "$1: flatpak" "$7" "$(status_get flatpak)"
	assert_equal "$1: flatpak_refs" "$8" "$(status_get flatpak_refs)"
	assert_equal "$1: slackpkg_updates" "$9" "$(status_get slackpkg_updates)"
	assert_equal "$1: exit" "${10}" "${STATUS}"
}

row "both clean" none none no-new-updates "" "" none 0 0 0
row "no flatpak" none absent no-new-updates "" "" absent 0 0 0
row "flatpak only" none 2-refs updates-available "" "" available 2 0 1
row "slackpkg only" updates none updates-available "" "" none 0 1 1
row "both" updates 2-refs updates-available "" "" available 2 1 1
row "flatpak failed" none failed check-failed flatpak-failed "" failed 0 0 2
row "flatpak timeout" none timeout check-failed flatpak-timeout "" failed 0 0 2
row "updates, fp failed" updates failed updates-available "" flatpak-failed failed 0 1 1
row "updates, fp timeout" updates timeout updates-available "" flatpak-timeout failed 0 1 1
row "slackpkg failed" down none check-failed mirror-unreachable "" none 0 0 2
row "slackpkg failed, fp" down 2-refs check-failed mirror-unreachable "" available 2 0 2
row "both failed" down failed check-failed mirror-unreachable "" failed 0 0 2
row "one scope failed" none system-ok-user-failed check-failed flatpak-failed "" failed 0 0 2

# The line of the check log counts the updates in good English.
update_fixture_new
slackpkg_no_updates
flatpak_fake "app/org.b.App/x86_64/stable" 0 "" 0
run_update check
assert_contains "one ref: the log says 1 update" "1 Flatpak update is pending." \
	"$(cat "${XDG_STATE_HOME}/slack-update/check.log")"
update_fixture_new
slackpkg_no_updates
flatpak_case 2-refs
run_update check
assert_contains "two refs: the log says 2 updates" "2 Flatpak updates are pending." \
	"$(cat "${XDG_STATE_HOME}/slack-update/check.log")"

# The output of check names the Flatpak reason.
update_fixture_new
slackpkg_no_updates
flatpak_case failed
run_update check
assert_equal "failed check says why" "Check failed: the Flatpak query failed." "${OUT}"
flatpak_case timeout
run_update check
assert_equal "timeout check says why" "Check failed: Flatpak did not answer in time." "${OUT}"

# Without Flatpak the output is today's.
update_fixture_new
slackpkg_no_updates
flatpak_case absent
run_update check
assert_equal "absent: output" "No new updates." "${OUT}"
assert_equal "absent: stderr" "" "${ERR}"

# A failing mirror does not reset the failure counters, whatever Flatpak says.
update_fixture_new
slackpkg_unreachable
flatpak_case 2-refs
run_update check
run_update check
run_update check
assert_equal "mirror down, flatpak up: failures" 3 "$(status_get failures)"
if [ -n "$(status_get failing_since)" ]; then
	pass "mirror down, flatpak up: failing_since set"
else
	fail "mirror down, flatpak up: failing_since set" "it is empty"
fi

# A Flatpak query that failed while slackpkg has updates is a success.
update_fixture_new
slackpkg_updates
flatpak_case failed
run_update check
assert_equal "partial: failures" 0 "$(status_get failures)"

# Notifications by source.
notes() {
	cat "${FAKE_NOTIFY_LOG}"
}
update_fixture_new
slackpkg_updates
flatpak_case none
run_update check
assert_equal "only slackpkg: notification" \
	"--app-name=slack-update|Slackware updates available|There are new ChangeLog entries since the last slackpkg update." \
	"$(notes)"
update_fixture_new
slackpkg_no_updates
flatpak_case 2-refs
run_update check
assert_equal "only flatpak: notification" \
	"--app-name=slack-update|Flatpak updates available|2 Flatpak updates are pending." "$(notes)"
update_fixture_new
slackpkg_updates
flatpak_case 2-refs
run_update check
assert_equal "both: notification" \
	"--app-name=slack-update|Slackware and Flatpak updates available|There are new ChangeLog entries since the last slackpkg update, and 2 Flatpak updates are pending." \
	"$(notes)"
# A Flatpak update that appears while notified=updates-available sends nothing more.
update_fixture_new
slackpkg_updates
flatpak_case none
run_update check
flatpak_case 2-refs
run_update check
assert_equal "flatpak joins later: still one" 1 "$(wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' ')"
# One pending Flatpak update reads in the singular.
update_fixture_new
slackpkg_no_updates
flatpak_fake "app/org.b.App/x86_64/stable" 0 "" 0
run_update check
assert_equal "one ref: body" \
	"--app-name=slack-update|Flatpak updates available|1 Flatpak update is pending." "$(notes)"

# status.
update_fixture_new
slackpkg_no_updates
flatpak_case 2-refs
run_update check
run_update status
assert_contains "status: flatpak line" "Flatpak: 2 updates pending" "${OUT}"
case "${OUT}" in
*ChangeLog*) fail "status: flatpak only has no ChangeLog line" "got: ${OUT}" ;;
*) pass "status: flatpak only has no ChangeLog line" ;;
esac
assert_equal "status: exit" 1 "${STATUS}"

update_fixture_new
slackpkg_updates
flatpak_case 2-refs
run_update check
run_update status
assert_contains "status both: ChangeLog line" \
	"There are new ChangeLog entries since the last \`slackpkg update\`." "${OUT}"
assert_contains "status both: flatpak line" "Flatpak: 2 updates pending" "${OUT}"

update_fixture_new
slackpkg_no_updates
flatpak_case failed
run_update check
run_update status
assert_contains "status failed: says so" "Flatpak query failed" "${OUT}"
assert_equal "status failed: exit" 2 "${STATUS}"

update_fixture_new
slackpkg_updates
flatpak_case failed
run_update check
run_update status
assert_contains "status partial: says so" "Flatpak query failed" "${OUT}"
assert_contains "status partial: ChangeLog line" "ChangeLog entries" "${OUT}"

update_fixture_new
slackpkg_unreachable
flatpak_case 2-refs
run_update check
run_update status
assert_contains "status mirror down: flatpak shown" "Flatpak: 2 updates pending" "${OUT}"

update_fixture_new
slackpkg_no_updates
flatpak_case none
run_update check
run_update status
case "${OUT}" in
*Flatpak*) fail "status none: no flatpak line" "got: ${OUT}" ;;
*) pass "status none: no flatpak line" ;;
esac

# An old file without the new keys is valid and prints no Flatpak line.
update_fixture_new
status_seed state=updates-available
run_update status
assert_equal "old file: exit" 1 "${STATUS}"
assert_contains "old file: ChangeLog line" "ChangeLog entries" "${OUT}"
case "${OUT}" in
*Flatpak*) fail "old file: no flatpak line" "got: ${OUT}" ;;
*) pass "old file: no flatpak line" ;;
esac
status_seed state=no-new-updates
run_update status
assert_equal "old file, clean: exit" 0 "${STATUS}"

# Damaged values.
for bad in flatpak=bogus flatpak_refs=x partial=bogus slackpkg_updates=2; do
	update_fixture_new
	status_seed "${bad}"
	run_update status
	assert_equal "${bad}: unknown" 3 "${STATUS}"
done
update_fixture_new
status_seed state=updates-available flatpak=available flatpak_refs=3 \
	partial=flatpak-timeout slackpkg_updates=1
run_update status
assert_equal "good new keys: exit" 1 "${STATUS}"

# The check does not hold the run lock while Flatpak answers.
update_fixture_new
slackpkg_no_updates
flatpak_case 2-refs
printf '3\n' >"${FAKE_FLATPAK_DIR}/remote-ls.system.sleep"
export SLACK_UPDATE_FLATPAK_TIMEOUT=10
mkdir -p "${RUN_STATE_DIR}"
: >"${RUN_STATE_DIR}/run.lock"
"${SLACK_UPDATE}" check >/dev/null 2>&1 &
bg=$!
sleep 1
/usr/bin/flock -n -x "${RUN_STATE_DIR}/run.lock" -c true
assert_equal "run lock free during the flatpak query" 0 "$?"
wait "${bg}"

finish
