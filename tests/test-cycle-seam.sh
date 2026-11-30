#!/bin/bash
#
# Tests of the test seam of the cycle: the command table, test mode, the
# refusals of the root phase and its clean environment.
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
# shellcheck source=tests/cycle-fixture.sh
. "${tests_dir}/cycle-fixture.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

root_phase=${SLACK_UPDATE_ROOT_PHASE_BUILT}
clean_path=/usr/sbin:/sbin:/usr/bin:/bin

# Without test mode: the overrides are ignored.
output=$(env -u SLACK_UPDATE_TEST_MODE SLACK_UPDATE_SLACKPKG=/x \
	SLACK_UPDATE_ROOT=/somewhere "${SLACK_UPDATE}" --print-config 2>&1)
assert_contains "front end ignores SLACK_UPDATE_SLACKPKG without test mode" \
	"CY_SLACKPKG=/usr/sbin/slackpkg" "${output}"
assert_contains "front end ignores SLACK_UPDATE_ROOT without test mode" \
	"CY_PKG_DB=/var/lib/pkgtools/packages" "${output}"
assert_contains "front end default root phase is the installed one" \
	"CY_ROOT_PHASE=/usr/libexec/slack-update/slack-update-root" "${output}"
assert_contains "front end default table has script and flock" \
	"CY_SCRIPT=/usr/bin/script" "${output}"
assert_contains "front end default lock directory" "CY_LOCK_DIR=/var/lock" "${output}"
assert_contains "front end default update-grub" \
	"CY_UPDATE_GRUB=/usr/sbin/update-grub" "${output}"
assert_contains "front end default state directory" \
	"CY_STATE_DIR=/var/lib/slack-update" "${output}"

# As a normal user without test mode the root phase refuses.
output=$(env -u SLACK_UPDATE_TEST_MODE "${root_phase}" --print-config 2>&1)
assert_equal "root phase --print-config as a normal user exits 3" 3 "$?"
assert_contains "root phase says it needs root" "needs root" "${output}"
env -u SLACK_UPDATE_TEST_MODE "${root_phase}" run >/dev/null 2>&1
assert_equal "root phase run as a normal user without test mode exits 3" 3 "$?"
env -u SLACK_UPDATE_TEST_MODE SLACK_UPDATE_SLACKPKG=/x "${root_phase}" run >/dev/null 2>&1
assert_equal "root phase ignores the overrides without test mode" 3 "$?"

# In test mode the overrides are used.
cycle_fixture_new
SLACK_UPDATE_SLACKPKG=/x run_cycle --print-config
assert_equal "front end --print-config exits 0" 0 "${STATUS}"
assert_contains "front end uses SLACK_UPDATE_SLACKPKG in test mode" \
	"CY_SLACKPKG=/x" "${OUT}"
assert_contains "front end derives the package database from the root" \
	"CY_PKG_DB=${R}/var/lib/pkgtools/packages" "${OUT}"
assert_contains "front end derives the boot directory from the root" \
	"CY_BOOT=${R}/boot" "${OUT}"
for name in CY_EFIVARS=/sys/firmware/efi/efivars CY_MOUNTINFO=/proc/self/mountinfo \
	CY_DISK=/dev/disk CY_CMDLINE=/proc/cmdline; do
	assert_contains "front end derives ${name%%=*} from the root" \
		"${name%%=*}=${R}${name#*=}" "${OUT}"
done
assert_contains "front end uses the lock directory override" \
	"CY_LOCK_DIR=${FIXTURE}/lock" "${OUT}"
assert_contains "front end uses the root phase override" \
	"CY_ROOT_PHASE=${root_phase}" "${OUT}"
assert_contains "front end reports test mode" "CY_TEST=1" "${OUT}"
SLACK_UPDATE_SLACKPKG=/x run_root --print-config
assert_equal "root phase --print-config in test mode exits 0" 0 "${STATUS}"
assert_contains "root phase uses SLACK_UPDATE_SLACKPKG in test mode" \
	"CY_SLACKPKG=/x" "${OUT}"
assert_contains "root phase derives the state directory from the root" \
	"CY_STATE_DIR=${R}/var/lib/slack-update" "${OUT}"
assert_contains "root phase derives the functions directory" \
	"CY_FUNCTIONS_D=${R}/usr/libexec/slackpkg/functions.d" "${OUT}"
# --print-config passes the same refusal as run, without running a cycle.
run_root --print-config
assert_equal "root phase in test mode is not refused" 0 "${STATUS}"

# Test mode is not taken for a root, whatever the variable says.
SLACK_UPDATE_EUID=0 run_root run
assert_equal "root phase refuses a root with SLACK_UPDATE_* set" 3 "${STATUS}"
assert_contains "the refusal names the variable" "SLACK_UPDATE_" "${ERR}"
SLACK_UPDATE_EUID=1000 run_root --print-config
assert_equal "the effective user override accepts a normal user" 0 "${STATUS}"

# --clean-env is accepted only from the re-execution.
run_root --clean-env run
assert_equal "--clean-env from the command line exits 64" 64 "${STATUS}"
env -u SLACK_UPDATE_TEST_MODE "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env without test mode exits 64" 64 "$?"
env -i PATH="${clean_path}" LC_ALL=C HOME=/root TERM=xterm "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env with exactly the four variables is accepted" 3 "$?"
env -i PATH="${clean_path}" LC_ALL=C HOME=/root TERM=xterm-256color "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env accepts a TERM with a dash" 3 "$?"
env -i PATH="${clean_path}" LC_ALL=C HOME=/root TERM='xterm;rm' "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env rejects a TERM the check would change" 64 "$?"
env -i PATH="${clean_path}" LC_ALL=C HOME=/root "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env rejects a missing TERM" 64 "$?"
env -i PATH="${clean_path}:/tmp" LC_ALL=C HOME=/root TERM=xterm "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env rejects another PATH" 64 "$?"
env -i PATH="${clean_path}" LC_ALL=C HOME=/home/x TERM=xterm "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env rejects another HOME" 64 "$?"
env -i PATH="${clean_path}" LC_ALL=en_US.UTF-8 HOME=/root TERM=xterm "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env rejects another LC_ALL" 64 "$?"
env -i PATH="${clean_path}" LC_ALL=C HOME=/root TERM=xterm EXTRA=1 "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env rejects an extra variable" 64 "$?"

# Nothing of the caller's environment runs before the clean environment.
mkdir "${FIXTURE}/evil"
printf '#!/bin/bash\necho ran >>%q\nexec /usr/bin/head "$@"\n' "${FIXTURE}/evil.log" >"${FIXTURE}/evil/head"
chmod 755 "${FIXTURE}/evil/head"
printf 'echo sourced >>%q\n' "${FIXTURE}/evil.log" >"${FIXTURE}/bash-env"
: >"${FIXTURE}/evil.log"
run_root_evil() {
	SLACK_UPDATE_EUID=0 PATH="${FIXTURE}/evil:${PATH}" BASH_ENV="${FIXTURE}/bash-env" \
		"${root_phase}" "$@" >/dev/null 2>&1
}
run_root_evil run
assert_equal "the refusal as root runs no command from the caller's PATH" "" "$(cat "${FIXTURE}/evil.log")"
# shellcheck disable=SC2329 # exported, to show that the root phase never runs it
head() { echo shadowed >>"${FIXTURE}/evil.log"; }
export -f head
# bash -p does not import the function at all, so the root phase gets past it.
env -i PATH="${clean_path}" LC_ALL=C HOME=/root TERM=xterm "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "the root phase does not import an exported function" 3 "$?"
# The check itself, in a bash that does import it.
clean_check() {
	env -i PATH="${clean_path}" LC_ALL=C HOME=/root TERM=xterm "$@" /bin/bash -c \
		". '${tests_dir}/../src/cycle-common.sh'; cycle_clean_env_ok" >/dev/null 2>&1
}
clean_check
assert_equal "cycle_clean_env_ok accepts the clean environment" 0 "$?"
clean_check 'BASH_FUNC_head%%=() { echo shadowed; }'
assert_equal "cycle_clean_env_ok rejects an exported function" 1 "$?"
export -nf head
unset -f head
env -i PATH="${clean_path}" LC_ALL=C HOME=/root TERM=xterm "${root_phase}" --clean-env run >/dev/null 2>&1
assert_equal "--clean-env accepts again without the function" 3 "$?"
assert_equal "a BASH_ENV file is not sourced by the root phase" "" "$(cat "${FIXTURE}/evil.log")"
assert_equal "the root phase starts bash in privileged mode" "#!/bin/bash -p" "$(head -n 1 "${root_phase}")"

# Review focus 5: the terminal type that the root phase passes on.
# The function is sourced from the shared code, with a stub of the root phase name.
term_value() (
	PROGRAM_NAME=slack-update-root
	# shellcheck source=src/cycle-common.sh
	. "${tests_dir}/../src/cycle-common.sh"
	cycle_term_value "$1"
)
assert_equal "TERM unset becomes vt100" vt100 "$(term_value "")"
assert_equal "TERM empty becomes vt100" vt100 "$(term_value "")"
assert_equal "TERM with a semicolon becomes vt100" vt100 "$(term_value 'xterm;rm')"
assert_equal "TERM with a space becomes vt100" vt100 "$(term_value 'a b')"
assert_equal "TERM with a newline becomes vt100" vt100 "$(term_value $'xterm\nx')"
assert_equal "TERM xterm-256color is kept" xterm-256color "$(term_value xterm-256color)"
assert_equal "TERM rxvt-unicode is kept" rxvt-unicode "$(term_value rxvt-unicode)"

# The fakes.
printf 'x\n' | "${SLACK_UPDATE_SU}" root -c 'cat; echo "$0"' >"${FIXTURE}/su.out"
assert_equal "fake su runs the command with bash" "x
bash" "$(cat "${FIXTURE}/su.out")"
assert_equal "fake su logs its arguments" "root -c cat; echo \"\$0\"" "$(cat "${FAKE_SU_LOG}")"
output=$("${SLACK_UPDATE_SUDO}" -- echo hello world)
assert_equal "fake sudo runs the command" "hello world" "${output}"
assert_equal "fake sudo logs its arguments" "-- echo hello world" "$(cat "${FAKE_SUDO_LOG}")"
output=$("${SLACK_UPDATE_DF}" -Pk /var/cache/packages | tail -n 1 | awk '{print $4}')
assert_equal "fake df prints the free KiB" 36700160 "${output}"
assert_equal "fake uname prints the release" 7.3.4 "$("${SLACK_UPDATE_UNAME}" -r)"
"${SLACK_UPDATE_TMUX}" has-session -t x
assert_equal "fake tmux has-session defaults to 1" 1 "$?"
printf '0\n' >"${FAKE_TMUX_HAS_SESSION}"
"${SLACK_UPDATE_TMUX}" has-session -t x
assert_equal "fake tmux has-session follows the file" 0 "$?"
output=$(printf 'in\n' | "${SLACK_UPDATE_TMUX}" new-session -d -s x 'cat')
assert_equal "fake tmux runs new-session in the foreground" in "${output}"
assert_contains "fake tmux logs the calls" "new-session -d -s x cat" "$(cat "${FAKE_TMUX_LOG}")"
output=$(FAKE_UPDATE_GRUB_RUN='echo grub-ran' "${SLACK_UPDATE_UPDATE_GRUB}")
assert_equal "fake update-grub runs the programmed command" grub-ran "${output}"
assert_contains "fake update-grub logs the call" update-grub "$(cat "${FAKE_UPDATE_GRUB_LOG}")"
output=$(printf 'ans\n' | "${SLACK_UPDATE_SCRIPT}" -q -e -c 'echo out; echo err >&2; exit 5' "${FIXTURE}/script.log")
assert_equal "fake script keeps the exit code of the command" 5 "$?"
assert_equal "fake script logs the output" "out
err" "$(cat "${FIXTURE}/script.log")"

# The fixture is a complete root.
assert_equal "fixture lists the kernel package" yes \
	"$([ -f "${R}/var/lib/pkgtools/packages/kernel-generic-7.3.4-x86_64-1" ] && echo yes || echo no)"
changelog_removed l/grantlee-5.3.1-x86_64-2.txz
assert_equal "changelog_removed writes the real line" "l/grantlee-5.3.1-x86_64-2.txz:  Removed." \
	"$(cat "${R}/var/lib/slackpkg/ChangeLog.txt")"
pkg_remove kernel-generic-7.3.4-x86_64-1
assert_equal "pkg_remove removes the record" no \
	"$([ -e "${R}/var/lib/pkgtools/packages/kernel-generic-7.3.4-x86_64-1" ] && echo yes || echo no)"

finish
