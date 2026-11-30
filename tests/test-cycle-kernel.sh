#!/bin/bash
#
# Tests of the kernel change detection and the GRUB check (D14), through the
# hidden test commands --kernel-records and --kernel-check of the root phase.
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

TAB=$'\t'

# new_kernel - a fresh fixture and the saved "before" list.
new_kernel() {
	cycle_fixture_new
	unset FAKE_UPDATE_GRUB_RUN
	run_root --kernel-records
	printf '%s\n' "${OUT}" >"${FIXTURE}/before"
}

# add_kernel VER - install kernel-generic-VER with its modules and initrd,
# and a grub.cfg that names it and is newer than the record.
add_kernel() {
	local ver=$1 record=kernel-generic-$1-x86_64-1
	pkg_add "${record}" "boot/vmlinuz-${ver}" "lib/modules/${ver}/"
	mkdir -p "${R}/lib/modules/${ver}"
	: >"${R}/boot/initrd-${ver}.img"
	touch -d '2026-01-01 00:00:00' "${R}/var/lib/pkgtools/packages/${record}"
	printf 'menuentry x {\n  linux /vmlinuz-%s root=/dev/sda2\n}\n' "${ver}" >"${R}/boot/grub/grub.cfg"
	touch -d '2026-01-02 00:00:00' "${R}/boot/grub/grub.cfg"
}

kernel_check() {
	run_root --kernel-check "${FIXTURE}/before"
}

grub_ran() {
	[ -e "${FAKE_UPDATE_GRUB_LOG}" ] && echo yes || echo no
}

# --- the records ---
new_kernel
assert_equal "the records name the version" \
	"kernel-generic-7.3.4-x86_64-1${TAB}7.3.4" "${OUT}"
assert_equal "the records exit 0 when the last record is not a kernel" 0 "${STATUS}"
pkg_add kernel-headers-7.3.4-x86-1 usr/include/linux/
run_root --kernel-records
assert_equal "a package without boot/vmlinuz is not a kernel record" \
	"kernel-generic-7.3.4-x86_64-1${TAB}7.3.4" "${OUT}"

# --- no change ---
new_kernel
kernel_check </dev/null
assert_equal "no change" none "${OUT}"

new_kernel
pkg_add kernel-headers-7.4.0-x86-1 usr/include/linux/
kernel_check </dev/null
assert_equal "a change in kernel-headers only" none "${OUT}"

# --- ok ---
new_kernel
add_kernel 7.4.0
kernel_check </dev/null
assert_equal "a new kernel with GRUB current" ok "${OUT}"
assert_equal "update-grub was not run" no "$(grub_ran)"

# --- stale grub.cfg ---
new_kernel
add_kernel 7.4.0
touch -d '2025-01-01 00:00:00' "${R}/boot/grub/grub.cfg"
export FAKE_UPDATE_GRUB_RUN="touch '${R}/boot/grub/grub.cfg'"
kernel_check <<<y
assert_equal "stale grub.cfg and answer y: fixed" fixed "${OUT}"
assert_equal "update-grub ran" yes "$(grub_ran)"

new_kernel
add_kernel 7.4.0
touch -d '2025-01-01 00:00:00' "${R}/boot/grub/grub.cfg"
export FAKE_UPDATE_GRUB_RUN=true
kernel_check <<<y
assert_equal "update-grub that fixes nothing: failed, naming grub.cfg" \
	"failed
${R}/boot/grub/grub.cfg is not newer than kernel-generic-7.4.0-x86_64-1" "${OUT}"

new_kernel
add_kernel 7.4.0
touch -d '2025-01-01 00:00:00' "${R}/boot/grub/grub.cfg"
export FAKE_UPDATE_GRUB_RUN="touch '${R}/boot/grub/grub.cfg'; exit 3"
kernel_check <<<y
assert_equal "update-grub exits non-zero: failed" failed "${OUT%%$'\n'*}"
assert_contains "update-grub exits non-zero: named" "update-grub failed" "${OUT}"

new_kernel
add_kernel 7.4.0
touch -d '2025-01-01 00:00:00' "${R}/boot/grub/grub.cfg"
kernel_check </dev/null
assert_equal "no answer: declined, with the point" \
	"declined
${R}/boot/grub/grub.cfg is not newer than kernel-generic-7.4.0-x86_64-1" "${OUT}"
assert_equal "declined: update-grub was not run" no "$(grub_ran)"

new_kernel
add_kernel 7.4.0
touch -d '2025-01-01 00:00:00' "${R}/boot/grub/grub.cfg"
kernel_check <<<n
assert_equal "answer n: declined" declined "${OUT%%$'\n'*}"

# --- a linux line must name the version ---
new_kernel
add_kernel 7.4.0
printf 'menuentry x {\n  initrd /initrd-7.4.0.img\n  # linux /vmlinuz-7.4.0\n}\n' >"${R}/boot/grub/grub.cfg"
touch -d '2026-01-02 00:00:00' "${R}/boot/grub/grub.cfg"
kernel_check </dev/null
assert_contains "initrd and comment lines do not count" \
	"has no linux line for 7.4.0" "${OUT}"

# --- missing modules, missing initrd, unknown version ---
new_kernel
add_kernel 7.4.0
rmdir "${R}/lib/modules/7.4.0"
kernel_check </dev/null
assert_equal "missing modules directory: failed without asking" \
	"failed
${R}/lib/modules/7.4.0 is not a directory (version 7.4.0)" "${OUT}"

new_kernel
add_kernel 7.4.0
rm "${R}/boot/initrd-7.4.0.img"
kernel_check <<<y
assert_equal "missing initrd: failed, update-grub cannot fix it" \
	"failed
${R}/boot/initrd-7.4.0.img does not exist (version 7.4.0)" "${OUT}"
assert_equal "missing initrd: update-grub was not run" no "$(grub_ran)"

new_kernel
pkg_add kernel-generic-7.4.0-x86_64-1 boot/vmlinuz-7.4.0
kernel_check </dev/null
assert_equal "no lib/modules line: failed" \
	"failed
kernel-generic-7.4.0-x86_64-1 has no lib/modules/<version>/ entry, so its version is unknown" "${OUT}"

# --- removals only ---
new_kernel
add_kernel 7.4.0
run_root --kernel-records
printf '%s\n' "${OUT}" >"${FIXTURE}/before"
pkg_remove kernel-generic-7.3.4-x86_64-1
kernel_check </dev/null
assert_equal "an old kernel removed, the remaining one is fine" ok "${OUT}"

new_kernel
pkg_remove kernel-generic-7.3.4-x86_64-1
kernel_check </dev/null
assert_equal "the last kernel removed: failed" \
	"failed
no kernel package is installed" "${OUT}"

# --- two new kernels: the worst counts ---
new_kernel
add_kernel 7.4.0
add_kernel 7.5.0
rmdir "${R}/lib/modules/7.4.0"
kernel_check </dev/null
assert_contains "the worst of two new kernels" "7.4.0 is not a directory" "${OUT}"

finish
