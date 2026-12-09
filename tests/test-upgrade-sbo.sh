#!/bin/bash
#
# Tests of the SBo part of the summary of "slack-update upgrade": the sbo line
# after kernel, one line per package from sbo-results, the notes, the Next
# lines, a machine without sbopkg, and the flatpak-user step skipped after a
# cancelled sbo step. tmux, su, script, flatpak and sbopkg are fakes; the root
# phase is the real one built by make, followed by a wrapper that leaves the
# run-state and sbo-results of a finished sbo step, in the format of the step.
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
# Both fixture files set an EXIT trap; run both cleanups.
trap 'run_lock_release; fixture_cleanup; sbo_fixture_cleanup' EXIT

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

unset TMUX

ANSWERS_OK=$'y\n\n'

# The fixture helpers below, up to seed, are copies of those of
# tests/test-upgrade-flatpak.sh.

# new_upgrade - a fresh fixture in which "upgrade" ends completed, with a
# fake sbopkg that the front end sees (the root phase does not, see seed) and
# no Flatpak.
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
	pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo
	printf '\177ELF fixture\n' >"${R}/usr/bin/foo"
	export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
	export SLACK_UPDATE_SBOPKG="${tests_dir}/fake-sbopkg.sh"
	export FAKE_SBOPKG_DIR="${FIXTURE}/sbopkg"
	mkdir -p "${FAKE_SBOPKG_DIR}"
	rm -f "${FIXTURE}/seed-results" "${FIXTURE}/seed-restart" "${FIXTURE}/seed-modules"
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

# seed STATE STATE_REASON RESULT REASON COUNTS [SKIP] - make the root phase leave
# these values in run-state for the sbo step (the real phase skips it, as a
# separate root never uses the real sbopkg), and the lines written by result,
# when there are any, in sbo-results of the run directory. STATE and
# STATE_REASON are those of the whole run; the empty STATE leaves them as the
# root phase wrote them.
seed() {
	printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$1" "$2" "$3" "$4" "$5" "${6:-}" >"${FIXTURE}/seed"
	cat >"${FIXTURE}/phase" <<EOF
#!/bin/bash
env -u SLACK_UPDATE_SBOPKG "${SLACK_UPDATE_ROOT_PHASE_BUILT}" "\$@"
rc=\$?
state=${R}/var/lib/slack-update/run-state
mapfile -t seed <"${FIXTURE}/seed"
journal=\$(sed -n 's/^journal=//p' "\${state}")
{
	if [ -n "\${seed[0]}" ]; then
		grep -v -e '^result_sbo=' -e '^reason_sbo=' -e '^sbo_counts=' -e '^sbo_skip=' \\
			-e '^state=' -e '^reason=' "\${state}"
		printf 'state=%s\nreason=%s\n' "\${seed[0]}" "\${seed[1]}"
	else
		grep -v -e '^result_sbo=' -e '^reason_sbo=' -e '^sbo_counts=' -e '^sbo_skip=' "\${state}"
	fi
	printf 'result_sbo=%s\nreason_sbo=%s\nsbo_counts=%s\nsbo_skip=%s\n' "\${seed[2]}" "\${seed[3]}" "\${seed[4]}" "\${seed[5]}"
} >"\${state}.new"
mv "\${state}.new" "\${state}"
if [ -f "${FIXTURE}/seed-restart" ]; then
	sed -i 's/^restart_needed=.*/restart_needed=1/' "\${state}"
fi
if [ -f "${FIXTURE}/seed-modules" ]; then
	IFS='|' read -r mk mp <"${FIXTURE}/seed-modules"
	sed -i -e '/^modules_kernels=/d' -e '/^modules_packages=/d' "\${state}"
	printf 'modules_kernels=%s\nmodules_packages=%s\n' "\${mk}" "\${mp}" >>"\${state}"
fi
if [ -f "${FIXTURE}/seed-results" ]; then
	cp "${FIXTURE}/seed-results" "\${journal%/*}/sbo-results"
fi
exit \${rc}
EOF
	chmod 755 "${FIXTURE}/phase"
	export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/phase"
}

# result NAME OLD NEW WHY RESULT REASON LOG - one line of sbo-results.
result() {
	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@" >>"${FIXTURE}/seed-results"
}

# order PATTERN - the words of the summary lines that match PATTERN (an
# extended regular expression of the first word), in order, on one line.
order() {
	summary | grep -oE "^ +($1)" | tr '\n' ' ' | tr -s ' ' | sed 's/^ //; s/ $//'
}

# ldd_key PATH - the file name prefix of the fake ldd for an installed file.
ldd_key() {
	local key="${R}$1"
	printf '%s\n' "${FAKE_LDD_DIR}/${key//\//_}"
}

# advice_copy - give the fixture the files of sbopkg under the root and a local
# copy of the repository (a git repository, SBo-git current) with foo and bar
# in misc, so that the advice for the packages of new findings can be given.
advice_copy() {
	local copy="${R}/var/lib/sbopkg/SBo-git"
	mkdir -p "${R}/etc/sbopkg/repos.d" "${copy}/misc"
	: >"${R}/etc/sbopkg/blacklist"
	printf 'REPO_NAME=${REPO_NAME:-SBo-git}\nREPO_BRANCH=${REPO_BRANCH:-current}\n' \
		>"${R}/etc/sbopkg/sbopkg.conf"
	# The update check after the run asks SBo: a repository that is not
	# there, never the network.
	printf '%s\n' 'SBo-git current "SBo git repository" _SBo git file:///nonexistent-sbo@current ""' \
		>"${R}/etc/sbopkg/repos.d/60-test.repo"
	sbo_repo_pkg "${copy}" misc foo 1.0 1
	sbo_repo_pkg "${copy}" misc bar 1.0 1
	sbo_git_repo "${copy}" current
}

# break_after PKG - the upgrade of the run breaks the file of the package PKG
# (an installed file /usr/bin/NAME).
break_after() {
	program upgrade-all run "printf '\\tlibbar.so.2 => not found\\n' >'$(ldd_key "/usr/bin/$1").out'"
}

# --- advice: a new finding in an _SBo package ---
new_upgrade
advice_copy
break_after foo
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "advice: exit 1" 1 "${STATUS}"
assert_contains "advice: the new finding" "New breakage since before the upgrade:" "$(summary)"
assert_contains "advice: the header" "To rebuild the broken SBo packages, run as root:" "$(summary)"
assert_contains "advice: the command" "  sbopkg -i foo" "$(summary)"
assert_contains "advice: the closing line" "Then run slack-update broken again to see what remains." "$(summary)"
assert_equal "advice: after the findings" "New breakage since before the upgrade:|To rebuild the broken SBo packages, run as root:|Next:" \
	"$(summary | grep -E '^(New breakage since|To rebuild the broken|Next:)' | paste -sd'|')"
assert_contains "advice: Next points to the command" \
	"rebuild the broken SBo packages with the command above, then run slack-update broken to see what remains" "$(next_lines)"
assert_equal "advice: the old Next wording is gone" 0 \
	"$(next_lines | grep -c 'to see the broken packages, and rebuild them')"

# --- advice: the finding existed before the run ---
new_upgrade
advice_copy
printf '\tlibbar.so.2 => not found\n' >"$(ldd_key /usr/bin/foo).out"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "advice, known finding: exit 0" 0 "${STATUS}"
assert_equal "advice, known finding: no block" 0 "$(summary | grep -c 'To rebuild the broken')"
assert_equal "advice, known finding: no Next item about broken" 0 "$(next_lines | grep -c 'slack-update broken')"

# --- advice: a restart of the run, with a kernel-module package ---
new_upgrade
advice_copy
pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.4/extra/foo.ko
break_after foo
: >"${FIXTURE}/seed-restart"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "advice, restart: exit 1" 1 "${STATUS}"
assert_contains "advice, restart: no command" "No command for:
  foo: has kernel modules and a restart is pending: rebuild it after the restart" "$(summary)"
assert_equal "advice, restart: no sbopkg -i line" 0 "$(summary | grep -c 'sbopkg -i foo')"

# --- kernel-module packages: a restart pending, foo in the record ---
new_upgrade
advice_copy
pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.4/extra/foo.ko
: >"${FIXTURE}/seed-restart"
printf '7.3.6|foo\n' >"${FIXTURE}/seed-modules"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "modules, restart: exit code unchanged" 0 "${STATUS}"
assert_contains "modules, restart: the header and the command" \
	"After the restart, rebuild these SBo kernel-module packages for the new kernel, as root:
  sbopkg -i foo" "$(summary)"
assert_equal "modules, restart: after the restart line, before Next" \
	"A restart is needed to use the new kernel.|After the restart, rebuild these SBo kernel-module packages for the new kernel, as root:|Next:" \
	"$(summary | grep -E '^(A restart is needed|After the restart, rebuild|Next:)' | paste -sd'|')"
assert_equal "modules, restart: Next items in order" \
	"after the restart, rebuild the SBo kernel-module packages as shown above|restart the machine to use the new kernel" \
	"$(next_lines | sed -n 's/^  - //p' | grep -e 'after the restart' -e 'restart the machine' | paste -sd'|')"

# --- kernel-module packages: the copy of the repository cannot be used ---
new_upgrade
: >"${FIXTURE}/seed-restart"
printf '7.3.6|foo\n' >"${FIXTURE}/seed-modules"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_contains "modules, no source: the header, with no promise of a command" \
	"After the restart, rebuild these SBo kernel-module packages for the new kernel:" "$(summary)"
assert_equal "modules, no source: no header ends in as root:" 0 "$(summary | grep -c 'kernel-module packages.*as root:$')"
assert_equal "modules, no source: a reason" 1 "$(summary | grep -c '^No rebuild command: ')"
assert_equal "modules, no source: no command" 0 "$(summary | grep -c 'sbopkg -i foo')"
assert_equal "modules, no source: header, the name, the reason" \
	"After the restart, rebuild these SBo kernel-module packages for the new kernel:|  foo|No rebuild command: " \
	"$(summary | grep -A2 -e '^After the restart, rebuild' | cut -c1-100 | sed '3s/\(No rebuild command: \).*/\1/' | paste -sd'|')"

# --- kernel-module packages: the only package is not in the repository ---
new_upgrade
advice_copy
pkg_add ghost-1.0-x86_64-1_SBo usr/bin/ghost lib/modules/7.3.4/extra/ghost.ko
: >"${FIXTURE}/seed-restart"
printf '7.3.6|ghost\n' >"${FIXTURE}/seed-modules"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "modules, no command: the header stays, without as root, then the list" \
	"After the restart, rebuild these SBo kernel-module packages for the new kernel:|No command for:|  ghost: " \
	"$(summary | grep -A2 -e '^After the restart, rebuild' | sed '3s/\(  ghost: \).*/\1/' | paste -sd'|')"
assert_equal "modules, no command: no sbopkg line" 0 "$(summary | grep -c 'sbopkg -i')"

# --- kernel-module packages: an empty record ---
new_upgrade
advice_copy
: >"${FIXTURE}/seed-restart"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "modules, empty record: no block" 0 "$(summary | grep -c 'kernel-module packages')"

# --- kernel-module packages: no sbopkg ---
new_upgrade
advice_copy
export SLACK_UPDATE_SBOPKG="${FIXTURE}/no-such-sbopkg"
: >"${FIXTURE}/seed-restart"
printf '7.3.6|foo\n' >"${FIXTURE}/seed-modules"
seed "" "" skipped "sbopkg is not installed" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "modules, no sbopkg: no block" 0 "$(summary | grep -c 'kernel-module packages')"
assert_equal "modules, no sbopkg: no Next item" 0 "$(next_lines | grep -c 'kernel-module')"

# --- kernel-module packages: after the restart, the record carried ---
new_upgrade
advice_copy
pkg_remove kernel-generic-7.3.4-x86_64-1
pkg_add kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-7.3.6 lib/modules/7.3.6/
pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.4/extra/foo.ko
pkg_add bar-1.0-x86_64-1_SBo usr/bin/bar lib/modules/7.3.6/extra/bar.ko
export FAKE_UNAME_R=7.3.6
printf '7.3.6|foo bar\n' >"${FIXTURE}/seed-modules"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_contains "modules, after: the header and the command" \
	"These SBo kernel-module packages have no module for the running kernel 7.3.6 yet; rebuild them, as root:
  sbopkg -i foo" "$(summary)"
assert_equal "modules, after: only foo, which still lacks its module" 0 "$(summary | grep -c 'sbopkg -i .*bar')"
assert_equal "modules, after: no restart line" 0 "$(summary | grep -c 'A restart is needed')"
assert_contains "modules, after: Next" \
	"rebuild the SBo kernel-module packages as shown above" "$(next_lines)"
assert_equal "modules, after: not the restart wording" 0 "$(next_lines | grep -c 'after the restart')"

# --- kernel-module packages: after the restart, every package rebuilt ---
new_upgrade
advice_copy
pkg_remove kernel-generic-7.3.4-x86_64-1
pkg_add kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-7.3.6 lib/modules/7.3.6/
pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.6/extra/foo.ko
export FAKE_UNAME_R=7.3.6
printf '7.3.6|foo\n' >"${FIXTURE}/seed-modules"
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "modules, rebuilt: no block" 0 "$(summary | grep -c 'kernel-module packages')"

# --- advice: a new finding in a _csb package only ---
new_upgrade
advice_copy
pkg_add baz-1.0-x86_64-1_csb usr/bin/baz
printf '\177ELF fixture\n' >"${R}/usr/bin/baz"
break_after baz
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "advice, _csb: exit 1" 1 "${STATUS}"
assert_contains "advice, _csb: the finding" "baz-1.0-x86_64-1_csb" "$(summary)"
assert_equal "advice, _csb: no block" 0 "$(summary | grep -c 'To rebuild the broken')"
assert_contains "advice, _csb: the old Next wording" \
	"run slack-update broken to see the broken packages, and rebuild them" "$(next_lines)"

# --- done: after kernel, before flatpak-system, one line per package ---
new_upgrade
result B 1.0-1 1.1-1 "rebuilt as a dependency of A" done - sbo-B.log
result A 2.0-1 2.1-1 update done - sbo-A.log
seed "" "" done "2 of 2 SBo packages built" 2,0,0,0
run_with "${ANSWERS_OK}" upgrade
assert_equal "done: exit 0" 0 "${STATUS}"
assert_contains "done: the sbo line" "  sbo           done (2 of 2 SBo packages built)" "$(summary)"
assert_equal "done: the line comes after kernel" "kernel sbo" "$(order 'kernel|sbo')"
assert_contains "done: package B" "    B 1.0-1 -> 1.1-1  done" "$(summary)"
assert_contains "done: package A" "    A 2.0-1 -> 2.1-1  done" "$(summary)"
assert_equal "done: one line per package" 2 "$(summary | grep -c -E '^    [AB] ')"
assert_contains "done: Next has nothing to do" "nothing: the installed packages match the mirror" \
	"$(next_lines)"

# --- done with Flatpak: the line is before flatpak-system ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
result Z 1.0-1 1.1-1 update done - sbo-Z.log
seed "" "" done "" 1,0,0,0
run_with "${ANSWERS_OK}" upgrade
assert_equal "done with Flatpak: order of the lines" "kernel sbo flatpak-system" \
	"$(order 'kernel|sbo|flatpak-system')"

# --- incomplete: B failed, A skipped ---
new_upgrade
result B 1.0-1 1.1-1 "rebuilt as a dependency of A" failed "the package was not installed" sbo-B.log
result A 2.0-1 2.1-1 update skipped "needs B" -
result Z 3.0-1 3.1-1 update done - sbo-Z.log
seed completed-with-warnings "the SBo update was incomplete" incomplete "1 of 3 SBo packages failed" 1,1,0,1
run_with "${ANSWERS_OK}" upgrade
assert_equal "incomplete: exit 1" 1 "${STATUS}"
assert_contains "incomplete: the sbo line" "  sbo           incomplete (1 of 3 SBo packages failed)" "$(summary)"
assert_contains "incomplete: the completed with warnings line" "The run completed with warnings" "$(summary)"
assert_contains "incomplete: B failed" "    B 1.0-1 -> 1.1-1  failed (the package was not installed)" "$(summary)"
assert_contains "incomplete: A skipped" "    A 2.0-1 -> 2.1-1  skipped (needs B)" "$(summary)"
assert_contains "incomplete: Next names B with its log" \
	"B did not build: see $(dirname "$(sed -n 's/^journal=//p' "${RUN_STATE}")")/sbo-B.log" "$(next_lines)"
assert_contains "incomplete: Next says A was not built" "A not built: needs B" "$(next_lines)"
assert_equal "incomplete: no line for Z in Next" 0 "$(next_lines | grep -c ' Z ')"

# --- source-missing ---
new_upgrade
result B 1.0-1 1.1-1 update source-missing "download https://example.org/b-1.1.tar.gz and put it in /var/cache/sbopkg" sbo-B.log
result A 2.0-1 2.1-1 update skipped "needs B" -
seed completed-with-warnings "the SBo update was incomplete" failed "no SBo package was built" 0,0,1,1
run_with "${ANSWERS_OK}" upgrade
assert_contains "source-missing: Next gives the URL" "https://example.org/b-1.1.tar.gz" "$(next_lines)"
assert_contains "source-missing: Next gives SRCDIR" "/var/cache/sbopkg" "$(next_lines)"
assert_contains "source-missing: the package line" "    B 1.0-1 -> 1.1-1  source-missing" "$(summary)"

# --- declined ---
new_upgrade
seed "" "" declined "declined at the question; the SBo updates stay pending" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "declined: exit 0" 0 "${STATUS}"
assert_contains "declined: the sbo line" "  sbo           declined (declined at the question; the SBo updates stay pending)" "$(summary)"
assert_contains "declined: Next says still pending" "SBo updates are still pending" "$(next_lines)"
assert_contains "declined: Next says how to build them" "run slack-update upgrade again" "$(next_lines)"

# --- unsupported (a skip by the configuration of sbopkg, after the heading) ---
new_upgrade
: >"${FIXTURE}/seed-results"
seed "" "" skipped "Slackware -current: sbopkg uses SBo master, not SBo-git current" "" config
run_with "${ANSWERS_OK}" upgrade
assert_equal "unsupported: exit 0" 0 "${STATUS}"
assert_contains "unsupported: the sbo line" "sbo           skipped (Slackware -current: sbopkg uses SBo master, not SBo-git current)" "$(summary)"
assert_contains "unsupported: Next says why" \
	"SBo was not built: Slackware -current: sbopkg uses SBo master, not SBo-git current" "$(next_lines)"
assert_contains "unsupported: Next says still pending" "SBo updates stay pending" "$(next_lines)"

# --- an empty sbo_counts and an sbo-results file are no longer taken for a config skip ---
new_upgrade
: >"${FIXTURE}/seed-results"
seed "" "" skipped "some other skip" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "no sbo_skip: nothing about SBo in Next" 0 "$(next_lines | grep -c 'SBo')"

# --- a skip before the step began (the kernel check failed): no Next line ---
new_upgrade
seed "" "" skipped "the kernel and bootloader check did not pass" ""
run_with "${ANSWERS_OK}" upgrade
assert_contains "early skip: the sbo line" "sbo           skipped (the kernel and bootloader check did not pass)" "$(summary)"
assert_equal "early skip: nothing about SBo in Next" 0 "$(next_lines | grep -c 'SBo')"

# --- every update blocked ---
new_upgrade
result A 2.0-1 2.1-1 update skipped "not for this architecture" -
result B 1.0-1 1.1-1 update skipped "blacklisted" -
seed "" "" skipped "no SBo update can be built: see the lines above" 0,0,0,2 blocked
run_with "${ANSWERS_OK}" upgrade
assert_equal "all blocked: exit 0" 0 "${STATUS}"
assert_contains "all blocked: the blocked lines" "    A 2.0-1 -> 2.1-1  skipped (not for this architecture)" "$(summary)"
assert_contains "all blocked: the other blocked line" "    B 1.0-1 -> 1.1-1  skipped (blacklisted)" "$(summary)"
assert_contains "all blocked: Next says still pending and why" \
	"SBo updates are still pending: no SBo update can be built (see the lines under sbo above)" "$(next_lines)"
assert_equal "all blocked: no 'not built' line" 0 "$(next_lines | grep -c 'not built')"

# The same when sbo-results could not be written: the Next line still drops
# the pointer to the lines above.
new_upgrade
seed "" "" skipped "no SBo update can be built: see the lines above; /x/sbo-results could not be written" 0,0,0,2 blocked
run_with "${ANSWERS_OK}" upgrade
assert_contains "all blocked, no sbo-results: Next says still pending and why" \
	"SBo updates are still pending: no SBo update can be built; /x/sbo-results could not be written (see the lines under sbo above)" \
	"$(next_lines)"

# --- no sbopkg: no sbo line at all, the output of today ---
new_upgrade
export SLACK_UPDATE_SBOPKG="${FIXTURE}/no-such-sbopkg"
seed "" "" skipped "sbopkg is not installed" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "no sbopkg: exit 0" 0 "${STATUS}"
assert_equal "no sbopkg: no sbo line" 0 "$(summary | grep -c -E '^  sbo ')"
assert_equal "no sbopkg: no SBo word" 0 "$(summary | grep -c 'SBo')"

# --- sbopkg but no _SBo package ---
new_upgrade
pkg_remove foo-1.0-x86_64-1_SBo
seed "" "" skipped "no _SBo package is installed" ""
run_with "${ANSWERS_OK}" upgrade
assert_equal "no _SBo package: no sbo line" 0 "$(summary | grep -c -E '^  sbo ')"

# --- notes ---
new_upgrade
result A 2.0-1 2.1-1 update done - sbo-A.log
result C - - skipped note "installed from _csb" -
result D - - held note "held: installed newer than SBo" -
result A - - readme note "see the README of A" -
result E - - - note "blacklisted" -
seed "" "" done "" 1,0,0,0
run_with "${ANSWERS_OK}" upgrade
assert_contains "notes: _csb" "    skipped C: installed from _csb" "$(summary)"
assert_contains "notes: held" "    skipped D: held: installed newer than SBo" "$(summary)"
assert_contains "notes: README" "    note: see the README of A" "$(summary)"
assert_equal "notes: the README note is not a skip" 0 "$(summary | grep -c 'skipped A:')"
assert_contains "notes: a note without its kind reads as a skip" "    skipped E: blacklisted" "$(summary)"
assert_equal "notes: no package line for a note" 0 "$(summary | grep -c -E '^    [CDE] ')"
assert_equal "notes: the package line comes first" "A skipped skipped note: skipped" \
	"$(order 'A|skipped|note:')"

# --- sbo-results missing ---
new_upgrade
seed "" "" done "" 1,0,0,0
run_with "${ANSWERS_OK}" upgrade
assert_equal "no sbo-results: one line saying so" 1 \
	"$(summary | grep -c 'sbo-results cannot be read')"
assert_equal "no sbo-results: no package line" 0 "$(summary | grep -c -E '^    [A-Z] ')"
assert_equal "no sbo-results: exit 0" 0 "${STATUS}"

# --- cancelled: flatpak-user is skipped, no *.user call ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
result Z 1.0-1 1.1-1 update skipped "stopped by a signal" -
seed completed-with-warnings "the SBo step was cancelled" cancelled "stopped by a signal during sbopkg -i Z" 0,0,0,1
run_with "${ANSWERS_OK}" upgrade
assert_equal "sbo cancelled: exit 1" 1 "${STATUS}"
assert_contains "sbo cancelled: flatpak-user skipped with the reason" \
	"flatpak-user   skipped (the SBo step was cancelled)" "$(summary)"
assert_equal "sbo cancelled: no update call for the user installation" 0 \
	"$(if [ -f "${FAKE_FLATPAK_DIR}/calls.log" ]; then cut -f1 "${FAKE_FLATPAK_DIR}/calls.log" | grep -c -e "^update .*--user"; else echo 0; fi)"
assert_contains "sbo cancelled: Next says what may be pending" "SBo and Flatpak updates may still be pending" "$(next_lines)"

finish
