#!/bin/bash
#
#
# Tests for the notification rule of "slack-update check".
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


set -u

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tests/lib.sh
. "${tests_dir}/lib.sh"
# shellcheck source=tests/update-fixture.sh
. "${tests_dir}/update-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"

notes() {
	# Print how many notifications were sent so far.
	if [ -f "${FAKE_NOTIFY_LOG}" ]; then
		wc -l <"${FAKE_NOTIFY_LOG}" | tr -d ' '
	else
		printf '0\n'
	fi
}

# The same state twice, and a new login in between, notify once.
update_fixture_new
slackpkg_updates
run_update check
assert_equal "updates: first check notifies" 1 "$(notes)"
assert_equal "updates: text" \
	"--app-name=slack-update|Slackware updates available|There are new ChangeLog entries since the last slackpkg update." \
	"$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "updates: notified" updates-available "$(status_get notified)"
logf="${XDG_STATE_HOME}/slack-update/check.log"
assert_equal "log: sent" sent "$(tail -n 1 "${logf}" | cut -f6)"
run_update check
assert_equal "log: none due is -" "-" "$(tail -n 1 "${logf}" | cut -f6)"
assert_equal "updates twice: still one" 1 "$(notes)"
run_update check
assert_equal "a new login changes nothing" 1 "$(notes)"
assert_equal "stderr stays empty" "" "${ERR}"

# A failure in between does not repeat it.
update_fixture_new
slackpkg_updates
run_update check
slackpkg_unreachable
run_update check
assert_equal "short failure keeps notified" updates-available "$(status_get notified)"
slackpkg_updates
run_update check
assert_equal "updates, failure, updates: one" 1 "$(notes)"

# No new updates in between resets it.
update_fixture_new
slackpkg_updates
run_update check
slackpkg_no_updates
run_update check
assert_equal "no new updates resets notified" none "$(status_get notified)"
slackpkg_updates
run_update check
assert_equal "updates, none, updates: two" 2 "$(notes)"

# A failure notifies after 24 hours, not before. The seeded counter makes
# this check the third failure in a row, so only the time is tested.
update_fixture_new
now=$(clock_now)
status_seed state=check-failed reason=mirror-unreachable failures=2 \
	failing_since=$((now - 82800)) notified=none
slackpkg_unreachable
run_update check
assert_equal "23 hours: no notification" 0 "$(notes)"
assert_equal "23 hours: notified unchanged" none "$(status_get notified)"

update_fixture_new
now=$(clock_now)
status_seed state=check-failed reason=mirror-unreachable failures=2 \
	failing_since=$((now - 86400)) notified=none
slackpkg_unreachable
run_update check
assert_equal "24 hours: one notification" 1 "$(notes)"
assert_contains "24 hours: summary" "Slackware update check failing" \
	"$(cat "${FAKE_NOTIFY_LOG}")"
assert_contains "24 hours: body" \
	"Failing since $(date -d "@$((now - 86400))" '+%Y-%m-%d %H:%M'): the mirror could not be reached." \
	"$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "24 hours: notified" check-failed "$(status_get notified)"
run_update check
assert_equal "another failure: still one" 1 "$(notes)"

# A failure that started long ago but has failed fewer than 3 checks in a
# row (a machine that was off) does not notify yet.
update_fixture_new
now=$(clock_now)
status_seed state=check-failed reason=mirror-unreachable failures=1 \
	failing_since=$((now - 172800)) notified=none
slackpkg_unreachable
run_update check
assert_equal "2 days, second failure: no notification" 0 "$(notes)"
assert_equal "2 days, second failure: failures 2" 2 "$(status_get failures)"
assert_equal "2 days, second failure: notified unchanged" none "$(status_get notified)"
run_update check
assert_equal "2 days, third failure: one notification" 1 "$(notes)"
assert_equal "2 days, third failure: failures 3" 3 "$(status_get failures)"
assert_equal "2 days, third failure: notified" check-failed "$(status_get notified)"

# A failing notify command warns, keeps the exit code and is retried.
update_fixture_new
slackpkg_updates
FAKE_NOTIFY_STATUS=1 run_update check
assert_equal "failing notify keeps exit 1" 1 "${STATUS}"
assert_contains "failing notify warns" "slack-update: warning: " "${ERR}"
assert_equal "failing notify: notified unchanged" none "$(status_get notified)"
assert_equal "failing notify: nothing recorded" 0 "$(notes)"
assert_equal "log: failed" failed "$(tail -n 1 "${XDG_STATE_HOME}/slack-update/check.log" | cut -f6)"
assert_contains "warning text" "slack-update: warning: cannot send the notification" "${ERR}"
run_update check
assert_equal "next check notifies" 1 "$(notes)"
assert_equal "then notified is set" updates-available "$(status_get notified)"

update_fixture_new
slackpkg_updates
SLACK_UPDATE_NOTIFY=/nonexistent run_update check
assert_equal "missing notify keeps exit 1" 1 "${STATUS}"
assert_contains "missing notify warns" "slack-update: warning: " "${ERR}"
assert_equal "missing notify: notified unchanged" none "$(status_get notified)"

# A notify command that writes several lines on stderr and fails.
update_fixture_new
slackpkg_updates
noisy="${FIXTURE}/noisy-notify"
printf '#!/bin/bash\necho first >&2\necho second >&2\nexit 1\n' >"${noisy}"
chmod +x "${noisy}"
SLACK_UPDATE_NOTIFY="${noisy}" run_update check
assert_equal "noisy notify keeps exit 1" 1 "${STATUS}"
assert_contains "noisy notify warning" "slack-update: warning: cannot send the notification" "${ERR}"
assert_equal "noisy notify: every stderr line is ours" 0 \
	"$(printf '%s\n' "${ERR}" | grep -vc '^slack-update: ')"

# A result that cannot be stored is not notified: the status is written to
# its temporary file before the notification is sent.
update_fixture_new
slackpkg_updates
status_seed notified=none
: >"${XDG_STATE_HOME}/slack-update/check.lock"
before=$(cat "${XDG_STATE_HOME}/slack-update/status")
chmod 500 "${XDG_STATE_HOME}/slack-update"
run_update check
chmod 700 "${XDG_STATE_HOME}/slack-update"
assert_equal "unstorable result: exit 2" 2 "${STATUS}"
assert_contains "unstorable result: says it cannot save" \
	"slack-update: cannot save the check result in ${XDG_STATE_HOME}/slack-update" "${ERR}"
assert_equal "unstorable result: no notification" 0 "$(notes)"
assert_equal "unstorable result: old status unchanged" "${before}" \
	"$(cat "${XDG_STATE_HOME}/slack-update/status")"
if ls "${XDG_STATE_HOME}"/slack-update/status.tmp.* >/dev/null 2>&1; then
	fail "unstorable result: no temporary file left" "found one"
else
	pass "unstorable result: no temporary file left"
fi
assert_equal "unstorable result: every stderr line is ours" 0 \
	"$(printf '%s\n' "${ERR}" | grep -vc '^slack-update: ')"

# Updates that a run left uninstalled notify once, and say what happened.
update_fixture_new
supported_system "${SLACK_UPDATE_ROOT}"
slackpkg_no_updates
run_state_seed state=cancelled upgrade_pending=1
run_update check
assert_equal "pending upgrade: notifies" 1 "$(notes)"
assert_equal "pending upgrade: text" \
	"--app-name=slack-update|Slackware updates available|The last update run did not install the new packages." \
	"$(cat "${FAKE_NOTIFY_LOG}")"
run_update check
assert_equal "pending upgrade: notifies once" 1 "$(notes)"

finish
