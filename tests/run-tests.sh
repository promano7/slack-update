#!/bin/bash
#
# Runs every tests/test-*.sh file and fails if any of them fails.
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

tests_dir=${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
failed_files=0
found_files=0

for test_file in "${tests_dir}"/test-*.sh; do
	[ -e "${test_file}" ] || continue
	found_files=$((found_files + 1))
	printf '# %s\n' "$(basename "${test_file}")"
	if ! bash "${test_file}"; then
		failed_files=$((failed_files + 1))
	fi
done

if [ "${found_files}" -eq 0 ]; then
	echo "run-tests: no test files found in ${tests_dir}" >&2
	exit 1
fi

if [ "${failed_files}" -ne 0 ]; then
	echo "run-tests: ${failed_files} of ${found_files} test files failed" >&2
	exit 1
fi

echo "run-tests: all ${found_files} test files passed"
