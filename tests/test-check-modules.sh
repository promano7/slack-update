#!/bin/bash
#
#
# Tests of the notification about the SBo kernel-module packages to rebuild
# once the new kernel runs, sent by check (the record of run-state, the
# once-per-kernel file modules-notified, the locks).
#
# Copyright (C) 2026 promano7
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

SUMMARY="SBo kernel modules to rebuild"
LINE="--app-name=slack-update|${SUMMARY}|The kernel 7.3.6 is running. These SBo packages have modules for another kernel: foo. As root: sbopkg -i foo"
STATE_FILE() { printf '%s\n' "${XDG_STATE_HOME}/slack-update/modules-notified"; }
notified() { grep -c . "${FAKE_NOTIFY_LOG}" 2>/dev/null || true; }

# Before the restart: the running kernel is not in the record.
modules_env_new
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
run_update check
assert_equal "before the restart: check exits 0" 0 "${STATUS}"
assert_equal "before the restart: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "before the restart: no record" "no" "$([ -e "$(STATE_FILE)" ] && echo yes || echo no)"

# After the restart: one notification, once.
export FAKE_UNAME_R=7.3.6
run_update check
assert_equal "after the restart: exit 0" 0 "${STATUS}"
assert_equal "after the restart: the notification" "${LINE}" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "after the restart: the record" "7.3.6" "$(cat "$(STATE_FILE)")"
assert_equal "after the restart: no standard error" "" "${ERR}"
run_update check
assert_equal "second check: no second notification" 1 "$(notified)"

# A notification that cannot be sent is tried again.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
FAKE_NOTIFY_STATUS=1 run_update check
assert_equal "failed send: nothing logged" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "failed send: no record" "no" "$([ -e "$(STATE_FILE)" ] && echo yes || echo no)"
assert_equal "failed send: no temporary file" "" \
	"$(ls "${XDG_STATE_HOME}/slack-update" | grep 'modules-notified' || true)"
run_update check
assert_equal "retry: sent on the second check" "${LINE}" "$(cat "${FAKE_NOTIFY_LOG}")"

# A run holds the run lock: none.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
run_lock_hold
run_update check
assert_equal "run lock held: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
run_lock_release
run_update check
assert_equal "run lock free again: sent" 1 "$(notified)"

# upgrade.lock held by a live process: none; a stale file: sent.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
mkdir -p "${XDG_STATE_HOME}/slack-update"
: >"${XDG_STATE_HOME}/slack-update/upgrade.lock"
(
	exec 7>>"${XDG_STATE_HOME}/slack-update/upgrade.lock"
	/usr/bin/flock -x 7
	exec sleep 30
) &
holder=$!
sleep 0.3
run_update check
assert_equal "live user run: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
kill "${holder}" 2>/dev/null
wait "${holder}" 2>/dev/null
run_update check
assert_equal "stale upgrade.lock: sent" 1 "$(notified)"

# foo rebuilt for 7.3.6: none. A record for 7.3.7: a new notification.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
sbo_pkg_add foo 1.0 1 _SBo lib/modules/7.3.5/kernel/foo.ko lib/modules/7.3.6/kernel/foo.ko
run_update check
assert_equal "rebuilt: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
sbo_pkg_add foo 1.0 1 _SBo lib/modules/7.3.5/kernel/foo.ko
run_update check
assert_equal "not rebuilt: sent" 1 "$(notified)"
run_state_seed state=completed modules_kernels="7.3.6 7.3.7" modules_packages=foo
export FAKE_UNAME_R=7.3.7
run_update check
assert_equal "new kernel: a second notification" 2 "$(notified)"
assert_contains "new kernel: it names 7.3.7" "The kernel 7.3.7 is running." "$(tail -n 1 "${FAKE_NOTIFY_LOG}")"
assert_equal "new kernel: the record" "7.3.7" "$(cat "$(STATE_FILE)")"

# A package without a command: one sentence NAME: REASON.
modules_env_new
export FAKE_UNAME_R=7.3.6
sbo_pkg_add baz 2.0 1 _SBo lib/modules/7.3.5/kernel/baz.ko
run_state_seed state=completed modules_kernels=7.3.6 "modules_packages=baz foo"
run_update check
assert_equal "no command: the body" \
	"--app-name=slack-update|${SUMMARY}|The kernel 7.3.6 is running. These SBo packages have modules for another kernel: baz, foo. As root: sbopkg -i foo
baz: not in the repository SBo-git current." \
	"$(cat "${FAKE_NOTIFY_LOG}")"

# No run-state, or one without the keys: nothing, and nothing on stderr.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_update check
assert_equal "no run-state: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "no run-state: no standard error" "" "${ERR}"
run_state_seed state=completed
run_update check
assert_equal "no keys: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "no keys: no standard error" "" "${ERR}"
chmod 000 "${RUN_STATE_DIR}/run-state"
run_update check
assert_equal "unreadable run-state: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "unreadable run-state: no standard error" "" "${ERR}"
chmod 644 "${RUN_STATE_DIR}/run-state"

# modules-notified is a directory: nothing, twice.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
mkdir -p "$(STATE_FILE)"
run_update check
run_update check
assert_equal "record is a directory: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"

# No module package anywhere: no record file.
modules_env_new
export FAKE_UNAME_R=7.3.6
rm -f "${CY_PKG_DB}"/foo-*
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
run_update check
assert_equal "no module package: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "no module package: no record" "no" "$([ -e "$(STATE_FILE)" ] && echo yes || echo no)"

# Without sbopkg: nothing new.
modules_env_new
export FAKE_UNAME_R=7.3.6
run_state_seed state=completed modules_kernels=7.3.6 modules_packages=foo
export SLACK_UPDATE_SBOPKG=${FIXTURE}/no-such-sbopkg
run_update check
assert_equal "no sbopkg: no notification" "" "$(cat "${FAKE_NOTIFY_LOG}")"
assert_equal "no sbopkg: no record" "no" "$([ -e "$(STATE_FILE)" ] && echo yes || echo no)"

finish
