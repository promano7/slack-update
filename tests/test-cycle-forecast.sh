#!/bin/bash
#
# Tests of the breakage forecast of the root phase (D6): the argument
# --python-use=, the block shown after the new ChangeLog entries and before
# "Continue with the upgrade?", and its file in the run directory. The fake
# slackpkg's update rewrites pkglist as the new tree would.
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
trap 'fixture_cleanup; sbo_fixture_cleanup' EXIT

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

OLD_TOP="Thu Nov 12 20:00:00 UTC 2026"
NEW_ENTRY="d/python3-3.14.10-x86_64-1.txz:  Upgraded."
PY312="slackware64 python3 3.12.16 x86_64 1 python3-3.12.16-x86_64-1 ./slackware64/d txz"
PY314="slackware64 python3 3.14.10 x86_64 1 python3-3.14.10-x86_64-1 ./slackware64/d txz"
USERS="libpeas-1.38.1-x86_64-1_SBo,cinnamon-6.8.4-x86_64-1_csb,mytool-1.0-x86_64-1"
CHANGE="Breakage forecast: python3 goes from 3.12 to 3.14 if it is upgraded."
QUESTION="Continue with the upgrade? [y/n]"

# new_run [LINE...] - a fresh fixture whose pkglist has python3 3.12.16, and
# whose update brings one ChangeLog entry and a pkglist of the LINEs (by
# default python3 3.14.10). The packages of USERS and python3 3.12.16 are
# installed.
new_run() {
	cycle_fixture_new
	PKGS="${R}/var/lib/pkgtools/packages"
	STATE="${R}/var/lib/slack-update/run-state"
	LOGS="${R}/var/log/slack-update"
	CHANGELOG="${R}/var/lib/slackpkg/ChangeLog.txt"
	PKGLIST="${R}/var/lib/slackpkg/pkglist"
	printf '%s\n' "${PY312}" >"${PKGLIST}"
	printf '%s\na/old-1.0-x86_64-1.txz:  Upgraded.\n+----+\n' "${OLD_TOP}" >"${CHANGELOG}"
	pkg_add libpeas-1.38.1-x86_64-1_SBo usr/lib64/libpeas-1.0.so.0
	pkg_add cinnamon-6.8.4-x86_64-1_csb usr/lib/python3.12/site-packages/cinnamon.py
	pkg_add mytool-1.0-x86_64-1 usr/bin/mytool
	pkg_add python3-3.12.16-x86_64-1 usr/lib64/python3.12/os.py
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	rm -rf "${FAKE_SLACKPKG_DIR}"
	mkdir -p "${FAKE_SLACKPKG_DIR}"
	program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
	if [ "$#" -eq 0 ]; then
		set -- "${PY314}"
	fi
	printf '%s\n' "$@" >"${FIXTURE}/pkglist.new"
	program update run "{ printf 'Fri Nov 13 20:00:00 UTC 2026\\n%s\\n+----+\\n' '${NEW_ENTRY}'
cat '${CHANGELOG}'; } >'${FIXTURE}/cl.tmp' && mv '${FIXTURE}/cl.tmp' '${CHANGELOG}'
cp '${FIXTURE}/pkglist.new' '${PKGLIST}'"
	program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n'
	program clean-system.1 status 20
}

# py_installed RECORD... - the installed python3 packages are the RECORDs
# (none without one).
py_installed() {
	local record
	rm -f "${PKGS}"/python3-*
	for record in "$@"; do
		pkg_add "${record}" usr/lib64/python3/os.py
	done
}

# program SUB EXT CONTENT - write a file of the programmed fake.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# run_with ANSWERS ARGS... - run "run ARGS" with ANSWERS on standard input, inside
# the run's tmux server, whose one client is on the text console /dev/tty2 unless
# FAKE_TMUX_CLIENTS says other.
run_with() {
	local answers=$1
	shift
	printf '%s' "${answers}" >"${FIXTURE}/answers"
	FAKE_TMUX_CLIENTS=${FAKE_TMUX_CLIENTS-/dev/tty2} \
		run_root run --tmux-socket="${FIXTURE}/tmux.socket" "$@" <"${FIXTURE}/answers"
}

# state_get KEY - the value of KEY in run-state.
state_get() {
	[ -f "${STATE}" ] || return 0
	sed -n "s/^$1=//p" "${STATE}"
}

# run_dirs - the run directories, one per line.
run_dirs() {
	local dir
	for dir in "${LOGS}"/run-*; do
		[ -d "${dir}" ] && [ ! -L "${dir}" ] && printf '%s\n' "${dir}"
	done
}

# after LINE - the line of OUT that follows the line LINE.
after() {
	printf '%s\n' "${OUT}" | grep -A1 -xF -e "$1" | sed -n 2p
}

# line_of TEXT - the number of the first line of OUT that contains TEXT.
line_of() {
	printf '%s\n' "${OUT}" | grep -n -F -m1 -e "$1" | cut -d: -f1
}

# forecast_of - the line of OUT that starts with "Breakage forecast:".
forecast_of() {
	printf '%s\n' "${OUT}" | grep '^Breakage forecast:'
}

# --- a change of the Python version, three users ---
new_run
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_contains "change: header" "${CHANGE}" "${OUT}"
assert_contains "change: count" \
	"These 3 third-party packages use Python 3.12 and are expected to break." "${OUT}"
assert_contains "change: SBo without sbopkg" "To rebuild by hand after the upgrade (SBo):" "${OUT}"
assert_equal "change: SBo without sbopkg: the name" "  libpeas" \
	"$(after "To rebuild by hand after the upgrade (SBo):")"
assert_contains "change: csb from a console" \
	"Rebuilt by the step csb of this run (from a text console (tty)):" "${OUT}"
assert_equal "change: csb from a console: the name" "  cinnamon" \
	"$(after "Rebuilt by the step csb of this run (from a text console (tty)):")"
assert_contains "change: other" "To rebuild from their source after the upgrade:" "${OUT}"
assert_equal "change: other: the name" "  mytool" \
	"$(after "To rebuild from their source after the upgrade:")"
assert_contains "change: the limit is said" "Only a change of the Python version is forecast" "${OUT}"
header_line=$(line_of "${CHANGE}")
question_line=$(line_of "${QUESTION}")
entry_line=$(line_of "${NEW_ENTRY}")
assert_equal "change: before the question" yes \
	"$([ -n "${header_line}" ] && [ -n "${question_line}" ] &&
		[ "${header_line}" -lt "${question_line}" ] && echo yes)"
assert_equal "change: after the ChangeLog" yes \
	"$([ -n "${header_line}" ] && [ -n "${entry_line}" ] &&
		[ "${entry_line}" -lt "${header_line}" ] && echo yes)"
forecast_file="$(run_dirs)/breakage-forecast"
assert_equal "change: kept in the run directory" "${CHANGE}" "$(head -n 1 "${forecast_file}")"
assert_equal "change: the whole block" "${CHANGE}
These 3 third-party packages use Python 3.12 and are expected to break.

To rebuild by hand after the upgrade (SBo):
  libpeas

Rebuilt by the step csb of this run (from a text console (tty)):
  cinnamon

To rebuild from their source after the upgrade:
  mytool

Only a change of the Python version is forecast; libraries that the new packages
no longer ship are not." "$(cat "${forecast_file}")"
assert_equal "change: no still cancels" "cancelled update" "$(state_get state) $(state_get step)"
assert_equal "change: no still cancels: exit 2" 2 "${STATUS}"
assert_equal "change: no error" "" "${ERR}"

# --- one package, a graphical session ---
new_run
run_with $'n\n' --graphical "--python-use=3.12:cinnamon-6.8.4-x86_64-1_csb"
assert_contains "change: one package" \
	"This third-party package uses Python 3.12 and is expected to break." "${OUT}"
assert_contains "change: csb graphical" \
	"Not rebuilt by this run, started from a graphical session: run slack-update upgrade again from a text console (tty) after it:" \
	"${OUT}"
assert_equal "change: csb graphical: the name" "  cinnamon" \
	"$(after "Not rebuilt by this run, started from a graphical session: run slack-update upgrade again from a text console (tty) after it:")"
assert_equal "change: csb graphical: no other group" 0 \
	"$(printf '%s\n' "${OUT}" | grep -c -e '^To rebuild' -e '^Rebuilt by')"

# --- one package, a run over ssh ---
# A pseudo-terminal is an ssh login or a terminal of the desktop, and the step
# csb is skipped at its question then: the forecast does not promise it.
NOT_TTY="Not rebuilt by this run, as a terminal attached to it is not a text console (tty) (an ssh login or a terminal of the desktop): run slack-update upgrade again from a text console (tty) after it:"
new_run
FAKE_TMUX_CLIENTS=/dev/pts/3 run_with $'n\n' "--python-use=3.12:cinnamon-6.8.4-x86_64-1_csb"
assert_contains "change: csb over ssh" "${NOT_TTY}" "${OUT}"
assert_equal "change: csb over ssh: the name" "  cinnamon" "$(after "${NOT_TTY}")"
assert_equal "change: csb over ssh: no promise" 0 \
	"$(printf '%s\n' "${OUT}" | grep -c -e '^Rebuilt by')"
new_run
FAKE_TMUX_CLIENTS=$'/dev/tty2\n/dev/pts/3' run_with $'n\n' "--python-use=3.12:cinnamon-6.8.4-x86_64-1_csb"
assert_contains "change: csb on a console and over ssh" "${NOT_TTY}" "${OUT}"

# --- several names in a group: sorted, joined with a comma ---
new_run
pkg_add xapp-3.4.3-x86_64-1_SBo usr/lib64/python3.12/xapp/__init__.py
run_with $'n\n' "--python-use=3.12:xapp-3.4.3-x86_64-1_SBo,libpeas-1.38.1-x86_64-1_SBo"
assert_equal "change: names sorted and joined" "  libpeas, xapp" \
	"$(after "To rebuild by hand after the upgrade (SBo):")"

# --- an _SBo package with sbopkg, and a local copy that cannot be used ---
new_run
export SLACK_UPDATE_SBOPKG="${tests_dir}/fake-sbopkg.sh"
pkg_add xapp-3.4.3-x86_64-1_SBo usr/lib64/python3.12/xapp/__init__.py
run_with $'n\n' "--python-use=3.12:xapp-3.4.3-x86_64-1_SBo,libpeas-1.38.1-x86_64-1_SBo"
unset SLACK_UPDATE_SBOPKG
assert_equal "change: SBo with sbopkg, no copy: no header of a command" 0 \
	"$(printf '%s\n' "${OUT}" | grep -c 'run as root:')"
assert_equal "change: SBo with sbopkg, no copy: the names stay" "  libpeas, xapp" \
	"$(after "To rebuild by hand after the upgrade (SBo):")"
assert_equal "change: SBo with sbopkg, no copy: the reason follows" "No rebuild command: " \
	"$(after "  libpeas, xapp" | cut -c 1-20)"

# --- an _SBo package with sbopkg and a local copy: the command of broken ---
new_run
mkdir -p "${R}/etc/sbopkg/repos.d"
: >"${R}/etc/sbopkg/blacklist"
printf 'REPO_NAME=${REPO_NAME:-SBo-git}\nREPO_BRANCH=${REPO_BRANCH:-current}\n' \
	>"${R}/etc/sbopkg/sbopkg.conf"
printf '%s\n' 'SBo-git current "SBo git repository" _SBo git https://github.com/Ponce/slackbuilds.git@current ""' \
	>"${R}/etc/sbopkg/repos.d/60-test.repo"
sbo_repo_pkg "${R}/var/lib/sbopkg/SBo-git" libraries libpeas 1.38.1 1
sbo_git_repo "${R}/var/lib/sbopkg/SBo-git" current
export SLACK_UPDATE_SBOPKG="${tests_dir}/fake-sbopkg.sh"
run_with $'n\n' "--python-use=3.12:libpeas-1.38.1-x86_64-1_SBo"
unset SLACK_UPDATE_SBOPKG
assert_equal "change: SBo with sbopkg: the command" "  sbopkg -i libpeas" \
	"$(after "To rebuild by hand after the upgrade (SBo), run as root:")"
assert_equal "change: SBo with sbopkg: no error" "" "${ERR}"

# --- the same version ---
new_run "${PY314}"
printf '%s\n' "${PY314}" >"${PKGLIST}"
py_installed python3-3.14.10-x86_64-1
run_with $'n\n' "--python-use=3.14:cinnamon-6.8.4-x86_64-1_csb"
assert_equal "same version" \
	"Breakage forecast: none (python3 stays at 3.14; only a change of the Python version is forecast)." \
	"$(forecast_of)"
assert_equal "same version: one line" 1 "$(wc -l <"$(run_dirs)/breakage-forecast")"

# --- a change, no users ---
new_run
run_with $'n\n' "--python-use=3.12:"
assert_equal "change, no users" \
	"Breakage forecast: none (python3 goes from 3.12 to 3.14 if it is upgraded, and no third-party package uses Python 3.12)." \
	"$(forecast_of)"

# --- not made ---
new_run
run_with $'n\n' --python-use=unfinished
assert_equal "unfinished" \
	"Breakage forecast: not made (the breakage check before the upgrade did not finish)." \
	"$(forecast_of)"

new_run
run_with $'n\n' --python-use=unreadable
assert_equal "unreadable" \
	"Breakage forecast: not made (the Python data of the breakage check before the upgrade could not be read)." \
	"$(forecast_of)"
assert_equal "unreadable: no still cancels" "cancelled update" "$(state_get state) $(state_get step)"

new_run
run_with $'n\n'
assert_equal "no argument" "Breakage forecast: not made (the front end gave no Python data)." \
	"$(forecast_of)"
assert_equal "no argument: no still cancels" "cancelled update" "$(state_get state) $(state_get step)"

new_run "slackware64 aaa_base 16.0 x86_64 1 aaa_base-16.0-x86_64-1 ./slackware64/a txz"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "no python3 in pkglist" \
	"Breakage forecast: not made (the stock list has no python3)." "$(forecast_of)"

new_run "slackware64 python3 3 x86_64 1 python3-3-x86_64-1 ./slackware64/d txz"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "a version that cannot be read" \
	"Breakage forecast: not made (the version of python3 in the stock list cannot be read)." \
	"$(forecast_of)"

new_run
program update run "rm -f '${PKGLIST}'"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "no pkglist" \
	"Breakage forecast: not made (the stock list cannot be read)." "$(forecast_of)"

# --- python3 on two stock lines ---
new_run "${PY312}" "patches python3 3.14.10 x86_64 1 python3-3.14.10-x86_64-1 ./patches/packages txz"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "two versions" \
	"Breakage forecast: not made (the stock list has python3 at more than one version)." \
	"$(forecast_of)"

new_run "${PY312}" "patches python3 3.12.18 x86_64 1 python3-3.12.18-x86_64-1 ./patches/packages txz"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "two lines, one major.minor" \
	"Breakage forecast: none (python3 stays at 3.12; only a change of the Python version is forecast)." \
	"$(forecast_of)"

new_run "${PY314}" "myrepo python3 3.15.0 x86_64 1 python3-3.15.0-x86_64-1 ./myrepo txz"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "a slackpkg+ line does not count" "${CHANGE}" "$(forecast_of)"

# --- a blacklisted python3 ---
BLACKLISTED="Breakage forecast: none (python3 is blacklisted in /etc/slackpkg/blacklist, so slackpkg does not upgrade it)."
for line in python3 'python3-.*' d/ slackware64/ '  python3' 'python3 	'; do
	new_run
	printf '%s\n' "${line}" >>"${R}/etc/slackpkg/blacklist"
	run_with $'n\n' "--python-use=3.12:${USERS}"
	assert_equal "blacklisted: '${line}'" "${BLACKLISTED}" "$(forecast_of)"
done
# A line with blanks on both sides keeps those of one side, as in slackpkg,
# whose sed removes only the first match.
for line in python '#python3' a/ patches/ 'python3-3\.14.*-x86_64-2' '  python3	'; do
	new_run
	printf '%s\n' "${line}" >>"${R}/etc/slackpkg/blacklist"
	run_with $'n\n' "--python-use=3.12:${USERS}"
	assert_equal "not blacklisted: '${line}'" "${CHANGE}" "$(forecast_of)"
done

# The installed record counts, as pkglist.awk renders it for slackpkg.
new_run
pkg_add python3-3.12.16-x86_64-1 usr/lib64/python3.12/os.py
printf '%s\n' 'python3-3\.12\.16-x86_64-1' >>"${R}/etc/slackpkg/blacklist"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "blacklisted: the installed package" "${BLACKLISTED}" "$(forecast_of)"

new_run
py_installed python3-3.12.18-x86_64-1
printf '%s\n' 'python3-3\.12\.16-x86_64-1' >>"${R}/etc/slackpkg/blacklist"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "not blacklisted: a version that is not installed" "${CHANGE}" "$(forecast_of)"

# A line of a repository of slackpkg+ that matches blacklists the name too.
new_run "${PY314}" "myrepo python3 3.15.0 x86_64 1 python3-3.15.0-x86_64-1 ./myrepo txz"
printf '%s\n' 'python3-3\.15\.0-x86_64-1' >>"${R}/etc/slackpkg/blacklist"
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "blacklisted: a slackpkg+ line" "${BLACKLISTED}" "$(forecast_of)"

# --- the Python of the breakage check against the installed python3 ---
# The breakage check runs the python3 of the user's PATH, which may not be
# the system's (conda, pyenv, ~/.local/bin).
new_run
run_with $'n\n' "--python-use=3.11:"
assert_equal "another Python: a change" \
	"Breakage forecast: not made (the breakage check found Python 3.11, but the installed python3 package is 3.12)." \
	"$(forecast_of)"
assert_equal "another Python: a change: kept in the run directory" "$(forecast_of)" \
	"$(cat "$(run_dirs)/breakage-forecast")"

new_run "${PY314}"
run_with $'n\n' "--python-use=3.14:"
assert_equal "another Python: no change" \
	"Breakage forecast: not made (the breakage check found Python 3.14, but the installed python3 package is 3.12)." \
	"$(forecast_of)"

new_run
py_installed
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "no python3 installed" \
	"Breakage forecast: not made (the breakage check found Python 3.12, but no python3 package is installed)." \
	"$(forecast_of)"

new_run
py_installed
pkg_add python3-pyinotify-0.9.6-x86_64-2_csb usr/lib64/python3.12/pyinotify.py
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "no python3 installed: another name that starts with python3-" \
	"Breakage forecast: not made (the breakage check found Python 3.12, but no python3 package is installed)." \
	"$(forecast_of)"

new_run
py_installed python3-3.12.16-x86_64-1 python3-3.14.10-x86_64-1
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "python3 installed at two versions" \
	"Breakage forecast: not made (the breakage check found Python 3.12, but python3 is installed at more than one version: 3.12, 3.14)." \
	"$(forecast_of)"

new_run
py_installed python3-3.12.16-x86_64-1 python3-3.12.18-x86_64-1
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "python3 installed twice at one major.minor" "${CHANGE}" "$(forecast_of)"

new_run
py_installed python3-3-x86_64-1
run_with $'n\n' "--python-use=3.12:${USERS}"
assert_equal "an installed version that cannot be read" \
	"Breakage forecast: not made (the breakage check found Python 3.12, but the version of the installed python3 package cannot be read)." \
	"$(forecast_of)"

# A blacklisted python3 is not upgraded, whatever the breakage check found.
new_run
printf 'python3\n' >>"${R}/etc/slackpkg/blacklist"
run_with $'n\n' "--python-use=3.11:"
assert_equal "another Python, python3 blacklisted" "${BLACKLISTED}" "$(forecast_of)"

# --- an _SBo package that the local copy has no SlackBuild for ---
new_run
mkdir -p "${R}/etc/sbopkg/repos.d"
: >"${R}/etc/sbopkg/blacklist"
printf 'REPO_NAME=${REPO_NAME:-SBo-git}\nREPO_BRANCH=${REPO_BRANCH:-current}\n' \
	>"${R}/etc/sbopkg/sbopkg.conf"
printf '%s\n' 'SBo-git current "SBo git repository" _SBo git https://github.com/Ponce/slackbuilds.git@current ""' \
	>"${R}/etc/sbopkg/repos.d/60-test.repo"
sbo_repo_pkg "${R}/var/lib/sbopkg/SBo-git" libraries libpeas 1.38.1 1
sbo_git_repo "${R}/var/lib/sbopkg/SBo-git" current
pkg_add xapp-3.4.3-x86_64-1_SBo usr/lib64/python3.12/xapp/__init__.py
export SLACK_UPDATE_SBOPKG="${tests_dir}/fake-sbopkg.sh"
run_with $'n\n' "--python-use=3.12:xapp-3.4.3-x86_64-1_SBo"
unset SLACK_UPDATE_SBOPKG
assert_equal "SBo, no command: no header of a command" 0 \
	"$(printf '%s\n' "${OUT}" | grep -c 'run as root:')"
assert_equal "SBo, no command: the header" "No command for:" \
	"$(after "To rebuild by hand after the upgrade (SBo):")"
assert_contains "SBo, no command: the name and its reason" "  xapp: " "$(after "No command for:")"
assert_equal "SBo, no command: no error" "" "${ERR}"

# --- bad arguments ---
for arg in --python-use=3.12 --python-use= --python-use=:a-1-x86_64-1 \
	--python-use=3:a-1-x86_64-1 --python-use=3.12.1:a-1-x86_64-1 \
	"--python-use=3.12:a b-1-x86_64-1" --python-use=3.12:a/b-1-x86_64-1 \
	$'--python-use=3.12:a-1-x86_64-1\nb' $'--python-use=3.12\n:a-1-x86_64-1' \
	--python-use=3.12:a-1-x86_64 --python-use=3.12:a-1-x86_64-1,,b-1-x86_64-1 \
	--python-use=Unfinished --python-use=unreadable: --python-use=3.12:-1-x86_64-1_csb \
	--python-use=3.12:a-1-x86_64-1,-1-x86_64-1; do
	new_run
	run_with $'n\n' "${arg}"
	assert_equal "bad argument: ${arg//$'\n'/\\n}" 64 "${STATUS}"
done
new_run
run_with $'n\n' --python-use=3.12:gtk+3-3.24-x86_64-1_SBo
assert_equal "a name with +: accepted" "cancelled update" "$(state_get state) $(state_get step)"
assert_contains "a name with +: listed" "  gtk+3" "${OUT}"

finish
