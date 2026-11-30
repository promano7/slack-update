#!/bin/bash
#
# Stand-in for update-grub in the cycle tests: logs the call to
# FAKE_UPDATE_GRUB_LOG and runs the bash command FAKE_UPDATE_GRUB_RUN when set and exits with its code.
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

printf 'update-grub %s\n' "$*" >>"${FAKE_UPDATE_GRUB_LOG:-/dev/null}"
if [ -n "${FAKE_UPDATE_GRUB_RUN:-}" ]; then
	bash -c "${FAKE_UPDATE_GRUB_RUN}"
	exit $?
fi
exit 0
