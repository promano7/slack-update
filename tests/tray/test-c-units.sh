#!/bin/bash
#
# Runs every C test program built into $TRAY_TEST_BIN.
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

: "${TRAY_TEST_BIN:?TRAY_TEST_BIN must be the directory of the built C tests}"

failed=0
for test_bin in "${TRAY_TEST_BIN}"/test_*; do
	[ -x "${test_bin}" ] || continue
	printf '# %s\n' "$(basename "${test_bin}")"
	"${test_bin}" || failed=$((failed + 1))
done

[ "${failed}" -eq 0 ]
