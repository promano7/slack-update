#!/bin/bash
#
# Tests for the man page of slack-update-tray. Its installation is tested in
# test-tray-install.sh.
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
. "${tests_dir}/../lib.sh"

: "${SLACK_UPDATE_TRAY_BUILT:?SLACK_UPDATE_TRAY_BUILT must be the path of the built slack-update-tray}"
: "${EXPECTED_VERSION:?EXPECTED_VERSION must be the version of the build}"

page=$(dirname "${SLACK_UPDATE_TRAY_BUILT}")/slack-update-tray.1
source_text=$(cat "${page}" 2>/dev/null)

assert_contains "the page names the version" \
	"slack\-update ${EXPECTED_VERSION}" "${source_text}"
assert_contains "option --version is in the page, its hyphens escaped" \
	'\-\-version' "${source_text}"
assert_equal "no unescaped -- is left" "" "$(grep -nE '(^|[^\\])--' "${page}" 2>&1)"
assert_equal "the name of a program is never written with an unescaped hyphen" "" \
	"$(grep -nvF '.\"' "${page}" 2>&1 | grep -E '(slack|SLACK|update|UPDATE)-(update|UPDATE|tray|TRAY)')"
assert_equal "no marker is left" "" "$(grep -nE '@[A-Z]+@' "${page}" 2>&1)"

if command -v groff >/dev/null 2>&1; then
	warnings=$(groff -man -ww -Tutf8 -z "${page}" 2>&1)
	assert_equal "groff reads the page" 0 "$?"
	assert_equal "groff gives no warning" "" "${warnings}"
	text=$(LC_ALL=C.UTF-8 groff -man -Tutf8 -P-c -P-b -P-u -P-o "${page}" 2>&1 |
		tr -s ' \n' ' ')
	for entry in "Check now" "Show status" "Update" "Show the running update"; do
		assert_contains "menu entry \"${entry}\" is in the rendered page" \
			"${entry}" "${text}"
	done
	# A command is never hyphenated at the end of a line, at any usual width.
	broken=""
	for width in {50..100}; do
		broken+=$(LC_ALL=C.UTF-8 groff -man -Tutf8 -P-c -P-b -P-u -P-o -rLL="${width}n" "${page}" 2>&1 |
			grep -E '(^|[^a-z])(slack|slack-[a-z-]+)‐$')
	done
	assert_equal "no command is hyphenated at the end of a line" "" "${broken}"
else
	echo "note: groff not installed, the rendered page is not checked"
fi

finish
