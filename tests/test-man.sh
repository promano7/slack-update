#!/bin/bash
#
# Tests for the man page of slack-update: its content against --help, its
# roff, and its installation, always under a DESTDIR.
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

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

: "${SLACK_UPDATE:?SLACK_UPDATE must be the path of the built slack-update}"
: "${EXPECTED_VERSION:?EXPECTED_VERSION must be the version being built}"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
page=$(dirname "${SLACK_UPDATE}")/slack-update.1
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT

# yes_no COMMAND... - print yes when the command succeeds, else no.
yes_no() {
	if "$@" >/dev/null 2>&1; then echo yes; else echo no; fi
}

assert_equal "the page is built" yes "$(yes_no test -f "${page}")"
source_text=$(cat "${page}" 2>/dev/null)

# run_make ARG... - run make here without the variables that the make of this
# test was called with, such as MANDIR=...
run_make() {
	env -u MAKEFLAGS -u MAKEOVERRIDES make -s -C "${root}" "$@" >/dev/null 2>&1
}

# The names that the program itself gives.
help=$("${SLACK_UPDATE}" --help)
mapfile -t commands < <(awk '/^Commands:/{f=1;next} /^$/{f=0} f && /^  [a-z]/{print $1}' <<<"${help}" | sort -u)
mapfile -t options < <(grep -oE -- '--[a-z-]+|-[hV]\b' <<<"${help}" | sort -u)
assert_equal "commands were read from --help" yes "$(yes_no test "${#commands[@]}" -ge 6)"
assert_equal "options were read from --help" yes "$(yes_no test "${#options[@]}" -ge 7)"

for option in "${options[@]}"; do
	# Whole words: -h is also in --help.
	assert_equal "option ${option} is in the page, its hyphens escaped" yes \
		"$(yes_no grep -qE -- "(^|[ ,])${option//-/\\\\-}([ ,\"]|\$)" <<<"${source_text}")"
done
assert_equal "no unescaped -- is left" "" "$(grep -nE '(^|[^\\])--' "${page}" 2>&1)"
assert_equal "the name of a program is never written with an unescaped hyphen" "" \
	"$(grep -nvF '.\"' "${page}" 2>&1 | grep -E '(slack|SLACK|update|UPDATE)-(update|UPDATE|tray|TRAY)')"
assert_equal "no marker is left" "" "$(grep -nE '@[A-Z]+@' "${page}" 2>&1)"
assert_contains "the page names the version" \
	"slack\-update ${EXPECTED_VERSION}" "${source_text}"

if command -v groff >/dev/null 2>&1; then
	warnings=$(groff -man -ww -Tutf8 -z "${page}" 2>&1)
	assert_equal "groff reads the page" 0 "$?"
	assert_equal "groff gives no warning" "" "${warnings}"
	text=$(LC_ALL=C.UTF-8 groff -man -Tutf8 -P-c -P-b -P-u -P-o "${page}" 2>&1)
	# One entry of the section COMMANDS starts with the name of the command;
	# the names are also headings under EXIT STATUS.
	entries=$(awk '/^[A-Z]/{f=($1 == "COMMANDS")} f' <<<"${text}")
	for command in "${commands[@]}"; do
		assert_equal "command ${command} has an entry" yes \
			"$(yes_no grep -qE "^ +${command}( |\$)" <<<"${entries}")"
	done
	for option in "${options[@]}"; do
		assert_equal "option ${option} is in the rendered page" yes \
			"$(yes_no grep -qE -- "(^|[ ,[])${option}([] ,]|\$)" <<<"${text}")"
	done
	# A command is never hyphenated at the end of a line, at any usual width.
	broken=""
	for width in {50..100}; do
		broken+=$(LC_ALL=C.UTF-8 groff -man -Tutf8 -P-c -P-b -P-u -P-o -rLL="${width}n" "${page}" 2>&1 |
			grep -E '(^|[^a-z])(slack|slack-[a-z-]+)‐$')
	done
	assert_equal "no command is hyphenated at the end of a line" "" "${broken}"
	assert_contains "the rendered page names the version" \
		"slack-update ${EXPECTED_VERSION}" "${text}"
else
	echo "note: groff not installed, the rendered page is not checked"
fi

# Other directories than the default ones.
run_make BUILD_DIR="${tmp}/b" LIBEXECDIR=/opt/lx SYSCONFDIR=/opt/etc \
	"${tmp}/b/slack-update.1"
other=$(cat "${tmp}/b/slack-update.1" 2>/dev/null)
# The page escapes the hyphens of a path; they are put back to compare.
other=${other//\\-/-}
assert_contains "another LIBEXECDIR is named" \
	/opt/lx/slack-update/slack-update-root "${other}"
assert_contains "another SYSCONFDIR is named" \
	/opt/etc/xdg/autostart/slack-update-watch.desktop "${other}"
assert_equal "the default LIBEXECDIR is not named then" no \
	"$(yes_no grep -qF /usr/libexec <<<"${other}")"

# Installation.
man1=${tmp}/dest/usr/man/man1
run_make install DESTDIR="${tmp}/dest"
assert_equal "make install: mode of the page" 644 \
	"$(stat -c %a "${man1}/slack-update.1" 2>/dev/null)"
assert_equal "make install: the built page" yes \
	"$(yes_no cmp "${page}" "${man1}/slack-update.1")"
assert_equal "make install: only this page" slack-update.1 \
	"$(ls "${man1}" 2>/dev/null)"
mkdir -p "${man1}"
: >"${man1}/slack-update-tray.1"
run_make uninstall DESTDIR="${tmp}/dest"
assert_equal "make uninstall: keeps the page of the tray" slack-update-tray.1 \
	"$(ls "${man1}")"

finish
