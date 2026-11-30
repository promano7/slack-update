#!/bin/bash
#
# Tests of the csb part of "slack-update upgrade": the three arguments the
# front end passes to the root phase, the csb line after flatpak-system, one
# line per package from csb-results, the notes, and the Next lines. tmux, su,
# script, flatpak and sbopkg are fakes; the root phase is the real one built
# by make, run through a wrapper that logs its arguments and leaves the
# run-state and csb-results of a finished csb step, in the format of the step.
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
# shellcheck source=tests/sbo-fixture.sh
. "${tests_dir}/sbo-fixture.sh"
# shellcheck source=tests/csb-fixture.sh
. "${tests_dir}/csb-fixture.sh"
# Both fixture files set an EXIT trap; run both cleanups.
trap 'run_lock_release; fixture_cleanup; sbo_fixture_cleanup' EXIT

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

unset TMUX

ANSWERS_OK=$'y\n\n'
GRAPHICAL_REASON="the run was started from a graphical session; csb packages are built only from a text console (tty)"

# new_upgrade - a fresh fixture in which "upgrade" ends completed, with an
# installed _csb package, no sbopkg and no Flatpak.
new_upgrade() {
	cycle_fixture_new
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	mkdir -p "${FAKE_SLACKPKG_DIR}" "${FIXTURE}/ldd" "${FIXTURE}/bin" \
		"${R}/var/log/pkgtools/removed_packages" "${R}/usr/bin"
	PKGS="${R}/var/lib/pkgtools/packages"
	RUN_STATE="${R}/var/lib/slack-update/run-state"
	{
		printf 'slackware64 aaa_base 16.0 x86_64 1 aaa_base-16.0-x86_64-1 ./slackware64/a txz\n'
		printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n'
		printf 'slackware64 kernel-generic 7.3.4 x86_64 1 kernel-generic-7.3.4-x86_64-1 ./slackware64/a txz\n'
	} >"${R}/var/lib/slackpkg/pkglist"
	program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
	program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n'
	program clean-system.1 status 20

	export FAKE_LDD_DIR="${FIXTURE}/ldd"
	printf '#!/bin/sh\necho 3.12\n' >"${FIXTURE}/bin/python3"
	chmod 755 "${FIXTURE}/bin/python3"
	export SLACK_UPDATE_PKG_DB="${PKGS}"
	export SLACK_UPDATE_STOCK_LIST="${R}/var/lib/slackpkg/pkglist"
	export SLACK_UPDATE_REMOVED_DB="${R}/var/log/pkgtools/removed_packages"
	export SLACK_UPDATE_LDD="${tests_dir}/fake-ldd.sh"
	export SLACK_UPDATE_PYTHON="${FIXTURE}/bin/python3"
	pkg_add foo-1.0-x86_64-1_csb usr/bin/foo
	printf '\177ELF fixture\n' >"${R}/usr/bin/foo"
	export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
	export SLACK_UPDATE_SBOPKG="${FIXTURE}/no-such-sbopkg"
	# The update check after the run asks csb: a repository that is not there,
	# never the network.
	export SLACK_UPDATE_CSB_URL="file://${FIXTURE}/no-such-csb"
	export SLACK_UPDATE_CSB_TIMEOUT=10
	export HOME="${FIXTURE}/home" XDG_CACHE_HOME="${FIXTURE}/cache"
	mkdir -p "${HOME}"
	rm -f "${FIXTURE}/seed-results" "${FIXTURE}/phase-args"
}

# program SUB EXT CONTENT - write a file of the programmed fake slackpkg.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# run_with ANSWERS ARGS... - run the front end with ARGS and ANSWERS on
# standard input; sets OUT, ERR and STATUS.
run_with() {
	printf '%s' "$1" >"${FIXTURE}/answers"
	shift
	run_cycle "$@" <"${FIXTURE}/answers"
}

# summary - the lines of OUT from the summary of the front end on.
summary() {
	printf '%s\n' "${OUT}" | sed -n '/^==> Summary of the run$/,$p'
}

# next_lines - the Next lines of the summary.
next_lines() {
	summary | sed -n '/^Next:$/,/^Journal:/p'
}

# run_dir - the run directory of the last run.
run_dir() {
	dirname "$(sed -n 's/^journal=//p' "${RUN_STATE}")"
}

# seed STATE STATE_REASON RESULT REASON COUNTS [SKIP] - make the root phase
# leave these values in run-state for the csb step (the real phase skips it
# on a separate root), the lines written by result in csb-results of the run
# directory, and its own arguments in phase-args. STATE and STATE_REASON are
# those of the whole run; the empty STATE leaves them as the phase wrote them.
seed() {
	printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$1" "$2" "$3" "$4" "$5" "${6:-}" >"${FIXTURE}/seed"
	cat >"${FIXTURE}/phase" <<EOF
#!/bin/bash
printf '%s\n' "\$@" >"${FIXTURE}/phase-args"
env -u SLACK_UPDATE_CSB_URL "${SLACK_UPDATE_ROOT_PHASE_BUILT}" "\$@"
rc=\$?
state=${R}/var/lib/slack-update/run-state
mapfile -t seed <"${FIXTURE}/seed"
journal=\$(sed -n 's/^journal=//p' "\${state}")
{
	if [ -n "\${seed[0]}" ]; then
		grep -v -e '^result_csb=' -e '^reason_csb=' -e '^csb_counts=' -e '^csb_skip=' \\
			-e '^state=' -e '^reason=' "\${state}"
		printf 'state=%s\nreason=%s\n' "\${seed[0]}" "\${seed[1]}"
	else
		grep -v -e '^result_csb=' -e '^reason_csb=' -e '^csb_counts=' -e '^csb_skip=' "\${state}"
	fi
	printf 'result_csb=%s\nreason_csb=%s\ncsb_counts=%s\ncsb_skip=%s\n' "\${seed[2]}" "\${seed[3]}" "\${seed[4]}" "\${seed[5]}"
} >"\${state}.new"
mv "\${state}.new" "\${state}"
if [ -f "${FIXTURE}/seed-results" ]; then
	cp "${FIXTURE}/seed-results" "\${journal%/*}/csb-results"
fi
exit \${rc}
EOF
	chmod 755 "${FIXTURE}/phase"
	export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/phase"
}

# result NAME OLD NEW WHY RESULT REASON LOG - one line of csb-results.
result() {
	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@" >>"${FIXTURE}/seed-results"
}

# order PATTERN - the words of the summary lines that match PATTERN (an
# extended regular expression of the first word), in order, on one line.
order() {
	summary | grep -oE "^ +($1)" | tr '\n' ' ' | tr -s ' ' | sed 's/^ //; s/ $//'
}

# phase_args - the arguments the root phase got, one per line.
phase_args() {
	cat "${FIXTURE}/phase-args"
}

# ldd_key PATH - the file name prefix of the fake ldd for an installed file.
ldd_key() {
	local key="${R}$1"
	printf '%s\n' "${FAKE_LDD_DIR}/${key//\//_}"
}

# break_file NAME - the installed file /usr/bin/NAME needs a missing library.
break_file() {
	printf '\tlibbar.so.2 => not found\n' >"$(ldd_key "/usr/bin/$1").out"
}

# break_after NAME - the upgrade of the run breaks the file of NAME.
break_after() {
	program upgrade-all run "printf '\\tlibbar.so.2 => not found\\n' >'$(ldd_key "/usr/bin/$1").out'"
}

# --- the arguments: none on a machine with neither DISPLAY nor TMUX ---
new_upgrade
seed "" "" nothing "no csb package needs a build" 0,0,0
run_with "${ANSWERS_OK}" upgrade
assert_equal "no arguments: no --graphical" 0 "$(phase_args | grep -c -e '--graphical')"
assert_equal "no arguments: no --tmux-socket" 0 "$(phase_args | grep -c -e '--tmux-socket')"
assert_equal "no arguments: no --csb-broken" 0 "$(phase_args | grep -c -e '--csb-broken')"

# --- the arguments: DISPLAY, TMUX, and a _csb and an _SBo finding before ---
new_upgrade
pkg_add bar-1.0-x86_64-1_SBo usr/bin/bar
printf '\177ELF fixture\n' >"${R}/usr/bin/bar"
break_file foo
break_file bar
seed "" "" nothing "no csb package needs a build" 0,0,0
DISPLAY=:0 FAKE_TMUX_SESSION_TMUX=/tmp/tmux-1000/default,123,0 run_with "${ANSWERS_OK}" upgrade
assert_contains "arguments: --graphical" "--graphical" "$(phase_args)"
assert_contains "arguments: --tmux-socket without the rest of TMUX" \
	"--tmux-socket=/tmp/tmux-1000/default" "$(phase_args)"
assert_equal "arguments: only the _csb name" "--csb-broken=foo" "$(phase_args | grep -e '--csb-broken')"

# WAYLAND_DISPLAY alone is graphical too; two _csb names are sorted, once each.
new_upgrade
pkg_add abc-1.0-x86_64-1_csb usr/bin/abc
printf '\177ELF fixture\n' >"${R}/usr/bin/abc"
break_file foo
break_file abc
seed "" "" nothing "no csb package needs a build" 0,0,0
WAYLAND_DISPLAY=wayland-0 run_with "${ANSWERS_OK}" upgrade
assert_contains "wayland: --graphical" "--graphical" "$(phase_args)"
assert_equal "wayland: no --tmux-socket" 0 "$(phase_args | grep -c -e '--tmux-socket')"
assert_equal "two names: sorted" "--csb-broken=abc,foo" "$(phase_args | grep -e '--csb-broken')"

# --- done: the csb line after flatpak-system, one line per package ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
result B 1.0-1 1.1-1 update done - csb-B.log
result A 2.0-1 2.0-1 broken done - csb-A.log
result N - 3.0-1 new done - csb-N.log
seed "" "" done "3 of 3 csb packages built" 3,0,0
run_with "${ANSWERS_OK}" upgrade
assert_equal "done: exit 0" 0 "${STATUS}"
assert_contains "done: the csb line" "  csb            done (3 of 3 csb packages built)" "$(summary)"
assert_equal "done: after flatpak-system" "flatpak-system csb" "$(order 'flatpak-system|csb')"
assert_contains "done: an update" "    B 1.0-1 -> 1.1-1  done" "$(summary)"
assert_contains "done: a rebuild" "    A 2.0-1 -> 2.0-1  done" "$(summary)"
assert_contains "done: a new package" "    N - -> 3.0-1  done" "$(summary)"
assert_equal "done: one line per package" 3 "$(summary | grep -c -E '^    [ABN] ')"
assert_contains "done: Next has nothing to do" "nothing: the installed packages match the mirror" "$(next_lines)"
assert_equal "done: no log-out line" 0 "$(next_lines | grep -c 'log out')"

# --- done with no Flatpak ---
new_upgrade
result B 1.0-1 1.1-1 update done - csb-B.log
seed "" "" done "1 of 1 csb packages built" 1,0,0
run_with "${ANSWERS_OK}" upgrade
assert_equal "no Flatpak: after kernel" "kernel csb" "$(order 'kernel|csb')"
assert_contains "no Flatpak: the csb line" "  csb           done (1 of 1 csb packages built)" "$(summary)"

# --- incomplete: A failed, the rest skipped ---
new_upgrade
result B 1.0-1 1.1-1 update done - csb-B.log
result A 2.0-1 2.1-1 update failed "the package was not installed" csb-A.log
result C 3.0-1 3.1-1 update skipped "A failed" -
result D 4.0-1 4.1-1 update failed "the package was not installed" csb-D.log
seed completed-with-warnings "the csb step was incomplete" incomplete "1 of 4 csb packages built, 2 failed" 1,2,1
run_with "${ANSWERS_OK}" upgrade
assert_equal "incomplete: exit 1" 1 "${STATUS}"
assert_contains "incomplete: the csb line" "  csb           incomplete (1 of 4 csb packages built, 2 failed)" "$(summary)"
assert_contains "incomplete: A failed" "    A 2.0-1 -> 2.1-1  failed (the package was not installed)" "$(summary)"
assert_contains "incomplete: C skipped" "    C 3.0-1 -> 3.1-1  skipped (A failed)" "$(summary)"
assert_contains "incomplete: Next names the first failure with its log" \
	"A failed to build: see $(run_dir)/csb-A.log" "$(next_lines)"
assert_equal "incomplete: only the first failure" 0 "$(next_lines | grep -c 'D failed to build')"
assert_contains "incomplete: Next names the work directory" \
	"the csb build files are kept in ${R}/var/lib/slack-update/csb-work" "$(next_lines)"

# --- a failure with no log ---
new_upgrade
result A 2.0-1 2.1-1 update failed "no package was written" -
seed completed-with-warnings "the csb step failed" failed "0 of 1 csb packages built, 1 failed" 0,1,0
run_with "${ANSWERS_OK}" upgrade
assert_contains "no log: Next says where the logs are" \
	"A failed to build: see the logs in $(run_dir)" "$(next_lines)"

# --- notes ---
new_upgrade
result A 2.0-1 2.1-1 update done - csb-A.log
result xapp - - - note "installed from SBo, not touched" -
result - - - - note "csb has changed since the last build" -
seed "" "" done "1 of 1 csb packages built" 1,0,0
run_with "${ANSWERS_OK}" upgrade
assert_contains "notes: a named one" "    skipped xapp: installed from SBo, not touched" "$(summary)"
assert_contains "notes: one about no name" "    note: csb has changed since the last build" "$(summary)"
assert_equal "notes: no package line for a note" 0 "$(summary | grep -c -E '^    xapp ')"
assert_equal "notes: the package line comes first" "A skipped note:" "$(order 'A|skipped|note:')"

# --- a running Cinnamon was replaced ---
new_upgrade
result A 2.0-1 2.1-1 update done - csb-A.log
result - - - desktop note - -
seed "" "" done "1 of 1 csb packages built" 1,0,0
run_with "${ANSWERS_OK}" upgrade
assert_contains "desktop: Next says to log in again" \
	"log out and log in again: Cinnamon was replaced" "$(next_lines)"
assert_equal "desktop: no line for the note in the list" 0 "$(summary | grep -c 'desktop')"

# --- declined ---
new_upgrade
seed "" "" declined "declined at the question; the csb updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "declined: exit 0" 0 "${STATUS}"
assert_contains "declined: the csb line" \
	"csb           declined (declined at the question; the csb updates stay pending)" "$(summary)"

# --- skipped for a graphical session, csb updates pending ---
new_upgrade
csb_dir="${FIXTURE}/csb-remote"
csb_repo_new "${csb_dir}" master foo
csb_repo_pkg "${csb_dir}" foo 1.1 1
csb_repo_commit "${csb_dir}" first
export SLACK_UPDATE_CSB_URL="file://${csb_dir}"
seed "" "" skipped "${GRAPHICAL_REASON}" "" graphical
run_with "${ANSWERS_OK}" upgrade
assert_contains "graphical, pending: Next" \
	"csb updates are pending: run slack-update upgrade from a text console (tty)" "$(next_lines)"
assert_equal "graphical, pending: the root's own reason is not repeated in Next" 0 \
	"$(next_lines | grep -c 'graphical session')"

# --- skipped for no terminal attached, csb updates pending ---
seed "" "" skipped "no terminal is attached to the run; csb packages are built only from a text console (tty)" "" graphical
run_with "${ANSWERS_OK}" upgrade
assert_contains "no terminal, pending: Next" \
	"csb updates are pending: run slack-update upgrade from a text console (tty)" "$(next_lines)"

# --- skipped for a graphical session, nothing pending ---
new_upgrade
seed "" "" skipped "${GRAPHICAL_REASON}" "" graphical
run_with "${ANSWERS_OK}" upgrade
assert_equal "graphical, nothing pending: no csb Next line" 0 "$(next_lines | grep -c 'csb')"
assert_equal "graphical, nothing pending: the summary asks for no text-console run" 0 \
	"$(summary | grep -c 'run slack-update upgrade from a text console (tty)')"
assert_equal "graphical, nothing pending: no --csb-broken" 0 "$(phase_args | grep -c -e '--csb-broken')"

# new_no_update - a fresh fixture whose csb has no update for foo. The clock
# of the update check is in the future, so that its answer is not older than
# the end of the run.
new_no_update() {
	new_upgrade
	csb_dir="${FIXTURE}/csb-remote"
	csb_repo_new "${csb_dir}" master foo
	csb_repo_pkg "${csb_dir}" foo 1.0 1
	csb_repo_commit "${csb_dir}" first
	export SLACK_UPDATE_CSB_URL="file://${csb_dir}"
	clock_set 9000000000
	seed "" "" skipped "${GRAPHICAL_REASON}" "" graphical
}

NOTHING_LINE="csb           nothing (no csb update is pending; csb packages are built only from a text console (tty))"
SKIPPED_LINE="csb           skipped (${GRAPHICAL_REASON})"

# --- skipped for a graphical session, the check found no csb update ---
new_no_update
run_with "${ANSWERS_OK}" upgrade
assert_equal "no update: exit 0" 0 "${STATUS}"
assert_contains "no update: the csb line says nothing is pending" "${NOTHING_LINE}" "$(summary)"
assert_equal "no update: no skipped csb line" 0 "$(summary | grep -cE '^  csb +skipped')"
assert_equal "no update: no csb Next line" 0 "$(next_lines | grep -c 'csb')"
assert_equal "no update: run-state keeps the skip" skipped \
	"$(sed -n 's/^result_csb=//p' "${RUN_STATE}")"

# --- the same, where one condition of "nothing" does not hold: skipped ---
new_no_update
break_file foo
run_with "${ANSWERS_OK}" upgrade
assert_contains "no update, broken before: skipped" "${SKIPPED_LINE}" "$(summary)"

new_no_update
break_after foo
run_with "${ANSWERS_OK}" upgrade
assert_contains "no update, broken by the run: skipped" "${SKIPPED_LINE}" "$(summary)"

new_no_update
printf 'exit 1\n' >"${FIXTURE}/bin/python3"
run_with $'y\ny\n\n' upgrade
assert_contains "no update, no comparison: the run went on" "==> Summary of the run" "${OUT}"
assert_contains "no update, no comparison: skipped" "${SKIPPED_LINE}" "$(summary)"

new_no_update
export SLACK_UPDATE_CSB_URL="file://${FIXTURE}/no-such-csb"
run_with "${ANSWERS_OK}" upgrade
assert_contains "the csb query failed: skipped" "${SKIPPED_LINE}" "$(summary)"

new_no_update
clock_set 1794484800
run_with "${ANSWERS_OK}" upgrade
assert_contains "no update, an answer older than the run: skipped" "${SKIPPED_LINE}" "$(summary)"

new_no_update
seed "" "" skipped "the kernel check failed" ""
run_with "${ANSWERS_OK}" upgrade
assert_contains "no update, skipped for another reason: skipped" \
	"csb           skipped (the kernel check failed)" "$(summary)"

new_no_update
seed "" "" skipped "no terminal is attached to the run; csb packages are built only from a text console (tty)" "" graphical
result bar - 1.0-1 - note "not installed" -
run_with "${ANSWERS_OK}" upgrade
assert_contains "no update, the step began: skipped" "csb           skipped (no terminal" "$(summary)"

# --- skipped for a graphical session, only broken csb packages pending ---
# The update check after the run fails (no csb repository), so only the
# names passed with --csb-broken are pending.
new_upgrade
break_file foo
seed "" "" skipped "${GRAPHICAL_REASON}" "" graphical
run_with "${ANSWERS_OK}" upgrade
assert_equal "graphical, broken only: the name was passed" "--csb-broken=foo" \
	"$(phase_args | grep -e '--csb-broken')"
assert_contains "graphical, broken only: Next" \
	"csb updates are pending: run slack-update upgrade from a text console (tty)" "$(next_lines)"
assert_equal "graphical, broken only: one such line" 1 \
	"$(next_lines | grep -c 'from a text console (tty)')"

# --- broken csb packages and a skip for another reason: no such line ---
new_upgrade
break_file foo
seed "" "" skipped "csb has no branch for Slackware 16.0" "" config
run_with "${ANSWERS_OK}" upgrade
assert_equal "config, broken: no text-console line" 0 \
	"$(next_lines | grep -c 'csb updates are pending')"

# --- a skip by the configuration ---
new_upgrade
seed "" "" skipped "csb has no branch for Slackware 16.0" "" config
run_with "${ANSWERS_OK}" upgrade
assert_contains "config: the csb line" "csb           skipped (csb has no branch for Slackware 16.0)" "$(summary)"
assert_equal "config: nothing in Next" 0 "$(next_lines | grep -c 'csb')"

# --- a new finding in a _csb package after the run ---
new_upgrade
break_after foo
seed "" "" nothing "no csb package needs a build" 0,0,0
run_with "${ANSWERS_OK}" upgrade
assert_contains "new csb breakage: Next" \
	"csb packages are broken after the upgrade: run slack-update upgrade again from a text console (tty)" "$(next_lines)"

# --- a new finding in an _SBo package only: no csb line ---
new_upgrade
pkg_remove foo-1.0-x86_64-1_csb
pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo
break_after foo
seed "" "" skipped "no _csb package is installed" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "SBo breakage: no csb Next line" 0 "$(next_lines | grep -c 'csb')"

# --- no _csb package: no csb line at all, the output of today ---
new_upgrade
pkg_remove foo-1.0-x86_64-1_csb
seed "" "" skipped "no _csb package is installed" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "no _csb: exit 0" 0 "${STATUS}"
assert_equal "no _csb: no csb line" 0 "$(summary | grep -c -E '^  csb ')"
assert_equal "no _csb: no csb word" 0 "$(summary | grep -c 'csb')"

# --- csb-results missing ---
new_upgrade
seed "" "" done "" 1,0,0
run_with "${ANSWERS_OK}" upgrade
assert_equal "no csb-results: one line saying so" 1 "$(summary | grep -c 'csb-results cannot be read')"

finish
