#!/bin/bash
#
# Tests of the gate: installed release, mirror release, bootloader and
# slackpkg variant against the support table.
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
# shellcheck source=tests/elilo-fixture.sh
. "${tests_dir}/elilo-fixture.sh"
# shellcheck source=src/cycle-common.sh
. "${tests_dir}/../src/cycle-common.sh"
# shellcheck source=src/elilo-common.sh
. "${tests_dir}/../src/elilo-common.sh"

: "${SLACK_UPDATE_ROOT_PHASE_BUILT:?SLACK_UPDATE_ROOT_PHASE_BUILT must be the built slack-update-root}"

# gate - run the gate in the root phase; sets OUT, ERR and STATUS.
gate() {
	run_root --gate
}

# fresh - a new fixture, with the cycle configuration read from it.
fresh() {
	cycle_fixture_new
	cycle_config
}

# Split of package records.
cycle_pkg_split gst-plugins-base-1.26.0-x86_64-1
assert_equal "split name" gst-plugins-base "${PK_NAME}"
assert_equal "split version" 1.26.0 "${PK_VERSION}"
assert_equal "split arch" x86_64 "${PK_ARCH}"
assert_equal "split build" 1 "${PK_BUILD}"
assert_equal "split stock tag is empty" "" "${PK_TAG}"
cycle_pkg_split kernel-generic-7.3.4-x86_64-1
assert_equal "split kernel name" kernel-generic "${PK_NAME}"
assert_equal "split kernel version" 7.3.4 "${PK_VERSION}"
assert_equal "split kernel arch" x86_64 "${PK_ARCH}"
assert_equal "split kernel build" 1 "${PK_BUILD}"
assert_equal "split kernel tag is empty" "" "${PK_TAG}"
cycle_pkg_split foo-1.0-x86_64-1_SBo2
assert_equal "split tagged build" 1_SBo2 "${PK_BUILD}"
assert_equal "split tag" _SBo2 "${PK_TAG}"

# The fixture passes.
fresh
gate
assert_equal "fixture passes the gate" 0 "${STATUS}"
assert_equal "fixture gate prints nothing" "" "${OUT}"
assert_equal "fixture release" current "$(cycle_installed_release)"
assert_equal "fixture bootloader" grub-efi "$(cycle_bootloader)"
assert_equal "fixture variant" plain "$(cycle_variant)"

# The gate command is a test command.
env -u SLACK_UPDATE_TEST_MODE "${SLACK_UPDATE_ROOT_PHASE_BUILT}" --gate >/dev/null 2>&1
assert_equal "gate command is refused without test mode" 3 "$?"

# Installed release.
fresh
printf 'VERSION_CODENAME=stable\nVERSION_ID="16.0"\n' >"${R}/etc/os-release"
assert_equal "stable gives the version id" 16.0 "$(cycle_installed_release)"
gate
assert_equal "stable release is refused" 1 "${STATUS}"
assert_contains "refusal names release 16.0" "release is 16.0" "${OUT}"
fresh
printf 'VERSION_ID=16.0\n' >"${R}/etc/os-release"
assert_equal "missing codename gives an empty release" "" "$(cycle_installed_release)"
gate
assert_equal "missing codename is refused" 1 "${STATUS}"
assert_contains "refusal says unknown release" "installed release is unknown" "${OUT}"
fresh
rm "${R}/etc/os-release"
assert_equal "missing os-release gives an empty release" "" "$(cycle_installed_release)"

# Mirror release.
fresh
printf 'https://example.org/slackware/slackware64-16.0/\n' >"${R}/etc/slackpkg/mirrors"
gate
assert_equal "16.0 mirror is refused" 1 "${STATUS}"
assert_contains "refusal names mirror release 16.0" "mirror release is 16.0" "${OUT}"
fresh
printf '# old\n\n  https://example.org/slackware64-current/  \n' >"${R}/etc/slackpkg/mirrors"
assert_equal "mirror line is trimmed" "https://example.org/slackware64-current/" \
	"$(cycle_mirror_lines)"
assert_equal "trimmed mirror gives current" current \
	"$(cycle_mirror_release "$(cycle_mirror_lines)")"
gate
assert_equal "trimmed mirror passes" 0 "${STATUS}"
fresh
printf 'https://example.org/slackware64-current\n' >"${R}/etc/slackpkg/mirrors"
assert_equal "mirror without slash gets one" "https://example.org/slackware64-current/" \
	"$(cycle_mirror_lines)"
assert_equal "mirror without slash gives current" current \
	"$(cycle_mirror_release "$(cycle_mirror_lines)")"
gate
assert_equal "mirror without slash passes" 0 "${STATUS}"
fresh
printf 'https://example.org/slackware64-current///\n' >"${R}/etc/slackpkg/mirrors"
assert_equal "several slashes become one" "https://example.org/slackware64-current/" \
	"$(cycle_mirror_lines)"
fresh
printf 'https://a/slackware64-current/\nhttps://b/slackware64-current/\n' \
	>"${R}/etc/slackpkg/mirrors"
gate
assert_equal "two mirrors are refused" 1 "${STATUS}"
assert_contains "two mirrors: release could not be read" "mirror release could not be read" "${OUT}"
fresh
printf 'https://a/slackware64-current/ # my mirror\n' >"${R}/etc/slackpkg/mirrors"
assert_equal "a line with a trailing comment is dropped" "" "$(cycle_mirror_lines)"
gate
assert_equal "a line with a trailing comment is refused" 1 "${STATUS}"
assert_contains "trailing comment: release could not be read" "mirror release could not be read" "${OUT}"
fresh
printf '#https://a/slackware64-16.0/\nhttps://a/slackware64-current/\n' >"${R}/etc/slackpkg/mirrors"
gate
assert_equal "a commented mirror next to the real one passes" 0 "${STATUS}"

# Bootloader.
fresh
: >"${R}/etc/lilo.conf"
assert_equal "lilo.conf next to GRUB" several "$(cycle_bootloader)"
gate
assert_equal "several bootloaders are refused" 1 "${STATUS}"
assert_contains "refusal names several" "bootloader is several" "${OUT}"
fresh
: >"${R}/boot/efi/EFI/GRUB/elilo.conf"
assert_equal "elilo.conf next to GRUB" several "$(cycle_bootloader)"
fresh
rm "${R}/boot/grub/grub.cfg"
assert_equal "no grub.cfg" unknown "$(cycle_bootloader)"
gate
assert_equal "unknown bootloader is refused" 1 "${STATUS}"
assert_contains "refusal names unknown" "bootloader is unknown" "${OUT}"
fresh
rm "${R}/boot/efi/EFI/GRUB/grubx64.efi"
assert_equal "no grubx64.efi" unknown "$(cycle_bootloader)"

# ELILO on EFI is accepted too.
elilo_fixture_new
cycle_config
assert_equal "fixture of ELILO" elilo-efi "$(cycle_bootloader)"
gate
assert_equal "ELILO passes the gate" 0 "${STATUS}"
assert_equal "ELILO: the gate prints nothing" "" "${OUT}"

# refused_is NAME LOADER - the gate refuses the fixture, and names LOADER.
refused_is() {
	gate
	assert_equal "$1: refused" 1 "${STATUS}"
	assert_equal "$1: the refusal" \
		"bootloader is $2; only grub-efi and elilo-efi are supported" "${OUT}"
}
: >"${R}/etc/lilo.conf"
refused_is "ELILO, lilo.conf next to it" several
rm "${R}/etc/lilo.conf"
efi_order 0003 0004 0000
refused_is "ELILO, GRUB before it" several
efi_order 0004 0003 0000
efi_var BootNext 0300
refused_is "ELILO, another entry next" unknown
rm "${EFIVARS}"/BootNext-*
esp_mount rw,relatime ext4
refused_is "ELILO, /boot/efi is not vfat" unknown
esp_mount rw,relatime
gate
assert_equal "ELILO passes the gate again" "0 " "${STATUS} ${OUT}"
fresh
: >"${R}/etc/lilo.conf"
refused_is "GRUB, lilo.conf next to it" several
fresh
rm "${R}/boot/grub/grub.cfg"
refused_is "no boot loader" unknown

# The caller can give the boot loader that was found before.
fresh
assert_equal "the boot loader is given: accepted" "" "$(cycle_gate elilo-efi)"
assert_equal "the boot loader is given: refused" \
	"bootloader is several; only grub-efi and elilo-efi are supported" "$(cycle_gate several)"

# Variant.
fresh
: >"${R}/usr/libexec/slackpkg/functions.d/slackpkgplus.sh"
assert_equal "slackpkgplus.sh" "slackpkg+" "$(cycle_variant)"
gate
assert_equal "slackpkg+ is refused" 1 "${STATUS}"
assert_contains "refusal names slackpkg+" "variant is slackpkg+" "${OUT}"
fresh
: >"${R}/usr/libexec/slackpkg/functions.d/local.sh"
assert_equal "local.sh" unknown:local.sh "$(cycle_variant)"
gate
assert_equal "unexpected file is refused" 1 "${STATUS}"
assert_contains "refusal names the file" "unknown:local.sh" "${OUT}"

finish
