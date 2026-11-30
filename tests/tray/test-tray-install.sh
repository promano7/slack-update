#!/bin/bash
#
# Tests for make install-tray and make uninstall-tray, always under a DESTDIR.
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

repo=$(cd "${tests_dir}/../.." && pwd)

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

icons="running available failed none unknown"
tray_dest="${work}/tray"
other_dest="${work}/other"
mkdir -p "${tray_dest}" "${other_dest}"

# run_make ARG... - run make here without the variables that the make of this
# test was called with, such as MANDIR=...
run_make() { env -u MAKEFLAGS -u MAKEOVERRIDES make -C "${repo}" "$@"; }

# mode_of FILE - the octal mode.
mode_of() { stat -c %a "$1"; }

if ! run_make install-tray DESTDIR="${tray_dest}" >"${work}/out" 2>&1; then
	fail "make install-tray succeeds"
	cat "${work}/out"
fi

check_file() {
	assert_equal "installed ${1#"${tray_dest}"}: mode" "$2" \
		"$([ -f "$1" ] && mode_of "$1" || echo missing)"
}
check_file "${tray_dest}/usr/bin/slack-update-tray" 755
check_file "${tray_dest}/usr/libexec/slack-update/slack-update-terminal" 755
check_file "${tray_dest}/etc/xdg/autostart/slack-update-tray.desktop" 644
check_file "${tray_dest}/usr/man/man1/slack-update-tray.1" 644
for icon in ${icons}; do
	check_file "${tray_dest}/usr/share/icons/hicolor/scalable/status/slack-update-${icon}.svg" 644
done

entry="${tray_dest}/etc/xdg/autostart/slack-update-tray.desktop"
assert_contains "entry: Exec" "Exec=slack-update-tray" "$(cat "${entry}" 2>/dev/null)"
if command -v desktop-file-validate >/dev/null 2>&1; then
	desktop-file-validate "${entry}" >"${work}/dfv" 2>&1
	assert_equal "entry: desktop-file-validate passes" 0 "$?"
else
	echo "note: desktop-file-validate not installed, entry not validated"
fi
if command -v xmllint >/dev/null 2>&1; then
	for icon in ${icons}; do
		xmllint --noout "${tray_dest}/usr/share/icons/hicolor/scalable/status/slack-update-${icon}.svg" 2>"${work}/xml"
		assert_equal "icon ${icon}: well-formed" 0 "$?"
	done
else
	echo "note: xmllint not installed, icons not checked"
fi
# shared-mime-info finds an SVG by "<svg" in its first 256 bytes (or a
# DOCTYPE there); gdk-pixbuf picks its loader by that type, so an icon whose
# "<svg" comes later is not loaded and the tray shows an empty space.
for icon in ${icons}; do
	head -c 256 "${tray_dest}/usr/share/icons/hicolor/scalable/status/slack-update-${icon}.svg" \
		2>/dev/null | grep -q '<svg'
	assert_equal "icon ${icon}: <svg in the first 256 bytes" 0 "$?"
done

# The plain install leaves the tray out.
run_make install DESTDIR="${other_dest}" >"${work}/out2" 2>&1
assert_equal "plain install has no tray binary" "" \
	"$(find "${other_dest}" \( -name 'slack-update-tray*' -o -name 'slack-update-terminal' -o -name 'slack-update-*.svg' \) | sort)"

# The root phase of make install shares the libexec directory.
run_make install-tray DESTDIR="${other_dest}" >/dev/null 2>&1
run_make uninstall-tray DESTDIR="${other_dest}" >/dev/null 2>&1
assert_equal "uninstall-tray keeps a libexec directory that is not empty" \
	"slack-update-root" \
	"$(ls "${other_dest}/usr/libexec/slack-update" 2>/dev/null)"
assert_equal "uninstall-tray keeps the page of the command" \
	"slack-update.1" \
	"$(ls "${other_dest}/usr/man/man1" 2>/dev/null)"

run_make uninstall-tray DESTDIR="${tray_dest}" >"${work}/out3" 2>&1
assert_equal "uninstall-tray succeeds" 0 "$?"
assert_equal "uninstall-tray leaves directories only" "" \
	"$(find "${tray_dest}" ! -type d)"

finish
