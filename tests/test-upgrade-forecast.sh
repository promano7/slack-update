#!/bin/bash
#
# Tests of the user side of the breakage forecast (D6): the third-party
# packages that use the installed Python version, recorded by the breakage
# check before the upgrade and passed to the root phase as --python-use=.
# tmux, su and script are fakes; the root phase is the real one built by
# make, run through a wrapper that logs its arguments.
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
TAB=$'\t'

# new_upgrade - a fresh fixture in which "upgrade" runs with no third-party
# package, no sbopkg and no Flatpak; python3 prints 3.12, and the root phase
# is run through a wrapper that logs its arguments in phase-args.
new_upgrade() {
	cycle_fixture_new
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	mkdir -p "${FAKE_SLACKPKG_DIR}" "${FIXTURE}/ldd" "${FIXTURE}/bin" \
		"${R}/var/log/pkgtools/removed_packages" "${R}/usr/bin" "${R}/usr/lib64"
	PKGS="${R}/var/lib/pkgtools/packages"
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
	export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
	export SLACK_UPDATE_SBOPKG="${FIXTURE}/no-such-sbopkg"
	# The update check after the run asks csb: a repository that is not there,
	# never the network.
	export SLACK_UPDATE_CSB_URL="file://${FIXTURE}/no-such-csb"
	export SLACK_UPDATE_CSB_TIMEOUT=10
	export HOME="${FIXTURE}/home" XDG_CACHE_HOME="${FIXTURE}/cache"
	mkdir -p "${HOME}"
	rm -f "${FIXTURE}/phase-args"
	cat >"${FIXTURE}/phase" <<EOF
#!/bin/bash
printf '%s\n' "\$@" >"${FIXTURE}/phase-args"
exec env -u SLACK_UPDATE_CSB_URL "${SLACK_UPDATE_ROOT_PHASE_BUILT}" "\$@"
EOF
	chmod 755 "${FIXTURE}/phase"
	export SLACK_UPDATE_ROOT_PHASE="${FIXTURE}/phase"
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

# phase_args - the arguments the root phase got, one per line.
phase_args() {
	cat "${FIXTURE}/phase-args"
}

# python_use - the --python-use argument the root phase got.
python_use() {
	phase_args | grep -e '--python-use'
}

# ldd_key PATH - the file name prefix of the fake ldd for an installed file.
ldd_key() {
	local key="${R}$1"
	printf '%s\n' "${FAKE_LDD_DIR}/${key//\//_}"
}

# elf PATH LINE... - make the installed file PATH an ELF file whose fake ldd
# prints the LINEs, each after a tab.
elf() {
	local path=$1 line
	shift
	printf '\177ELF fixture\n' >"${R}${path}"
	for line in "$@"; do
		printf '\t%s\n' "${line}"
	done >"$(ldd_key "${path}").out"
}

LIBPY312="libpython3.12.so.1.0 => /usr/lib64/libpython3.12.so.1.0 (0x0)"

# --- no Python user ---
new_upgrade
run_with "${ANSWERS_OK}" upgrade
assert_equal "no Python user: an empty list" "--python-use=3.12:" "$(python_use)"

# --- a python3.12 directory ---
new_upgrade
pkg_add xapp-3.4.3-x86_64-1_SBo usr/lib64/python3.12/ usr/lib64/python3.12/xapp/ \
	usr/lib64/python3.12/xapp/__init__.py
run_with "${ANSWERS_OK}" upgrade
assert_equal "a python3.12 directory" "--python-use=3.12:xapp-3.4.3-x86_64-1_SBo" "$(python_use)"

# --- a resolved libpython3.12 ---
new_upgrade
pkg_add libpeas-1.38.1-x86_64-1_SBo usr/lib64/libpeas-1.0.so.0.3800.1
elf /usr/lib64/libpeas-1.0.so.0.3800.1 "libc.so.6 => /lib64/libc.so.6 (0x0)" "${LIBPY312}"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a resolved libpython3.12" "--python-use=3.12:libpeas-1.38.1-x86_64-1_SBo" "$(python_use)"

# --- a libpython3.12 that is not found is a finding, not a use ---
new_upgrade
pkg_add libpeas-1.38.1-x86_64-1_SBo usr/lib64/libpeas-1.0.so.0.3800.1
elf /usr/lib64/libpeas-1.0.so.0.3800.1 "libpython3.12.so.1.0 => not found"
run_with "${ANSWERS_OK}" upgrade
assert_equal "a libpython3.12 not found does not count" "--python-use=3.12:" "$(python_use)"

# --- both kinds, listed once ---
new_upgrade
pkg_add cinnamon-6.8.4-x86_64-1_csb usr/lib/python3.12/site-packages/cinnamon.py \
	usr/lib64/python3.12/site-packages/cinnamon.py usr/bin/cinnamon usr/lib64/libcinnamon.so.0
elf /usr/bin/cinnamon "${LIBPY312}"
elf /usr/lib64/libcinnamon.so.0 "${LIBPY312}"
run_with "${ANSWERS_OK}" upgrade
assert_equal "both kinds, listed once" "--python-use=3.12:cinnamon-6.8.4-x86_64-1_csb" "$(python_use)"

# --- the free-threaded build ---
new_upgrade
pkg_add mytool-1.0-x86_64-1 usr/bin/mytool
elf /usr/bin/mytool "libpython3.12t.so.1.0 => /usr/lib64/libpython3.12t.so.1.0 (0x0)"
run_with "${ANSWERS_OK}" upgrade
assert_equal "free-threaded counts" "--python-use=3.12:mytool-1.0-x86_64-1" "$(python_use)"

# --- another version does not count ---
new_upgrade
pkg_add old-1.0-x86_64-1_SBo usr/lib64/python3.11/old/__init__.py usr/lib/python3.1/x.py \
	usr/lib64/python3.120/x.py usr/bin/old
elf /usr/bin/old "libpython3.1.so.1.0 => /usr/lib64/libpython3.1.so.1.0 (0x0)" \
	"libpython3.120.so.1.0 => /usr/lib64/libpython3.120.so.1.0 (0x0)" \
	"libpython3.11.so.1.0 => /usr/lib64/libpython3.11.so.1.0 (0x0)" \
	"libpython3x12.so.1.0 => /usr/lib64/libpython3x12.so.1.0 (0x0)"
run_with "${ANSWERS_OK}" upgrade
assert_equal "another version does not count" "--python-use=3.12:" "$(python_use)"

# --- a stock package does not count ---
new_upgrade
printf 'slackware64 python3 3.12.16 x86_64 1 python3-3.12.16-x86_64-1 ./slackware64/d txz\n' \
	>>"${R}/var/lib/slackpkg/pkglist"
pkg_add python3-3.12.16-x86_64-1 usr/lib64/python3.12/os.py usr/lib64/libpython3.12.so.1.0
run_with "${ANSWERS_OK}" upgrade
assert_equal "a stock package does not count" "--python-use=3.12:" "$(python_use)"

# --- sorted, comma separated ---
new_upgrade
pkg_add xapp-3.4.3-x86_64-1_SBo usr/lib64/python3.12/xapp/__init__.py
pkg_add libpeas-1.38.1-x86_64-1_SBo usr/lib64/libpeas-1.0.so.0.3800.1
elf /usr/lib64/libpeas-1.0.so.0.3800.1 "${LIBPY312}"
run_with "${ANSWERS_OK}" upgrade
assert_equal "sorted, comma separated" \
	"--python-use=3.12:libpeas-1.38.1-x86_64-1_SBo,xapp-3.4.3-x86_64-1_SBo" "$(python_use)"
assert_equal "one argument" 1 "$(phase_args | grep -c -e '--python-use')"

# --- a check that did not finish ---
new_upgrade
pkg_add xapp-3.4.3-x86_64-1_SBo usr/lib64/python3.12/xapp/__init__.py usr/bin/xapp
printf '\177ELF fixture\n' >"${R}/usr/bin/xapp"
printf 'ldd: something went wrong\n' >"$(ldd_key /usr/bin/xapp).out"
printf '1\n' >"$(ldd_key /usr/bin/xapp).status"
run_with $'y\ny\n\n' upgrade
assert_contains "a check that did not finish: the question" "Continue without the comparison?" "${OUT}"
assert_equal "a check that did not finish" "--python-use=unfinished" "$(python_use)"

# --- a record whose name is not a full package name: unreadable ---
new_upgrade
pkg_add xapp_SBo usr/lib64/python3.12/xapp/__init__.py
# No line of the blacklist covers the odd tag: the pre-flight asks first.
run_with $'y\n'"${ANSWERS_OK}" upgrade
assert_equal "a name the root phase would refuse: unreadable" "--python-use=unreadable" "$(python_use)"
assert_contains "a name the root phase would refuse: the root phase says so" \
	"Breakage forecast: not made (the Python data of the breakage check before the upgrade could not be read)." \
	"${OUT}"

# --- a record whose package part is empty: unreadable ---
new_upgrade
pkg_add -1-x86_64-1_csb usr/lib64/python3.12/x/__init__.py
run_with "${ANSWERS_OK}" upgrade
assert_equal "an empty package part: unreadable" "--python-use=unreadable" "$(python_use)"

# --- python3 cannot be run: the check did not finish ---
new_upgrade
printf 'exit 1\n' >"${FIXTURE}/bin/python3"
run_with $'y\ny\n\n' upgrade
assert_equal "no Python version: unfinished" "--python-use=unfinished" "$(python_use)"

# --- broken prints the same ---
new_upgrade
pkg_add xapp-3.4.3-x86_64-1_SBo usr/lib64/python3.12/xapp/__init__.py
pkg_add libpeas-1.38.1-x86_64-1_SBo usr/lib64/libpeas-1.0.so.0.3800.1
elf /usr/lib64/libpeas-1.0.so.0.3800.1 "${LIBPY312}" "libbar.so.2 => not found"
pkg_add old-1.0-x86_64-1_SBo usr/lib64/python3.11/old/__init__.py
run_cycle broken --tsv
assert_equal "broken prints the same: exit 1" 1 "${STATUS}"
assert_equal "broken prints the same" \
	"missing-lib${TAB}libpeas-1.38.1-x86_64-1_SBo${TAB}/usr/lib64/libpeas-1.0.so.0.3800.1${TAB}libbar.so.2${TAB}-${TAB}unknown
python-dir${TAB}old-1.0-x86_64-1_SBo${TAB}/usr/lib64/python3.11${TAB}python=3.12${TAB}-${TAB}unknown" "${OUT}"
assert_equal "broken prints the same: no warning" "" "${ERR}"
export BROKEN_PYUSE_FILE="${FIXTURE}/python-use"
run_cycle broken --tsv
unset BROKEN_PYUSE_FILE
assert_equal "the environment does not choose a Python file" no \
	"$([ -e "${FIXTURE}/python-use" ] && echo yes || echo no)"

finish
