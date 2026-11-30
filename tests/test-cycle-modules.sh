#!/bin/bash
#
# Tests of the record of the SBo kernel-module packages to rebuild after a
# restart, written by the root phase at the end of a run (the run-state keys
# modules_kernels and modules_packages).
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
. "${tests_dir}/lib.sh"
# shellcheck source=tests/cycle-fixture.sh
. "${tests_dir}/cycle-fixture.sh"

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

OLD_TOP="Thu Nov 12 20:00:00 UTC 2026"
NEW_ENTRY="a/foo-1.1-x86_64-1.txz:  Upgraded."

# program SUB EXT CONTENT - write a file of the programmed fake slackpkg.
program() {
	printf '%s' "$3" >"${FAKE_SLACKPKG_DIR}/$1.$2"
}

# next_run - program a new fake slackpkg for a run that ends completed: update
# is confirmed by check-updates and brings one ChangeLog entry, every package
# step does nothing, and the guard finds nothing to remove.
next_run() {
	export FAKE_SLACKPKG_DIR="${FIXTURE}/fake"
	rm -rf "${FAKE_SLACKPKG_DIR}"
	mkdir -p "${FAKE_SLACKPKG_DIR}"
	program check-updates stdout $'Slackpkg: No updated packages since last check.\n'
	program update run "{ printf 'Fri Nov 13 20:00:00 UTC 2026\\n%s\\n+----+\\n' '${NEW_ENTRY}'
cat '${CHANGELOG}'; } >'${FIXTURE}/cl.tmp' && mv '${FIXTURE}/cl.tmp' '${CHANGELOG}'"
	program clean-system.1 stdout $'Looking for packages to remove. Please wait... DONE\n\nNo packages match the pattern for clean-system\n'
	program clean-system.1 status 20
}

# new_run - a fresh fixture running kernel 7.3.5, with that kernel installed
# and the package foo, built with _SBo for it. The first line of the ChangeLog
# is old, so that the run sees a new ChangeLog.
new_run() {
	cycle_fixture_new
	unset FAKE_CLOCK_FILE FAKE_UPDATE_GRUB_RUN
	PKGS="${R}/var/lib/pkgtools/packages"
	STATE="${R}/var/lib/slack-update/run-state"
	CHANGELOG="${R}/var/lib/slackpkg/ChangeLog.txt"
	BLACKLIST="${R}/etc/sbopkg/blacklist"
	printf 'a aaa_base 16.0 x86_64 1 aaa_base-16.0-x86_64-1 ./a txz\n' \
		>"${R}/var/lib/slackpkg/pkglist"
	printf '%s\na/old-1.0-x86_64-1.txz:  Upgraded.\n+----+\n' "${OLD_TOP}" >"${CHANGELOG}"
	pkg_remove kernel-generic-7.3.4-x86_64-1
	rmdir "${R}/lib/modules/7.3.4"
	mkdir -p "${R}/lib/modules/7.3.5" "${R}/etc/sbopkg"
	: >"${BLACKLIST}"
	: >"${R}/boot/vmlinuz-7.3.5"
	: >"${R}/boot/initrd-7.3.5.img"
	printf 'linux /vmlinuz-7.3.5 root=/dev/sda2\n' >"${R}/boot/grub/grub.cfg"
	pkg_add kernel-generic-7.3.5-x86_64-1 boot/vmlinuz-7.3.5 lib/modules/7.3.5/
	touch -d '2026-01-01 00:00:00' "${PKGS}/kernel-generic-7.3.5-x86_64-1"
	touch -d '2026-01-02 00:00:00' "${R}/boot/grub/grub.cfg"
	export FAKE_UNAME_R=7.3.5
	pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.5/ lib/modules/7.3.5/extra/foo.ko
	next_run
}

# kernel_step VER - the text of a fake step that replaces the kernel by
# kernel-generic-VER, with its initrd and a grub.cfg newer than the record.
kernel_step() {
	local ver=$1 record="${PKGS}/kernel-generic-$1-x86_64-1"
	printf "rm -f '%s'/kernel-generic-*\n" "${PKGS}"
	printf "printf 'PACKAGE NAME:  x\\\\nFILE LIST:\\\\nboot/vmlinuz-%s\\\\nlib/modules/%s/\\\\n' >'%s'\n" \
		"${ver}" "${ver}" "${record}"
	printf "mkdir -p '%s/lib/modules/%s'\n" "${R}" "${ver}"
	printf ": >'%s/boot/initrd-%s.img'\n" "${R}" "${ver}"
	printf "touch -d '2026-01-01 00:00:00' '%s'\n" "${record}"
	printf "printf 'linux /vmlinuz-%s root=/dev/sda2\\\\n' >'%s/boot/grub/grub.cfg'\n" "${ver}" "${R}"
	printf "touch -d '2026-01-02 00:00:00' '%s/boot/grub/grub.cfg'\n" "${R}"
}

# restart_to VER - the machine restarts into kernel VER: the fake uname says
# so, and the grub.cfg names it.
restart_to() {
	export FAKE_UNAME_R=$1
	printf 'linux /vmlinuz-%s root=/dev/sda2\n' "$1" >"${R}/boot/grub/grub.cfg"
	touch -d '2026-01-02 00:00:00' "${R}/boot/grub/grub.cfg"
}

# run - one run with the answer "y" to the ChangeLog question.
run() {
	printf 'y\n' >"${FIXTURE}/answers"
	run_root run <"${FIXTURE}/answers"
}

# state_get KEY - the value of KEY in run-state.
state_get() {
	[ -f "${STATE}" ] || return 0
	sed -n "s/^$1=//p" "${STATE}"
}

# record - the two keys of the record, on one line, "-" for an absent one.
record() {
	local kernels packages
	kernels=$(state_get modules_kernels)
	packages=$(state_get modules_packages)
	printf '%s %s\n' "${kernels:--}" "${packages:--}"
}

# upgrade_run - a run that upgrades the kernel from 7.3.5 to 7.3.6.
upgrade_run() {
	program upgrade-all run "$(kernel_step 7.3.6)"
	run
}

# --- a run that upgrades the kernel ---
new_run
upgrade_run
assert_equal "a kernel upgraded: restart needed" 1 "$(state_get restart_needed)"
assert_equal "a kernel upgraded: the record" "7.3.6 foo" "$(record)"

# --- a restart pending from an earlier run ---
new_run
pkg_remove kernel-generic-7.3.5-x86_64-1
pkg_add kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-7.3.6 lib/modules/7.3.6/
run
assert_equal "a restart pending from an earlier run: no restart in this run" 0 "$(state_get restart_needed)"
assert_equal "a restart pending from an earlier run: the record" "7.3.6 foo" "$(record)"

# --- no module package, a blacklisted one ---
new_run
pkg_remove foo-1.0-x86_64-1_SBo
pkg_add bar-1.0-x86_64-1_SBo usr/bin/bar
upgrade_run
assert_equal "no module package: both keys absent" "- -" "$(record)"
assert_equal "no module package: the keys are not in the file" 0 \
	"$(grep -c '^modules_' "${STATE}")"

new_run
printf 'foo\n' >"${BLACKLIST}"
upgrade_run
assert_equal "a blacklisted module package: both keys absent" "- -" "$(record)"

new_run
pkg_remove foo-1.0-x86_64-1_SBo
pkg_add foo-1.0-x86_64-1 usr/bin/foo lib/modules/7.3.5/extra/foo.ko
upgrade_run
assert_equal "a module package without the _SBo tag: both keys absent" "- -" "$(record)"

# --- no restart pending ---
new_run
run
assert_equal "no restart pending: both keys absent" "- -" "$(record)"

# --- after the restart ---
new_run
upgrade_run
restart_to 7.3.6
next_run
run
assert_equal "after the restart, foo unchanged: the record is kept" "7.3.6 foo" "$(record)"

next_run
pkg_add foo-1.0-x86_64-2_SBo usr/bin/foo lib/modules/7.3.6/ lib/modules/7.3.6/extra/foo.ko
pkg_remove foo-1.0-x86_64-1_SBo
run
assert_equal "after the restart, foo rebuilt for 7.3.6: the record is emptied" "- -" "$(record)"

new_run
upgrade_run
restart_to 7.3.6
next_run
pkg_add foo-1.0-x86_64-2_SBo usr/bin/foo
pkg_remove foo-1.0-x86_64-1_SBo
run
assert_equal "after the restart, foo rebuilt without modules: emptied" "- -" "$(record)"

new_run
upgrade_run
restart_to 7.3.6
next_run
pkg_remove foo-1.0-x86_64-1_SBo
run
assert_equal "after the restart, foo removed: emptied" "- -" "$(record)"

# --- a run that fails keeps the record ---
new_run
upgrade_run
restart_to 7.3.6
next_run
program update stdout $'Error downloading from https://x/ChangeLog.txt\n'
program check-updates stdout $'Slackpkg: Updated packages are available since last check.\n'
run
assert_equal "a run that fails at update: exit 2" 2 "${STATUS}"
assert_equal "a run that fails at update: the record is kept" "7.3.6 foo" "$(record)"

# --- a kernel name that is a prefix of another ---
new_run
pkg_remove kernel-generic-7.3.5-x86_64-1
pkg_add kernel-generic-smp-7.3.6_smp-x86_64-1 boot/vmlinuz-7.3.6-smp lib/modules/7.3.6-smp/
pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.6/extra/foo.ko
run
assert_equal "foo has modules for 7.3.6, not for 7.3.6-smp: still listed" \
	"7.3.6-smp foo" "$(record)"

# --- a fallback kernel kept installed ---
# foo has modules for the new kernel already, but none for the older one.
new_run
pkg_add kernel-fallback-7.2.0-x86_64-1 boot/vmlinuz-7.2.0 lib/modules/7.2.0/
pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.6/extra/foo.ko
upgrade_run
assert_equal "a fallback kernel: foo lacks modules for it only: no record" "- -" "$(record)"

new_run
pkg_add kernel-fallback-7.2.0-x86_64-1 boot/vmlinuz-7.2.0 lib/modules/7.2.0/
upgrade_run
assert_equal "a fallback kernel: only the newer kernel is recorded" "7.3.6 foo" "$(record)"

# --- a kernel taken back to an older one ---
new_run
pkg_remove kernel-generic-7.3.5-x86_64-1
pkg_add kernel-generic-7.3.4-x86_64-1 boot/vmlinuz-7.3.4 lib/modules/7.3.4/
run
assert_equal "only an older kernel is installed: it is recorded" "7.3.4 foo" "$(record)"

# --- several new kernels ---
# bar has modules for both, foo for one of them, baz for none.
several() {
	new_run
	pkg_remove kernel-generic-7.3.5-x86_64-1
	pkg_add kernel-generic-7.3.6-x86_64-1 boot/vmlinuz-7.3.6 lib/modules/7.3.6/
	pkg_add kernel-next-7.4.0-x86_64-1 boot/vmlinuz-7.4.0 lib/modules/7.4.0/
	pkg_add foo-1.0-x86_64-1_SBo usr/bin/foo lib/modules/7.3.6/extra/foo.ko
	pkg_add bar-1.0-x86_64-1_SBo lib/modules/7.3.6/extra/bar.ko lib/modules/7.4.0/extra/bar.ko
	pkg_add baz-1.0-x86_64-1_SBo lib/modules/7.3.5/extra/baz.ko
	run
}
several
assert_equal "several kernels: the record" "7.3.6 7.4.0 baz foo" "$(record)"
restart_to 7.3.6
next_run
run
assert_equal "several kernels, restart to one: what lacks it" "7.3.6 7.4.0 baz" "$(record)"
several
restart_to 7.4.0
next_run
run
assert_equal "several kernels, restart to the other: what lacks it" "7.3.6 7.4.0 baz foo" "$(record)"

finish
