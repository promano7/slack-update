# Test helpers for slack-update. Sourced by every tests/test-*.sh file.
#
# Copyright (C) 2026 promano7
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

# No test may see the graphical session of the developer who runs it: the front
# end passes --graphical to the root phase when either variable is set. A test
# that wants a graphical session sets one for its own run.
unset DISPLAY WAYLAND_DISPLAY

TESTS_RUN=0
TESTS_FAILED=0

# pass NAME
pass() {
	TESTS_RUN=$((TESTS_RUN + 1))
	printf 'ok - %s\n' "$1"
}

# fail NAME DETAIL
fail() {
	TESTS_RUN=$((TESTS_RUN + 1))
	TESTS_FAILED=$((TESTS_FAILED + 1))
	printf 'not ok - %s\n' "$1"
	printf '    %s\n' "$2"
}

# assert_equal NAME EXPECTED ACTUAL
assert_equal() {
	if [ "$2" = "$3" ]; then
		pass "$1"
	else
		fail "$1" "expected '$2', got '$3'"
	fi
}

# assert_contains NAME NEEDLE HAYSTACK
assert_contains() {
	case "$3" in
	*"$2"*) pass "$1" ;;
	*) fail "$1" "expected text containing '$2', got '$3'" ;;
	esac
}

# finish - print the totals and set the exit status of the test file.
finish() {
	printf '# %d checks, %d failed\n' "${TESTS_RUN}" "${TESTS_FAILED}"
	[ "${TESTS_FAILED}" -eq 0 ]
}
