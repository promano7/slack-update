#!/bin/bash
#
# Regression test on a real terminal: a key typed while a Flatpak step is
# silent must not answer Flatpak's question, where Enter means yes. The run is
# the real one, with the real script, on a pseudo-terminal made by
# tests/pty-drive.py; flatpak, slackpkg and su are the fakes. The fake script
# has no terminal, so it cannot show this.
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

if ! command -v python3 >/dev/null 2>&1 || [ ! -x /usr/bin/script ]; then
	printf '# SKIP: the real-terminal test needs python3 and /usr/bin/script\n'
	finish
	exit
fi
python3 -I "${tests_dir}/pty-drive.py" /dev/null 10 -- true
if [ "$?" -eq 77 ]; then
	printf '# SKIP: the real-terminal test needs a usable pseudo-terminal\n'
	finish
	exit
fi

unset TMUX

TAB=$'\t'
REF=app/org.a.App/x86_64/stable
ENTER=$'\r'
QUESTION="Continue with the upgrade?"

# new_upgrade - a fixture in which a run ends completed, with the real script.
new_upgrade() {
	cycle_fixture_new
	export SLACK_UPDATE_SCRIPT=/usr/bin/script
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	mkdir -p "${FAKE_SLACKPKG_DIR}" "${FIXTURE}/ldd" "${FIXTURE}/bin" \
		"${R}/var/log/pkgtools/removed_packages" "${R}/usr/bin"
	RUN_STATE="${R}/var/lib/slack-update/run-state"
	USER_STATE="${XDG_STATE_HOME}/slack-update"
	{
		printf 'slackware64 aaa_base 16.0 x86_64 1 aaa_base-16.0-x86_64-1 ./slackware64/a txz\n'
		printf 'slackware64 slackpkg 16.0.1 noarch 1 slackpkg-16.0.1-noarch-1 ./slackware64/ap txz\n'
		printf 'slackware64 kernel-generic 7.3.4 x86_64 1 kernel-generic-7.3.4-x86_64-1 ./slackware64/a txz\n'
	} >"${R}/var/lib/slackpkg/pkglist"
	printf 'Slackpkg: No updated packages since last check.\n' \
		>"${FAKE_SLACKPKG_DIR}/check-updates.stdout"
	printf 'No packages match the pattern for clean-system\n' \
		>"${FAKE_SLACKPKG_DIR}/clean-system.1.stdout"
	printf 20 >"${FAKE_SLACKPKG_DIR}/clean-system.1.status"
	export FAKE_LDD_DIR="${FIXTURE}/ldd"
	printf '#!/bin/sh\necho 3.12\n' >"${FIXTURE}/bin/python3"
	chmod 755 "${FIXTURE}/bin/python3"
	export SLACK_UPDATE_PKG_DB="${R}/var/lib/pkgtools/packages"
	export SLACK_UPDATE_STOCK_LIST="${R}/var/lib/slackpkg/pkglist"
	export SLACK_UPDATE_REMOVED_DB="${R}/var/log/pkgtools/removed_packages"
	export SLACK_UPDATE_LDD="${tests_dir}/fake-ldd.sh"
	export SLACK_UPDATE_PYTHON="${FIXTURE}/bin/python3"
	pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo
	printf '\177ELF fixture\n' >"${R}/usr/bin/foo"
}

# fp_question SCOPE - the stand-in for "flatpak update --SCOPE": one pending
# ref, a query slow enough to type during it, and an update that prints
# Flatpak's question, reads one line as flatpak does, records it and exits 1
# with nothing changed.
fp_question() {
	local dir=${FAKE_FLATPAK_DIR}
	printf '%s\n' "${REF}" >"${dir}/remote-ls.$1.stdout"
	printf 1 >"${dir}/remote-ls.$1.sleep"
	printf '%s%s%s\n' "${REF}" "${TAB}" c1 >"${dir}/list.$1.stdout"
	cat >"${dir}/update.$1.run" <<EOF
printf 'Proceed with these changes to the $1 installation? [Y/n]: '
IFS= read -r answer
printf '$1=[%s]\n' "\${answer}" >>'${FIXTURE}/answers-seen'
EOF
	printf 1 >"${dir}/update.$1.status"
}

# drive LIMIT [EXPECT SEND]... - run the session part of the run on a real
# terminal; sets STATUS and OUT.
drive() {
	local limit=$1
	shift
	python3 -I "${tests_dir}/pty-drive.py" "${FIXTURE}/transcript" "${limit}" "$@" -- \
		"${SLACK_UPDATE}" upgrade --in-session
	STATUS=$?
	OUT=$(cat "${FIXTURE}/transcript")
}

# --- a key typed during the query of each step does not answer the question ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
fp_question system
fp_question user
drive 60 \
	"${QUESTION}" "y${ENTER}" \
	"==> flatpak-system" "${ENTER}" \
	"to the system installation? [Y/n]: " "n${ENTER}" \
	"==> flatpak-user" "${ENTER}" \
	"to the user installation? [Y/n]: " "n${ENTER}" \
	"Press Enter to close." "${ENTER}"
assert_equal "real terminal: the run ended by itself" 0 "${STATUS}"
assert_equal "real terminal: the keys typed early reached neither question" \
	"system=[n]"$'\n'"user=[n]" "$(cat "${FIXTURE}/answers-seen" 2>/dev/null)"
assert_equal "real terminal: the system step was declined" declined \
	"$(sed -n 's/^result_flatpak_system=//p' "${RUN_STATE}")"
assert_equal "real terminal: the user step was declined" declined \
	"$(awk -F '\t' '{ print $6 }' "${USER_STATE}/flatpak-journal" | tail -n 1)"

# --- a key held during the query: 1000 Enters queued before each step ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
fp_question system
fp_question user
printf -v HELD '%1000s' ""
HELD=${HELD// /${ENTER}}
drive 60 \
	"${QUESTION}" "y${ENTER}" \
	"==> flatpak-system" "${HELD}" \
	"to the system installation? [Y/n]: " "n${ENTER}" \
	"==> flatpak-user" "${HELD}" \
	"to the user installation? [Y/n]: " "n${ENTER}" \
	"Press Enter to close." "${ENTER}"
assert_equal "1000 Enters: the run ended by itself" 0 "${STATUS}"
assert_equal "1000 Enters: none reached either question" \
	"system=[n]"$'\n'"user=[n]" "$(cat "${FIXTURE}/answers-seen" 2>/dev/null)"
assert_equal "1000 Enters: the system step was declined" declined \
	"$(sed -n 's/^result_flatpak_system=//p' "${RUN_STATE}")"
assert_equal "1000 Enters: the user step was declined" declined \
	"$(awk -F '\t' '{ print $6 }' "${USER_STATE}/flatpak-journal" | tail -n 1)"

# --- 150 NUL bytes (Ctrl+Space) and an Enter queued before each step ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${tests_dir}/fake-flatpak.sh"
export FAKE_FLATPAK_DIR="${FIXTURE}/fp"
mkdir -p "${FAKE_FLATPAK_DIR}"
fp_question system
fp_question user
printf -v NULS '%150s' ""
NULS=${NULS// /^@}${ENTER}
drive 60 \
	"${QUESTION}" "y${ENTER}" \
	"==> flatpak-system" "${NULS}" \
	"to the system installation? [Y/n]: " "n${ENTER}" \
	"==> flatpak-user" "${NULS}" \
	"to the user installation? [Y/n]: " "n${ENTER}" \
	"Press Enter to close." "${ENTER}"
assert_equal "NUL bytes: the run ended by itself" 0 "${STATUS}"
assert_equal "NUL bytes: none reached either question" \
	"system=[n]"$'\n'"user=[n]" "$(cat "${FIXTURE}/answers-seen" 2>/dev/null)"
assert_equal "NUL bytes: the system step was declined" declined \
	"$(sed -n 's/^result_flatpak_system=//p' "${RUN_STATE}")"
assert_equal "NUL bytes: the user step was declined" declined \
	"$(awk -F '\t' '{ print $6 }' "${USER_STATE}/flatpak-journal" | tail -n 1)"

# --- without Flatpak the same key stays queued, for the last question ---
new_upgrade
export SLACK_UPDATE_FLATPAK="${FIXTURE}/no-such-flatpak"
unset FAKE_FLATPAK_DIR
drive 30 \
	"${QUESTION}" "y${ENTER}" \
	"==> kernel and bootloader check" "${ENTER}"
assert_equal "no Flatpak: nothing discarded the key, which closed the run" 0 "${STATUS}"
assert_equal "no Flatpak: nothing is said about it" 0 \
	"$(printf '%s\n' "${OUT}" | grep -ci flatpak)"

finish
