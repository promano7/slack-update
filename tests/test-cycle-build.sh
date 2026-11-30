#!/bin/bash
#
# Tests for building and installing the two scripts.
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
: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"
: "${EXPECTED_VERSION:?EXPECTED_VERSION must be the version being built}"

output=$("${SLACK_UPDATE_ROOT_PHASE_BUILT}" --version 2>&1)
status=$?
assert_equal "root phase --version exits 0" 0 "${status}"
assert_equal "root phase --version prints name and version" \
	"slack-update-root ${EXPECTED_VERSION}" "${output}"

"${SLACK_UPDATE_ROOT_PHASE_BUILT}" >/dev/null 2>&1
assert_equal "root phase without argument exits 64" 64 "$?"

"${SLACK_UPDATE_ROOT_PHASE_BUILT}" --no-such-option >/dev/null 2>&1
assert_equal "root phase with an unknown argument exits 64" 64 "$?"

for built in "${SLACK_UPDATE}" "${SLACK_UPDATE_ROOT_PHASE_BUILT}"; do
	name=$(basename "${built}")
	for marker in '@CYCLE_COMMON@' '@ELILO_COMMON@' '@VERSION@' '@LIBEXECDIR@'; do
		if grep -qF -- "${marker}" "${built}"; then found=yes; else found=no; fi
		assert_equal "${name} has no ${marker} left" no "${found}"
	done
	if grep -qF cycle_common_loaded "${built}"; then found=yes; else found=no; fi
	assert_equal "${name} contains the common code" yes "${found}"
done

if grep -qF 'CYCLE_ROOT_PHASE="/usr/libexec/slack-update/slack-update-root"' \
	"${SLACK_UPDATE}"; then found=yes; else found=no; fi
assert_equal "front end names the installed root phase" yes "${found}"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
installed="${tmp}/usr/libexec/slack-update/slack-update-root"
make -s -C "${root}" install DESTDIR="${tmp}" >/dev/null 2>&1
assert_equal "make install creates the root phase" yes \
	"$([ -f "${installed}" ] && echo yes || echo no)"
assert_equal "installed root phase has mode 755" 755 \
	"$(stat -c %a "${installed}" 2>/dev/null)"
make -s -C "${root}" uninstall DESTDIR="${tmp}" >/dev/null 2>&1
assert_equal "make uninstall removes the root phase" no \
	"$([ -e "${installed}" ] && echo yes || echo no)"
assert_equal "make uninstall removes the empty directory" no \
	"$([ -e "${tmp}/usr/libexec/slack-update" ] && echo yes || echo no)"
rm -rf "${tmp}"

finish
