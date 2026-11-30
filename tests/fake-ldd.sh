#!/bin/bash
#
# Stand-in for ldd in the tests of "slack-update broken". For a file, it
# prints and exits with what tests/broken-fixture.sh (fixture_ldd) stored for
# it in FAKE_LDD_DIR; for any other file it prints one resolved library and
# exits 0.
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

key=${1//\//_}
dir=${FAKE_LDD_DIR:?FAKE_LDD_DIR must be set}

# A test can run a script first, to change the world in the middle of a scan.
[ -f "${dir}/${key}.run" ] && bash "${dir}/${key}.run"

if [ -f "${dir}/${key}.out" ]; then
	cat "${dir}/${key}.out"
else
	printf '\tlinux-vdso.so.1 (0x00007ffc00000000)\n'
fi

status=0
[ -f "${dir}/${key}.status" ] && status=$(cat "${dir}/${key}.status")
exit "${status}"
