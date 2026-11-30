# Test helpers for slack-update. Sourced by every tests/test-*.sh file.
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

# No test may see the graphical session of the developer who runs it: the front
# end passes --graphical to the root phase when either variable is set. A test
# that wants a graphical session sets one for its own run.
unset DISPLAY WAYLAND_DISPLAY

# No test may reach the network. git and rsync are wrapped (tests/net-guard,
# first on PATH): a call that names a remote other than a file:// URL or a
# local path is refused and recorded in NET_GUARD_LOG, and finish fails the
# test file for it. GIT_ALLOW_PROTOCOL keeps git itself to local repositories
# for what the wrapper does not see (a remote of a checkout's configuration).
if [ -z "${NET_GUARD_GIT:-}" ]; then
	NET_GUARD_GIT=$(command -v git) || NET_GUARD_GIT=/usr/bin/git
	NET_GUARD_RSYNC=$(command -v rsync) || NET_GUARD_RSYNC=/usr/bin/rsync
	export NET_GUARD_GIT NET_GUARD_RSYNC
	PATH=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/net-guard:${PATH}
	export PATH
fi
export NET_GUARD_LOG=${TMPDIR:-/tmp}/slack-update-net-guard.$$
rm -f "${NET_GUARD_LOG}"
export GIT_ALLOW_PROTOCOL=file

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

# supported_system ROOT - the files below ROOT that the gate of the cycle reads,
# as on a tested system: -current, its mirror, GRUB on EFI and plain slackpkg.
supported_system() {
	mkdir -p "$1/etc/slackpkg" "$1/boot/grub" "$1/boot/efi/EFI/GRUB" \
		"$1/usr/libexec/slackpkg/functions.d"
	printf 'VERSION_ID=16.0\nVERSION_CODENAME=current\n' >"$1/etc/os-release"
	printf 'https://mirrors.slackware.com/slackware/slackware64-current/\n' \
		>"$1/etc/slackpkg/mirrors"
	: >"$1/boot/grub/grub.cfg"
	: >"$1/boot/efi/EFI/GRUB/grubx64.efi"
}

# net_guard_check - one check that no command of the test file was refused
# by the network guard; the record is removed.
net_guard_check() {
	if [ -s "${NET_GUARD_LOG}" ]; then
		fail "no test reaches the network" "refused: $(tr '\n' ';' <"${NET_GUARD_LOG}")"
	else
		pass "no test reaches the network"
	fi
	rm -f "${NET_GUARD_LOG}"
}

# finish - check the network guard, print the totals and set the exit status
# of the test file.
finish() {
	net_guard_check
	printf '# %d checks, %d failed\n' "${TESTS_RUN}" "${TESTS_FAILED}"
	[ "${TESTS_FAILED}" -eq 0 ]
}
