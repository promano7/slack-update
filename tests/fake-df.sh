#!/bin/bash
#
# Stand-in for df in the cycle tests: "-Pk DIR" prints a header and one line
# with the free KiB taken from FAKE_DF_FREE.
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

printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf 'fake 104857600 1 %s 1%% %s\n' "${FAKE_DF_FREE:-0}" "${2:-/}"
