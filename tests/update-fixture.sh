# Fixture helpers for the tests of the update check (check, status and
# watch). Sourced by the update test files, after lib.sh.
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


UPDATE_FIXTURE_TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
FIXTURE=""
FIXTURE_ALL=()
FIXTURE_BASE_TMP=${TMPDIR:-/tmp}

fixture_cleanup() {
	local dir
	for dir in "${FIXTURE_ALL[@]}"; do
		chmod -R u+rwx "${dir}" 2>/dev/null
		rm -rf "${dir}"
	done
}
trap 'run_lock_release; fixture_cleanup' EXIT

# update_fixture_new - start a new fixture and point the command at the fakes.
update_fixture_new() {
	FIXTURE=$(mktemp -d -p "${FIXTURE_BASE_TMP}") || exit 1
	FIXTURE_ALL+=("${FIXTURE}")
	mkdir -p "${FIXTURE}/state" "${FIXTURE}/slackpkg" "${FIXTURE}/lock"
	export TZ=UTC
	export XDG_STATE_HOME="${FIXTURE}/state"
	export FAKE_SLACKPKG_DIR="${FIXTURE}/slackpkg"
	export FAKE_CLOCK_FILE="${FIXTURE}/clock"
	export FAKE_SLEEP_LOG="${FIXTURE}/sleep.log"
	export FAKE_BUS_ANSWERS="${FIXTURE}/bus"
	export FAKE_NOTIFY_LOG="${FIXTURE}/notify.log"
	printf '1794484800\n' >"${FAKE_CLOCK_FILE}"
	printf '1000\n' >"${FAKE_BUS_ANSWERS}"
	: >"${FAKE_SLEEP_LOG}"
	: >"${FAKE_NOTIFY_LOG}"
	export SLACK_UPDATE_SLACKPKG="${UPDATE_FIXTURE_TESTS_DIR}/fake-slackpkg.sh"
	export SLACK_UPDATE_CLOCK="${UPDATE_FIXTURE_TESTS_DIR}/fake-clock.sh"
	export SLACK_UPDATE_SLEEP="${UPDATE_FIXTURE_TESTS_DIR}/fake-sleep.sh"
	export SLACK_UPDATE_BUS_PROBE="${UPDATE_FIXTURE_TESTS_DIR}/fake-bus.sh"
	export SLACK_UPDATE_NOTIFY="${UPDATE_FIXTURE_TESTS_DIR}/fake-notify.sh"
	export SLACK_UPDATE_LOCK_DIR="${FIXTURE}/lock"
	# A check that finds a _csb package asks csb: a repository that is not
	# there, never the network; and every cache is the fixture's.
	export SLACK_UPDATE_CSB_URL=file:///nonexistent-csb
	export XDG_CACHE_HOME="${FIXTURE}/cache"
	# The run lock and run-state of the cycle lie under a root of the
	# fixture's own; test mode lets the command read that root.
	export SLACK_UPDATE_TEST_MODE=1
	export SLACK_UPDATE_ROOT="${FIXTURE}/root"
	RUN_STATE_DIR="${SLACK_UPDATE_ROOT}/var/lib/slack-update"
	mkdir -p "${RUN_STATE_DIR}"
}

RUN_HOLDER=""

# run_lock_hold [-x|-s] - hold the run lock (exclusive by default) from a
# background process, as a root run does. The subshell keeps the lock, so
# killing it releases the lock.
run_lock_hold() {
	local mode=${1:--x}
	(
		exec 8>>"${RUN_STATE_DIR}/run.lock"
		/usr/bin/flock "${mode}" 8
		exec sleep 30
	) &
	RUN_HOLDER=$!
	sleep 0.3
}

# run_lock_release - let the background holder go.
run_lock_release() {
	if [ -n "${RUN_HOLDER}" ]; then
		kill "${RUN_HOLDER}" 2>/dev/null
		wait "${RUN_HOLDER}" 2>/dev/null
		RUN_HOLDER=""
	fi
}

# run_state_seed KEY=VALUE... - write run-state with format 1.
run_state_seed() {
	{
		printf 'format=1\n'
		printf '%s\n' "$@"
	} >"${RUN_STATE_DIR}/run-state"
}

# slackpkg_prefix [N] - the file prefix for call N, or for every call.
slackpkg_prefix() {
	if [ -n "${1:-}" ]; then
		printf '%s\n' "${FAKE_SLACKPKG_DIR}/check-updates.$1"
	else
		printf '%s\n' "${FAKE_SLACKPKG_DIR}/check-updates"
	fi
}

# slackpkg_answer [N] STATUS STDOUT [STDERR] - program check-updates, for
# call N or, without N, for every call. The first argument is N only when
# at least three arguments follow it.
slackpkg_answer() {
	local n=""
	if [ $# -ge 4 ]; then
		n=$1
		shift
	fi
	local prefix
	prefix=$(slackpkg_prefix "${n}")
	printf '%s\n' "$1" >"${prefix}.status"
	: >"${prefix}.stdout"
	: >"${prefix}.stderr"
	[ -n "$2" ] && printf '%s\n' "$2" >"${prefix}.stdout"
	[ -n "${3:-}" ] && printf '%s\n' "$3" >"${prefix}.stderr"
	return 0
}

# slackpkg_no_updates [N] - fact 1: nothing new.
slackpkg_no_updates() {
	slackpkg_answer ${1:+"$1"} 0 "Slackpkg: No updated packages since last check." ""
}

# slackpkg_updates [N] - fact 2: updates are available.
slackpkg_updates() {
	slackpkg_answer ${1:+"$1"} 100 "" \
		"Slackpkg: Updated packages are available since last check."
}

# slackpkg_unreachable [N] - fact 3: a single empty line and status 0.
slackpkg_unreachable() {
	local prefix
	prefix=$(slackpkg_prefix "${1:-}")
	printf '0\n' >"${prefix}.status"
	printf '\n' >"${prefix}.stdout"
	: >"${prefix}.stderr"
}

# clock_set EPOCH, clock_now - set and read the fake clock.
clock_set() {
	printf '%s\n' "$1" >"${FAKE_CLOCK_FILE}"
}

clock_now() {
	cat "${FAKE_CLOCK_FILE}"
}

# status_seed KEY=VALUE... - write the status file with format 1 and the
# defaults of a quiet system, each overridden by the arguments. Keys that
# are not defaults are appended in the order given.
status_seed() {
	local now key arg found
	local -a keys=(state reason detail checked succeeded failures failing_since notified)
	local -A values extra=()
	local -a extras=()
	now=$(clock_now)
	values=([state]=no-new-updates [reason]="" [detail]="" [checked]=$((now - 60))
		[succeeded]=$((now - 60)) [failures]=0 [failing_since]="" [notified]=none)
	for arg in "$@"; do
		key=${arg%%=*}
		found=0
		for default in "${keys[@]}"; do
			[ "${default}" = "${key}" ] && found=1
		done
		if [ "${found}" -eq 1 ]; then
			values[${key}]=${arg#*=}
		else
			extra[${key}]=${arg#*=}
			extras+=("${key}")
		fi
	done
	mkdir -p "${XDG_STATE_HOME}/slack-update"
	{
		printf 'format=1\n'
		for key in "${keys[@]}"; do
			printf '%s=%s\n' "${key}" "${values[${key}]}"
		done
		for key in "${extras[@]}"; do
			printf '%s=%s\n' "${key}" "${extra[${key}]}"
		done
	} >"${XDG_STATE_HOME}/slack-update/status"
}

# status_get KEY - print the value of KEY in the status file.
status_get() {
	sed -n "s/^$1=//p" "${XDG_STATE_HOME}/slack-update/status" | head -n 1
}

# run_update CMD ARGS... - run the command; sets OUT, ERR and STATUS.
# shellcheck disable=SC2034 # OUT, STATUS and ERR are read by the tests that source this
run_update() {
	OUT=$("${SLACK_UPDATE}" "$@" 2>"${FIXTURE}/stderr")
	STATUS=$?
	ERR=$(cat "${FIXTURE}/stderr")
}

# modules_env_new - a new update fixture with a separate root that has sbopkg
# (a fake one that only has to be executable), a local git copy of the SBo
# repository with foo and bar, the package foo installed with modules for
# kernel 7.3.5 only, and a fake uname that says the running kernel is
# FAKE_UNAME_R (set it). Needs lib.sh, cycle-common.sh, sbo-common.sh and
# sbo-fixture.sh to be sourced, and the traps of both fixtures.
modules_env_new() {
	local copy
	update_fixture_new
	sbo_fixture_new
	RUN_STATE_DIR="${SLACK_UPDATE_ROOT}/var/lib/slack-update"
	mkdir -p "${RUN_STATE_DIR}"
	export HOME=${FIXTURE}/home
	export XDG_CACHE_HOME=${FIXTURE}/cache
	mkdir -p "${HOME}"
	export SLACK_UPDATE_SBOPKG=${FIXTURE}/sbopkg
	printf '#!/bin/sh\nexit 0\n' >"${SLACK_UPDATE_SBOPKG}"
	chmod +x "${SLACK_UPDATE_SBOPKG}"
	export SLACK_UPDATE_UNAME="${UPDATE_FIXTURE_TESTS_DIR}/fake-uname.sh"
	export FAKE_UNAME_R=7.3.5
	export FAKE_NOTIFY_STATUS=0
	export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
	copy=${SLACK_UPDATE_ROOT}/var/lib/sbopkg/SBo-git
	mkdir -p "${copy}"
	sbo_repo_pkg "${copy}" misc foo 1.0 1
	sbo_repo_pkg "${copy}" misc bar 1.0 1
	# foo builds its kernel module for the running kernel by default; bar
	# does not say so (the note of the advice).
	printf 'KERNEL=${KERNEL:-$(uname -r)}\n' >>"${copy}/misc/foo/foo.SlackBuild"
	sbo_git_repo "${copy}" current
	sbo_repos_line "SBo-git current \"SBo git repository\" _SBo git file://${copy}@current \"\""
	export SLACK_UPDATE_SBO_TIMEOUT=10
	sbo_pkg_add foo 1.0 1 _SBo lib/modules/7.3.5/kernel/foo.ko usr/bin/foo
	slackpkg_no_updates
}
